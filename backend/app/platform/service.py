"""Business rules for accounts, workspaces, invitations and memberships.

Every function takes the caller's identity and validates it here, so the
rules hold no matter which client calls the API.
"""

import secrets
from datetime import datetime, timedelta, timezone

from sqlalchemy import func, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from ..models import (
    AuditLog,
    ConnectionRequest,
    Invitation,
    TrainerClientAssignment,
    TrainerSchedule,
    User,
    Workspace,
    WorkspaceMember,
    utcnow,
)
from . import errors
from .permissions import WorkspaceContext

INVITATION_TTL = timedelta(days=14)
CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"  # no 0/O/1/I

# Which account types may hold which kinds of home screen.
WORKSPACE_TYPE_FOR_ACCOUNT = {"personal_trainer": "solo", "gym_owner": "gym"}


def as_utc(value: datetime) -> datetime:
    # SQLite returns naive datetimes; treat them as UTC.
    return value if value.tzinfo else value.replace(tzinfo=timezone.utc)


def audit(db: Session, actor: User, action: str, entity: str, entity_id: str,
          workspace_id: str | None = None, **details) -> None:
    db.add(AuditLog(
        workspace_id=workspace_id, actor_user_id=actor.id, action=action,
        entity=entity, entity_id=entity_id, details=details,
    ))


# ------------------------------------------------------------------ users


def get_or_create_user(db: Session, token: dict) -> User:
    uid = token["uid"]
    email = (token.get("email") or "").strip().lower()
    user = db.scalar(select(User).where(User.firebase_uid == uid))
    if user is None:
        name = (token.get("name") or "").strip() or email.split("@")[0]
        candidate = User(firebase_uid=uid, email=email, display_name=name[:120])
        try:
            # Savepoint: two first requests at once (the app loads several
            # screens in parallel) must not fail with a duplicate-key error.
            with db.begin_nested():
                db.add(candidate)
            return candidate
        except IntegrityError:
            user = db.scalar(select(User).where(User.firebase_uid == uid))
            if user is None:
                raise
    if email and user.email != email:
        user.email = email  # keep in sync with Firebase (e.g. email change)
    return user


def active_memberships(db: Session, user: User) -> list[WorkspaceMember]:
    return list(db.scalars(
        select(WorkspaceMember)
        .join(Workspace)
        .where(
            WorkspaceMember.user_id == user.id,
            WorkspaceMember.status == "active",
            Workspace.status != "suspended",
        )
        .order_by(WorkspaceMember.created_at)
    ))


def pending_invitations_for(db: Session, user: User) -> list[Invitation]:
    now = utcnow()
    invitations = db.scalars(
        select(Invitation)
        .where(Invitation.email == user.email, Invitation.status == "pending")
        .order_by(Invitation.created_at.desc())
    )
    return [i for i in invitations if as_utc(i.expires_at) > now]


def compute_home(user: User, memberships: list[WorkspaceMember]) -> tuple[str, str | None]:
    """Decide which dashboard a user lands on. Business roles win over client."""
    def first(predicate):
        return next((m for m in memberships if predicate(m)), None)

    gym_admin = first(lambda m: m.workspace.type == "gym" and m.role in ("owner", "manager"))
    if gym_admin:
        return "gym_admin", gym_admin.workspace_id
    solo = first(lambda m: m.workspace.type == "solo" and m.role in ("owner", "trainer"))
    if solo:
        return "solo_trainer", solo.workspace_id
    gym_trainer = first(lambda m: m.workspace.type == "gym" and m.role == "trainer")
    if gym_trainer:
        return "gym_trainer", gym_trainer.workspace_id

    if user.account_type in WORKSPACE_TYPE_FOR_ACCOUNT:
        return "create_workspace", None
    if user.account_type == "gym_staff":
        return "awaiting_invite", None
    client = first(lambda m: m.role == "client")
    if client or user.account_type == "client":
        return "client", client.workspace_id if client else None
    return "onboarding", None


def set_account_type(db: Session, user: User, account_type: str,
                     display_name: str | None) -> None:
    if user.account_type and user.account_type != account_type:
        # Changing type is allowed only before the user holds any business role,
        # so a gym owner cannot silently become something else.
        business = [m for m in active_memberships(db, user) if m.role != "client"]
        if business:
            raise errors.conflict(
                "account_type_locked",
                "Your account already manages a workspace, so its type cannot change.",
            )
    user.account_type = account_type
    if display_name:
        user.display_name = display_name
    audit(db, user, "account.type_set", "user", user.id, account_type=account_type)


