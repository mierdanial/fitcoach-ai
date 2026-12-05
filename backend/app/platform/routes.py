"""HTTP routes for accounts, workspaces, invitations and memberships.

All routes require a verified Firebase user. Workspace routes resolve the
caller's membership first; non-members get 404 so workspace IDs reveal nothing.
"""

from fastapi import APIRouter, Depends, Query, Request, Response
from sqlalchemy.orm import Session

from ..auth import require_firebase_user
from ..db import get_db
from ..models import (
    ConnectionRequest,
    Invitation,
    TrainerClientAssignment,
    User,
    WorkspaceMember,
)
from . import service
from .permissions import WorkspaceContext
from .schemas import (
    AccountTypeUpdate,
    AssignmentUpdate,
    ClientOut,
    CoachingOut,
    DashboardOut,
    ConnectionRequestCreate,
    ConnectionRequestOut,
    HomeOut,
    InvitationCreate,
    InvitationOut,
    MemberOut,
    MembershipOut,
    MeOut,
    ProfileUpdate,
    UserOut,
    WorkspaceCreate,
    WorkspaceOut,
    WorkspaceUpdate,
)

router = APIRouter(tags=["platform"])


# ------------------------------------------------------------ dependencies


def current_user(
    token: dict = Depends(require_firebase_user),
    db: Session = Depends(get_db),
) -> User:
    return service.get_or_create_user(db, token)


def workspace_context(
    workspace_id: str,
    request: Request,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
) -> WorkspaceContext:
    ctx = service.load_context(db, user, workspace_id)
    # Subscription status, plan features and inactive-account rules, in one place.
    from .billing import enforce_request
    enforce_request(db, ctx, request.method, request.url.path)
    return ctx


# ----------------------------------------------------------------- helpers


def _user_out(user: User) -> UserOut:
    return UserOut(id=user.id, email=user.email, display_name=user.display_name,
                   account_type=user.account_type, is_platform_admin=bool(user.is_platform_admin))


def _membership_out(m: WorkspaceMember) -> MembershipOut:
    return MembershipOut(
        member_id=m.id, workspace_id=m.workspace_id, workspace_name=m.workspace.name,
        workspace_type=m.workspace.type, role=m.role, trainer_code=m.trainer_code,
    )


def _member_out(m: WorkspaceMember) -> MemberOut:
    return MemberOut(
        member_id=m.id, user_id=m.user_id, display_name=m.user.display_name,
        email=m.user.email, role=m.role, trainer_code=m.trainer_code,
        joined_at=m.created_at,
    )


def _invitation_out(db: Session, i: Invitation) -> InvitationOut:
    trainer = db.get(WorkspaceMember, i.trainer_member_id) if i.trainer_member_id else None
    inviter = db.get(User, i.invited_by_user_id)
    return InvitationOut(
        id=i.id, workspace_id=i.workspace_id, workspace_name=i.workspace.name,
        workspace_type=i.workspace.type, email=i.email, role=i.role,
        trainer_member_id=i.trainer_member_id,
        trainer_name=trainer.user.display_name if trainer else None,
        invited_by_name=inviter.display_name if inviter else "",
        status=i.status, expires_at=i.expires_at, created_at=i.created_at,
    )


def _me(db: Session, user: User) -> MeOut:
    memberships = service.active_memberships(db, user)
    kind, workspace_id = service.compute_home(user, memberships)
    return MeOut(
        user=_user_out(user),
        memberships=[_membership_out(m) for m in memberships],
        pending_invitations=len(service.pending_invitations_for(db, user)),
        home=HomeOut(kind=kind, workspace_id=workspace_id),
    )


# --------------------------------------------------------- Task 1: account


@router.get("/me", response_model=MeOut)
def get_me(user: User = Depends(current_user), db: Session = Depends(get_db)):
    return _me(db, user)


