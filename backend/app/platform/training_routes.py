"""HTTP routes for the exercise library and training sessions."""

from datetime import datetime

from fastapi import APIRouter, Depends, Query, Response
from sqlalchemy.orm import Session

from ..db import get_db
from ..models import TrainingSession, User
from . import training
from .permissions import WorkspaceContext
from .scheduling import local_naive
from .schemas import (
    CompleteBody,
    ConsistencyOut,
    ExerciseIn,
    ExerciseOut,
    MyTrainingOut,
    SessionCreate,
    SessionExerciseOut,
    SessionOut,
    SessionUpdate,
    SetOut,
    TrainingSettingUpdate,
    TrainingSummaryOut,
    WorkspaceOut,
)
from .service import as_utc

router = APIRouter(tags=["training"])


def _deps():
    from .routes import current_user, workspace_context
    return current_user, workspace_context


current_user, workspace_context = _deps()


def exercise_out(e) -> ExerciseOut:
    return ExerciseOut(id=e.id, name=e.name, category=e.category, measure=e.measure,
                       muscle_group=e.muscle_group, equipment=e.equipment,
                       description=e.description, instructions=e.instructions,
                       custom=e.workspace_id is not None)


def session_out(s: TrainingSession, *, can_edit: bool, private: bool,
                with_exercises: bool = True) -> SessionOut:
    ws = s.workspace
    sets = [st for e in s.exercises for st in e.sets]
    return SessionOut(
        id=s.id, workspace_id=s.workspace_id, workspace_name=ws.name, timezone=ws.timezone,
        trainer_member_id=s.trainer_member_id, trainer_name=s.trainer.user.display_name,
        client_member_id=s.client_member_id, client_name=s.client.user.display_name,
        appointment_id=s.appointment_id, starts_at=as_utc(s.starts_at), ends_at=as_utc(s.ends_at),
        local_start=local_naive(s.starts_at, ws), local_end=local_naive(s.ends_at, ws),
        duration_minutes=int((as_utc(s.ends_at) - as_utc(s.starts_at)).total_seconds() // 60),
        session_type=s.session_type, status=s.status, attendance=s.attendance, notes=s.notes,
        trainer_feedback=s.trainer_feedback, private_notes=s.private_notes if private else None,
        shared_with_client=s.shared_with_client, can_edit=can_edit,
        exercise_count=len(s.exercises), set_count=len(sets),
        total_volume_kg=round(sum((st.weight_kg or 0) * (st.reps or 0) for st in sets), 1),
        exercises=[SessionExerciseOut(
            exercise_id=e.exercise_id, exercise_name=e.exercise_name, measure=e.measure,
            position=e.position, rest_seconds=e.rest_seconds, notes=e.notes,
            sets=[SetOut(set_number=st.set_number, reps=st.reps, weight_kg=st.weight_kg,
                         duration_seconds=st.duration_seconds, distance_m=st.distance_m)
                  for st in e.sets],
        ) for e in s.exercises] if with_exercises else [],
        completed_at=as_utc(s.completed_at) if s.completed_at else None,
        created_at=as_utc(s.created_at), updated_at=as_utc(s.updated_at),
    )


def _out(ctx: WorkspaceContext, s: TrainingSession, with_exercises: bool = True) -> SessionOut:
    return session_out(s, can_edit=training.can_edit(ctx, s),
                       private=training.sees_private_notes(ctx, s), with_exercises=with_exercises)


# --------------------------------------------------------------- exercises


@router.get("/workspaces/{workspace_id}/exercises", response_model=list[ExerciseOut])
def get_exercises(q: str | None = Query(default=None, max_length=60),
                  category: str | None = Query(
                      default=None, pattern="^(chest|back|shoulders|arms|legs|core|cardio|full_body)$"),
                  ctx: WorkspaceContext = Depends(workspace_context), db: Session = Depends(get_db)):
    return [exercise_out(e) for e in training.list_exercises(db, ctx, q, category)]


@router.post("/workspaces/{workspace_id}/exercises", response_model=ExerciseOut, status_code=201)
def post_exercise(body: ExerciseIn, ctx: WorkspaceContext = Depends(workspace_context),
                  user: User = Depends(current_user), db: Session = Depends(get_db)):
    return exercise_out(training.create_exercise(db, ctx, user, body))


@router.put("/workspaces/{workspace_id}/exercises/{exercise_id}", response_model=ExerciseOut)
def put_exercise(exercise_id: str, body: ExerciseIn,
                 ctx: WorkspaceContext = Depends(workspace_context),
                 user: User = Depends(current_user), db: Session = Depends(get_db)):
    return exercise_out(training.update_exercise(db, ctx, user, exercise_id, body))


@router.delete("/workspaces/{workspace_id}/exercises/{exercise_id}", status_code=204)
def delete_exercise(exercise_id: str, ctx: WorkspaceContext = Depends(workspace_context),
                    user: User = Depends(current_user), db: Session = Depends(get_db)):
    training.archive_exercise(db, ctx, user, exercise_id)
    return Response(status_code=204)


# ---------------------------------------------------------------- sessions


@router.post("/workspaces/{workspace_id}/training-sessions", response_model=SessionOut,
             status_code=201)
def post_session(body: SessionCreate, ctx: WorkspaceContext = Depends(workspace_context),
                 user: User = Depends(current_user), db: Session = Depends(get_db)):
    s = training.create_session(db, ctx, user, appointment_id=body.appointment_id,
                                client_member_id=body.client_member_id, starts_at=body.starts_at,
                                duration_minutes=body.duration_minutes,
                                session_type=body.session_type)
    return _out(ctx, s)


@router.get("/workspaces/{workspace_id}/training-sessions", response_model=list[SessionOut])
def get_sessions(client_member_id: str | None = None, trainer_member_id: str | None = None,
                 status: str | None = Query(
                     default=None, pattern="^(scheduled|in_progress|completed|cancelled|missed)$"),
                 start: datetime | None = Query(default=None, alias="from"),
                 end: datetime | None = Query(default=None, alias="to"),
                 ctx: WorkspaceContext = Depends(workspace_context), db: Session = Depends(get_db)):
    sessions = training.list_sessions(db, ctx, client_member_id=client_member_id,
                                      trainer_member_id=trainer_member_id, status=status,
                                      start=start, end=end)
    return [_out(ctx, s, with_exercises=False) for s in sessions]


@router.get("/workspaces/{workspace_id}/training-sessions/{session_id}", response_model=SessionOut)
def get_session(session_id: str, ctx: WorkspaceContext = Depends(workspace_context),
                db: Session = Depends(get_db)):
    return _out(ctx, training.get_session(db, ctx, session_id))


@router.put("/workspaces/{workspace_id}/training-sessions/{session_id}", response_model=SessionOut)
def put_session(session_id: str, body: SessionUpdate,
                ctx: WorkspaceContext = Depends(workspace_context),
                user: User = Depends(current_user), db: Session = Depends(get_db)):
    s = training.get_session(db, ctx, session_id)
    return _out(ctx, training.update_session(db, ctx, user, s, body))


@router.post("/workspaces/{workspace_id}/training-sessions/{session_id}/complete",
             response_model=SessionOut)
def post_complete(session_id: str, body: CompleteBody = CompleteBody(),
                  ctx: WorkspaceContext = Depends(workspace_context),
                  user: User = Depends(current_user), db: Session = Depends(get_db)):
    s = training.get_session(db, ctx, session_id)
    training.complete(db, ctx, user, s, body.attendance)
    db.flush()
    return _out(ctx, s)


def _simple(name: str):
    def handler(session_id: str, ctx: WorkspaceContext = Depends(workspace_context),
                user: User = Depends(current_user), db: Session = Depends(get_db)):
        s = training.get_session(db, ctx, session_id)
        {"start": training.start, "missed": training.mark_missed, "cancel": training.cancel,
         "share": training.share}[name](db, ctx, user, s)
        db.flush()
        return _out(ctx, s)
    handler.__name__ = f"post_session_{name}"
    return handler


for _name in ("start", "missed", "cancel", "share"):
    router.add_api_route(
        f"/workspaces/{{workspace_id}}/training-sessions/{{session_id}}/{_name}",
        _simple(_name), methods=["POST"], response_model=SessionOut)


@router.get("/workspaces/{workspace_id}/training-summary", response_model=TrainingSummaryOut)
def get_summary(start: datetime | None = Query(default=None, alias="from"),
                end: datetime | None = Query(default=None, alias="to"),
                ctx: WorkspaceContext = Depends(workspace_context), db: Session = Depends(get_db)):
    data = training.summary(db, ctx, start, end)
    recent = [_out(ctx, s, with_exercises=False) for s in data.pop("sessions")]
    to_record = [{
        "appointment_id": a.id, "client_member_id": a.client_member_id,
        "client_name": a.client.user.display_name, "status": a.status,
        "starts_at": as_utc(a.starts_at), "local_start": local_naive(a.starts_at, a.workspace),
        "duration_minutes": int((as_utc(a.ends_at) - as_utc(a.starts_at)).total_seconds() // 60),
    } for a in training.appointments_to_record(db, ctx)]
    return TrainingSummaryOut(**data, recent=recent, to_record=to_record)


@router.patch("/workspaces/{workspace_id}/training-settings", response_model=WorkspaceOut)
def patch_training_settings(body: TrainingSettingUpdate,
                            ctx: WorkspaceContext = Depends(workspace_context),
                            user: User = Depends(current_user), db: Session = Depends(get_db)):
    training.update_settings(db, ctx, user, body.admins_see_private_notes)
    w = ctx.workspace
    return WorkspaceOut(id=w.id, type=w.type, name=w.name, timezone=w.timezone, status=w.status,
                        my_roles=sorted(ctx.roles),
                        allow_any_trainer_booking=w.allow_any_trainer_booking,
                        admins_see_private_notes=w.admins_see_private_notes)


@router.get("/me/training", response_model=MyTrainingOut)
def get_my_training(user: User = Depends(current_user), db: Session = Depends(get_db)):
    sessions = training.my_training(db, user)
    return MyTrainingOut(
        consistency=ConsistencyOut(**training.consistency(sessions)),
        sessions=[session_out(s, can_edit=False, private=False) for s in sessions],
    )
