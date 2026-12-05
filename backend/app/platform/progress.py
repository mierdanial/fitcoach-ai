"""Client fitness progression: body measurements, strength history from
recorded sessions, fitness goals, progress notes and private photos.

Who sees a client's progress: the client, and the trainer currently
assigned to them. Gym owners and managers get organisation-level totals
only, never one client's measurements or photos. Progress photos also need
the client's recorded consent before a trainer can add or view them.
Nothing here diagnoses anything; it records and compares numbers.
"""

import base64
import binascii
from datetime import date, datetime, timedelta, timezone

from sqlalchemy import select
from sqlalchemy.orm import Session

from ..models import (
    MEASUREMENT_FIELDS,
    BodyMeasurement,
    ClientConsent,
    Exercise,
    FitnessGoal,
    GoalUpdate,
    ProgressNote,
    ProgressPhoto,
    TrainingSession,
    User,
    WorkspaceMember,
    utcnow,
)
from . import errors, photo_store as photos_mod
from .permissions import WorkspaceContext
from .service import as_utc, audit, current_trainer_of

ACTIVE_GOALS = ("not_started", "in_progress")
UNITS = {"body_weight": "kg", "body_fat": "%", "waist": "cm", "strength": "kg",
         "sessions": "sessions"}
GOAL_FIELD = {"body_weight": "weight_kg", "body_fat": "body_fat_pct", "waist": "waist_cm"}


# ------------------------------------------------------------------ access


def client_member(db: Session, ctx: WorkspaceContext, client_member_id: str) -> WorkspaceMember:
    client = db.get(WorkspaceMember, client_member_id)
    if (client is None or client.workspace_id != ctx.workspace.id or client.role != "client"
            or client.status != "active"):
        raise errors.not_found("Client not found.")
    return client


def viewer_role(db: Session, ctx: WorkspaceContext, client: WorkspaceMember) -> str:
    """'client' for the client themself, 'trainer' for their assigned trainer."""
    own_client = ctx.member("client")
    if own_client is not None and own_client.id == client.id:
        return "client"
    own_trainer = ctx.member("trainer")
    current = current_trainer_of(db, client.id)
    if own_trainer is not None and current is not None and current.trainer_member_id == own_trainer.id:
        return "trainer"
    if ctx.workspace.type == "gym" and ctx.can("schedule.manage_all"):
        raise errors.forbidden(
            "A client's progress is private to them and their trainer. Gym analytics show totals.")
    raise errors.forbidden("Only this client's trainer can see their progress.")


def require_trainer(role: str) -> None:
    if role != "trainer":
        raise errors.forbidden("Only the client's trainer can do that.")


# ------------------------------------------------------------- measurements


def _today(ctx: WorkspaceContext) -> date:
    from zoneinfo import ZoneInfo
    return datetime.now(ZoneInfo(ctx.workspace.timezone)).date()


def measurements(db: Session, client: WorkspaceMember, start: date | None = None,
                 end: date | None = None) -> list[BodyMeasurement]:
    query = select(BodyMeasurement).where(BodyMeasurement.client_member_id == client.id,
                                          BodyMeasurement.deleted_at.is_(None))
    if start:
        query = query.where(BodyMeasurement.measured_on >= start)
    if end:
        query = query.where(BodyMeasurement.measured_on <= end)
    return list(db.scalars(query.order_by(BodyMeasurement.measured_on, BodyMeasurement.created_at)))


def _values(body) -> dict:
    return {f: getattr(body, f) for f in MEASUREMENT_FIELDS}


def add_measurement(db: Session, ctx: WorkspaceContext, actor: User, client: WorkspaceMember,
                    role: str, body) -> BodyMeasurement:
    if body.measured_on > _today(ctx):
        raise errors.invalid("in_the_future", "Measurements can't be dated in the future.")
    m = BodyMeasurement(
        workspace_id=ctx.workspace.id, client_member_id=client.id,
        trainer_member_id=ctx.member("trainer").id if role == "trainer" else None,
        recorded_by_user_id=actor.id, recorded_by_role=role, measured_on=body.measured_on,
        notes=body.notes, **_values(body))
    db.add(m)
    db.flush()
    audit(db, actor, "measurement.recorded", "body_measurement", m.id, ctx.workspace.id,
          client_member_id=client.id, role=role)
    return m


