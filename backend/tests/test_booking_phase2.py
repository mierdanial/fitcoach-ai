"""Booking phase 2: buffers, notifications, conflicts, availability overview,
workspace time zones and the full client-to-trainer workflow."""

from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo

import pytest

from conftest import accept, invite

KL = ZoneInfo("Asia/Kuala_Lumpur")
ALL_WEEK = [{"weekday": d, "start": "08:00", "end": "20:00"} for d in range(7)]


def day(offset=3):
    return datetime.now(KL).date() + timedelta(days=offset)


def next_weekday(weekday: int, after: int = 2) -> date:
    d = day(after)
    while d.weekday() != weekday:
        d += timedelta(days=1)
    return d


def at(d, hhmm, offset="+08:00"):
    return f"{d.isoformat()}T{hhmm}:00{offset}"


def hours(person, ws, tid, weekly=None, **extra):
    body = {"slot_minutes": 15, "durations": [60], "min_notice_minutes": 0, "max_days_ahead": 60,
            "weekly": ALL_WEEK if weekly is None else weekly, **extra}
    response = person.put(f"/workspaces/{ws}/trainers/{tid}/availability", body)
    assert response.status_code == 200, response.text
    return response.json()


def book(person, ws, tid, starts, **extra):
    return person.post(f"/workspaces/{ws}/appointments",
                       {"trainer_member_id": tid, "starts_at": starts, "duration_minutes": 60,
                        **extra})


def act(person, ws, aid, action, body=None):
    return person.post(f"/workspaces/{ws}/appointments/{aid}/{action}", body or {})


def inbox(person):
    return person.get("/me/notifications").json()


def unread(person):
    return person.get("/me/notifications/unread-count").json()["count"]


@pytest.fixture
def s(solo, actor):
    ws, tid = solo["ws"]["id"], solo["trainer_member"]["member_id"]
    hours(solo["trainer"], ws, tid)
    client = actor("p2client", "Dina Client")
    accept(client, invite(solo["trainer"], ws, client.email, "client")["id"])
    other = actor("p2other", "Omar Other")
    accept(other, invite(solo["trainer"], ws, other.email, "client")["id"])
    return {**solo, "ws_id": ws, "tid": tid, "client": client, "other": other}


@pytest.fixture
def g(gym, actor):
    ws = gym["ws"]["id"]
    ids = {k: gym[f"{k}_member"]["member_id"] for k in ("trainer_a", "trainer_b")}
    hours(gym["trainer_a"], ws, ids["trainer_a"])
    hours(gym["trainer_b"], ws, ids["trainer_b"])
    client = actor("p2gym", "Gina Client")
    accept(client, invite(gym["trainer_a"], ws, client.email, "client")["id"])
    return {**gym, "ws_id": ws, "ids": ids, "client": client}


# ------------------------------------------------------------- availability


def test_spec_example_week_produces_the_right_slots(s):
    weekly = [{"weekday": 0, "start": "09:00", "end": "12:00"},
              {"weekday": 0, "start": "14:00", "end": "18:00"},
              {"weekday": 1, "start": "10:00", "end": "17:00"}]
    hours(s["trainer"], s["ws_id"], s["tid"], weekly, slot_minutes=60)
    path = f"/workspaces/{s['ws_id']}/trainers/{s['tid']}/slots"

    def times(d):
        return [x["local_start"][11:16] for x in s["client"].get(
            path, params={"from": d.isoformat(), "to": d.isoformat(), "duration": 60}).json()]

    assert times(next_weekday(0)) == ["09:00", "10:00", "11:00", "14:00", "15:00", "16:00", "17:00"]
    assert times(next_weekday(1)) == ["10:00", "11:00", "12:00", "13:00", "14:00", "15:00", "16:00"]
    assert times(next_weekday(2)) == []  # Wednesday: unavailable
    assert book(s["client"], s["ws_id"], s["tid"], at(next_weekday(0), "12:30")).status_code == 409