# -------------------------------------------------------------- workspaces


def load_context(db: Session, user: User, workspace_id: str) -> WorkspaceContext:
    """Membership check for every workspace route. Non-members get 404."""
    workspace = db.get(Workspace, workspace_id)
    if workspace is None or workspace.status == "suspended":
        raise errors.not_found("Workspace not found.")
    memberships = list(db.scalars(select(WorkspaceMember).where(
        WorkspaceMember.workspace_id == workspace_id,
        WorkspaceMember.user_id == user.id,
        WorkspaceMember.status == "active",
    )))
    if not memberships:
        raise errors.not_found("Workspace not found.")
    return WorkspaceContext(workspace=workspace, user_id=user.id, memberships=memberships)


def require(ctx: WorkspaceContext, permission: str) -> None:
    if not ctx.can(permission):
        raise errors.forbidden()


def new_trainer_code(db: Session) -> str:
    while True:
        code = "".join(secrets.choice(CODE_ALPHABET) for _ in range(8))
        exists = db.scalar(select(WorkspaceMember.id).where(WorkspaceMember.trainer_code == code))
        if not exists:
            return code


def add_member(db: Session, workspace: Workspace, user: User, role: str) -> WorkspaceMember:
    """Create or reactivate a membership; trainers get a client invite code."""
    member = db.scalar(select(WorkspaceMember).where(
        WorkspaceMember.workspace_id == workspace.id,
        WorkspaceMember.user_id == user.id,
        WorkspaceMember.role == role,
    ))
    if member is None:
        member = WorkspaceMember(workspace_id=workspace.id, user_id=user.id, role=role)
        db.add(member)
    member.status = "active"
    member.removed_at = None
    if role == "trainer" and not member.trainer_code:
        member.trainer_code = new_trainer_code(db)
    db.flush()
    if role == "trainer" and db.get(TrainerSchedule, member.id) is None:
        # Default booking settings; nothing is bookable until hours are set.
        db.add(TrainerSchedule(trainer_member_id=member.id, workspace_id=workspace.id,
                               durations=[60]))
        db.flush()
    return member


def create_workspace(db: Session, user: User, type_: str, name: str) -> Workspace:
    expected = WORKSPACE_TYPE_FOR_ACCOUNT.get(user.account_type or "")
    if expected != type_:
        message = (
            "Only personal trainer accounts can create a trainer workspace."
            if type_ == "solo"
            else "Only gym owner accounts can create a gym workspace."
        )
        raise errors.forbidden(message)
    owned = db.scalar(
        select(func.count()).select_from(WorkspaceMember).join(Workspace).where(
            WorkspaceMember.user_id == user.id,
            WorkspaceMember.role == "owner",
            WorkspaceMember.status == "active",
            Workspace.type == type_,
        )
    )
    if type_ == "solo" and owned:
        raise errors.conflict("workspace_exists", "You already have a trainer workspace.")

    workspace = Workspace(type=type_, name=name, created_by_user_id=user.id)
    db.add(workspace)
    db.flush()
    add_member(db, workspace, user, "owner")
    if type_ == "solo":
        add_member(db, workspace, user, "trainer")
    audit(db, user, "workspace.created", "workspace", workspace.id, workspace.id, type=type_)
    from . import billing
    billing.after_workspace_created(db, workspace, user)
    return workspace


def update_workspace(db: Session, ctx: WorkspaceContext, actor: User, name: str | None,
                     timezone_name: str | None = None) -> Workspace:
    require(ctx, "workspace.update")
    if name is not None:
        ctx.workspace.name = name
    if timezone_name is not None:
        ctx.workspace.timezone = timezone_name
    audit(db, actor, "workspace.updated", "workspace", ctx.workspace.id, ctx.workspace.id,
          timezone=ctx.workspace.timezone)
    return ctx.workspace


def list_members(db: Session, ctx: WorkspaceContext, role: str | None) -> list[WorkspaceMember]:
    require(ctx, "members.view")
    query = (
        select(WorkspaceMember)
        .where(WorkspaceMember.workspace_id == ctx.workspace.id,
               WorkspaceMember.status == "active")
        .order_by(WorkspaceMember.created_at)
    )
    if role:
        query = query.where(WorkspaceMember.role == role)
    members = list(db.scalars(query))
    if ctx.can("clients.view_all"):
        return members
    # Trainers see staff plus only their own assigned clients.
    mine = ctx.member("trainer")
    assigned = set(db.scalars(select(TrainerClientAssignment.client_member_id).where(
        TrainerClientAssignment.trainer_member_id == (mine.id if mine else ""),
        TrainerClientAssignment.ended_at.is_(None),
    )))
    return [m for m in members if m.role != "client" or m.id in assigned]