def _own_measurement(db: Session, actor: User, client: WorkspaceMember,
                     measurement_id: str) -> BodyMeasurement:
    m = db.get(BodyMeasurement, measurement_id)
    if m is None or m.client_member_id != client.id or m.deleted_at is not None:
        raise errors.not_found("Measurement not found.")
    if m.recorded_by_user_id != actor.id:
        raise errors.forbidden("Only the person who recorded a measurement can change it.")
    return m


def correct_measurement(db: Session, ctx: WorkspaceContext, actor: User, client: WorkspaceMember,
                        measurement_id: str, body) -> BodyMeasurement:
    """Fix a typo in an existing record. The previous values are kept in the
    audit log, so history is never silently overwritten."""
    m = _own_measurement(db, actor, client, measurement_id)
    if body.measured_on > _today(ctx):
        raise errors.invalid("in_the_future", "Measurements can't be dated in the future.")
    before = {"measured_on": m.measured_on.isoformat(), "notes": m.notes,
              **{f: getattr(m, f) for f in MEASUREMENT_FIELDS}}
    m.measured_on, m.notes = body.measured_on, body.notes
    for field, value in _values(body).items():
        setattr(m, field, value)
    db.flush()
    audit(db, actor, "measurement.corrected", "body_measurement", m.id, ctx.workspace.id,
          client_member_id=client.id, previous=before)
    return m


def delete_measurement(db: Session, ctx: WorkspaceContext, actor: User, client: WorkspaceMember,
                       measurement_id: str) -> None:
    m = _own_measurement(db, actor, client, measurement_id)
    m.deleted_at = utcnow()
    audit(db, actor, "measurement.deleted", "body_measurement", m.id, ctx.workspace.id,
          client_member_id=client.id)


def latest_values(rows: list[BodyMeasurement]) -> dict:
    """For each field: latest and previous recorded value with dates."""
    out = {}
    for field in MEASUREMENT_FIELDS:
        points = [(r.measured_on, getattr(r, field)) for r in rows if getattr(r, field) is not None]
        if points:
            out[field] = {"value": points[-1][1], "date": points[-1][0],
                          "previous": points[-2][1] if len(points) > 1 else None,
                          "previous_date": points[-2][0] if len(points) > 1 else None}
    return out


# ---------------------------------------------------------------- strength


def _completed_sessions(db: Session, client: WorkspaceMember, since: date | None = None,
                        until: date | None = None) -> list[TrainingSession]:
    query = select(TrainingSession).where(TrainingSession.client_member_id == client.id,
                                          TrainingSession.status == "completed")
    if since:
        query = query.where(TrainingSession.starts_at >= datetime.combine(
            since, datetime.min.time(), timezone.utc) - timedelta(days=1))
    if until:
        query = query.where(TrainingSession.starts_at < datetime.combine(
            until, datetime.min.time(), timezone.utc) + timedelta(days=2))
    return list(db.scalars(query.order_by(TrainingSession.starts_at)))


def _local_day(s: TrainingSession) -> date:
    from .scheduling import local_naive
    return local_naive(s.starts_at, s.workspace).date()


def exercises_done(db: Session, client: WorkspaceMember) -> list[dict]:
    by_exercise: dict[str, dict] = {}
    for s in _completed_sessions(db, client):
        for e in s.exercises:
            row = by_exercise.setdefault(e.exercise_id, {
                "exercise_id": e.exercise_id, "sessions": 0, "last_done": None})
            row["sessions"] += 1
            row["exercise_name"], row["measure"] = e.exercise_name, e.measure
            row["last_done"] = _local_day(s)
    return sorted(by_exercise.values(), key=lambda r: (r["last_done"], r["sessions"]), reverse=True)


def _epley(weight: float, reps: int) -> float | None:
    # Estimates are only meaningful for low-to-moderate rep sets.
    return round(weight * (1 + reps / 30), 1) if weight and 1 <= reps <= 12 else None


