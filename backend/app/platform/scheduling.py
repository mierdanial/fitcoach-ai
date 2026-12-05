"""Trainer availability and appointment booking.

Rules are enforced here, never only in the app:
- times are stored in UTC; working hours are in the workspace's time zone;
- a booking must fit the trainer's weekly hours and avoid blocked periods;
- a trainer's pending/confirmed bookings (and slots a client has asked to
  move to) never overlap. Each booking first locks the trainer's schedule
  row, so simultaneous requests for one trainer run one at a time;
- clients book only their assigned trainer unless the gym allows any trainer.
"""

from dataclasses import dataclass
from datetime import date, datetime, time, timedelta, timezone
from zoneinfo import ZoneInfo

from sqlalchemy import and_, or_, select, update
from sqlalchemy.orm import Session

from ..models import (
    ACTIVE_APPOINTMENT_STATUSES,
    Appointment,
    AppointmentEvent,
    AvailabilityBlock,
    AvailabilityRule,
    TrainerSchedule,
    User,
    Workspace,
    WorkspaceMember,
    utcnow,
)
from . import errors
from .permissions import WorkspaceContext
from .service import as_utc, audit, current_trainer_of

MAX_RANGE_DAYS = 42
MIN_DURATION, MAX_DURATION = 15, 240


def to_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        raise errors.invalid("timezone_required",
                             "Times must include a time zone offset, e.g. +08:00.")
    return value.astimezone(timezone.utc)


def zone(workspace: Workspace) -> ZoneInfo:
    return ZoneInfo(workspace.timezone)


def local_naive(value: datetime, workspace: Workspace) -> datetime:
    return as_utc(value).astimezone(zone(workspace)).replace(tzinfo=None)


def local_today(workspace: Workspace) -> date:
    return utcnow().astimezone(zone(workspace)).date()


# ---------------------------------------------------------------- access


def get_trainer(db: Session, ctx: WorkspaceContext, trainer_member_id: str) -> WorkspaceMember:
    trainer = db.get(WorkspaceMember, trainer_member_id)
    if (trainer is None or trainer.workspace_id != ctx.workspace.id
            or trainer.role != "trainer" or trainer.status != "active"):
        raise errors.not_found("Trainer not found.")
    return trainer


def manages_trainer(ctx: WorkspaceContext, trainer: WorkspaceMember) -> bool:
    """The trainer themself, or a gym owner/manager."""
    own = ctx.member("trainer")
    if own is not None and own.id == trainer.id:
        return True
    return ctx.workspace.type == "gym" and ctx.can("schedule.manage_all")


def require_manages(ctx: WorkspaceContext, trainer: WorkspaceMember) -> None:
    if not manages_trainer(ctx, trainer):
        raise errors.forbidden("You cannot manage this trainer's schedule.")


def client_may_book(db: Session, ctx: WorkspaceContext, trainer: WorkspaceMember) -> bool:
    client = ctx.member("client")
    if client is None:
        return False
    if ctx.workspace.type == "gym" and ctx.workspace.allow_any_trainer_booking:
        return True
    current = current_trainer_of(db, client.id)
    return current is not None and current.trainer_member_id == trainer.id


def bookable_trainers(db: Session, ctx: WorkspaceContext) -> list[WorkspaceMember]:
    client = ctx.member("client")
    if client is None:
        raise errors.forbidden("Only clients book appointments here.")
    if ctx.workspace.type == "gym" and ctx.workspace.allow_any_trainer_booking:
        return list(db.scalars(select(WorkspaceMember).where(
            WorkspaceMember.workspace_id == ctx.workspace.id,
            WorkspaceMember.role == "trainer", WorkspaceMember.status == "active")))
    current = current_trainer_of(db, client.id)
    return [current.trainer] if current is not None else []


# ------------------------------------------------------------ availability


def schedule_for(db: Session, trainer: WorkspaceMember) -> TrainerSchedule:
    schedule = db.get(TrainerSchedule, trainer.id)
    if schedule is None:
        schedule = TrainerSchedule(trainer_member_id=trainer.id,
                                   workspace_id=trainer.workspace_id, durations=[60])
        db.add(schedule)
        db.flush()
    return schedule