def end_assignments_for(db: Session, member: WorkspaceMember) -> None:
    column = (TrainerClientAssignment.trainer_member_id if member.role == "trainer"
              else TrainerClientAssignment.client_member_id)
    for assignment in db.scalars(select(TrainerClientAssignment).where(
        column == member.id, TrainerClientAssignment.ended_at.is_(None)
    )):
        assignment.ended_at = utcnow()


def remove_member(db: Session, ctx: WorkspaceContext, actor: User, member_id: str) -> None:
    require(ctx, "members.remove")
    member = db.get(WorkspaceMember, member_id)
    if member is None or member.workspace_id != ctx.workspace.id or member.status != "active":
        raise errors.not_found("Member not found.")
    if member.role == "owner":
        raise errors.forbidden("The workspace owner cannot be removed.")
    if member.role == "manager" and "owner" not in ctx.roles:
        raise errors.forbidden("Only the owner can remove a manager.")
    if member.user_id == actor.id and member.role == "trainer" and ctx.workspace.type == "solo":
        raise errors.forbidden("You cannot remove yourself from your own workspace.")
    member.status = "removed"
    member.removed_at = utcnow()
    end_assignments_for(db, member)
    cancel_open_requests_for(db, member)
    revoke_invitations_from(db, ctx.workspace.id, member)
    if member.role == "client":
        close_client_links(db, member)
        from .progress import purge_photos
        purge_photos(db, actor, member, reason="client removed from workspace")
    if member.role in ("client", "trainer"):
        from .scheduling import cancel_future_for
        cancel_future_for(db, actor, member, reason=f"{member.role.title()} removed from workspace.")
    audit(db, actor, "member.removed", "workspace_member", member.id, ctx.workspace.id,
          role=member.role)


def close_client_links(db: Session, member: WorkspaceMember) -> None:
    """A client who leaves or is removed must not be pulled back in by an
    earlier request or invitation that is still open."""
    end_assignments_for(db, member)
    now = utcnow()
    for request in db.scalars(select(ConnectionRequest).where(
        ConnectionRequest.workspace_id == member.workspace_id,
        ConnectionRequest.client_user_id == member.user_id,
        ConnectionRequest.status == "pending",
    )):
        request.status = "cancelled"
        request.decided_at = now
    for invitation in db.scalars(select(Invitation).where(
        Invitation.workspace_id == member.workspace_id,
        Invitation.email == member.user.email,
        Invitation.role == "client",
        Invitation.status == "pending",
    )):
        invitation.status = "revoked"
        invitation.responded_at = now


def revoke_invitations_from(db: Session, workspace_id: str, member: WorkspaceMember) -> None:
    """Invitations a removed staff member sent, or that would assign clients to
    a removed trainer, must not let anyone join afterwards."""
    if member.role not in ("manager", "trainer"):
        return
    still_staff = db.scalar(select(WorkspaceMember.id).where(
        WorkspaceMember.workspace_id == workspace_id,
        WorkspaceMember.user_id == member.user_id,
        WorkspaceMember.role.in_(("owner", "manager", "trainer")),
        WorkspaceMember.status == "active",
    ))
    conditions = [Invitation.trainer_member_id == member.id]
    if not still_staff:
        conditions.append(Invitation.invited_by_user_id == member.user_id)
    for invitation in db.scalars(select(Invitation).where(
        Invitation.workspace_id == workspace_id,
        Invitation.status == "pending",
        or_(*conditions),
    )):
        invitation.status = "revoked"
        invitation.responded_at = utcnow()


def cancel_open_requests_for(db: Session, member: WorkspaceMember) -> None:
    """A removed trainer can no longer approve; close their pending requests."""
    if member.role != "trainer":
        return
    for request in db.scalars(select(ConnectionRequest).where(
        ConnectionRequest.trainer_member_id == member.id,
        ConnectionRequest.status == "pending",
    )):
        request.status = "cancelled"
        request.decided_at = utcnow()


# ------------------------------------------------------------- invitations


def _user_by_email(db: Session, email: str) -> User | None:
    return db.scalar(select(User).where(User.email == email))


