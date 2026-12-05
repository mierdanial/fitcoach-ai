"""HTTP routes for client progression and gym analytics."""

from datetime import date

from fastapi import APIRouter, Depends, Query, Response
from sqlalchemy.orm import Session

from ..db import get_db
from ..models import Exercise, User
from . import progress as prog
from .permissions import WorkspaceContext
from .schemas import (
    ConsentIn,
    GoalIn,
    GoalNoteIn,
    GoalOut,
    GoalPatch,
    GoalUpdateOut,
    MeasurementIn,
    MeasurementOut,
    PhotoIn,
    PhotoOut,
    ProgressNoteIn,
    ProgressNoteOut,
)
from .service import as_utc

router = APIRouter(tags=["progress"])


def _deps():
    from .routes import current_user, workspace_context
    return current_user, workspace_context


current_user, workspace_context = _deps()
BASE = "/workspaces/{workspace_id}/clients/{client_member_id}/progress"


def _who(db: Session, ctx: WorkspaceContext, client_member_id: str):
    client = prog.client_member(db, ctx, client_member_id)
    return client, prog.viewer_role(db, ctx, client)


def _measurement_out(db: Session, m, user: User) -> MeasurementOut:
    author = db.get(User, m.recorded_by_user_id)
    return MeasurementOut(
        id=m.id, measured_on=m.measured_on, weight_kg=m.weight_kg, body_fat_pct=m.body_fat_pct,
        waist_cm=m.waist_cm, chest_cm=m.chest_cm, arm_left_cm=m.arm_left_cm,
        arm_right_cm=m.arm_right_cm, thigh_left_cm=m.thigh_left_cm, thigh_right_cm=m.thigh_right_cm,
        hip_cm=m.hip_cm, notes=m.notes, recorded_by_role=m.recorded_by_role,
        recorded_by_name=author.display_name if author else "",
        can_edit=m.recorded_by_user_id == user.id, created_at=as_utc(m.created_at))


def _goal_out(db: Session, client, goal, rows=None, with_updates=False) -> GoalOut:
    current = prog.current_value(db, client, goal, rows)
    exercise = db.get(Exercise, goal.exercise_id) if goal.exercise_id else None
    updates = []
    if with_updates:
        for u in prog.goal_updates(db, goal):
            author = db.get(User, u.author_user_id)
            updates.append(GoalUpdateOut(note=u.note, value=u.value, from_status=u.from_status,
                                         to_status=u.to_status,
                                         author_name=author.display_name if author else "",
                                         at=as_utc(u.created_at)))
    return GoalOut(
        id=goal.id, category=goal.category, title=goal.title, description=goal.description,
        exercise_id=goal.exercise_id, exercise_name=exercise.name if exercise else None,
        unit=goal.unit, start_value=goal.start_value, target_value=goal.target_value,
        current_value=current, progress_pct=prog.progress_pct(goal, current),
        start_date=goal.start_date, target_date=goal.target_date, status=goal.status,
        completed_at=as_utc(goal.completed_at) if goal.completed_at else None, updates=updates)


def _photo_out(p, user: User, role: str) -> PhotoOut:
    return PhotoOut(id=p.id, view=p.view, custom_label=p.custom_label, taken_on=p.taken_on,
                    notes=p.notes, uploaded_by_role=p.uploaded_by_role,
                    can_delete=role == "client" or p.uploaded_by_user_id == user.id,
                    content_type=p.content_type, byte_size=p.byte_size,
                    created_at=as_utc(p.created_at))


# ---------------------------------------------------------------- overview


@router.get(f"{BASE}/overview")
def get_overview(client_member_id: str, ctx: WorkspaceContext = Depends(workspace_context),
                 db: Session = Depends(get_db)):
    client, role = _who(db, ctx, client_member_id)
    return prog.overview(db, ctx, client, role)


# ------------------------------------------------------------ measurements


@router.get(f"{BASE}/measurements", response_model=list[MeasurementOut])
def get_measurements(client_member_id: str, start: date | None = Query(default=None, alias="from"),
                     end: date | None = Query(default=None, alias="to"),
                     ctx: WorkspaceContext = Depends(workspace_context),
                     user: User = Depends(current_user), db: Session = Depends(get_db)):
    client, _ = _who(db, ctx, client_member_id)
    return [_measurement_out(db, m, user) for m in prog.measurements(db, client, start, end)]