@router.put("/me/account-type", response_model=MeOut)
def put_account_type(body: AccountTypeUpdate, user: User = Depends(current_user),
                     db: Session = Depends(get_db)):
    service.set_account_type(db, user, body.account_type, body.display_name)
    return _me(db, user)


@router.patch("/me", response_model=MeOut)
def patch_me(body: ProfileUpdate, user: User = Depends(current_user),
             db: Session = Depends(get_db)):
    user.display_name = body.display_name
    return _me(db, user)


# ----------------------------------------------------- Task 2: workspaces


@router.post("/workspaces", response_model=WorkspaceOut, status_code=201)
def post_workspace(body: WorkspaceCreate, user: User = Depends(current_user),
                   db: Session = Depends(get_db)):
    workspace = service.create_workspace(db, user, body.type, body.name)
    ctx = service.load_context(db, user, workspace.id)
    return _workspace_out(ctx)


def _workspace_out(ctx: WorkspaceContext) -> WorkspaceOut:
    w = ctx.workspace
    return WorkspaceOut(id=w.id, type=w.type, name=w.name, timezone=w.timezone,
                        status=w.status, my_roles=sorted(ctx.roles),
                        allow_any_trainer_booking=w.allow_any_trainer_booking,
                        admins_see_private_notes=w.admins_see_private_notes)


@router.get("/workspaces/{workspace_id}", response_model=WorkspaceOut)
def get_workspace(ctx: WorkspaceContext = Depends(workspace_context)):
    return _workspace_out(ctx)


@router.patch("/workspaces/{workspace_id}", response_model=WorkspaceOut)
def patch_workspace(body: WorkspaceUpdate, ctx: WorkspaceContext = Depends(workspace_context),
                    user: User = Depends(current_user), db: Session = Depends(get_db)):
    service.update_workspace(db, ctx, user, body.name, body.timezone)
    return _workspace_out(ctx)


@router.get("/workspaces/{workspace_id}/members", response_model=list[MemberOut])
def get_members(role: str | None = Query(default=None, pattern="^(owner|manager|trainer|client)$"),
                ctx: WorkspaceContext = Depends(workspace_context),
                db: Session = Depends(get_db)):
    return [_member_out(m) for m in service.list_members(db, ctx, role)]


@router.delete("/workspaces/{workspace_id}/members/{member_id}", status_code=204)
def delete_member(member_id: str, ctx: WorkspaceContext = Depends(workspace_context),
                  user: User = Depends(current_user), db: Session = Depends(get_db)):
    service.remove_member(db, ctx, user, member_id)
    return Response(status_code=204)


@router.post("/workspaces/{workspace_id}/invitations", response_model=InvitationOut,
             status_code=201)
def post_invitation(body: InvitationCreate, ctx: WorkspaceContext = Depends(workspace_context),
                    user: User = Depends(current_user), db: Session = Depends(get_db)):
    invitation = service.create_invitation(db, ctx, user, body.email, body.role,
                                           body.trainer_member_id)
    return _invitation_out(db, invitation)


@router.get("/workspaces/{workspace_id}/invitations", response_model=list[InvitationOut])
def get_workspace_invitations(ctx: WorkspaceContext = Depends(workspace_context),
                              db: Session = Depends(get_db)):
    return [_invitation_out(db, i) for i in service.list_workspace_invitations(db, ctx)]


@router.post("/workspaces/{workspace_id}/invitations/{invitation_id}/revoke", status_code=204)
def post_revoke(invitation_id: str, ctx: WorkspaceContext = Depends(workspace_context),
                user: User = Depends(current_user), db: Session = Depends(get_db)):
    service.revoke_invitation(db, ctx, user, invitation_id)
    return Response(status_code=204)


@router.get("/me/invitations", response_model=list[InvitationOut])
def get_my_invitations(user: User = Depends(current_user), db: Session = Depends(get_db)):
    return [_invitation_out(db, i) for i in service.pending_invitations_for(db, user)]