def create_invitation(db: Session, ctx: WorkspaceContext, actor: User, email: str,
                      role: str, trainer_member_id: str | None) -> Invitation:
    require(ctx, f"invite.{role}")
    if email == actor.email:
        raise errors.invalid("self_invite", "You cannot invite yourself.")

    trainer = None
    if role == "client":
        if trainer_member_id is None:
            # A trainer inviting a client assigns them to themselves (always the
            # case in a solo workspace). Gym owners and managers may leave the
            # client unassigned and assign a trainer later.
            if ctx.workspace.type == "solo" or not ctx.can("clients.assign"):
                trainer = ctx.member("trainer")
        else:
            trainer = db.get(WorkspaceMember, trainer_member_id)
            if (trainer is None or trainer.workspace_id != ctx.workspace.id
                    or trainer.role != "trainer" or trainer.status != "active"):
                raise errors.invalid("trainer_not_found", "That trainer is not in this workspace.")
            if not ctx.can("clients.assign") and trainer.user_id != actor.id:
                raise errors.forbidden("You can only invite clients for yourself.")
    elif trainer_member_id is not None:
        raise errors.invalid("trainer_not_allowed", "Only client invitations name a trainer.")

    if role in ("client", "trainer"):
        # Pending invitations count too, so a plan cannot be over-invited.
        from . import billing
        billing.check_limit(db, ctx.workspace, "max_clients" if role == "client" else "max_trainers",
                            include_pending=True, for_owner="owner" in ctx.roles)

    existing_user = _user_by_email(db, email)
    if existing_user is not None:
        already = db.scalar(select(WorkspaceMember.id).where(
            WorkspaceMember.workspace_id == ctx.workspace.id,
            WorkspaceMember.user_id == existing_user.id,
            WorkspaceMember.role == role,
            WorkspaceMember.status == "active",
        ))
        if already:
            raise errors.conflict("already_member", f"This person is already a {role} here.")

    duplicate = db.scalar(select(Invitation).where(
        Invitation.workspace_id == ctx.workspace.id,
        Invitation.email == email,
        Invitation.role == role,
        Invitation.status == "pending",
    ))
    if duplicate is not None and as_utc(duplicate.expires_at) > utcnow():
        raise errors.conflict("already_invited", "An invitation is already pending for this email.")
    if duplicate is not None:
        duplicate.status = "revoked"  # expired; replace it

    invitation = Invitation(
        workspace_id=ctx.workspace.id, email=email, role=role,
        trainer_member_id=trainer.id if trainer else None,
        invited_by_user_id=actor.id, expires_at=utcnow() + INVITATION_TTL,
    )
    db.add(invitation)
    db.flush()
    audit(db, actor, "invitation.created", "invitation", invitation.id, ctx.workspace.id,
          role=role)
    return invitation


def list_workspace_invitations(db: Session, ctx: WorkspaceContext) -> list[Invitation]:
    query = select(Invitation).where(
        Invitation.workspace_id == ctx.workspace.id, Invitation.status == "pending"
    ).order_by(Invitation.created_at.desc())
    if ctx.can("invitations.view_all"):
        return list(db.scalars(query))
    if ctx.can("invite.client"):
        return list(db.scalars(query.where(Invitation.invited_by_user_id == ctx.user_id)))
    raise errors.forbidden()


def revoke_invitation(db: Session, ctx: WorkspaceContext, actor: User, invitation_id: str) -> None:
    invitation = db.get(Invitation, invitation_id)
    if (invitation is None or invitation.workspace_id != ctx.workspace.id
            or invitation.status != "pending"):
        raise errors.not_found("Invitation not found.")
    if not ctx.can("invitations.view_all") and invitation.invited_by_user_id != actor.id:
        raise errors.forbidden()
    invitation.status = "revoked"
    invitation.responded_at = utcnow()
    audit(db, actor, "invitation.revoked", "invitation", invitation.id, ctx.workspace.id)


def _own_pending_invitation(db: Session, user: User, invitation_id: str) -> Invitation:
    invitation = db.get(Invitation, invitation_id)
    if invitation is None or invitation.email != user.email:
        raise errors.not_found("Invitation not found.")
    if invitation.status != "pending" or as_utc(invitation.expires_at) <= utcnow():
        raise errors.conflict("invitation_closed", "This invitation is no longer valid.")
    if invitation.workspace.status != "active":
        raise errors.conflict("workspace_unavailable", "This workspace is not accepting members.")
    return invitation


