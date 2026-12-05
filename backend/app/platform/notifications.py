"""In-app notifications. Each booking change tells the people involved
(never the person who made the change). The records are the source for any
later email, WhatsApp or push delivery."""

from datetime import datetime

from sqlalchemy import func, select, update
from sqlalchemy.orm import Session

from ..models import Appointment, Notification, User, utcnow
from . import errors


def when(appointment: Appointment, start: datetime | None = None) -> str:
    """'Sat 6 Dec, 10:00' in the workspace's time zone."""
    from .scheduling import local_naive
    local = local_naive(start or appointment.starts_at, appointment.workspace)
    return f"{local:%a} {local.day} {local:%b}, {local:%H:%M}"


def notify(db: Session, user_id: str, kind: str, title: str, body: str,
           workspace_id: str | None = None, appointment_id: str | None = None) -> None:
    db.add(Notification(user_id=user_id, kind=kind, title=title[:120], body=body,
                        workspace_id=workspace_id, appointment_id=appointment_id))


def notify_appointment(db: Session, actor: User, appointment: Appointment, kind: str, *,
                       to_client: tuple[str, str] | None = None,
                       to_trainer: tuple[str, str] | None = None) -> None:
    """Tell the client and/or trainer about a change, skipping whoever made it
    (a gym manager acting on a trainer's booking informs the trainer too)."""
    for member, message in ((appointment.client, to_client), (appointment.trainer, to_trainer)):
        if message is None or member.user_id == actor.id:
            continue
        notify(db, member.user_id, kind, message[0], message[1],
               appointment.workspace_id, appointment.id)


def reason_suffix(reason: str) -> str:
    return f" Reason: {reason}" if reason else ""


# ------------------------------------------------------------- reading


def list_for(db: Session, user: User, unread_only: bool, limit: int) -> list[Notification]:
    query = select(Notification).where(Notification.user_id == user.id)
    if unread_only:
        query = query.where(Notification.read_at.is_(None))
    return list(db.scalars(query.order_by(Notification.created_at.desc()).limit(limit)))


def unread_count(db: Session, user: User) -> int:
    return db.scalar(select(func.count()).select_from(Notification).where(
        Notification.user_id == user.id, Notification.read_at.is_(None))) or 0


def mark_read(db: Session, user: User, notification_id: str) -> Notification:
    notification = db.get(Notification, notification_id)
    if notification is None or notification.user_id != user.id:
        raise errors.not_found("Notification not found.")
    if notification.read_at is None:
        notification.read_at = utcnow()
    return notification


def mark_all_read(db: Session, user: User) -> None:
    db.execute(update(Notification)
               .where(Notification.user_id == user.id, Notification.read_at.is_(None))
               .values(read_at=utcnow()))