def exercise_history(db: Session, client: WorkspaceMember, exercise_id: str,
                     start: date | None, end: date | None) -> dict:
    """Per-session performance for one exercise. Records are only compared
    when they are the same exercise measured the same way."""
    entries = []
    for s in _completed_sessions(db, client, start, end):
        day = _local_day(s)
        if (start and day < start) or (end and day > end):
            continue
        for e in s.exercises:
            if e.exercise_id == exercise_id:
                entries.append((s, day, e))
    if not entries:
        exercise = db.get(Exercise, exercise_id)
        return {"exercise_id": exercise_id,
                "exercise_name": exercise.name if exercise else "", "measure": None,
                "sessions": [], "excluded": 0, "summary": None, "records": []}
    measure = entries[-1][2].measure
    comparable = [x for x in entries if x[2].measure == measure]
    rows = []
    for s, day, e in comparable:
        sets = e.sets
        weights = [st.weight_kg for st in sets if st.weight_kg is not None and (st.reps or 0) > 0]
        top = max(weights) if weights else None
        top_set = max((st for st in sets if st.weight_kg is not None and (st.reps or 0) > 0),
                      key=lambda st: (st.weight_kg, st.reps), default=None)
        e1rm = [v for v in (_epley(st.weight_kg or 0, st.reps or 0) for st in sets) if v]
        rows.append({
            "session_id": s.id, "date": day, "sets": len(sets),
            "reps": sum(st.reps or 0 for st in sets),
            "top_weight_kg": top,
            "top_set_reps": top_set.reps if top_set else None,
            "volume_kg": round(sum((st.weight_kg or 0) * (st.reps or 0) for st in sets), 1),
            "estimated_1rm_kg": max(e1rm) if e1rm else None,
            "best_reps": max((st.reps or 0 for st in sets), default=0) or None,
            "duration_seconds": sum(st.duration_seconds or 0 for st in sets) or None,
            "distance_m": sum(st.distance_m or 0 for st in sets) or None,
        })
    key = {"weight_reps": "top_weight_kg", "reps": "best_reps", "duration": "duration_seconds",
           "duration_distance": "distance_m"}[measure]
    # The duration_distance key falls back to time when no distance was recorded.
    if measure == "duration_distance" and not any(r["distance_m"] for r in rows):
        key = "duration_seconds"
    series = [r for r in rows if r[key] is not None]
    records, best = [], None
    for r in series:
        if best is None or r[key] > best:
            best = r[key]
            records.append({"date": r["date"], "value": r[key], "session_id": r["session_id"]})
    summary = None
    if series:
        summary = {
            "metric": key,
            "current": series[-1][key], "current_date": series[-1]["date"],
            "previous": series[-2][key] if len(series) > 1 else None,
            "previous_date": series[-2]["date"] if len(series) > 1 else None,
            "best": best, "best_date": records[-1]["date"],
            "best_volume_kg": max((r["volume_kg"] for r in rows), default=None) if measure == "weight_reps" else None,
            "best_estimated_1rm_kg": max((r["estimated_1rm_kg"] for r in rows if r["estimated_1rm_kg"]),
                                         default=None),
        }
    return {"exercise_id": exercise_id, "exercise_name": comparable[-1][2].exercise_name,
            "measure": measure, "sessions": rows, "excluded": len(entries) - len(comparable),
            "summary": summary, "records": records}


# ------------------------------------------------------------------- goals


def current_value(db: Session, client: WorkspaceMember, goal: FitnessGoal,
                  rows: list[BodyMeasurement] | None = None) -> float | None:
    if goal.category in GOAL_FIELD:
        field = GOAL_FIELD[goal.category]
        rows = rows if rows is not None else measurements(db, client)
        values = [getattr(r, field) for r in rows if getattr(r, field) is not None]
        return values[-1] if values else None
    if goal.category == "strength":
        history = exercise_history(db, client, goal.exercise_id, goal.start_date, None)
        weights = [r["top_weight_kg"] for r in history["sessions"] if r["top_weight_kg"] is not None]
        return max(weights) if weights else None
    if goal.category == "sessions":
        return float(sum(1 for s in _completed_sessions(db, client, goal.start_date)
                         if _local_day(s) >= goal.start_date))
    return goal.manual_value


