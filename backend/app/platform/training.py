"""Exercise library and training session records.

Ownership: the session's trainer records and edits it. Gym owners and
managers can read their gym's sessions but not change them. Clients read
only their own sessions, and only once completed or explicitly shared.
Private notes are the trainer's; gym admins see them only if the gym allows.
"""

from collections import Counter
from datetime import datetime, timedelta, timezone

from fastapi import HTTPException
from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from ..models import (
    Appointment,
    Exercise,
    ExerciseSet,
    SessionExercise,
    TrainingSession,
    User,
    WorkspaceMember,
    utcnow,
)
from . import errors
from .permissions import WorkspaceContext
from .service import as_utc, audit, current_trainer_of

EDITABLE = ("scheduled", "in_progress", "completed")
DRAFT = ("scheduled", "in_progress")
MAX_EXERCISES, MAX_SETS = 40, 30


# ------------------------------------------------------------------ access


def _own_trainer(ctx: WorkspaceContext) -> WorkspaceMember | None:
    return ctx.member("trainer")


def _is_gym_admin(ctx: WorkspaceContext) -> bool:
    return ctx.workspace.type == "gym" and ctx.can("schedule.manage_all")


def is_staff(ctx: WorkspaceContext) -> bool:
    return _own_trainer(ctx) is not None or _is_gym_admin(ctx)


def can_edit(ctx: WorkspaceContext, s: TrainingSession) -> bool:
    own = _own_trainer(ctx)
    return own is not None and own.id == s.trainer_member_id


def can_view_as_staff(ctx: WorkspaceContext, s: TrainingSession) -> bool:
    return can_edit(ctx, s) or _is_gym_admin(ctx)


def sees_private_notes(ctx: WorkspaceContext, s: TrainingSession) -> bool:
    return can_edit(ctx, s) or (_is_gym_admin(ctx) and ctx.workspace.admins_see_private_notes)


def visible_to_client(s: TrainingSession) -> bool:
    return s.status == "completed" or s.shared_with_client


# ---------------------------------------------------------------- exercises


def _name_key(name: str) -> str:
    return " ".join(name.lower().split())


def list_exercises(db: Session, ctx: WorkspaceContext, q: str | None,
                   category: str | None) -> list[Exercise]:
    if not is_staff(ctx):
        raise errors.forbidden("Only trainers and gym staff use the exercise library.")
    query = select(Exercise).where(
        or_(Exercise.workspace_id.is_(None), Exercise.workspace_id == ctx.workspace.id),
        Exercise.archived.is_(False))
    if category:
        query = query.where(Exercise.category == category)
    if q:
        term = f"%{_name_key(q)}%"
        query = query.where(or_(Exercise.name_key.like(term),
                                Exercise.muscle_group.ilike(term),
                                Exercise.equipment.ilike(term)))
    return list(db.scalars(query.order_by(Exercise.category, Exercise.name_key).limit(200)))


def _usable_exercise(db: Session, ctx: WorkspaceContext, exercise_id: str) -> Exercise:
    exercise = db.get(Exercise, exercise_id)
    if exercise is None or exercise.workspace_id not in (None, ctx.workspace.id):
        raise errors.invalid("exercise_not_found", "That exercise is not in your library.")
    return exercise


def create_exercise(db: Session, ctx: WorkspaceContext, actor: User, body) -> Exercise:
    if not is_staff(ctx):
        raise errors.forbidden("Only trainers and gym staff add exercises.")
    key = _name_key(body.name)
    clash = db.scalar(select(Exercise.id).where(
        Exercise.name_key == key, Exercise.archived.is_(False),
        or_(Exercise.workspace_id.is_(None), Exercise.workspace_id == ctx.workspace.id)))
    if clash:
        raise errors.conflict("exercise_exists", f"{body.name} is already in your library.")
    archived = db.scalar(select(Exercise).where(
        Exercise.workspace_id == ctx.workspace.id, Exercise.name_key == key))
    exercise = archived or Exercise(workspace_id=ctx.workspace.id, name_key=key)
    exercise.name, exercise.category = body.name, body.category
    exercise.muscle_group, exercise.equipment = body.muscle_group, body.equipment
    exercise.description, exercise.instructions = body.description, body.instructions
    exercise.measure, exercise.archived = body.measure, False
    exercise.created_by_user_id = actor.id
    if archived is None:
        db.add(exercise)
    db.flush()
    audit(db, actor, "exercise.created", "exercise", exercise.id, ctx.workspace.id)
    return exercise


