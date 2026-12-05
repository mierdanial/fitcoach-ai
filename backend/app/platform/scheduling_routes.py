"""HTTP routes for availability and appointments.

Same rules as the rest of the platform: verified user, workspace membership
resolved first (non-members get 404), permissions checked in scheduling.py.
"""

from datetime import date, datetime

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session

from ..db import get_db
from sqlalchemy import select

from ..models import Appointment, TrainingSession, User
from . import scheduling as sched
from .permissions import WorkspaceContext
from .schemas import (
    AppointmentCreate,
    AppointmentEventOut,
    AppointmentOut,
    AvailabilityOut,
    AvailabilityUpdate,
    BlockCreate,
    BlockOut,
    BookableTrainerOut,
    BookingSettingUpdate,
    NotesBody,
    ReasonBody,
    RescheduleBody,
    RespondBody,
    SlotOut,
    TrainerAvailabilityRow,
    WorkspaceOut,
    _hhmm,
    minutes_to_hhmm,
)
from .service import as_utc, load_context

router = APIRouter(tags=["scheduling"])


def _deps():
    # Imported lazily: routes.py includes this router at import time.
    from .routes import current_user, workspace_context
    return current_user, workspace_context


current_user, workspace_context = _deps()


# ----------------------------------------------------------------- helpers


def _availability_out(db: Session, ctx: WorkspaceContext, trainer, affected: int = 0):
    schedule = sched.schedule_for(db, trainer)
    now = sched.utcnow()
    blocks = sched.blocks_for(db, trainer.id, now, now.replace(year=now.year + 2))
    return AvailabilityOut(
        trainer_member_id=trainer.id, trainer_name=trainer.user.display_name,
        timezone=ctx.workspace.timezone, slot_minutes=schedule.slot_minutes,
        durations=schedule.durations, min_notice_minutes=schedule.min_notice_minutes,
        max_days_ahead=schedule.max_days_ahead, buffer_minutes=schedule.buffer_minutes,
        weekly=[{"weekday": r.weekday, "start": minutes_to_hhmm(r.start_minute),
                 "end": minutes_to_hhmm(r.end_minute)} for r in sched.rules_for(db, trainer.id)],
        blocks=[BlockOut(id=b.id, starts_at=as_utc(b.starts_at), ends_at=as_utc(b.ends_at),
                         local_start=sched.local_naive(b.starts_at, ctx.workspace),
                         local_end=sched.local_naive(b.ends_at, ctx.workspace),
                         reason=b.reason) for b in blocks],
        affected_bookings=affected,
    )