def rules_for(db: Session, trainer_member_id: str) -> list[AvailabilityRule]:
    return list(db.scalars(select(AvailabilityRule).where(
        AvailabilityRule.trainer_member_id == trainer_member_id
    ).order_by(AvailabilityRule.weekday, AvailabilityRule.start_minute)))


def blocks_for(db: Session, trainer_member_id: str, start: datetime,
               end: datetime) -> list[AvailabilityBlock]:
    return list(db.scalars(select(AvailabilityBlock).where(
        AvailabilityBlock.trainer_member_id == trainer_member_id,
        AvailabilityBlock.starts_at < end, AvailabilityBlock.ends_at > start,
    ).order_by(AvailabilityBlock.starts_at)))


def set_availability(db: Session, ctx: WorkspaceContext, actor: User,
                     trainer: WorkspaceMember, body) -> TrainerSchedule:
    require_manages(ctx, trainer)
    schedule = schedule_for(db, trainer)
    schedule.slot_minutes = body.slot_minutes
    schedule.durations = sorted(set(body.durations))
    schedule.min_notice_minutes = body.min_notice_minutes
    schedule.max_days_ahead = body.max_days_ahead
    schedule.buffer_minutes = body.buffer_minutes
    for rule in rules_for(db, trainer.id):
        db.delete(rule)
    db.flush()
    for window in body.weekly:
        db.add(AvailabilityRule(
            workspace_id=ctx.workspace.id, trainer_member_id=trainer.id,
            weekday=window.weekday, start_minute=window.start_minute,
            end_minute=window.end_minute))
    db.flush()
    audit(db, actor, "availability.updated", "trainer_schedule", trainer.id, ctx.workspace.id,
          trainer_member_id=trainer.id)
    return schedule


def add_block(db: Session, ctx: WorkspaceContext, actor: User, trainer: WorkspaceMember,
              start_date: date, end_date: date, start_minute: int | None,
              end_minute: int | None, reason: str) -> tuple[AvailabilityBlock, int]:
    """Block whole local days (or part of one day). Returns how many active
    bookings fall inside it, so the trainer can deal with them."""
    require_manages(ctx, trainer)
    tz = zone(ctx.workspace)
    if start_minute is None:
        starts = datetime.combine(start_date, time(), tz)
        ends = datetime.combine(end_date + timedelta(days=1), time(), tz)
    else:
        starts = datetime.combine(start_date, time(), tz) + timedelta(minutes=start_minute)
        ends = datetime.combine(start_date, time(), tz) + timedelta(minutes=end_minute)
    block = AvailabilityBlock(
        workspace_id=ctx.workspace.id, trainer_member_id=trainer.id,
        starts_at=starts.astimezone(timezone.utc), ends_at=ends.astimezone(timezone.utc),
        reason=reason, created_by_user_id=actor.id)
    db.add(block)
    db.flush()
    affected = len(overlapping(db, trainer.id, block.starts_at, block.ends_at))
    audit(db, actor, "availability.blocked", "availability_block", block.id, ctx.workspace.id,
          trainer_member_id=trainer.id)
    return block, affected


def delete_block(db: Session, ctx: WorkspaceContext, actor: User, trainer: WorkspaceMember,
                 block_id: str) -> None:
    require_manages(ctx, trainer)
    block = db.get(AvailabilityBlock, block_id)
    if block is None or block.trainer_member_id != trainer.id:
        raise errors.not_found("Blocked time not found.")
    db.delete(block)
    audit(db, actor, "availability.unblocked", "availability_block", block_id, ctx.workspace.id,
          trainer_member_id=trainer.id)


# ------------------------------------------------------- overlap checking


def overlapping(db: Session, trainer_member_id: str, start: datetime, end: datetime,
                exclude_id: str | None = None) -> list[Appointment]:
    """Active bookings of this trainer that intersect [start, end), including
    slots that clients have asked to move to (those are held too)."""
    query = select(Appointment).where(
        Appointment.trainer_member_id == trainer_member_id,
        or_(
            and_(Appointment.status.in_(ACTIVE_APPOINTMENT_STATUSES),
                 Appointment.starts_at < end, Appointment.ends_at > start),
            and_(Appointment.change_request == "reschedule",
                 Appointment.requested_starts_at < end,
                 Appointment.requested_ends_at > start),
        ),
    )
    if exclude_id:
        query = query.where(Appointment.id != exclude_id)
    return list(db.scalars(query))