def _own_custom(db: Session, ctx: WorkspaceContext, actor: User, exercise_id: str) -> Exercise:
    exercise = db.get(Exercise, exercise_id)
    if exercise is None or exercise.workspace_id != ctx.workspace.id or exercise.archived:
        if exercise is not None and exercise.workspace_id is None:
            raise errors.forbidden("Built-in exercises cannot be changed.")
        raise errors.not_found("Exercise not found.")
    if exercise.created_by_user_id != actor.id and not _is_gym_admin(ctx) \
            and "owner" not in ctx.roles:
        raise errors.forbidden("Only the person who added this exercise or a gym admin can change it.")
    return exercise


def update_exercise(db: Session, ctx: WorkspaceContext, actor: User, exercise_id: str,
                    body) -> Exercise:
    exercise = _own_custom(db, ctx, actor, exercise_id)
    key = _name_key(body.name)
    if key != exercise.name_key and db.scalar(select(Exercise.id).where(
            Exercise.name_key == key, Exercise.archived.is_(False),
            or_(Exercise.workspace_id.is_(None), Exercise.workspace_id == ctx.workspace.id))):
        raise errors.conflict("exercise_exists", f"{body.name} is already in your library.")
    exercise.name, exercise.name_key, exercise.category = body.name, key, body.category
    exercise.muscle_group, exercise.equipment = body.muscle_group, body.equipment
    exercise.description, exercise.instructions = body.description, body.instructions
    exercise.measure = body.measure
    return exercise


def archive_exercise(db: Session, ctx: WorkspaceContext, actor: User, exercise_id: str) -> None:
    """Hidden from the library; sessions that used it keep their records."""
    exercise = _own_custom(db, ctx, actor, exercise_id)
    exercise.archived = True
    audit(db, actor, "exercise.archived", "exercise", exercise.id, ctx.workspace.id)


# ------------------------------------------------------------------ sessions


def _to_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        raise errors.invalid("timezone_required",
                             "Times must include a time zone offset, e.g. +08:00.")
    return value.astimezone(timezone.utc)


def _require_trainer(ctx: WorkspaceContext) -> WorkspaceMember:
    trainer = _own_trainer(ctx)
    if trainer is None:
        raise errors.forbidden("Only trainers record training sessions.")
    return trainer


def _initial_status(start: datetime) -> str:
    return "scheduled" if start > utcnow() else "in_progress"


def create_session(db: Session, ctx: WorkspaceContext, actor: User, *,
                   appointment_id: str | None, client_member_id: str | None,
                   starts_at: datetime | None, duration_minutes: int | None,
                   session_type: str) -> TrainingSession:
    trainer = _require_trainer(ctx)
    if appointment_id:
        appointment = db.get(Appointment, appointment_id)
        if (appointment is None or appointment.workspace_id != ctx.workspace.id
                or appointment.trainer_member_id != trainer.id):
            raise errors.not_found("Appointment not found.")
        if appointment.status not in ("confirmed", "completed"):
            raise errors.conflict("appointment_not_confirmed",
                                  "Only confirmed or completed appointments can have a session record.")
        existing = db.scalar(select(TrainingSession).where(
            TrainingSession.appointment_id == appointment.id))
        if existing is not None:
            raise HTTPException(status_code=409, detail={
                "code": "session_exists", "session_id": existing.id,
                "message": "This appointment already has a training record."})
        start, end = as_utc(appointment.starts_at), as_utc(appointment.ends_at)
        client_id = appointment.client_member_id
    else:
        client = db.get(WorkspaceMember, client_member_id or "")
        if (client is None or client.workspace_id != ctx.workspace.id
                or client.role != "client" or client.status != "active"):
            raise errors.not_found("Client not found.")
        current = current_trainer_of(db, client.id)
        if current is None or current.trainer_member_id != trainer.id:
            raise errors.forbidden("You can only record sessions for your own clients.")
        if starts_at is None or duration_minutes is None:
            raise errors.invalid("time_required", "Give the session's start time and length.")
        start = _to_utc(starts_at)
        _check_time(start, duration_minutes)
        end = start + timedelta(minutes=duration_minutes)
        client_id = client.id

    session = TrainingSession(
        workspace_id=ctx.workspace.id, trainer_member_id=trainer.id, client_member_id=client_id,
        appointment_id=appointment_id, starts_at=start, ends_at=end, session_type=session_type,
        status=_initial_status(start), attendance="unknown", created_by_user_id=actor.id)
    db.add(session)
    db.flush()
    audit(db, actor, "session.created", "training_session", session.id, ctx.workspace.id,
          appointment_id=appointment_id)
    return session