def assign_client(db: Session, workspace: Workspace, actor: User,
                  trainer: WorkspaceMember, client: WorkspaceMember) -> TrainerClientAssignment:
    for current in db.scalars(select(TrainerClientAssignment).where(
        TrainerClientAssignment.client_member_id == client.id,
        TrainerClientAssignment.ended_at.is_(None),
    )):
        if current.trainer_member_id == trainer.id:
            return current
        current.ended_at = utcnow()
    db.flush()
    assignment = TrainerClientAssignment(
        workspace_id=workspace.id, trainer_member_id=trainer.id,
        client_member_id=client.id, assigned_by_user_id=actor.id,
    )
    db.add(assignment)
    db.flush()
    audit(db, actor, "client.assigned", "trainer_client_assignment", assignment.id,
          workspace.id, trainer_member_id=trainer.id, client_member_id=client.id)
    return assignment


def accept_invitation(db: Session, user: User, invitation_id: str) -> WorkspaceMember:
    invitation = _own_pending_invitation(db, user, invitation_id)
    workspace = invitation.workspace
    if invitation.role in ("client", "trainer"):
        already = db.scalar(select(WorkspaceMember.id).where(
            WorkspaceMember.workspace_id == workspace.id, WorkspaceMember.user_id == user.id,
            WorkspaceMember.role == invitation.role, WorkspaceMember.status == "active"))
        if not already:
            from . import billing
            billing.check_limit(db, workspace, "max_clients" if invitation.role == "client"
                                else "max_trainers", for_owner=False)
    member = add_member(db, workspace, user, invitation.role)
    if invitation.role == "client" and invitation.trainer_member_id:
        trainer = db.get(WorkspaceMember, invitation.trainer_member_id)
        if trainer is not None and trainer.status == "active":
            assign_client(db, workspace, user, trainer, member)
    if user.account_type is None:
        user.account_type = "client" if invitation.role == "client" else "gym_staff"
    invitation.status = "accepted"
    invitation.responded_at = utcnow()
    audit(db, user, "invitation.accepted", "invitation", invitation.id, workspace.id,
          role=invitation.role)
    return member


def decline_invitation(db: Session, user: User, invitation_id: str) -> None:
    invitation = _own_pending_invitation(db, user, invitation_id)
    invitation.status = "declined"
    invitation.responded_at = utcnow()
    audit(db, user, "invitation.declined", "invitation", invitation.id, invitation.workspace_id)


# ------------------------------------------ Task 3: trainer-client links

MAX_PENDING_REQUESTS = 5


def _active_client_member(db: Session, workspace_id: str, user_id: str) -> WorkspaceMember | None:
    return db.scalar(select(WorkspaceMember).where(
        WorkspaceMember.workspace_id == workspace_id,
        WorkspaceMember.user_id == user_id,
        WorkspaceMember.role == "client",
        WorkspaceMember.status == "active",
    ))


def current_trainer_of(db: Session, client_member_id: str) -> TrainerClientAssignment | None:
    return db.scalar(select(TrainerClientAssignment).where(
        TrainerClientAssignment.client_member_id == client_member_id,
        TrainerClientAssignment.ended_at.is_(None),
    ))


def request_connection(db: Session, user: User, code: str, message: str) -> ConnectionRequest:
    trainer = db.scalar(
        select(WorkspaceMember).join(Workspace).where(
            WorkspaceMember.trainer_code == code,
            WorkspaceMember.role == "trainer",
            WorkspaceMember.status == "active",
            Workspace.status == "active",
        )
    )
    if trainer is None:
        raise errors.not_found("No trainer was found with that code. Check it and try again.")
    if trainer.user_id == user.id:
        raise errors.invalid("self_request", "That is your own trainer code.")

    client = _active_client_member(db, trainer.workspace_id, user.id)
    if client is not None:
        current = current_trainer_of(db, client.id)
        if current is not None and current.trainer_member_id == trainer.id:
            raise errors.conflict("already_connected", "You are already connected to this trainer.")

    pending = list(db.scalars(select(ConnectionRequest).where(
        ConnectionRequest.client_user_id == user.id, ConnectionRequest.status == "pending"
    )))
    if any(r.trainer_member_id == trainer.id for r in pending):
        raise errors.conflict("already_requested", "Your request to this trainer is still pending.")
    if len(pending) >= MAX_PENDING_REQUESTS:
        raise errors.conflict(
            "too_many_requests",
            "You have too many pending requests. Cancel one or wait for a reply.",
        )

    request = ConnectionRequest(
        workspace_id=trainer.workspace_id, trainer_member_id=trainer.id,
        client_user_id=user.id, message=message,
    )
    db.add(request)
    if user.account_type is None:
        user.account_type = "client"
    db.flush()
    audit(db, user, "connection.requested", "connection_request", request.id,
          trainer.workspace_id)
    return request