def test_buffer_time_between_sessions(s):
    out = hours(s["trainer"], s["ws_id"], s["tid"], buffer_minutes=15)
    assert out["buffer_minutes"] == 15
    d = day()
    assert book(s["client"], s["ws_id"], s["tid"], at(d, "10:00")).status_code == 201
    response = book(s["other"], s["ws_id"], s["tid"], at(d, "11:00"))
    assert response.status_code == 409 and response.json()["detail"]["code"] == "buffer"
    response = book(s["other"], s["ws_id"], s["tid"], at(d, "09:00"))  # ends 10:00, no gap
    assert response.json()["detail"]["code"] == "buffer"
    assert book(s["other"], s["ws_id"], s["tid"], at(d, "11:15")).status_code == 201
    slots = s["client"].get(f"/workspaces/{s['ws_id']}/trainers/{s['tid']}/slots",
                            params={"from": d.isoformat(), "to": d.isoformat(),
                                    "duration": 60}).json()
    starts = {x["local_start"][11:16] for x in slots}
    assert "08:45" in starts            # ends 09:45: exactly 15 minutes before 10:00
    assert not {"09:00", "09:30", "11:00", "11:15", "12:15"} & starts
    assert "12:30" in starts            # 15 minutes after the 11:15-12:15 session


@pytest.mark.parametrize("buffer", [-5, 121])
def test_buffer_limits(s, buffer):
    body = {"slot_minutes": 30, "durations": [60], "min_notice_minutes": 0, "max_days_ahead": 60,
            "buffer_minutes": buffer, "weekly": ALL_WEEK}
    assert s["trainer"].put(f"/workspaces/{s['ws_id']}/trainers/{s['tid']}/availability",
                            body).status_code == 422


# ------------------------------------------------------------ notifications


def test_booking_request_and_approval_notify_the_other_person(s):
    a = book(s["client"], s["ws_id"], s["tid"], at(day(), "10:00"), note="Leg day").json()
    assert unread(s["client"]) == 0  # never notified about your own action
    [n] = inbox(s["trainer"])
    assert (n["kind"], n["title"], n["read"]) == ("booking_requested", "New booking request", False)
    assert "Dina Client requested" in n["body"] and "10:00" in n["body"]
    assert n["appointment_id"] == a["id"] and n["workspace_id"] == s["ws_id"]

    act(s["trainer"], s["ws_id"], a["id"], "approve")
    [n] = inbox(s["client"])
    assert n["title"] == "Session confirmed" and "Sam Solo" in n["body"]


@pytest.mark.parametrize("steps,expected", [
    (["reject"], ("client", "booking_declined", "Request declined")),
    (["approve", "cancel"], ("client", "booking_cancelled", "Session cancelled")),
    (["client_withdraw"], ("trainer", "booking_withdrawn", "Request withdrawn")),
    (["approve", "client_cancel"], ("trainer", "cancel_requested", "Cancellation requested")),
    (["approve", "client_cancel", "decline"], ("client", "change_declined", "Cancellation declined")),
    (["approve", "client_cancel", "accept"], ("client", "booking_cancelled", "Session cancelled")),
    (["approve", "move"], ("client", "booking_rescheduled", "Session moved")),
    (["approve", "client_move"], ("trainer", "reschedule_requested", "New time requested")),
    (["approve", "client_move", "accept"], ("client", "booking_rescheduled", "Session moved")),
    (["client_pending_move"], ("trainer", "time_changed", "Requested time changed")),
])
def test_each_change_notifies_the_right_person(s, steps, expected):
    ws = s["ws_id"]
    a = book(s["client"], ws, s["tid"], at(day(), "10:00")).json()
    for step in steps:
        if step == "reject":
            act(s["trainer"], ws, a["id"], "reject", {"reason": "Fully booked"})
        elif step == "approve":
            act(s["trainer"], ws, a["id"], "approve")
        elif step == "cancel":
            act(s["trainer"], ws, a["id"], "cancel", {"reason": "Ill"})
        elif step in ("client_withdraw", "client_cancel"):
            act(s["client"], ws, a["id"], "cancel", {"reason": "Busy"})
        elif step in ("decline", "accept"):
            act(s["trainer"], ws, a["id"], "respond", {"accept": step == "accept"})
        elif step == "move":
            act(s["trainer"], ws, a["id"], "reschedule",
                {"starts_at": at(day(), "15:00"), "duration_minutes": 60})
        elif step in ("client_move", "client_pending_move"):
            act(s["client"], ws, a["id"], "reschedule",
                {"starts_at": at(day(), "16:00"), "duration_minutes": 60})
    who, kind, title = expected
    latest = inbox(s[who])[0]
    assert (latest["kind"], latest["title"]) == (kind, title), inbox(s[who])
    other = "trainer" if who == "client" else "client"
    assert all(n["kind"] != kind or n["title"] != title for n in inbox(s[other])[:1])