def _check_time(start: datetime, duration_minutes: int) -> None:
    now = utcnow()
    if not (5 <= duration_minutes <= 480):
        raise errors.invalid("bad_duration", "Sessions are 5 minutes to 8 hours long.")
    if start < now - timedelta(days=365) or start > now + timedelta(days=365):
        raise errors.invalid("bad_date", "Choose a date within a year of today.")


def get_session(db: Session, ctx: WorkspaceContext, session_id: str) -> TrainingSession:
    s = db.get(TrainingSession, session_id)
    if s is None or s.workspace_id != ctx.workspace.id:
        raise errors.not_found("Training session not found.")
    if can_view_as_staff(ctx, s):
        return s
    client = ctx.member("client")
    if client is not None and client.id == s.client_member_id and visible_to_client(s):
        return s
    raise errors.not_found("Training session not found.")


def _validate_set(measure: str, number: int, data) -> None:
    has = {k: getattr(data, k) is not None for k in ("reps", "weight_kg", "duration_seconds",
                                                     "distance_m")}
    ok = {
        "weight_reps": has["reps"],
        "reps": has["reps"],
        "duration": has["duration_seconds"],
        "duration_distance": has["duration_seconds"] or has["distance_m"],
    }[measure]
    if not ok:
        need = {"weight_reps": "reps (and weight)", "reps": "reps", "duration": "a duration",
                "duration_distance": "a duration or distance"}[measure]
        raise errors.invalid("incomplete_set", f"Set {number} needs {need}.")