def my_requests(db: Session, user: User) -> list[ConnectionRequest]:
    return list(db.scalars(
        select(ConnectionRequest)
        .where(ConnectionRequest.client_user_id == user.id)
        .order_by(ConnectionRequest.created_at.desc())
        .limit(50)
    ))


def cancel_my_request(db: Session, user: User, request_id: str) -> None:
    request = db.get(ConnectionRequest, request_id)
    if request is None or request.client_user_id != user.id:
        raise errors.not_found("Request not found.")
    if request.status != "pending":
        raise errors.conflict("request_closed", "This request has already been answered.")
    request.status = "cancelled"
    request.decided_at = utcnow()
    audit(db, user, "connection.cancelled", "connection_request", request.id,
          request.workspace_id)


def workspace_requests(db: Session, ctx: WorkspaceContext, status: str | None) -> list[ConnectionRequest]:
    query = (select(ConnectionRequest)
             .where(ConnectionRequest.workspace_id == ctx.workspace.id)
             .order_by(ConnectionRequest.created_at.desc()))
    if status:
        query = query.where(ConnectionRequest.status == status)
    if ctx.can("requests.decide_any"):
        return list(db.scalars(query))
    trainer = ctx.member("trainer")
    if trainer is None:
        raise errors.forbidden()
    return list(db.scalars(query.where(ConnectionRequest.trainer_member_id == trainer.id)))


def decide_request(db: Session, ctx: WorkspaceContext, actor: User, request_id: str,
                   approve: bool) -> ConnectionRequest:
    request = db.get(ConnectionRequest, request_id)
    if request is None or request.workspace_id != ctx.workspace.id:
        raise errors.not_found("Request not found.")
    mine = ctx.member("trainer")
    is_target = mine is not None and mine.id == request.trainer_member_id
    if not is_target and not ctx.can("requests.decide_any"):
        raise errors.forbidden("Only the requested trainer or a gym manager can answer this.")
    if request.status != "pending":
        raise errors.conflict("request_closed", "This request has already been answered.")

    if approve:
        trainer = request.trainer
        if trainer.status != "active":
            raise errors.conflict("trainer_unavailable", "This trainer is no longer active here.")
        client_user = request.client
        existing = _active_client_member(db, ctx.workspace.id, client_user.id)
        if existing is not None:
            current = current_trainer_of(db, existing.id)
            if (current is not None and current.trainer_member_id != trainer.id
                    and not ctx.can("requests.decide_any")):
                raise errors.conflict(
                    "client_has_trainer",
                    "This client already trains with another trainer here. "
                    "A gym manager can reassign them.",
                )
        if existing is None:
            from . import billing
            billing.check_limit(db, ctx.workspace, "max_clients", for_owner="owner" in ctx.roles)
        client = add_member(db, ctx.workspace, client_user, "client")
        assign_client(db, ctx.workspace, actor, trainer, client)

    request.status = "approved" if approve else "declined"
    request.decided_at = utcnow()
    request.decided_by_user_id = actor.id
    audit(db, actor, f"connection.{request.status}", "connection_request", request.id,
          ctx.workspace.id)
    return request


def list_clients(db: Session, ctx: WorkspaceContext) -> list[tuple[WorkspaceMember, TrainerClientAssignment | None]]:
    clients = list(db.scalars(
        select(WorkspaceMember)
        .where(WorkspaceMember.workspace_id == ctx.workspace.id,
               WorkspaceMember.role == "client",
               WorkspaceMember.status == "active")
        .order_by(WorkspaceMember.created_at)
    ))
    pairs = [(c, current_trainer_of(db, c.id)) for c in clients]
    if ctx.can("clients.view_all"):
        return pairs
    trainer = ctx.member("trainer")
    if trainer is None:
        raise errors.forbidden()
    return [(c, a) for c, a in pairs if a is not None and a.trainer_member_id == trainer.id]


def set_client_trainer(db: Session, ctx: WorkspaceContext, actor: User, client_member_id: str,
                       trainer_member_id: str | None) -> WorkspaceMember:
    require(ctx, "clients.assign")
    client = db.get(WorkspaceMember, client_member_id)
    if (client is None or client.workspace_id != ctx.workspace.id
            or client.role != "client" or client.status != "active"):
        raise errors.not_found("Client not found.")
    if trainer_member_id is None:
        current = current_trainer_of(db, client.id)
        if current is not None:
            current.ended_at = utcnow()
            from .scheduling import cancel_open_requests_with
            cancel_open_requests_with(db, actor, client, current.trainer_member_id,
                                      "Client no longer assigned to this trainer.")
            audit(db, actor, "client.unassigned", "trainer_client_assignment", current.id,
                  ctx.workspace.id)
        return client
    trainer = db.get(WorkspaceMember, trainer_member_id)
    if (trainer is None or trainer.workspace_id != ctx.workspace.id
            or trainer.role != "trainer" or trainer.status != "active"):
        raise errors.invalid("trainer_not_found", "That trainer is not in this workspace.")
    previous = current_trainer_of(db, client.id)
    if previous is not None and previous.trainer_member_id != trainer.id:
        from .scheduling import cancel_open_requests_with
        cancel_open_requests_with(db, actor, client, previous.trainer_member_id,
                                  "Client reassigned to another trainer.")
    assign_client(db, ctx.workspace, actor, trainer, client)
    return client


