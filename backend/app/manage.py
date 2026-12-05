"""Small operator commands.

    python -m app.manage grant-platform-admin someone@example.com
    python -m app.manage revoke-platform-admin someone@example.com
    python -m app.manage run-billing-cycle

The person must have signed in to the app at least once.
"""

import sys

from sqlalchemy import select

from .config import get_settings
from .db import _session_factory, run_migrations
from .models import User


def main(argv: list[str]) -> int:
    if not argv or argv[0] not in ("grant-platform-admin", "revoke-platform-admin", "run-billing-cycle"):
        print(__doc__)
        return 2
    run_migrations(get_settings().resolved_database_url)
    session = _session_factory()()
    try:
        if argv[0] == "run-billing-cycle":
            from .platform.billing import run_billing_cycle
            print(run_billing_cycle(session))
        else:
            if len(argv) != 2:
                print("Give the person's e-mail address.")
                return 2
            user = session.scalar(select(User).where(User.email == argv[1].strip().lower()))
            if user is None:
                print("No user with that e-mail. They must sign in to the app first.")
                return 1
            user.is_platform_admin = argv[0] == "grant-platform-admin"
            print(f"{user.email}: platform admin = {user.is_platform_admin}")
        session.commit()
        return 0
    finally:
        session.close()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