def progress_pct(goal: FitnessGoal, current: float | None) -> float | None:
    """Only when start, target and current are all numbers and differ;
    general goals without numbers have no percentage."""
    if goal.start_value is None or goal.target_value is None or current is None:
        return None
    span = goal.target_value - goal.start_value
    if span == 0:
        return None
    return round(max(0.0, min(100.0, (current - goal.start_value) / span * 100)), 1)


def create_goal(db: Session, ctx: WorkspaceContext, actor: User, client: WorkspaceMember,
                body) -> FitnessGoal:
    if body.category == "strength":
        exercise = db.get(Exercise, body.exercise_id or "")
        if exercise is None or exercise.workspace_id not in (None, ctx.workspace.id):
            raise errors.invalid("exercise_not_found", "Choose an exercise from your library.")
        if exercise.measure != "weight_reps":
            raise errors.invalid("not_weighted", "Strength goals need a weighted exercise.")
    elif body.exercise_id:
        raise errors.invalid("exercise_not_allowed", "Only strength goals have an exercise.")
    if body.category != "general" and body.target_value is None:
        raise errors.invalid("target_required", "This kind of goal needs a target value.")
    goal = FitnessGoal(
        workspace_id=ctx.workspace.id, client_member_id=client.id, created_by_user_id=actor.id,
        category=body.category, title=body.title, description=body.description,
        exercise_id=body.exercise_id, unit=UNITS.get(body.category, body.unit),
        target_value=body.target_value, manual_value=body.manual_value,
        start_date=body.start_date or _today(ctx), target_date=body.target_date,
        status=body.status)
    if goal.target_date and goal.target_date < goal.start_date:
        raise errors.invalid("bad_dates", "The target date must be after the start date.")
    goal.start_value = body.start_value if body.start_value is not None else (
        0.0 if body.category == "sessions" else current_value(db, client, goal))
    if goal.status == "completed":
        goal.completed_at = utcnow()
    db.add(goal)
    db.flush()
    db.add(GoalUpdate(goal_id=goal.id, author_user_id=actor.id, note="Goal created.",
                      to_status=goal.status))
    audit(db, actor, "goal.created", "fitness_goal", goal.id, ctx.workspace.id,
          client_member_id=client.id)
    return goal


def get_goal(db: Session, client: WorkspaceMember, goal_id: str) -> FitnessGoal:
    goal = db.get(FitnessGoal, goal_id)
    if goal is None or goal.client_member_id != client.id:
        raise errors.not_found("Goal not found.")
    return goal


def update_goal(db: Session, ctx: WorkspaceContext, actor: User, client: WorkspaceMember,
                goal: FitnessGoal, body) -> FitnessGoal:
    changes = body.model_dump(exclude_unset=True)
    note = changes.pop("note", "") or ""
    new_status = changes.pop("status", None)
    if "manual_value" in changes and goal.category != "general":
        raise errors.invalid("not_manual", "This goal's progress comes from recorded data.")
    for field, value in changes.items():
        setattr(goal, field, value)
    if goal.target_date and goal.target_date < goal.start_date:
        raise errors.invalid("bad_dates", "The target date must be after the start date.")
    if goal.category != "general" and goal.target_value is None:
        raise errors.invalid("target_required", "This kind of goal needs a target value.")
    before = goal.status
    if new_status and new_status != before:
        goal.status = new_status
        goal.completed_at = utcnow() if new_status == "completed" else None
    if note or (new_status and new_status != before) or "manual_value" in changes:
        db.add(GoalUpdate(goal_id=goal.id, author_user_id=actor.id, note=note,
                          value=changes.get("manual_value"),
                          from_status=before if goal.status != before else None,
                          to_status=goal.status if goal.status != before else None))
    goal.updated_at = utcnow()
    audit(db, actor, "goal.updated", "fitness_goal", goal.id, ctx.workspace.id,
          client_member_id=client.id, status=goal.status)
    db.flush()
    return goal