def test_reason_is_included(s):
    a = book(s["client"], s["ws_id"], s["tid"], at(day(), "10:00")).json()
    act(s["trainer"], s["ws_id"], a["id"], "reject", {"reason": "On leave"})
    assert inbox(s["client"])[0]["body"].endswith("Reason: On leave")


def test_manager_actions_inform_both_client_and_trainer(g):
    a = book(g["client"], g["ws_id"], g["ids"]["trainer_a"], at(day(), "10:00")).json()
    act(g["manager"], g["ws_id"], a["id"], "approve")
    assert inbox(g["client"])[0]["title"] == "Session confirmed"
    trainer_titles = [n["title"] for n in inbox(g["trainer_a"])]
    assert trainer_titles[:2] == ["Booking confirmed", "New booking request"]
    assert "Mia Manager confirmed Gina Client" in inbox(g["trainer_a"])[0]["body"]
    assert inbox(g["trainer_b"]) == [] and inbox(g["manager"]) == []


def test_relationship_changes_notify_about_cancelled_sessions(g):
    a = book(g["client"], g["ws_id"], g["ids"]["trainer_a"], at(day(), "10:00")).json()
    act(g["trainer_a"], g["ws_id"], a["id"], "approve")
    g["client"].post(f"/me/workspaces/{g['ws_id']}/leave")
    latest = inbox(g["trainer_a"])[0]
    assert latest["title"] == "Session cancelled" and "Client left the workspace." in latest["body"]


def test_reading_notifications(s):
    a = book(s["client"], s["ws_id"], s["tid"], at(day(), "10:00")).json()
    book(s["other"], s["ws_id"], s["tid"], at(day(), "14:00"))
    assert unread(s["trainer"]) == 2
    first = inbox(s["trainer"])[0]
    out = s["trainer"].post(f"/me/notifications/{first['id']}/read").json()
    assert out["read"] is True and unread(s["trainer"]) == 1
    assert len(s["trainer"].get("/me/notifications", params={"unread_only": True}).json()) == 1
    assert s["trainer"].post("/me/notifications/read-all").status_code == 204
    assert unread(s["trainer"]) == 0
    # Nobody can read or mark someone else's notifications.
    assert s["client"].post(f"/me/notifications/{first['id']}/read").status_code == 404
    act(s["trainer"], s["ws_id"], a["id"], "approve")
    theirs = inbox(s["client"])[0]["id"]
    assert s["other"].post(f"/me/notifications/{theirs}/read").status_code == 404
    assert all(n["id"] != theirs for n in inbox(s["other"]))


# --------------------------------------------------------------- conflicts


