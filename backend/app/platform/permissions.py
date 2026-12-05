"""Role-based permissions for workspaces.

Handlers check named permissions, never role names, so the role matrix can
change in one place. Membership roles are per workspace; one user can hold
several (a solo trainer is both "owner" and "trainer" of their workspace).
"""

from dataclasses import dataclass, field

from ..models import Workspace, WorkspaceMember

PERMISSIONS: dict[str, frozenset[str]] = {
    "workspace.view": frozenset({"owner", "manager", "trainer", "client"}),
    "workspace.update": frozenset({"owner"}),
    "members.view": frozenset({"owner", "manager", "trainer"}),
    "members.remove": frozenset({"owner", "manager"}),
    "invite.manager": frozenset({"owner"}),
    "invite.trainer": frozenset({"owner", "manager"}),
    "invite.client": frozenset({"owner", "manager", "trainer"}),
    "invitations.view_all": frozenset({"owner", "manager"}),
    "clients.view_all": frozenset({"owner", "manager"}),
    "clients.assign": frozenset({"owner", "manager"}),
    # A gym trainer hands a client back to the gym (owners/managers reassign).
    "clients.release": frozenset({"trainer"}),
    "requests.decide_any": frozenset({"owner", "manager"}),
    "dashboard.business": frozenset({"owner", "manager"}),
    # View and manage every trainer's availability and appointments (gyms).
    "schedule.manage_all": frozenset({"owner", "manager"}),
    # The owner's subscription and invoices. Managers only when the owner
    # turns on workspace.managers_see_billing (checked in billing_routes).
    "billing.view": frozenset({"owner", "manager"}),
    "billing.manage": frozenset({"owner"}),
    # Plan features and limits without prices, so staff screens can adapt.
    "entitlements.view": frozenset({"owner", "manager", "trainer"}),
}

# Permissions that only make sense in a gym workspace (a solo workspace has
# exactly one trainer, so there is nobody to invite or assign clients to).
GYM_ONLY = frozenset({"invite.manager", "invite.trainer", "clients.assign", "clients.release"})


@dataclass
class WorkspaceContext:
    workspace: Workspace
    user_id: str
    memberships: list[WorkspaceMember] = field(default_factory=list)

    @property
    def roles(self) -> set[str]:
        return {m.role for m in self.memberships if m.status == "active"}

    def member(self, role: str) -> WorkspaceMember | None:
        for membership in self.memberships:
            if membership.role == role and membership.status == "active":
                return membership
        return None

    def can(self, permission: str) -> bool:
        allowed = PERMISSIONS.get(permission)
        if allowed is None:
            raise KeyError(f"Unknown permission: {permission}")
        if permission in GYM_ONLY and self.workspace.type != "gym":
            return False
        return bool(self.roles & allowed)