@router.post("/me/invitations/{invitation_id}/accept", response_model=MeOut)
def post_accept(invitation_id: str, user: User = Depends(current_user),
                db: Session = Depends(get_db)):
    service.accept_invitation(db, user, invitation_id)
    return _me(db, user)


@router.post("/me/invitations/{invitation_id}/decline", status_code=204)
def post_decline(invitation_id: str, user: User = Depends(current_user),
                 db: Session = Depends(get_db)):
    service.decline_invitation(db, user, invitation_id)
    return Response(status_code=204)


# ----------------------------------------- Task 3: trainer-client links


def _request_out(r: ConnectionRequest) -> ConnectionRequestOut:
    return ConnectionRequestOut(
        id=r.id, workspace_id=r.workspace_id, workspace_name=r.workspace.name,
        trainer_member_id=r.trainer_member_id, trainer_name=r.trainer.user.display_name,
        client_user_id=r.client_user_id, client_name=r.client.display_name,
        client_email=r.client.email, message=r.message, status=r.status,
        created_at=r.created_at, decided_at=r.decided_at,
    )


def _client_out(member: WorkspaceMember, assignment: TrainerClientAssignment | None) -> ClientOut:
    return ClientOut(
        member_id=member.id, user_id=member.user_id, display_name=member.user.display_name,
        email=member.user.email,
        trainer_member_id=assignment.trainer_member_id if assignment else None,
        trainer_name=assignment.trainer.user.display_name if assignment else None,
        joined_at=member.created_at,
    )


@router.post("/connections", response_model=ConnectionRequestOut, status_code=201)
def post_connection(body: ConnectionRequestCreate, user: User = Depends(current_user),
                    db: Session = Depends(get_db)):
    return _request_out(service.request_connection(db, user, body.trainer_code, body.message))


@router.get("/me/connections", response_model=list[ConnectionRequestOut])
def get_my_connections(user: User = Depends(current_user), db: Session = Depends(get_db)):
    return [_request_out(r) for r in service.my_requests(db, user)]


@router.post("/me/connections/{request_id}/cancel", status_code=204)
def post_cancel_connection(request_id: str, user: User = Depends(current_user),
                           db: Session = Depends(get_db)):
    service.cancel_my_request(db, user, request_id)
    return Response(status_code=204)


@router.get("/me/coaching", response_model=list[CoachingOut])
def get_my_coaching(user: User = Depends(current_user), db: Session = Depends(get_db)):
    result = []
    for member, assignment in service.my_coaching(db, user):
        trainer = assignment.trainer.user if assignment else None
        result.append(CoachingOut(
            workspace_id=member.workspace_id, workspace_name=member.workspace.name,
            workspace_type=member.workspace.type, client_member_id=member.id,
            trainer_member_id=assignment.trainer_member_id if assignment else None,
            trainer_name=trainer.display_name if trainer else None,
            trainer_email=trainer.email if trainer else None,
            since=assignment.started_at if assignment else member.created_at,
        ))
    return result


@router.get("/workspaces/{workspace_id}/connection-requests",
            response_model=list[ConnectionRequestOut])
def get_workspace_requests(
    status: str | None = Query(default="pending", pattern="^(pending|approved|declined|cancelled)$"),
    ctx: WorkspaceContext = Depends(workspace_context),
    db: Session = Depends(get_db),
):
    return [_request_out(r) for r in service.workspace_requests(db, ctx, status)]


@router.post("/workspaces/{workspace_id}/connection-requests/{request_id}/approve",
             response_model=ConnectionRequestOut)
def post_approve(request_id: str, ctx: WorkspaceContext = Depends(workspace_context),
                 user: User = Depends(current_user), db: Session = Depends(get_db)):
    return _request_out(service.decide_request(db, ctx, user, request_id, approve=True))


@router.post("/workspaces/{workspace_id}/connection-requests/{request_id}/decline",
             response_model=ConnectionRequestOut)