def add_goal_note(db: Session, actor: User, goal: FitnessGoal, note: str) -> GoalUpdate:
    update = GoalUpdate(goal_id=goal.id, author_user_id=actor.id, note=note)
    db.add(update)
    db.flush()
    return update


def goal_updates(db: Session, goal: FitnessGoal) -> list[GoalUpdate]:
    return list(db.scalars(select(GoalUpdate).where(GoalUpdate.goal_id == goal.id)
                           .order_by(GoalUpdate.created_at)))


def goals_for(db: Session, client: WorkspaceMember) -> list[FitnessGoal]:
    return list(db.scalars(select(FitnessGoal).where(FitnessGoal.client_member_id == client.id)
                           .order_by(FitnessGoal.created_at.desc())))


# ------------------------------------------------------------------- notes


def add_note(db: Session, ctx: WorkspaceContext, actor: User, client: WorkspaceMember, body: str,
             visible: bool) -> ProgressNote:
    note = ProgressNote(workspace_id=ctx.workspace.id, client_member_id=client.id,
                        author_user_id=actor.id, body=body, visible_to_client=visible)
    db.add(note)
    db.flush()
    return note


def notes_for(db: Session, client: WorkspaceMember, role: str) -> list[ProgressNote]:
    query = select(ProgressNote).where(ProgressNote.client_member_id == client.id)
    if role == "client":
        query = query.where(ProgressNote.visible_to_client.is_(True))
    return list(db.scalars(query.order_by(ProgressNote.created_at.desc()).limit(100)))


# ----------------------------------------------------------------- consent


def photo_consent(db: Session, client: WorkspaceMember) -> ClientConsent | None:
    return db.scalar(select(ClientConsent).where(
        ClientConsent.client_member_id == client.id, ClientConsent.scope == "progress_photos",
        ClientConsent.revoked_at.is_(None)))


def set_photo_consent(db: Session, ctx: WorkspaceContext, actor: User, client: WorkspaceMember,
                      granted: bool, delete_photos: bool) -> None:
    current = photo_consent(db, client)
    if granted and current is None:
        db.add(ClientConsent(workspace_id=ctx.workspace.id, client_member_id=client.id,
                             scope="progress_photos"))
        audit(db, actor, "consent.granted", "client_consent", client.id, ctx.workspace.id,
              scope="progress_photos")
    elif not granted:
        if current is not None:
            current.revoked_at = utcnow()
            audit(db, actor, "consent.revoked", "client_consent", client.id, ctx.workspace.id,
                  scope="progress_photos")
        if delete_photos:
            purge_photos(db, actor, client, reason="client revoked consent")
    db.flush()


def _require_photo_access(db: Session, client: WorkspaceMember, role: str) -> None:
    if role == "trainer" and photo_consent(db, client) is None:
        raise errors.api_error(403, "consent_required",
                               "The client has not agreed to progress photos with their trainer.")


# ------------------------------------------------------------------ photos


def add_photo(db: Session, ctx: WorkspaceContext, actor: User, client: WorkspaceMember, role: str,
              body) -> ProgressPhoto:
    _require_photo_access(db, client, role)
    if body.taken_on > _today(ctx):
        raise errors.invalid("in_the_future", "Photos can't be dated in the future.")
    try:
        raw = base64.b64decode(body.image_base64, validate=True)
    except (binascii.Error, ValueError):
        raise errors.invalid("invalid_image", "The photo could not be read.")
    clean, content_type = photos_mod.clean_image(raw)
    key = photos_mod.photo_store().put(clean)
    photo = ProgressPhoto(
        workspace_id=ctx.workspace.id, client_member_id=client.id, uploaded_by_user_id=actor.id,
        uploaded_by_role=role, view=body.view, custom_label=body.custom_label,
        taken_on=body.taken_on, notes=body.notes, storage_key=key, content_type=content_type,
        byte_size=len(clean))
    db.add(photo)
    db.flush()
    audit(db, actor, "photo.uploaded", "progress_photo", photo.id, ctx.workspace.id,
          client_member_id=client.id, role=role)
    return photo