def test_later_days_off_or_hour_changes_are_flagged_as_conflicts(g):
    ws, tid = g["ws_id"], g["ids"]["trainer_a"]
    d = day(5)
    a = book(g["client"], ws, tid, at(d, "10:00")).json()
    act(g["trainer_a"], ws, a["id"], "approve")
    assert g["manager"].get(f"/workspaces/{ws}/appointments/{a['id']}").json()["conflict"] is None

    g["trainer_a"].post(f"/workspaces/{ws}/trainers/{tid}/blocks", {"start_date": d.isoformat()})
    assert g["manager"].get(f"/workspaces/{ws}/appointments/{a['id']}").json()["conflict"] == "blocked"
    listed = g["trainer_a"].get(f"/workspaces/{ws}/appointments").json()
    assert listed[0]["conflict"] == "blocked"
    assert g["owner"].get(f"/workspaces/{ws}/dashboard").json()["conflicts"] == 1
    assert g["trainer_a"].get(f"/workspaces/{ws}/dashboard").json()["conflicts"] == 1
    assert g["trainer_b"].get(f"/workspaces/{ws}/dashboard").json()["conflicts"] == 0
    # Clients never see the internal conflict flag.
    assert g["client"].get(f"/workspaces/{ws}/appointments/{a['id']}").json()["conflict"] is None

    block = g["trainer_a"].get(f"/workspaces/{ws}/trainers/{tid}/availability").json()["blocks"][0]
    g["trainer_a"].delete(f"/workspaces/{ws}/trainers/{tid}/blocks/{block['id']}")
    hours(g["trainer_a"], ws, tid, [{"weekday": w, "start": "14:00", "end": "20:00"} for w in range(7)])
    assert g["manager"].get(f"/workspaces/{ws}/appointments/{a['id']}").json()["conflict"] == "outside_hours"


# ---------------------------------------------------------------- overview


def test_managers_see_every_trainers_availability(g):
    ws = g["ws_id"]
    hours(g["trainer_b"], g["ws_id"], g["ids"]["trainer_b"],
          [{"weekday": 0, "start": "07:00", "end": "11:00"}], buffer_minutes=10)
    g["trainer_b"].post(f"/workspaces/{ws}/trainers/{g['ids']['trainer_b']}/blocks",
                        {"start_date": day(9).isoformat(), "reason": "Course"})
    a = book(g["client"], ws, g["ids"]["trainer_a"], at(day(1), "10:00")).json()
    act(g["trainer_a"], ws, a["id"], "approve")
    book(g["client"], ws, g["ids"]["trainer_a"], at(day(2), "10:00"))

    for person in (g["owner"], g["manager"]):
        rows = {r["name"]: r for r in person.get(f"/workspaces/{ws}/availability-overview").json()}
        assert set(rows) == {"Adam Trainer", "Bella Trainer"}
        assert (rows["Adam Trainer"]["sessions_next_7d"], rows["Adam Trainer"]["open_requests"]) == (1, 1)
        bella = rows["Bella Trainer"]
        assert bella["weekly"] == [{"weekday": 0, "start": "07:00", "end": "11:00"}]
        assert bella["buffer_minutes"] == 10 and bella["upcoming_blocks"][0]["reason"] == "Course"


def test_overview_is_for_gym_admins_only(g, s):
    assert g["trainer_a"].get(f"/workspaces/{g['ws_id']}/availability-overview").status_code == 403
    assert g["client"].get(f"/workspaces/{g['ws_id']}/availability-overview").status_code == 403
    assert s["trainer"].get(f"/workspaces/{s['ws_id']}/availability-overview").status_code == 403
    assert g["owner"].get(f"/workspaces/{s['ws_id']}/availability-overview").status_code == 404


# --------------------------------------------------------------- time zones