def my_coaching(db: Session, user: User) -> list[tuple[WorkspaceMember, TrainerClientAssignment | None]]:
    clients = [m for m in active_memberships(db, user) if m.role == "client"]
    return [(c, current_trainer_of(db, c.id)) for c in clients]


# ------------------------------------------------- Task 4: dashboards

ACTIVITY_TEXT = {
    "workspace.created": "{actor} created the workspace",
    "invitation.created": "{actor} sent a {role} invitation",
    "invitation.accepted": "{actor} joined as {role}",
    "invitation.declined": "{actor} declined an invitation",
    "connection.requested": "{actor} asked to train with {trainer}",
    "connection.approved": "{actor} approved a client request",
    "connection.declined": "{actor} declined a client request",
    "client.assigned": "{actor} assigned a client to {trainer}",
    "client.unassigned": "{actor} unassigned a client",
    "member.removed": "{actor} removed a {role}",
    "client.left": "{actor} left",
    "client.released": "{actor} released a client",
}


def _activity(db: Session, workspace_id: str, limit: int = 8) -> list[tuple[str, datetime]]:
    entries = db.scalars(
        select(AuditLog).where(AuditLog.workspace_id == workspace_id,
                               AuditLog.action.in_(ACTIVITY_TEXT))
        .order_by(AuditLog.created_at.desc()).limit(limit)
    )
    result = []
    for entry in entries:
        actor = db.get(User, entry.actor_user_id)
        trainer_name = "a trainer"
        trainer_id = entry.details.get("trainer_member_id")
        if trainer_id is None and entry.entity == "connection_request":
            request = db.get(ConnectionRequest, entry.entity_id)
            trainer_id = request.trainer_member_id if request else None
        if trainer_id:
            trainer = db.get(WorkspaceMember, trainer_id)
            trainer_name = trainer.user.display_name if trainer else trainer_name
        text_ = ACTIVITY_TEXT[entry.action].format(
            actor=actor.display_name if actor else "Someone",
            role=entry.details.get("role", "member"),
            trainer=trainer_name,
        )
        result.append((text_, entry.created_at))
    return result