def photos_for(db: Session, client: WorkspaceMember, role: str) -> list[ProgressPhoto]:
    _require_photo_access(db, client, role)
    return list(db.scalars(select(ProgressPhoto).where(ProgressPhoto.client_member_id == client.id)
                           .order_by(ProgressPhoto.taken_on, ProgressPhoto.created_at)))


def photo_bytes(db: Session, ctx: WorkspaceContext, actor: User, client: WorkspaceMember,
                role: str, photo_id: str) -> tuple[bytes, str]:
    _require_photo_access(db, client, role)
    photo = db.get(ProgressPhoto, photo_id)
    if photo is None or photo.client_member_id != client.id:
        raise errors.not_found("Photo not found.")
    if role == "trainer":
        audit(db, actor, "photo.viewed", "progress_photo", photo.id, ctx.workspace.id,
              client_member_id=client.id)
    return photos_mod.photo_store().get(photo.storage_key), photo.content_type


def delete_photo(db: Session, ctx: WorkspaceContext, actor: User, client: WorkspaceMember,
                 role: str, photo_id: str) -> None:
    photo = db.get(ProgressPhoto, photo_id)
    if photo is None or photo.client_member_id != client.id:
        raise errors.not_found("Photo not found.")
    if role == "trainer":
        _require_photo_access(db, client, role)
        if photo.uploaded_by_user_id != actor.id:
            raise errors.forbidden("Trainers can delete only photos they uploaded.")
    _erase(db, actor, photo, "deleted by " + role)


def _erase(db: Session, actor: User, photo: ProgressPhoto, reason: str) -> None:
    photos_mod.photo_store().delete(photo.storage_key)
    audit(db, actor, "photo.deleted", "progress_photo", photo.id, photo.workspace_id,
          client_member_id=photo.client_member_id, reason=reason)
    db.delete(photo)


def purge_photos(db: Session, actor: User, client: WorkspaceMember, reason: str) -> int:
    """Erase every progress photo of this client in this workspace (file and
    record). Used when consent is withdrawn with deletion, and when the client
    leaves or is removed: photos never outlive the relationship."""
    photos = list(db.scalars(select(ProgressPhoto).where(
        ProgressPhoto.client_member_id == client.id)))
    for photo in photos:
        _erase(db, actor, photo, reason)
    db.flush()
    return len(photos)


# ---------------------------------------------------------------- overview


def overview(db: Session, ctx: WorkspaceContext, client: WorkspaceMember, role: str) -> dict:
    from .training import consistency
    rows = measurements(db, client)
    sessions = list(db.scalars(select(TrainingSession).where(
        TrainingSession.client_member_id == client.id).order_by(TrainingSession.starts_at.desc())))
    visible_sessions = [s for s in sessions if s.status == "completed" or s.shared_with_client]
    goals = goals_for(db, client)
    updates = []
    if rows:
        updates.append({"kind": "measurement", "date": rows[-1].measured_on,
                        "text": f"Measurements recorded by {rows[-1].recorded_by_role}"})
    done = [s for s in sessions if s.status == "completed"]
    if done:
        updates.append({"kind": "session", "date": _local_day(done[0]),
                        "text": f"Completed a session with {done[0].trainer.user.display_name}"})
    for g in goals:
        if g.status == "completed" and g.completed_at:
            updates.append({"kind": "goal", "date": as_utc(g.completed_at).date(),
                            "text": f"Goal reached: {g.title}"})
    for n in notes_for(db, client, role)[:3]:
        updates.append({"kind": "note", "date": as_utc(n.created_at).date(), "text": n.body[:140]})
    updates.sort(key=lambda u: u["date"], reverse=True)
    return {
        "client_member_id": client.id,
        "client_name": client.user.display_name,
        "viewer": role,
        "latest": latest_values(rows),
        "latest_measurement_date": rows[-1].measured_on if rows else None,
        "measurement_count": len(rows),
        "completed_sessions": len(done),
        "consistency": consistency(visible_sessions),
        "active_goals": sum(1 for g in goals if g.status in ACTIVE_GOALS),
        "completed_goals": sum(1 for g in goals if g.status == "completed"),
        "photo_consent": photo_consent(db, client) is not None,
        "updates": updates[:6],
    }