def test_workspace_time_zone_is_configurable(s):
    ws = s["ws_id"]
    assert s["trainer"].get(f"/workspaces/{ws}").json()["timezone"] == "Asia/Kuala_Lumpur"
    out = s["trainer"].patch(f"/workspaces/{ws}", {"timezone": "Europe/London"})
    assert out.status_code == 200 and out.json()["timezone"] == "Europe/London"
    d = day(10)
    slots = s["client"].get(f"/workspaces/{ws}/trainers/{s['tid']}/slots",
                            params={"from": d.isoformat(), "to": d.isoformat(), "duration": 60}).json()
    first = slots[0]
    assert first["local_start"].endswith("08:00:00")  # hours stay local wall-clock times
    london = ZoneInfo("Europe/London")
    expected_utc = datetime.combine(d, datetime.min.time().replace(hour=8), london).astimezone(
        ZoneInfo("UTC"))
    assert datetime.fromisoformat(first["starts_at"]) == expected_utc
    booked = book(s["client"], ws, s["tid"], first["starts_at"]).json()
    assert booked["timezone"] == "Europe/London" and booked["local_start"].endswith("08:00:00")


@pytest.mark.parametrize("body,status", [
    ({"timezone": "Mars/Base"}, 422), ({"timezone": ""}, 422), ({}, 422),
    ({"name": "Renamed"}, 200), ({"timezone": "Asia/Singapore"}, 200),
])
def test_time_zone_validation(s, body, status):
    assert s["trainer"].patch(f"/workspaces/{s['ws_id']}", body).status_code == status


def test_only_owner_changes_time_zone(g):
    assert g["manager"].patch(f"/workspaces/{g['ws_id']}", {"timezone": "UTC"}).status_code == 403
    assert g["trainer_a"].patch(f"/workspaces/{g['ws_id']}", {"timezone": "UTC"}).status_code == 403


# ------------------------------------------------------ appointment fields


def test_appointment_carries_contact_and_timestamps(s):
    a = book(s["client"], s["ws_id"], s["tid"], at(day(), "10:00")).json()
    assert a["trainer_email"] == "solo@example.com"
    assert a["client_email"] is None  # clients see trainer contact, not their own record
    staff = s["trainer"].get(f"/workspaces/{s['ws_id']}/appointments/{a['id']}").json()
    assert staff["client_email"] == "p2client@example.com"
    assert staff["duration_minutes"] == 60
    assert staff["updated_at"] and staff["created_at"]


# ------------------------------------------------------- the spec workflow


def test_client_to_trainer_workflow_end_to_end(g):
    ws = g["ws_id"]
    client, trainer = g["client"], g["trainer_a"]
    # 1-3. Client opens their dashboard / appointments and sees their trainer.
    assert client.me()["home"]["kind"] == "client"
    coaching = client.get("/me/coaching").json()
    assert coaching[0]["trainer_name"] == "Adam Trainer"
    bookable = client.get(f"/workspaces/{ws}/bookable-trainers").json()
    assert [t["name"] for t in bookable] == ["Adam Trainer"]
    # 4-6. Picks a date and a free time.
    d = day(4)
    slots = client.get(f"/workspaces/{ws}/trainers/{bookable[0]['member_id']}/slots",
                       params={"from": d.isoformat(), "to": d.isoformat(), "duration": 60}).json()
    chosen = next(x for x in slots if x["local_start"].endswith("11:00:00"))
    # 7. Submits the request.
    a = book(client, ws, bookable[0]["member_id"], chosen["starts_at"]).json()
    assert a["status"] == "pending"
    # 8. The trainer receives it.
    assert inbox(trainer)[0]["title"] == "New booking request"
    assert [x["id"] for x in trainer.get(f"/workspaces/{ws}/appointments",
                                         params={"status": "pending"}).json()] == [a["id"]]
    # 9. Approves it.
    act(trainer, ws, a["id"], "approve")
    # 10. The client sees the new status and is told.
    assert client.get("/me/appointments").json()[0]["status"] == "confirmed"
    assert inbox(client)[0]["title"] == "Session confirmed"
    # The slot is no longer offered to anyone.
    again = client.get(f"/workspaces/{ws}/trainers/{bookable[0]['member_id']}/slots",
                       params={"from": d.isoformat(), "to": d.isoformat(), "duration": 60}).json()
    assert chosen["starts_at"] not in [x["starts_at"] for x in again]