def update_session(db: Session, ctx: WorkspaceContext, actor: User, s: TrainingSession,
                   body) -> TrainingSession:
    if not can_edit(ctx, s):
        raise errors.forbidden("Only the session's trainer can change it.")
    if s.status not in EDITABLE:
        raise errors.conflict("not_editable", f"A {s.status} session cannot be edited.")
    if body.starts_at is not None or body.duration_minutes is not None:
        start = _to_utc(body.starts_at) if body.starts_at is not None else as_utc(s.starts_at)
        minutes = body.duration_minutes if body.duration_minutes is not None else int(
            (as_utc(s.ends_at) - as_utc(s.starts_at)).total_seconds() // 60)
        _check_time(start, minutes)
        if s.status == "completed" and start > utcnow():
            raise errors.invalid("in_the_future", "A completed session cannot be in the future.")
        s.starts_at, s.ends_at = start, start + timedelta(minutes=minutes)
    if body.session_type is not None:
        s.session_type = body.session_type
    for field in ("notes", "trainer_feedback", "private_notes"):
        value = getattr(body, field)
        if value is not None:
            setattr(s, field, value)
    if body.exercises is not None:
        if len(body.exercises) > MAX_EXERCISES:
            raise errors.invalid("too_many", f"A session can have up to {MAX_EXERCISES} exercises.")
        items = []
        for position, item in enumerate(body.exercises):
            exercise = _usable_exercise(db, ctx, item.exercise_id)
            if len(item.sets) > MAX_SETS:
                raise errors.invalid("too_many", f"An exercise can have up to {MAX_SETS} sets.")
            for number, data in enumerate(item.sets, start=1):
                _validate_set(exercise.measure, number, data)
            items.append(SessionExercise(
                exercise_id=exercise.id, exercise_name=exercise.name, measure=exercise.measure,
                position=position, rest_seconds=item.rest_seconds, notes=item.notes,
                sets=[ExerciseSet(set_number=n, reps=d.reps, weight_kg=d.weight_kg,
                                  duration_seconds=d.duration_seconds, distance_m=d.distance_m)
                      for n, d in enumerate(item.sets, start=1)]))
        s.exercises.clear()
        db.flush()
        s.exercises.extend(items)
    if s.status == "scheduled" and body.exercises:
        s.status = "in_progress" if as_utc(s.starts_at) <= utcnow() else s.status
    s.updated_at = utcnow()
    db.flush()
    return s


def _require_editor(ctx: WorkspaceContext, s: TrainingSession) -> None:
    if not can_edit(ctx, s):
        raise errors.forbidden("Only the session's trainer can change it.")


def start(db: Session, ctx: WorkspaceContext, actor: User, s: TrainingSession) -> None:
    _require_editor(ctx, s)
    if s.status != "scheduled":
        raise errors.conflict("wrong_status", f"This session is already {s.status}.")
    s.status = "in_progress"


def complete(db: Session, ctx: WorkspaceContext, actor: User, s: TrainingSession,
             attendance: str) -> None:
    """Mark done and share with the client. A linked confirmed appointment is
    completed too (never a second record: the link is one-to-one)."""
    _require_editor(ctx, s)
    if s.status not in DRAFT:
        raise errors.conflict("wrong_status", f"This session is already {s.status}.")
    if as_utc(s.starts_at) > utcnow():
        raise errors.conflict("not_started", "You can complete a session once it has started.")
    if not s.exercises or not any(e.sets for e in s.exercises):
        raise errors.invalid("no_exercises", "Record at least one exercise with a set first.")
    if attendance != "attended":
        from .billing import require_feature
        require_feature(db, ctx, "attendance_tracking")  # 'late' is attendance tracking
    s.status, s.attendance = "completed", attendance
    s.completed_at = utcnow()
    s.shared_with_client = True
    if s.appointment_id:
        appointment = db.get(Appointment, s.appointment_id)
        if appointment is not None and appointment.status == "confirmed":
            from .scheduling import _event
            appointment.status = "completed"
            _event(db, appointment, actor, "completed", "confirmed",
                   "Completed with its training record.")
    audit(db, actor, "session.completed", "training_session", s.id, ctx.workspace.id,
          attendance=attendance)


def mark_missed(db: Session, ctx: WorkspaceContext, actor: User, s: TrainingSession) -> None:
    """The client did not attend. The appointment keeps its own status; the
    no-show is recorded as attendance on the session."""
    _require_editor(ctx, s)
    if s.status not in DRAFT:
        raise errors.conflict("wrong_status", f"This session is already {s.status}.")
    if as_utc(s.starts_at) > utcnow():
        raise errors.conflict("not_started", "A session can be marked missed once its time has passed.")
    s.status, s.attendance = "missed", "no_show"
    audit(db, actor, "session.missed", "training_session", s.id, ctx.workspace.id)


def cancel(db: Session, ctx: WorkspaceContext, actor: User, s: TrainingSession) -> None:
    _require_editor(ctx, s)
    if s.status not in DRAFT:
        raise errors.conflict("wrong_status", f"This session is already {s.status}.")
    s.status, s.attendance = "cancelled", "cancelled"
    audit(db, actor, "session.cancelled", "training_session", s.id, ctx.workspace.id)


def share(db: Session, ctx: WorkspaceContext, actor: User, s: TrainingSession) -> None:
    """Show a missed or cancelled session in the client's history."""
    _require_editor(ctx, s)
    if s.status in DRAFT:
        raise errors.conflict("still_draft", "Finish the session before sharing it.")
    s.shared_with_client = True


def list_sessions(db: Session, ctx: WorkspaceContext, *, client_member_id: str | None,
                  trainer_member_id: str | None, status: str | None, start: datetime | None,
                  end: datetime | None) -> list[TrainingSession]:
    query = select(TrainingSession).where(TrainingSession.workspace_id == ctx.workspace.id)
    if _is_gym_admin(ctx):
        if trainer_member_id:
            query = query.where(TrainingSession.trainer_member_id == trainer_member_id)
    elif _own_trainer(ctx) is not None:
        query = query.where(TrainingSession.trainer_member_id == _own_trainer(ctx).id)
    elif ctx.member("client") is not None:
        query = query.where(TrainingSession.client_member_id == ctx.member("client").id,
                            or_(TrainingSession.status == "completed",
                                TrainingSession.shared_with_client.is_(True)))
    else:
        raise errors.forbidden()
    if client_member_id:
        query = query.where(TrainingSession.client_member_id == client_member_id)
    if status:
        query = query.where(TrainingSession.status == status)
    if start is not None:
        query = query.where(TrainingSession.starts_at >= _to_utc(start))
    if end is not None:
        query = query.where(TrainingSession.starts_at < _to_utc(end))
    return list(db.scalars(query.order_by(TrainingSession.starts_at.desc()).limit(500)))


def my_training(db: Session, user: User) -> list[TrainingSession]:
    member_ids = list(db.scalars(select(WorkspaceMember.id).where(
        WorkspaceMember.user_id == user.id, WorkspaceMember.role == "client",
        WorkspaceMember.status == "active")))
    if not member_ids:
        return []
    return list(db.scalars(select(TrainingSession).where(
        TrainingSession.client_member_id.in_(member_ids),
        or_(TrainingSession.status == "completed", TrainingSession.shared_with_client.is_(True)),
    ).order_by(TrainingSession.starts_at.desc()).limit(500)))


def consistency(sessions: list[TrainingSession], weeks: int = 8) -> dict:
    """Completed sessions per week (Monday start, most recent last) and totals."""
    done = [s for s in sessions if s.status == "completed"]
    now = utcnow()
    this_monday = (now - timedelta(days=now.weekday())).replace(
        hour=0, minute=0, second=0, microsecond=0)
    starts = [this_monday - timedelta(weeks=i) for i in range(weeks - 1, -1, -1)]
    per_week = [sum(1 for s in done if w <= as_utc(s.starts_at) < w + timedelta(weeks=1))
                for w in starts]
    streak = 0
    for count in reversed(per_week):
        if count == 0:
            break
        streak += 1
    month_start = now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    return {
        "total_completed": len(done),
        "this_month": sum(1 for s in done if as_utc(s.starts_at) >= month_start),
        "weekly_counts": per_week,
        "week_streak": streak,
        "last_session_at": as_utc(done[0].starts_at) if done else None,
    }


def summary(db: Session, ctx: WorkspaceContext, start: datetime | None,
            end: datetime | None) -> dict:
    """Training activity: gym admins see the whole gym, trainers their own."""
    if not is_staff(ctx):
        raise errors.forbidden()
    sessions = list_sessions(db, ctx, client_member_id=None, trainer_member_id=None,
                             status=None, start=start, end=end)
    statuses = Counter(s.status for s in sessions)
    attendance = Counter(s.attendance for s in sessions if s.status in ("completed", "missed"))
    by_trainer: dict[str, dict] = {}
    by_client: dict[str, dict] = {}
    for s in sessions:
        t = by_trainer.setdefault(s.trainer_member_id, {
            "member_id": s.trainer_member_id, "name": s.trainer.user.display_name,
            "completed": 0, "missed": 0, "drafts": 0})
        c = by_client.setdefault(s.client_member_id, {
            "member_id": s.client_member_id, "name": s.client.user.display_name,
            "completed": 0, "missed": 0, "last_session_at": None})
        if s.status == "completed":
            t["completed"] += 1
            c["completed"] += 1
            if c["last_session_at"] is None or as_utc(s.starts_at) > c["last_session_at"]:
                c["last_session_at"] = as_utc(s.starts_at)
        elif s.status == "missed":
            t["missed"] += 1
            c["missed"] += 1
        elif s.status in DRAFT:
            t["drafts"] += 1
    attended = attendance["attended"] + attendance["late"]
    held = attended + attendance["no_show"]
    return {
        "total": len(sessions),
        "completed": statuses["completed"],
        "drafts": statuses["scheduled"] + statuses["in_progress"],
        "missed": statuses["missed"],
        "cancelled": statuses["cancelled"],
        "attended": attendance["attended"],
        "late": attendance["late"],
        "no_show": attendance["no_show"],
        "attendance_rate": round(attended / held, 3) if held else None,
        "by_trainer": sorted(by_trainer.values(), key=lambda r: -r["completed"]),
        "by_client": sorted(by_client.values(), key=lambda r: -r["completed"]),
        "sessions": sessions[:20],
    }


def appointments_to_record(db: Session, ctx: WorkspaceContext) -> list[Appointment]:
    """The trainer's past confirmed/completed appointments with no training
    record yet (the last 30 days), so nothing goes unrecorded or doubled."""
    trainer = _own_trainer(ctx)
    if trainer is None:
        return []
    now = utcnow()
    recorded = select(TrainingSession.appointment_id).where(
        TrainingSession.appointment_id.is_not(None))
    return list(db.scalars(select(Appointment).where(
        Appointment.trainer_member_id == trainer.id,
        Appointment.status.in_(("confirmed", "completed")),
        Appointment.starts_at <= now, Appointment.starts_at >= now - timedelta(days=30),
        Appointment.id.not_in(recorded),
    ).order_by(Appointment.starts_at.desc())))


def update_settings(db: Session, ctx: WorkspaceContext, actor: User, share_private: bool) -> None:
    if ctx.workspace.type != "gym" or "owner" not in ctx.roles:
        raise errors.forbidden("Only the gym owner can change who reads private notes.")
    ctx.workspace.admins_see_private_notes = share_private
    audit(db, actor, "workspace.training_setting", "workspace", ctx.workspace.id,
          ctx.workspace.id, admins_see_private_notes=share_private)