# ---------------------------------------------------------- gym analytics


def gym_analytics(db: Session, ctx: WorkspaceContext) -> dict:
    """Organisation totals only: no individual measurements or photos."""
    if ctx.workspace.type != "gym" or not ctx.can("schedule.manage_all"):
        raise errors.forbidden("Only gym owners and managers can see gym analytics.")
    ws = ctx.workspace.id
    now = utcnow()
    month_ago = now - timedelta(days=30)
    clients = list(db.scalars(select(WorkspaceMember).where(
        WorkspaceMember.workspace_id == ws, WorkspaceMember.role == "client",
        WorkspaceMember.status == "active")))
    client_ids = {c.id for c in clients}
    trainers = list(db.scalars(select(WorkspaceMember).where(
        WorkspaceMember.workspace_id == ws, WorkspaceMember.role == "trainer",
        WorkspaceMember.status == "active")))
    goals = [g for g in db.scalars(select(FitnessGoal).where(FitnessGoal.workspace_id == ws))
             if g.client_member_id in client_ids]
    sessions = list(db.scalars(select(TrainingSession).where(TrainingSession.workspace_id == ws)))
    this_monday = (now - timedelta(days=now.weekday())).replace(hour=0, minute=0, second=0,
                                                                microsecond=0)
    weeks = [this_monday - timedelta(weeks=i) for i in range(7, -1, -1)]

    def week_of(s):
        return next((i for i, w in enumerate(weeks) if w <= as_utc(s.starts_at) < w + timedelta(weeks=1)), None)

    completed_weekly, attended_weekly, no_show_weekly = [0] * 8, [0] * 8, [0] * 8
    for s in sessions:
        i = week_of(s)
        if i is None:
            continue
        if s.status == "completed":
            completed_weekly[i] += 1
            attended_weekly[i] += 1
        elif s.status == "missed":
            no_show_weekly[i] += 1
    assignments = {c.id: current_trainer_of(db, c.id) for c in clients}
    active_goal_clients = {g.client_member_id for g in goals if g.status in ACTIVE_GOALS}
    recent_done = [s for s in sessions if s.status == "completed" and as_utc(s.starts_at) >= month_ago]
    per_trainer = []
    for t in trainers:
        mine = {cid for cid, a in assignments.items() if a and a.trainer_member_id == t.id}
        done = [s for s in recent_done if s.trainer_member_id == t.id]
        per_trainer.append({
            "member_id": t.id, "name": t.user.display_name, "clients": len(mine),
            "clients_with_active_goals": len(mine & active_goal_clients),
            "goals_completed": sum(1 for g in goals if g.status == "completed"
                                   and g.client_member_id in mine),
            "sessions_completed_30d": len(done),
            "avg_sessions_per_client_30d": round(len(done) / len(mine), 1) if mine else None,
        })
    active_clients = {s.client_member_id for s in recent_done} & client_ids
    return {
        "total_clients": len(clients),
        "clients_trained_30d": len(active_clients),
        "clients_with_active_goals": len(active_goal_clients),
        "active_goals": sum(1 for g in goals if g.status in ACTIVE_GOALS),
        "completed_goals": sum(1 for g in goals if g.status == "completed"),
        "completed_goals_90d": sum(1 for g in goals if g.status == "completed" and g.completed_at
                                   and as_utc(g.completed_at) >= now - timedelta(days=90)),
        "sessions_completed_30d": len(recent_done),
        "avg_sessions_per_active_client_30d": round(len(recent_done) / len(active_clients), 1)
        if active_clients else None,
        "weekly_completed": completed_weekly,
        "weekly_no_shows": no_show_weekly,
        "trainers": sorted(per_trainer, key=lambda r: -r["clients"]),
    }

