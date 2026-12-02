"""Request and response models for the platform API."""

from datetime import datetime
from typing import Literal

import re

from pydantic import BaseModel, ConfigDict, Field, field_validator

AccountType = Literal["personal_trainer", "gym_owner", "gym_staff", "client"]
WorkspaceType = Literal["solo", "gym"]
InviteRole = Literal["manager", "trainer", "client"]
HomeKind = Literal[
    "onboarding",
    "create_workspace",
    "awaiting_invite",
    "gym_admin",
    "solo_trainer",
    "gym_trainer",
    "client",
]


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid")


_EMAIL = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


def normalise_email(value: str) -> str:
    value = value.strip().lower()
    if len(value) > 320 or not _EMAIL.match(value):
        raise ValueError("must be a valid email address")
    return value


def _clean_name(value: str) -> str:
    value = " ".join(value.split())
    if not value:
        raise ValueError("must not be empty")
    return value


# ---------------------------------------------------------------- requests


class AccountTypeUpdate(Strict):
    account_type: AccountType
    display_name: str | None = Field(default=None, max_length=120)

    @field_validator("display_name")
    @classmethod
    def _name(cls, value: str | None) -> str | None:
        return None if value is None else _clean_name(value)


class ProfileUpdate(Strict):
    display_name: str = Field(min_length=1, max_length=120)

    _clean = field_validator("display_name")(classmethod(lambda cls, v: _clean_name(v)))


class WorkspaceCreate(Strict):
    type: WorkspaceType
    name: str = Field(min_length=2, max_length=120)

    _clean = field_validator("name")(classmethod(lambda cls, v: _clean_name(v)))


class WorkspaceUpdate(Strict):
    name: str = Field(min_length=2, max_length=120)

    _clean = field_validator("name")(classmethod(lambda cls, v: _clean_name(v)))


class InvitationCreate(Strict):
    email: str
    role: InviteRole
    # Client invitations: which trainer the client is assigned to on accept.
    # Trainers inviting their own clients may omit it.
    trainer_member_id: str | None = None

    _email = field_validator("email")(classmethod(lambda cls, v: normalise_email(v)))


class ConnectionRequestCreate(Strict):
    trainer_code: str = Field(min_length=4, max_length=20)
    message: str = Field(default="", max_length=500)

    @field_validator("trainer_code")
    @classmethod
    def _code(cls, value: str) -> str:
        cleaned = "".join(ch for ch in value.upper() if ch.isalnum())
        if len(cleaned) != 8:
            raise ValueError("must be the 8-character code from your trainer")
        return cleaned

    _msg = field_validator("message")(classmethod(lambda cls, v: v.strip()))


class AssignmentUpdate(Strict):
    # None unassigns the client.
    trainer_member_id: str | None


# --------------------------------------------------------------- responses


class UserOut(BaseModel):
    id: str
    email: str
    display_name: str
    account_type: AccountType | None


class MembershipOut(BaseModel):
    member_id: str
    workspace_id: str
    workspace_name: str
    workspace_type: WorkspaceType
    role: str
    trainer_code: str | None = None


class HomeOut(BaseModel):
    kind: HomeKind
    workspace_id: str | None = None


class MeOut(BaseModel):
    user: UserOut
    memberships: list[MembershipOut]
    pending_invitations: int
    home: HomeOut


class WorkspaceOut(BaseModel):
    id: str
    type: WorkspaceType
    name: str
    timezone: str
    status: str
    my_roles: list[str]


class MemberOut(BaseModel):
    member_id: str
    user_id: str
    display_name: str
    email: str
    role: str
    trainer_code: str | None = None
    joined_at: datetime


class InvitationOut(BaseModel):
    id: str
    workspace_id: str
    workspace_name: str
    workspace_type: WorkspaceType
    email: str
    role: str
    trainer_member_id: str | None
    trainer_name: str | None
    invited_by_name: str
    status: str
    expires_at: datetime
    created_at: datetime


class ConnectionRequestOut(BaseModel):
    id: str
    workspace_id: str
    workspace_name: str
    trainer_member_id: str
    trainer_name: str
    client_user_id: str
    client_name: str
    client_email: str
    message: str
    status: str
    created_at: datetime
    decided_at: datetime | None


class ClientOut(BaseModel):
    member_id: str
    user_id: str
    display_name: str
    email: str
    trainer_member_id: str | None
    trainer_name: str | None
    joined_at: datetime


class CoachingOut(BaseModel):
    workspace_id: str
    workspace_name: str
    workspace_type: WorkspaceType
    client_member_id: str
    trainer_member_id: str | None
    trainer_name: str | None
    trainer_email: str | None
    since: datetime


# ------------------------------------------------- Task 4: dashboards


class TrainerLoadOut(BaseModel):
    member_id: str
    name: str
    clients: int
    pending_requests: int


class ActivityOut(BaseModel):
    text: str
    at: datetime


class RecentClientOut(BaseModel):
    member_id: str
    name: str
    since: datetime


class DashboardOut(BaseModel):
    view: Literal["business", "trainer"]
    workspace_name: str
    workspace_type: WorkspaceType
    # Business view (gym owners and managers)
    trainers: int | None = None
    managers: int | None = None
    clients: int
    unassigned_clients: int | None = None
    pending_requests: int
    pending_invitations: int
    new_clients_30d: int
    trainer_load: list[TrainerLoadOut] = []
    activity: list[ActivityOut] = []
    # Trainer view (independent and gym trainers)
    trainer_code: str | None = None
    recent_clients: list[RecentClientOut] = []