@router.post(f"{BASE}/measurements", response_model=MeasurementOut, status_code=201)
def post_measurement(client_member_id: str, body: MeasurementIn,
                     ctx: WorkspaceContext = Depends(workspace_context),
                     user: User = Depends(current_user), db: Session = Depends(get_db)):
    client, role = _who(db, ctx, client_member_id)
    return _measurement_out(db, prog.add_measurement(db, ctx, user, client, role, body), user)


@router.put(f"{BASE}/measurements/{{measurement_id}}", response_model=MeasurementOut)
def put_measurement(client_member_id: str, measurement_id: str, body: MeasurementIn,
                    ctx: WorkspaceContext = Depends(workspace_context),
                    user: User = Depends(current_user), db: Session = Depends(get_db)):
    client, _ = _who(db, ctx, client_member_id)
    return _measurement_out(db, prog.correct_measurement(db, ctx, user, client, measurement_id, body),
                            user)


@router.delete(f"{BASE}/measurements/{{measurement_id}}", status_code=204)
def delete_measurement(client_member_id: str, measurement_id: str,
                       ctx: WorkspaceContext = Depends(workspace_context),
                       user: User = Depends(current_user), db: Session = Depends(get_db)):
    client, _ = _who(db, ctx, client_member_id)
    prog.delete_measurement(db, ctx, user, client, measurement_id)
    return Response(status_code=204)


# ---------------------------------------------------------------- strength


@router.get(f"{BASE}/exercises")
def get_exercises_done(client_member_id: str, ctx: WorkspaceContext = Depends(workspace_context),
                       db: Session = Depends(get_db)):
    client, _ = _who(db, ctx, client_member_id)
    return prog.exercises_done(db, client)


@router.get(f"{BASE}/exercises/{{exercise_id}}")
def get_exercise_history(client_member_id: str, exercise_id: str,
                         start: date | None = Query(default=None, alias="from"),
                         end: date | None = Query(default=None, alias="to"),
                         ctx: WorkspaceContext = Depends(workspace_context),
                         db: Session = Depends(get_db)):
    client, _ = _who(db, ctx, client_member_id)
    return prog.exercise_history(db, client, exercise_id, start, end)


# ------------------------------------------------------------------- goals


@router.get(f"{BASE}/goals", response_model=list[GoalOut])
def get_goals(client_member_id: str, ctx: WorkspaceContext = Depends(workspace_context),
              db: Session = Depends(get_db)):
    client, _ = _who(db, ctx, client_member_id)
    rows = prog.measurements(db, client)
    return [_goal_out(db, client, g, rows) for g in prog.goals_for(db, client)]


@router.post(f"{BASE}/goals", response_model=GoalOut, status_code=201)
def post_goal(client_member_id: str, body: GoalIn,
              ctx: WorkspaceContext = Depends(workspace_context),
              user: User = Depends(current_user), db: Session = Depends(get_db)):
    client, role = _who(db, ctx, client_member_id)
    prog.require_trainer(role)
    return _goal_out(db, client, prog.create_goal(db, ctx, user, client, body), with_updates=True)


@router.get(f"{BASE}/goals/{{goal_id}}", response_model=GoalOut)
def get_goal(client_member_id: str, goal_id: str,
             ctx: WorkspaceContext = Depends(workspace_context), db: Session = Depends(get_db)):
    client, _ = _who(db, ctx, client_member_id)
    return _goal_out(db, client, prog.get_goal(db, client, goal_id), with_updates=True)


@router.patch(f"{BASE}/goals/{{goal_id}}", response_model=GoalOut)
def patch_goal(client_member_id: str, goal_id: str, body: GoalPatch,
               ctx: WorkspaceContext = Depends(workspace_context),
               user: User = Depends(current_user), db: Session = Depends(get_db)):
    client, role = _who(db, ctx, client_member_id)
    prog.require_trainer(role)
    goal = prog.update_goal(db, ctx, user, client, prog.get_goal(db, client, goal_id), body)
    return _goal_out(db, client, goal, with_updates=True)


@router.post(f"{BASE}/goals/{{goal_id}}/notes", response_model=GoalOut)
def post_goal_note(client_member_id: str, goal_id: str, body: GoalNoteIn,
                   ctx: WorkspaceContext = Depends(workspace_context),
                   user: User = Depends(current_user), db: Session = Depends(get_db)):
    client, _ = _who(db, ctx, client_member_id)  # client or trainer may add a progress note
    goal = prog.get_goal(db, client, goal_id)
    prog.add_goal_note(db, user, goal, body.note.strip())
    return _goal_out(db, client, goal, with_updates=True)