def post_decline_request(request_id: str, ctx: WorkspaceContext = Depends(workspace_context),
                         user: User = Depends(current_user), db: Session = Depends(get_db)):
    return _request_out(service.decide_request(db, ctx, user, request_id, approve=False))


@router.get("/workspaces/{workspace_id}/clients", response_model=list[ClientOut])
def get_clients(ctx: WorkspaceContext = Depends(workspace_context), db: Session = Depends(get_db)):
    return [_client_out(m, a) for m, a in service.list_clients(db, ctx)]


@router.put("/workspaces/{workspace_id}/clients/{client_member_id}/trainer",
            response_model=ClientOut)
def put_client_trainer(client_member_id: str, body: AssignmentUpdate,
                       ctx: WorkspaceContext = Depends(workspace_context),
                       user: User = Depends(current_user), db: Session = Depends(get_db)):
    client = service.set_client_trainer(db, ctx, user, client_member_id, body.trainer_member_id)
    db.flush()
    return _client_out(client, service.current_trainer_of(db, client.id))


# ------------------------------------------------- Task 4: dashboards


@router.get("/workspaces/{workspace_id}/dashboard", response_model=DashboardOut)
def get_dashboard(ctx: WorkspaceContext = Depends(workspace_context),
                  db: Session = Depends(get_db)):
    return service.dashboard(db, ctx)


# ------------------------------------------------ disconnecting clients


@router.post("/me/workspaces/{workspace_id}/leave", status_code=204)
def post_leave_workspace(workspace_id: str, user: User = Depends(current_user),
                         db: Session = Depends(get_db)):
    service.leave_workspace(db, user, workspace_id)
    return Response(status_code=204)


@router.post("/workspaces/{workspace_id}/clients/{client_member_id}/release",
             response_model=ClientOut)
def post_release_client(client_member_id: str,
                        ctx: WorkspaceContext = Depends(workspace_context),
                        user: User = Depends(current_user), db: Session = Depends(get_db)):
    client = service.release_client(db, ctx, user, client_member_id)
    db.flush()
    return _client_out(client, None)


# --------------------------------------------------------- notifications

from . import notifications as _notifications  # noqa: E402
from .schemas import NotificationOut, UnreadCountOut  # noqa: E402


def _notification_out(n) -> NotificationOut:
    return NotificationOut(id=n.id, kind=n.kind, title=n.title, body=n.body,
                           workspace_id=n.workspace_id, appointment_id=n.appointment_id,
                           read=n.read_at is not None, created_at=n.created_at)


@router.get("/me/notifications", response_model=list[NotificationOut])
def get_notifications(unread_only: bool = False, limit: int = Query(default=50, ge=1, le=200),
                      user: User = Depends(current_user), db: Session = Depends(get_db)):
    return [_notification_out(n) for n in _notifications.list_for(db, user, unread_only, limit)]


@router.get("/me/notifications/unread-count", response_model=UnreadCountOut)
def get_unread_count(user: User = Depends(current_user), db: Session = Depends(get_db)):
    return UnreadCountOut(count=_notifications.unread_count(db, user))


@router.post("/me/notifications/{notification_id}/read", response_model=NotificationOut)
def post_read(notification_id: str, user: User = Depends(current_user),
              db: Session = Depends(get_db)):
    return _notification_out(_notifications.mark_read(db, user, notification_id))


@router.post("/me/notifications/read-all", status_code=204)
def post_read_all(user: User = Depends(current_user), db: Session = Depends(get_db)):
    _notifications.mark_all_read(db, user)
    return Response(status_code=204)


# ------------------------------------------------------------ scheduling

from .scheduling_routes import router as _scheduling_router  # noqa: E402

router.include_router(_scheduling_router)

from .training_routes import router as _training_router  # noqa: E402

router.include_router(_training_router)

from .progress_routes import router as _progress_router  # noqa: E402

router.include_router(_progress_router)

from .billing_routes import router as _billing_router  # noqa: E402

router.include_router(_billing_router)