def lock_trainer(db: Session, trainer: WorkspaceMember) -> None:
    """Serialise bookings for one trainer. Taking the row lock (PostgreSQL)
    or the write lock (SQLite) before reading means a second concurrent
    booking waits and then sees the first one."""
    schedule_for(db, trainer)
    db.execute(update(TrainerSchedule)
               .where(TrainerSchedule.trainer_member_id == trainer.id)
               .values(lock_version=TrainerSchedule.lock_version + 1))


@dataclass
class Window:
    start: datetime
    end: datetime


def check_slot(db: Session, workspace: Workspace, trainer: WorkspaceMember, start: datetime,
               end: datetime, *, for_client: bool, exclude_id: str | None = None) -> None:
    """Raise a clear error if [start, end) cannot be booked with this trainer."""
    now = utcnow()
    if start <= now:
        raise errors.invalid("in_the_past", "Choose a time in the future.")
    schedule = schedule_for(db, trainer)
    tz = zone(workspace)
    local_start, local_end = start.astimezone(tz), end.astimezone(tz)
    if local_start.date() != local_end.date() and local_end.time() != time():
        raise errors.invalid("crosses_midnight", "A session must start and end on the same day.")
    if for_client:
        if start < now + timedelta(minutes=schedule.min_notice_minutes):
            hours = schedule.min_notice_minutes / 60
            raise errors.invalid(
                "too_soon", f"Book at least {hours:g} hour{'s' if hours != 1 else ''} ahead.")
        if local_start.date() > local_today(workspace) + timedelta(days=schedule.max_days_ahead):
            raise errors.invalid(
                "too_far", f"You can book up to {schedule.max_days_ahead} days ahead.")
        minutes = int((end - start).total_seconds() // 60)
        if minutes not in schedule.durations:
            raise errors.invalid("duration_not_offered",
                                 "This trainer does not offer that session length.")

    start_minute = local_start.hour * 60 + local_start.minute
    end_minute = start_minute + int((end - start).total_seconds() // 60)
    fits = [r for r in rules_for(db, trainer.id)
            if r.weekday == local_start.weekday()
            and r.start_minute <= start_minute and end_minute <= r.end_minute]
    if not fits:
        raise errors.conflict("outside_hours", "The trainer is not available at that time.")
    if for_client and not any((start_minute - r.start_minute) % schedule.slot_minutes == 0
                              for r in fits):
        raise errors.invalid("not_a_slot", "Choose one of the available start times.")
    if blocks_for(db, trainer.id, start, end):
        raise errors.conflict("blocked", "The trainer is unavailable on that date.")
    buffer = timedelta(minutes=schedule.buffer_minutes)
    if overlapping(db, trainer.id, start - buffer, end + buffer, exclude_id):
        if buffer and not overlapping(db, trainer.id, start, end, exclude_id):
            raise errors.conflict(
                "buffer", f"The trainer keeps {schedule.buffer_minutes} minutes free between sessions.")
        raise errors.conflict("slot_taken", "That time has just been booked. Choose another slot.")


def compute_slots(db: Session, workspace: Workspace, trainer: WorkspaceMember, first: date,
                  last: date, duration: int, for_client: bool) -> list[Window]:
    if last < first or (last - first).days >= MAX_RANGE_DAYS:
        raise errors.invalid("bad_range", f"Ask for at most {MAX_RANGE_DAYS} days at a time.")
    schedule = schedule_for(db, trainer)
    if for_client and duration not in schedule.durations:
        raise errors.invalid("duration_not_offered",
                             "This trainer does not offer that session length.")
    tz = zone(workspace)
    now = utcnow()
    earliest = now + timedelta(minutes=schedule.min_notice_minutes if for_client else 0)
    latest_day = local_today(workspace) + timedelta(days=schedule.max_days_ahead)
    range_start = datetime.combine(first, time(), tz).astimezone(timezone.utc)
    range_end = datetime.combine(last + timedelta(days=1), time(), tz).astimezone(timezone.utc)
    busy = [Window(as_utc(b.starts_at), as_utc(b.ends_at))
            for b in blocks_for(db, trainer.id, range_start, range_end)]
    pad = timedelta(minutes=schedule.buffer_minutes)
    for a in overlapping(db, trainer.id, range_start - pad, range_end + pad):
        if a.status in ACTIVE_APPOINTMENT_STATUSES:
            busy.append(Window(as_utc(a.starts_at) - pad, as_utc(a.ends_at) + pad))
        if a.change_request == "reschedule" and a.requested_starts_at:
            busy.append(Window(as_utc(a.requested_starts_at) - pad,
                               as_utc(a.requested_ends_at) + pad))
    rules = rules_for(db, trainer.id)
    slots: list[Window] = []
    day = first
    while day <= last:
        if not (for_client and day > latest_day):
            for rule in (r for r in rules if r.weekday == day.weekday()):
                minute = rule.start_minute
                while minute + duration <= rule.end_minute:
                    start = (datetime.combine(day, time(), tz)
                             + timedelta(minutes=minute)).astimezone(timezone.utc)
                    end = start + timedelta(minutes=duration)
                    if start >= earliest and not any(b.start < end and b.end > start
                                                     for b in busy):
                        slots.append(Window(start, end))
                    minute += schedule.slot_minutes
        day += timedelta(days=1)
    return slots


# ------------------------------------------------------------ appointments


def _event(db: Session, appointment: Appointment, actor: User, action: str,
           from_status: str | None, note: str = "") -> None:
    db.add(AppointmentEvent(
        appointment_id=appointment.id, workspace_id=appointment.workspace_id,
        actor_user_id=actor.id, action=action, from_status=from_status,
        to_status=appointment.status, note=note))
    _notify(db, appointment, actor, action, note)


def _notify(db: Session, a: Appointment, actor: User, action: str, note: str) -> None:
    """Every recorded change tells the people involved, except whoever made it."""
    from .notifications import notify_appointment, reason_suffix, when

    client, trainer = a.client.user.display_name, a.trainer.user.display_name
    at, why, by = when(a), reason_suffix(note), actor.display_name
    messages = {
        "requested": ("booking_requested", None,
                      ("New booking request", f"{client} requested {at}.{why}")),
        "approved": ("booking_confirmed",
                     ("Session confirmed", f"{at} with {trainer} is confirmed."),
                     ("Booking confirmed", f"{by} confirmed {client} on {at}.")),
        "rejected": ("booking_declined",
                     ("Request declined", f"{trainer} can't take {at}.{why}"),
                     ("Request declined", f"{by} declined {client}'s request for {at}.{why}")),
        "cancelled": ("booking_cancelled",
                      ("Session cancelled", f"{at} with {trainer} was cancelled.{why}"),
                      ("Session cancelled", f"{client} on {at} was cancelled.{why}")),
        "withdrawn": ("booking_withdrawn", None,
                      ("Request withdrawn", f"{client} withdrew the request for {at}.{why}")),
        "cancel_requested": ("cancel_requested", None,
                             ("Cancellation requested", f"{client} asked to cancel {at}.{why}")),
        "reschedule_requested": (
            "reschedule_requested", None,
            ("New time requested",
             f"{client} asked to move {at} to "
             f"{when(a, a.requested_starts_at) if a.requested_starts_at else 'another time'}.{why}")),
        "time_changed": ("time_changed", None,
                         ("Requested time changed", f"{client} now asks for {at}.{why}")),
        "cancel_declined": ("change_declined",
                            ("Cancellation declined", f"{trainer} kept {at} as booked.{why}"), None),
        "reschedule_declined": ("change_declined",
                                ("New time declined", f"{trainer} kept {at} as booked.{why}"), None),
    }
    if action == "booked":
        if a.rescheduled_from_id:
            messages["booked"] = ("booking_rescheduled",
                                  ("Session moved", f"Your session with {trainer} is now {at}."),
                                  ("Session moved", f"{client}'s session is now {at}."))
        else:
            messages["booked"] = ("booking_booked",
                                  ("Session booked", f"{trainer} booked a session for you on {at}."),
                                  ("Session booked", f"{by} booked {client} with you on {at}."))
    entry = messages.get(action)
    if entry is None:  # completed, notes, the old half of a move: nothing to announce
        return
    kind, to_client, to_trainer = entry
    notify_appointment(db, actor, a, kind, to_client=to_client, to_trainer=to_trainer)


def _validate_duration(duration: int) -> None:
    if not (MIN_DURATION <= duration <= MAX_DURATION) or duration % 5:
        raise errors.invalid("bad_duration", "Sessions are 15 to 240 minutes, in steps of 5.")


def create_appointment(db: Session, ctx: WorkspaceContext, actor: User, trainer_member_id: str,
                       client_member_id: str | None, starts_at: datetime, duration: int,
                       note: str) -> Appointment:
    trainer = get_trainer(db, ctx, trainer_member_id)
    _validate_duration(duration)
    start = to_utc(starts_at)
    end = start + timedelta(minutes=duration)

    if client_member_id is not None:
        # Staff booking on a client's behalf: confirmed straight away.
        require_manages(ctx, trainer)
        client = db.get(WorkspaceMember, client_member_id)
        if (client is None or client.workspace_id != ctx.workspace.id
                or client.role != "client" or client.status != "active"):
            raise errors.not_found("Client not found.")
        own = ctx.member("trainer")
        if not ctx.can("schedule.manage_all") or ctx.workspace.type != "gym":
            current = current_trainer_of(db, client.id)
            if own is None or current is None or current.trainer_member_id != own.id:
                raise errors.forbidden("You can only book sessions for your own clients.")
        status, for_client = "confirmed", False
    else:
        client = ctx.member("client")
        if client is None:
            raise errors.forbidden("Only clients can request appointments.")
        if not client_may_book(db, ctx, trainer):
            raise errors.forbidden("You can only book with your assigned trainer.")
        status, for_client = "pending", True

    lock_trainer(db, trainer)
    check_slot(db, ctx.workspace, trainer, start, end, for_client=for_client)
    clash = db.scalar(select(Appointment.id).where(
        Appointment.client_member_id == client.id,
        Appointment.status.in_(ACTIVE_APPOINTMENT_STATUSES),
        Appointment.starts_at < end, Appointment.ends_at > start))
    if clash:
        raise errors.conflict("client_busy", "The client already has a session at that time.")

    appointment = Appointment(
        workspace_id=ctx.workspace.id, trainer_member_id=trainer.id, client_member_id=client.id,
        starts_at=start, ends_at=end, status=status, created_by_user_id=actor.id,
        client_note=note if for_client else "")
    db.add(appointment)
    db.flush()
    _event(db, appointment, actor, "requested" if for_client else "booked", None, note)
    return appointment


def get_appointment(db: Session, ctx: WorkspaceContext, appointment_id: str) -> Appointment:
    """Load an appointment the caller may see; anything else is not found."""
    appointment = db.get(Appointment, appointment_id)
    if appointment is None or appointment.workspace_id != ctx.workspace.id:
        raise errors.not_found("Appointment not found.")
    if manages_trainer(ctx, appointment.trainer):
        return appointment
    client = ctx.member("client")
    if client is not None and client.id == appointment.client_member_id:
        return appointment
    raise errors.not_found("Appointment not found.")


def is_staff_for(ctx: WorkspaceContext, appointment: Appointment) -> bool:
    return manages_trainer(ctx, appointment.trainer)


def list_appointments(db: Session, ctx: WorkspaceContext, start: datetime | None,
                      end: datetime | None, status: str | None,
                      trainer_member_id: str | None) -> list[Appointment]:
    query = select(Appointment).where(Appointment.workspace_id == ctx.workspace.id)
    if start is not None:
        query = query.where(Appointment.ends_at > to_utc(start))
    if end is not None:
        query = query.where(Appointment.starts_at < to_utc(end))
    if status:
        query = query.where(Appointment.status == status)
    if ctx.workspace.type == "gym" and ctx.can("schedule.manage_all"):
        if trainer_member_id:
            query = query.where(Appointment.trainer_member_id == trainer_member_id)
    elif ctx.member("trainer") is not None:
        query = query.where(Appointment.trainer_member_id == ctx.member("trainer").id)
    elif ctx.member("client") is not None:
        query = query.where(Appointment.client_member_id == ctx.member("client").id)
    else:
        raise errors.forbidden()
    return list(db.scalars(query.order_by(Appointment.starts_at).limit(500)))


def _require_staff(ctx: WorkspaceContext, appointment: Appointment) -> None:
    if not is_staff_for(ctx, appointment):
        raise errors.forbidden("Only the trainer or gym staff can do that.")


def _require_status(appointment: Appointment, *allowed: str) -> None:
    if appointment.status not in allowed:
        raise errors.conflict("wrong_status",
                              f"This appointment is {appointment.status} and cannot be changed.")


def approve(db: Session, ctx: WorkspaceContext, actor: User, appointment: Appointment) -> None:
    _require_staff(ctx, appointment)
    _require_status(appointment, "pending")
    lock_trainer(db, appointment.trainer)
    start, end = as_utc(appointment.starts_at), as_utc(appointment.ends_at)
    if start <= utcnow():
        raise errors.conflict("in_the_past", "This request's time has already passed.")
    # Hours or blocked dates may have changed since the client asked.
    check_slot(db, ctx.workspace, appointment.trainer, start, end, for_client=False,
               exclude_id=appointment.id)
    appointment.status = "confirmed"
    _event(db, appointment, actor, "approved", "pending")


def reject(db: Session, ctx: WorkspaceContext, actor: User, appointment: Appointment,
           reason: str) -> None:
    _require_staff(ctx, appointment)
    _require_status(appointment, "pending")
    appointment.status = "rejected"
    _event(db, appointment, actor, "rejected", "pending", reason)


def cancel(db: Session, ctx: WorkspaceContext, actor: User, appointment: Appointment,
           reason: str) -> None:
    """Staff cancel directly. A client withdraws a pending request directly,
    but asks the trainer to cancel a confirmed session."""
    _require_status(appointment, "pending", "confirmed")
    before = appointment.status
    if is_staff_for(ctx, appointment):
        appointment.status = "cancelled"
        appointment.change_request = None
        appointment.requested_starts_at = appointment.requested_ends_at = None
        _event(db, appointment, actor, "cancelled", before, reason)
        return
    if as_utc(appointment.starts_at) <= utcnow():
        raise errors.conflict("in_the_past", "This session has already started.")
    if before == "pending":
        appointment.status = "cancelled"
        _event(db, appointment, actor, "withdrawn", before, reason)
        return
    if appointment.change_request:
        raise errors.conflict("change_pending", "You already have a request open for this session.")
    appointment.change_request = "cancel"
    appointment.change_reason = reason
    _event(db, appointment, actor, "cancel_requested", before, reason)


def _move(db: Session, actor: User, appointment: Appointment, start: datetime,
          end: datetime, note: str) -> Appointment:
    """Replace a booking with a confirmed one at a new time; the old record is
    kept with status 'rescheduled' so the history is never lost."""
    before = appointment.status
    appointment.status = "rescheduled"
    appointment.change_request = None
    appointment.requested_starts_at = appointment.requested_ends_at = None
    db.flush()  # frees the old slot before the new booking is inserted
    replacement = Appointment(
        workspace_id=appointment.workspace_id, trainer_member_id=appointment.trainer_member_id,
        client_member_id=appointment.client_member_id, starts_at=start, ends_at=end,
        status="confirmed", created_by_user_id=actor.id, client_note=appointment.client_note,
        trainer_notes=appointment.trainer_notes, rescheduled_from_id=appointment.id)
    db.add(replacement)
    db.flush()
    _event(db, appointment, actor, "rescheduled", before, note)
    _event(db, replacement, actor, "booked", None, f"Moved from an earlier time. {note}".strip())
    return replacement


def reschedule(db: Session, ctx: WorkspaceContext, actor: User, appointment: Appointment,
               starts_at: datetime, duration: int, reason: str) -> Appointment:
    _require_status(appointment, "pending", "confirmed")
    _validate_duration(duration)
    start = to_utc(starts_at)
    end = start + timedelta(minutes=duration)
    lock_trainer(db, appointment.trainer)
    if is_staff_for(ctx, appointment):
        check_slot(db, ctx.workspace, appointment.trainer, start, end, for_client=False,
                   exclude_id=appointment.id)
        return _move(db, actor, appointment, start, end, reason)

    if as_utc(appointment.starts_at) <= utcnow():
        raise errors.conflict("in_the_past", "This session has already started.")
    check_slot(db, ctx.workspace, appointment.trainer, start, end, for_client=True,
               exclude_id=appointment.id)
    if appointment.status == "pending":
        # Still only a request: just change the requested time.
        appointment.starts_at, appointment.ends_at = start, end
        _event(db, appointment, actor, "time_changed", "pending", reason)
        return appointment
    if appointment.change_request:
        raise errors.conflict("change_pending", "You already have a request open for this session.")
    appointment.change_request = "reschedule"
    appointment.requested_starts_at, appointment.requested_ends_at = start, end
    appointment.change_reason = reason
    _event(db, appointment, actor, "reschedule_requested", "confirmed", reason)
    return appointment


def respond_to_change(db: Session, ctx: WorkspaceContext, actor: User, appointment: Appointment,
                      accept: bool, note: str) -> Appointment:
    _require_staff(ctx, appointment)
    if appointment.status != "confirmed" or not appointment.change_request:
        raise errors.conflict("no_change_request", "There is no open request for this session.")
    kind = appointment.change_request
    if not accept:
        appointment.change_request = None
        appointment.requested_starts_at = appointment.requested_ends_at = None
        _event(db, appointment, actor, f"{kind}_declined", "confirmed", note)
        return appointment
    if kind == "cancel":
        appointment.change_request = None
        appointment.status = "cancelled"
        _event(db, appointment, actor, "cancelled", "confirmed", note or appointment.change_reason)
        return appointment
    lock_trainer(db, appointment.trainer)
    start, end = as_utc(appointment.requested_starts_at), as_utc(appointment.requested_ends_at)
    appointment.change_request = None  # release the held slot before re-checking it
    appointment.requested_starts_at = appointment.requested_ends_at = None
    db.flush()
    check_slot(db, ctx.workspace, appointment.trainer, start, end, for_client=False,
               exclude_id=appointment.id)
    return _move(db, actor, appointment, start, end, note or appointment.change_reason)


def complete(db: Session, ctx: WorkspaceContext, actor: User, appointment: Appointment) -> None:
    _require_staff(ctx, appointment)
    _require_status(appointment, "confirmed")
    if as_utc(appointment.starts_at) > utcnow():
        raise errors.conflict("not_started", "You can mark a session done once it has started.")
    appointment.status = "completed"
    appointment.change_request = None
    _event(db, appointment, actor, "completed", "confirmed")


def set_notes(db: Session, ctx: WorkspaceContext, actor: User, appointment: Appointment,
              notes: str) -> None:
    _require_staff(ctx, appointment)
    appointment.trainer_notes = notes
    _event(db, appointment, actor, "notes_updated", appointment.status)


def history(db: Session, appointment: Appointment) -> list[AppointmentEvent]:
    return list(db.scalars(select(AppointmentEvent).where(
        AppointmentEvent.appointment_id == appointment.id
    ).order_by(AppointmentEvent.created_at)))


def my_appointments(db: Session, user: User, upcoming_only: bool) -> list[Appointment]:
    """A client's appointments across every workspace they belong to."""
    member_ids = list(db.scalars(select(WorkspaceMember.id).where(
        WorkspaceMember.user_id == user.id, WorkspaceMember.role == "client",
        WorkspaceMember.status == "active")))
    if not member_ids:
        return []
    query = select(Appointment).where(Appointment.client_member_id.in_(member_ids))
    if upcoming_only:
        query = query.where(Appointment.ends_at > utcnow(),
                            Appointment.status.in_(ACTIVE_APPOINTMENT_STATUSES))
    return list(db.scalars(query.order_by(Appointment.starts_at).limit(200)))


def update_booking_setting(db: Session, ctx: WorkspaceContext, actor: User,
                           allow_any_trainer: bool) -> None:
    if ctx.workspace.type != "gym" or not ctx.can("schedule.manage_all"):
        raise errors.forbidden("Only gym owners and managers can change booking settings.")
    ctx.workspace.allow_any_trainer_booking = allow_any_trainer
    audit(db, actor, "workspace.booking_setting", "workspace", ctx.workspace.id,
          ctx.workspace.id, allow_any_trainer=allow_any_trainer)


def cancel_future_for(db: Session, actor: User, member: WorkspaceMember,
                      trainer_member_id: str | None = None, reason: str = "") -> None:
    """When a relationship ends, the client's or trainer's upcoming bookings
    end with it, with a recorded reason."""
    column = (Appointment.trainer_member_id if member.role == "trainer"
              else Appointment.client_member_id)
    query = select(Appointment).where(
        column == member.id, Appointment.status.in_(ACTIVE_APPOINTMENT_STATUSES),
        Appointment.ends_at > utcnow())
    if trainer_member_id:
        query = query.where(Appointment.trainer_member_id == trainer_member_id)
    for appointment in db.scalars(query):
        before = appointment.status
        appointment.status = "cancelled"
        appointment.change_request = None
        appointment.requested_starts_at = appointment.requested_ends_at = None
        _event(db, appointment, actor, "cancelled", before, reason)


def cancel_open_requests_with(db: Session, actor: User, client: WorkspaceMember,
                              trainer_member_id: str, reason: str) -> None:
    """When a client moves to another trainer (or none), booking requests still
    waiting for the old trainer are closed; confirmed sessions stay booked."""
    for appointment in db.scalars(select(Appointment).where(
        Appointment.client_member_id == client.id,
        Appointment.trainer_member_id == trainer_member_id,
        Appointment.status == "pending",
    )):
        appointment.status = "cancelled"
        _event(db, appointment, actor, "cancelled", "pending", reason)


# ---------------------------------------------------- conflicts and overview


def conflict_of(db: Session, a: Appointment, rules_cache: dict) -> str | None:
    """Why an upcoming active booking no longer fits: the trainer's hours or
    days off changed after it was made, or another booking overlaps it."""
    if a.status not in ACTIVE_APPOINTMENT_STATUSES or as_utc(a.ends_at) <= utcnow():
        return None
    start, end = as_utc(a.starts_at), as_utc(a.ends_at)
    tz = zone(a.workspace)
    local = start.astimezone(tz)
    s_min = local.hour * 60 + local.minute
    e_min = s_min + int((end - start).total_seconds() // 60)
    if a.trainer_member_id not in rules_cache:
        rules_cache[a.trainer_member_id] = rules_for(db, a.trainer_member_id)
    if not any(r.weekday == local.weekday() and r.start_minute <= s_min and e_min <= r.end_minute
               for r in rules_cache[a.trainer_member_id]):
        return "outside_hours"
    if blocks_for(db, a.trainer_member_id, start, end):
        return "blocked"
    if any(o.status in ACTIVE_APPOINTMENT_STATUSES
           for o in overlapping(db, a.trainer_member_id, start, end, a.id)):
        return "overlap"
    return None


def availability_overview(db: Session, ctx: WorkspaceContext) -> list[dict]:
    """Gym owners/managers: every trainer's hours, upcoming days off and load."""
    if ctx.workspace.type != "gym" or not ctx.can("schedule.manage_all"):
        raise errors.forbidden("Only gym owners and managers can see every trainer's schedule.")
    now = utcnow()
    week = now + timedelta(days=7)
    trainers = list(db.scalars(select(WorkspaceMember).where(
        WorkspaceMember.workspace_id == ctx.workspace.id, WorkspaceMember.role == "trainer",
        WorkspaceMember.status == "active").order_by(WorkspaceMember.created_at)))
    rows = []
    for t in trainers:
        schedule = schedule_for(db, t)
        upcoming = list(db.scalars(select(Appointment).where(
            Appointment.trainer_member_id == t.id,
            Appointment.status.in_(ACTIVE_APPOINTMENT_STATUSES), Appointment.ends_at > now)))
        cache: dict = {}
        rows.append({
            "trainer_member_id": t.id,
            "name": t.user.display_name,
            "rules": rules_for(db, t.id),
            "durations": schedule.durations,
            "buffer_minutes": schedule.buffer_minutes,
            "blocks": blocks_for(db, t.id, now, now + timedelta(days=60))[:3],
            "sessions_next_7d": sum(1 for a in upcoming if a.status == "confirmed"
                                    and as_utc(a.starts_at) < week),
            "open_requests": sum(1 for a in upcoming if a.status == "pending" or a.change_request),
            "conflicts": sum(1 for a in upcoming if conflict_of(db, a, cache)),
        })
    return rows