# ------------------------------------------------------------------- notes


@router.get(f"{BASE}/notes", response_model=list[ProgressNoteOut])
def get_notes(client_member_id: str, ctx: WorkspaceContext = Depends(workspace_context),
              db: Session = Depends(get_db)):
    client, role = _who(db, ctx, client_member_id)
    out = []
    for n in prog.notes_for(db, client, role):
        author = db.get(User, n.author_user_id)
        out.append(ProgressNoteOut(id=n.id, body=n.body, visible_to_client=n.visible_to_client,
                                   author_name=author.display_name if author else "",
                                   created_at=as_utc(n.created_at)))
    return out


@router.post(f"{BASE}/notes", response_model=ProgressNoteOut, status_code=201)
def post_note(client_member_id: str, body: ProgressNoteIn,
              ctx: WorkspaceContext = Depends(workspace_context),
              user: User = Depends(current_user), db: Session = Depends(get_db)):
    client, role = _who(db, ctx, client_member_id)
    prog.require_trainer(role)
    n = prog.add_note(db, ctx, user, client, body.body.strip(), body.visible_to_client)
    return ProgressNoteOut(id=n.id, body=n.body, visible_to_client=n.visible_to_client,
                           author_name=user.display_name, created_at=as_utc(n.created_at))


# --------------------------------------------------------- consent/photos


@router.get(f"{BASE}/consent")
def get_consent(client_member_id: str, ctx: WorkspaceContext = Depends(workspace_context),
                db: Session = Depends(get_db)):
    client, _ = _who(db, ctx, client_member_id)
    consent = prog.photo_consent(db, client)
    return {"progress_photos": consent is not None,
            "granted_at": as_utc(consent.granted_at) if consent else None}


@router.put(f"{BASE}/consent")
def put_consent(client_member_id: str, body: ConsentIn,
                ctx: WorkspaceContext = Depends(workspace_context),
                user: User = Depends(current_user), db: Session = Depends(get_db)):
    client, role = _who(db, ctx, client_member_id)
    if role != "client":
        from . import errors
        raise errors.forbidden("Only the client can give or withdraw consent.")
    prog.set_photo_consent(db, ctx, user, client, body.granted, body.delete_photos)
    consent = prog.photo_consent(db, client)
    return {"progress_photos": consent is not None,
            "granted_at": as_utc(consent.granted_at) if consent else None}


@router.get(f"{BASE}/photos", response_model=list[PhotoOut])
def get_photos(client_member_id: str, ctx: WorkspaceContext = Depends(workspace_context),
               user: User = Depends(current_user), db: Session = Depends(get_db)):
    client, role = _who(db, ctx, client_member_id)
    return [_photo_out(p, user, role) for p in prog.photos_for(db, client, role)]


@router.post(f"{BASE}/photos", response_model=PhotoOut, status_code=201)
def post_photo(client_member_id: str, body: PhotoIn,
               ctx: WorkspaceContext = Depends(workspace_context),
               user: User = Depends(current_user), db: Session = Depends(get_db)):
    client, role = _who(db, ctx, client_member_id)
    return _photo_out(prog.add_photo(db, ctx, user, client, role, body), user, role)


@router.get(f"{BASE}/photos/{{photo_id}}/image")
def get_photo_image(client_member_id: str, photo_id: str,
                    ctx: WorkspaceContext = Depends(workspace_context),
                    user: User = Depends(current_user), db: Session = Depends(get_db)):
    client, role = _who(db, ctx, client_member_id)
    data, content_type = prog.photo_bytes(db, ctx, user, client, role, photo_id)
    return Response(content=data, media_type=content_type, headers={
        "Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff"})


@router.delete(f"{BASE}/photos/{{photo_id}}", status_code=204)
def delete_photo(client_member_id: str, photo_id: str,
                 ctx: WorkspaceContext = Depends(workspace_context),
                 user: User = Depends(current_user), db: Session = Depends(get_db)):
    client, role = _who(db, ctx, client_member_id)
    prog.delete_photo(db, ctx, user, client, role, photo_id)
    return Response(status_code=204)


# ------------------------------------------------------------ gym analytics


@router.get("/workspaces/{workspace_id}/progress-analytics")
def get_gym_analytics(ctx: WorkspaceContext = Depends(workspace_context),
                      db: Session = Depends(get_db)):
    return prog.gym_analytics(db, ctx)