def appointment_out(db: Session, a: Appointment, can_manage: bool,
                    with_history: bool = False, rules_cache: dict | None = None) -> AppointmentOut:
    ws = a.workspace
    return AppointmentOut(
        id=a.id, workspace_id=a.workspace_id, workspace_name=ws.name, timezone=ws.timezone,
        trainer_member_id=a.trainer_member_id, trainer_name=a.trainer.user.display_name,
        trainer_email=a.trainer.user.email,
        client_member_id=a.client_member_id, client_name=a.client.user.display_name,
        client_email=a.client.user.email if can_manage else None,
        updated_at=as_utc(a.updated_at),
        conflict=(sched.conflict_of(db, a, rules_cache if rules_cache is not None else {})
                  if can_manage else None),
        **_training_link(db, a, can_manage),
        starts_at=as_utc(a.starts_at), ends_at=as_utc(a.ends_at),
        local_start=sched.local_naive(a.starts_at, ws), local_end=sched.local_naive(a.ends_at, ws),
        duration_minutes=int((as_utc(a.ends_at) - as_utc(a.starts_at)).total_seconds() // 60),
        status=a.status, client_note=a.client_note,
        trainer_notes=a.trainer_notes if can_manage else None,
        change_request=a.change_request,
        requested_local_start=(sched.local_naive(a.requested_starts_at, ws)
                               if a.requested_starts_at else None),
        requested_local_end=(sched.local_naive(a.requested_ends_at, ws)
                             if a.requested_ends_at else None),
        change_reason=a.change_reason, rescheduled_from_id=a.rescheduled_from_id,
        can_manage=can_manage, created_at=as_utc(a.created_at),
        history=[AppointmentEventOut(
            action=e.action, from_status=e.from_status, to_status=e.to_status, note=e.note,
            actor_name=db.get(User, e.actor_user_id).display_name, at=as_utc(e.created_at),
        ) for e in sched.history(db, a)] if with_history else [],
    )


def _training_link(db: Session, a: Appointment, can_manage: bool) -> dict:
    record = db.scalar(select(TrainingSession).where(TrainingSession.appointment_id == a.id))
    if record is None:
        return {"training_session_id": None, "attendance": None}
    visible = can_manage or record.status == "completed" or record.shared_with_client
    return {"training_session_id": record.id if visible else None,
            "attendance": record.attendance if visible and record.attendance != "unknown" else None}


def _out(db: Session, ctx: WorkspaceContext, a: Appointment, with_history=True,
         rules_cache: dict | None = None):
    return appointment_out(db, a, sched.is_staff_for(ctx, a), with_history, rules_cache)


# ------------------------------------------------------------ availability


@router.get("/workspaces/{workspace_id}/trainers/{trainer_member_id}/availability",
            response_model=AvailabilityOut)
def get_availability(trainer_member_id: str, ctx: WorkspaceContext = Depends(workspace_context),
                     db: Session = Depends(get_db)):
    trainer = sched.get_trainer(db, ctx, trainer_member_id)
    sched.require_manages(ctx, trainer)
    return _availability_out(db, ctx, trainer)


@router.put("/workspaces/{workspace_id}/trainers/{trainer_member_id}/availability",
            response_model=AvailabilityOut)
def put_availability(trainer_member_id: str, body: AvailabilityUpdate,
                     ctx: WorkspaceContext = Depends(workspace_context),
                     user: User = Depends(current_user), db: Session = Depends(get_db)):
    trainer = sched.get_trainer(db, ctx, trainer_member_id)
    sched.set_availability(db, ctx, user, trainer, body)
    return _availability_out(db, ctx, trainer)


@router.post("/workspaces/{workspace_id}/trainers/{trainer_member_id}/blocks",
             response_model=AvailabilityOut, status_code=201)
def post_block(trainer_member_id: str, body: BlockCreate,
               ctx: WorkspaceContext = Depends(workspace_context),
               user: User = Depends(current_user), db: Session = Depends(get_db)):
    trainer = sched.get_trainer(db, ctx, trainer_member_id)
    _, affected = sched.add_block(
        db, ctx, user, trainer, body.start_date, body.end_date or body.start_date,
        _hhmm(body.start_time) if body.start_time else None,
        _hhmm(body.end_time) if body.end_time else None, body.reason.strip())
    return _availability_out(db, ctx, trainer, affected)


@router.delete("/workspaces/{workspace_id}/trainers/{trainer_member_id}/blocks/{block_id}",
               response_model=AvailabilityOut)
def delete_block(trainer_member_id: str, block_id: str,
                 ctx: WorkspaceContext = Depends(workspace_context),
                 user: User = Depends(current_user), db: Session = Depends(get_db)):
    trainer = sched.get_trainer(db, ctx, trainer_member_id)
    sched.delete_block(db, ctx, user, trainer, block_id)
    db.flush()
    return _availability_out(db, ctx, trainer)


@router.get("/workspaces/{workspace_id}/trainers/{trainer_member_id}/slots",
            response_model=list[SlotOut])
def get_slots(trainer_member_id: str, start: date = Query(alias="from"),
              end: date = Query(alias="to"), duration: int = Query(ge=15, le=240),
              ctx: WorkspaceContext = Depends(workspace_context), db: Session = Depends(get_db)):
    trainer = sched.get_trainer(db, ctx, trainer_member_id)
    staff = sched.manages_trainer(ctx, trainer)
    if not staff and not sched.client_may_book(db, ctx, trainer):
        # Clients only see trainers they are allowed to book.
        raise sched.errors.not_found("Trainer not found.")
    slots = sched.compute_slots(db, ctx.workspace, trainer, start, end, duration,
                                for_client=not staff)
    return [SlotOut(starts_at=s.start, ends_at=s.end,
                    local_start=sched.local_naive(s.start, ctx.workspace),
                    local_end=sched.local_naive(s.end, ctx.workspace)) for s in slots]


@router.get("/workspaces/{workspace_id}/bookable-trainers",
            response_model=list[BookableTrainerOut])
def get_bookable_trainers(ctx: WorkspaceContext = Depends(workspace_context),
                          db: Session = Depends(get_db)):
    return [BookableTrainerOut(member_id=t.id, name=t.user.display_name,
                               durations=sched.schedule_for(db, t).durations,
                               timezone=ctx.workspace.timezone)
            for t in sched.bookable_trainers(db, ctx)]


@router.patch("/workspaces/{workspace_id}/booking-settings", response_model=WorkspaceOut)
def patch_booking_settings(body: BookingSettingUpdate,
                           ctx: WorkspaceContext = Depends(workspace_context),
                           user: User = Depends(current_user), db: Session = Depends(get_db)):
    sched.update_booking_setting(db, ctx, user, body.allow_any_trainer_booking)
    w = ctx.workspace
    return WorkspaceOut(id=w.id, type=w.type, name=w.name, timezone=w.timezone, status=w.status,
                        my_roles=sorted(ctx.roles),
                        allow_any_trainer_booking=w.allow_any_trainer_booking,
                        admins_see_private_notes=w.admins_see_private_notes)


# ------------------------------------------------------------ appointments


@router.post("/workspaces/{workspace_id}/appointments", response_model=AppointmentOut,
             status_code=201)
def post_appointment(body: AppointmentCreate, ctx: WorkspaceContext = Depends(workspace_context),
                     user: User = Depends(current_user), db: Session = Depends(get_db)):
    a = sched.create_appointment(db, ctx, user, body.trainer_member_id, body.client_member_id,
                                 body.starts_at, body.duration_minutes, body.note.strip())
    return _out(db, ctx, a)


@router.get("/workspaces/{workspace_id}/appointments", response_model=list[AppointmentOut])
def get_appointments(
    start: datetime | None = Query(default=None, alias="from"),
    end: datetime | None = Query(default=None, alias="to"),
    status: str | None = Query(
        default=None, pattern="^(pending|confirmed|completed|cancelled|rejected|rescheduled)$"),
    trainer_member_id: str | None = None,
    ctx: WorkspaceContext = Depends(workspace_context), db: Session = Depends(get_db),
):
    cache: dict = {}
    return [_out(db, ctx, a, with_history=False, rules_cache=cache)
            for a in sched.list_appointments(db, ctx, start, end, status, trainer_member_id)]


@router.get("/workspaces/{workspace_id}/appointments/{appointment_id}",
            response_model=AppointmentOut)
def get_appointment(appointment_id: str, ctx: WorkspaceContext = Depends(workspace_context),
                    db: Session = Depends(get_db)):
    return _out(db, ctx, sched.get_appointment(db, ctx, appointment_id))


def _act(name: str):
    """Shared shape for the simple state-change endpoints."""
    def handler(appointment_id: str, body: ReasonBody = ReasonBody(),
                ctx: WorkspaceContext = Depends(workspace_context),
                user: User = Depends(current_user), db: Session = Depends(get_db)):
        a = sched.get_appointment(db, ctx, appointment_id)
        if name == "approve":
            sched.approve(db, ctx, user, a)
        elif name == "reject":
            sched.reject(db, ctx, user, a, body.reason.strip())
        elif name == "cancel":
            sched.cancel(db, ctx, user, a, body.reason.strip())
        else:
            sched.complete(db, ctx, user, a)
        db.flush()
        return _out(db, ctx, a)
    handler.__name__ = f"post_{name}"
    return handler


for _name in ("approve", "reject", "cancel", "complete"):
    router.add_api_route(
        f"/workspaces/{{workspace_id}}/appointments/{{appointment_id}}/{_name}",
        _act(_name), methods=["POST"], response_model=AppointmentOut)


@router.post("/workspaces/{workspace_id}/appointments/{appointment_id}/reschedule",
             response_model=AppointmentOut)
def post_reschedule(appointment_id: str, body: RescheduleBody,
                    ctx: WorkspaceContext = Depends(workspace_context),
                    user: User = Depends(current_user), db: Session = Depends(get_db)):
    a = sched.get_appointment(db, ctx, appointment_id)
    result = sched.reschedule(db, ctx, user, a, body.starts_at, body.duration_minutes,
                              body.reason.strip())
    db.flush()
    return _out(db, ctx, result)


@router.post("/workspaces/{workspace_id}/appointments/{appointment_id}/respond",
             response_model=AppointmentOut)
def post_respond(appointment_id: str, body: RespondBody,
                 ctx: WorkspaceContext = Depends(workspace_context),
                 user: User = Depends(current_user), db: Session = Depends(get_db)):
    a = sched.get_appointment(db, ctx, appointment_id)
    result = sched.respond_to_change(db, ctx, user, a, body.accept, body.note.strip())
    db.flush()
    return _out(db, ctx, result)


@router.put("/workspaces/{workspace_id}/appointments/{appointment_id}/notes",
            response_model=AppointmentOut)
def put_notes(appointment_id: str, body: NotesBody,
              ctx: WorkspaceContext = Depends(workspace_context),
              user: User = Depends(current_user), db: Session = Depends(get_db)):
    a = sched.get_appointment(db, ctx, appointment_id)
    sched.set_notes(db, ctx, user, a, body.notes.strip())
    db.flush()
    return _out(db, ctx, a)


@router.get("/me/appointments", response_model=list[AppointmentOut])
def get_my_appointments(upcoming: bool = True, user: User = Depends(current_user),
                        db: Session = Depends(get_db)):
    return [appointment_out(db, a, can_manage=False)
            for a in sched.my_appointments(db, user, upcoming)]


@router.get("/workspaces/{workspace_id}/availability-overview",
            response_model=list[TrainerAvailabilityRow])
def get_availability_overview(ctx: WorkspaceContext = Depends(workspace_context),
                              db: Session = Depends(get_db)):
    return [TrainerAvailabilityRow(
        trainer_member_id=row["trainer_member_id"], name=row["name"],
        weekly=[{"weekday": r.weekday, "start": minutes_to_hhmm(r.start_minute),
                 "end": minutes_to_hhmm(r.end_minute)} for r in row["rules"]],
        durations=row["durations"], buffer_minutes=row["buffer_minutes"],
        upcoming_blocks=[BlockOut(id=b.id, starts_at=as_utc(b.starts_at), ends_at=as_utc(b.ends_at),
                                  local_start=sched.local_naive(b.starts_at, ctx.workspace),
                                  local_end=sched.local_naive(b.ends_at, ctx.workspace),
                                  reason=b.reason) for b in row["blocks"]],
        sessions_next_7d=row["sessions_next_7d"], open_requests=row["open_requests"],
        conflicts=row["conflicts"],
    ) for row in sched.availability_overview(db, ctx)]


__all__ = ["router", "appointment_out", "load_context"]