def dashboard(db: Session, ctx: WorkspaceContext) -> dict:
    """Role-specific overview computed from live workspace data."""
    workspace = ctx.workspace
    since = utcnow() - timedelta(days=30)
    members = list(db.scalars(select(WorkspaceMember).where(
        WorkspaceMember.workspace_id == workspace.id, WorkspaceMember.status == "active")))
    assignments = list(db.scalars(select(TrainerClientAssignment).where(
        TrainerClientAssignment.workspace_id == workspace.id,
        TrainerClientAssignment.ended_at.is_(None))))
    pending = list(db.scalars(select(ConnectionRequest).where(
        ConnectionRequest.workspace_id == workspace.id, ConnectionRequest.status == "pending")))
    invitations = [i for i in db.scalars(select(Invitation).where(
        Invitation.workspace_id == workspace.id, Invitation.status == "pending"))
        if as_utc(i.expires_at) > utcnow()]
    clients = [m for m in members if m.role == "client"]
    assigned_ids = {a.client_member_id for a in assignments}
    base = {"workspace_name": workspace.name, "workspace_type": workspace.type}
    from ..models import Appointment
    now = utcnow()
    bookings = list(db.scalars(select(Appointment).where(
        Appointment.workspace_id == workspace.id,
        Appointment.status.in_(("pending", "confirmed")),
        Appointment.ends_at > now)))

    def booking_counts(trainer_id: str | None) -> dict:
        from .scheduling import conflict_of
        from ..models import TrainingSession
        from .training import appointments_to_record
        records = list(db.scalars(select(TrainingSession).where(
            TrainingSession.workspace_id == workspace.id,
            *([TrainingSession.trainer_member_id == trainer_id] if trainer_id else []))))
        month_ago = now - timedelta(days=30)
        mine = [b for b in bookings if trainer_id is None or b.trainer_member_id == trainer_id]
        week = now + timedelta(days=7)
        cache: dict = {}
        return {
            "sessions_completed_30d": sum(1 for r in records if r.status == "completed"
                                          and as_utc(r.starts_at) >= month_ago),
            "draft_sessions": sum(1 for r in records if r.status in ("scheduled", "in_progress")),
            "sessions_to_record": len(appointments_to_record(db, ctx)) if trainer_id else 0,
            "conflicts": sum(1 for b in mine if conflict_of(db, b, cache)),
            "upcoming_sessions_7d": sum(1 for b in mine if b.status == "confirmed"
                                        and as_utc(b.starts_at) < week),
            "pending_bookings": sum(1 for b in mine if b.status == "pending"
                                    or b.change_request is not None),
        }

    if ctx.can("dashboard.business") and workspace.type == "gym":
        trainers = [m for m in members if m.role == "trainer"]
        return {
            **base,
            "view": "business",
            "trainers": len(trainers),
            "managers": sum(1 for m in members if m.role == "manager"),
            "clients": len(clients),
            "unassigned_clients": sum(1 for c in clients if c.id not in assigned_ids),
            "pending_requests": len(pending),
            "pending_invitations": len(invitations),
            "new_clients_30d": sum(1 for c in clients if as_utc(c.created_at) >= since),
            "trainer_load": sorted((
                {
                    "member_id": t.id,
                    "name": t.user.display_name,
                    "clients": sum(1 for a in assignments if a.trainer_member_id == t.id),
                    "pending_requests": sum(1 for r in pending if r.trainer_member_id == t.id),
                } for t in trainers), key=lambda row: (-row["clients"], row["name"])),
            "activity": [{"text": t, "at": at} for t, at in _activity(db, workspace.id)],
            **booking_counts(None),
        }

    trainer = ctx.member("trainer")
    if trainer is None:
        raise errors.forbidden()
    mine = sorted((a for a in assignments if a.trainer_member_id == trainer.id),
                  key=lambda a: as_utc(a.started_at), reverse=True)
    return {
        **base,
        "view": "trainer",
        "clients": len(mine),
        "pending_requests": sum(1 for r in pending if r.trainer_member_id == trainer.id),
        "pending_invitations": sum(1 for i in invitations if i.invited_by_user_id == ctx.user_id),
        "new_clients_30d": sum(1 for a in mine if as_utc(a.started_at) >= since),
        "trainer_code": trainer.trainer_code,
        "recent_clients": [
            {"member_id": a.client_member_id, "name": a.client.user.display_name,
             "since": a.started_at}
            for a in mine[:5]
        ],
        **booking_counts(trainer.id),
    }


# ------------------------------------------------ disconnecting clients


def leave_workspace(db: Session, user: User, workspace_id: str) -> None:
    """A client leaves a trainer's or gym's workspace on their own."""
    member = _active_client_member(db, workspace_id, user.id)
    if member is None:
        raise errors.not_found("You are not a client of this workspace.")
    member.status = "removed"
    member.removed_at = utcnow()
    close_client_links(db, member)
    from .scheduling import cancel_future_for
    cancel_future_for(db, user, member, reason="Client left the workspace.")
    from .progress import purge_photos
    purge_photos(db, user, member, reason="client left the workspace")
    audit(db, user, "client.left", "workspace_member", member.id, workspace_id)


def release_client(db: Session, ctx: WorkspaceContext, actor: User,
                   client_member_id: str) -> WorkspaceMember:
    """A gym trainer stops coaching a client; the client stays in the gym
    without a trainer so an owner or manager can reassign them."""
    if ctx.workspace.type != "gym":
        raise errors.forbidden("In your own workspace, remove the client instead.")
    require(ctx, "clients.release")
    trainer = ctx.member("trainer")
    client = db.get(WorkspaceMember, client_member_id)
    current = current_trainer_of(db, client_member_id) if client else None
    if (client is None or client.workspace_id != ctx.workspace.id or client.role != "client"
            or client.status != "active" or current is None
            or current.trainer_member_id != trainer.id):
        raise errors.not_found("Client not found.")
    current.ended_at = utcnow()
    from .scheduling import cancel_future_for
    cancel_future_for(db, actor, client, trainer_member_id=trainer.id,
                      reason="Trainer released the client.")
    audit(db, actor, "client.released", "trainer_client_assignment", current.id,
          ctx.workspace.id, trainer_member_id=trainer.id)
    return client
