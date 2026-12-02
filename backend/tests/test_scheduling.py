"""Appointment booking and availability: rules, permissions, isolation, concurrency."""

from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime, timedelta, timezone
from zoneinfo import ZoneInfo

import pytest
from sqlalchemy import text

from conftest import accept, invite

KL = ZoneInfo("Asia/Kuala_Lumpur")
ALL_WEEK = [{"weekday": d, "start": "08:00", "end": "20:00"} for d in range(7)]


def day(offset: int = 3) -> date:
    return datetime.now(KL).date() + timedelta(days=offset)


def at(d: date, hhmm: str) -> str:
    """Local Kuala Lumpur time as an ISO string with offset."""
    return f"{d.isoformat()}T{hhmm}:00+08:00"


def set_hours(person, ws, trainer_id, weekly=None, **settings):
    body = {"slot_minutes": 30, "durations": [60, 30], "min_notice_minutes": 0,
            "max_days_ahead": 60, "weekly": ALL_WEEK if weekly is None else weekly}
    body.update(settings)
    response = person.put(f"/workspaces/{ws}/trainers/{trainer_id}/availability", body)
    assert response.status_code == 200, response.text
    return response.json()


def book(person, ws, trainer_id, starts, duration=60, **extra):
    return person.post(f"/workspaces/{ws}/appointments",
                       {"trainer_member_id": trainer_id, "starts_at": starts,
                        "duration_minutes": duration, **extra})


def act(person, ws, appointment_id, action, body=None):
    return person.post(f"/workspaces/{ws}/appointments/{appointment_id}/{action}", body or {})


@pytest.fixture
def solo_setup(solo, actor):
    ws, trainer_id = solo["ws"]["id"], solo["trainer_member"]["member_id"]
    set_hours(solo["trainer"], ws, trainer_id)
    clients = []
    for name in ("ana", "ben", "cai"):
        client = actor(f"sc{name}", name.title())
        accept(client, invite(solo["trainer"], ws, client.email, "client")["id"])
        clients.append(client)
    return {**solo, "ws_id": ws, "trainer_id": trainer_id, "clients": clients}


@pytest.fixture
def gym_setup(gym, actor):
    ws = gym["ws"]["id"]
    ids = {k: gym[f"{k}_member"]["member_id"] for k in ("trainer_a", "trainer_b")}
    set_hours(gym["trainer_a"], ws, ids["trainer_a"])
    set_hours(gym["manager"], ws, ids["trainer_b"])  # managers can set trainers' hours
    client_a, client_b = actor("gca", "Gina A"), actor("gcb", "Greg B")
    accept(client_a, invite(gym["trainer_a"], ws, client_a.email, "client")["id"])
    accept(client_b, invite(gym["trainer_b"], ws, client_b.email, "client")["id"])
    return {**gym, "ws_id": ws, "ids": ids, "client_a": client_a, "client_b": client_b}


# ------------------------------------------------------------ availability


def test_trainer_sets_weekly_hours_rest_days_and_durations(solo):
    ws, tid = solo["ws"]["id"], solo["trainer_member"]["member_id"]
    out = set_hours(solo["trainer"], ws, tid, weekly=[
        {"weekday": 0, "start": "07:00", "end": "12:00"},
        {"weekday": 0, "start": "16:00", "end": "21:00"},
        {"weekday": 2, "start": "09:00", "end": "17:00"},
    ], durations=[45, 60, 90], slot_minutes=15, min_notice_minutes=180, max_days_ahead=30)
    assert out["timezone"] == "Asia/Kuala_Lumpur"
    assert out["durations"] == [45, 60, 90]
    assert [w["weekday"] for w in out["weekly"]] == [0, 0, 2]  # other days are rest days
    again = solo["trainer"].get(f"/workspaces/{ws}/trainers/{tid}/availability").json()
    assert again["weekly"] == out["weekly"] and again["slot_minutes"] == 15


@pytest.mark.parametrize("weekly,extra", [
    ([{"weekday": 7, "start": "09:00", "end": "10:00"}], {}),
    ([{"weekday": 1, "start": "10:00", "end": "09:00"}], {}),
    ([{"weekday": 1, "start": "9am", "end": "10:00"}], {}),
    ([{"weekday": 1, "start": "09:00", "end": "12:00"},
      {"weekday": 1, "start": "11:00", "end": "13:00"}], {}),
    (ALL_WEEK, {"durations": [10]}),
    (ALL_WEEK, {"durations": [62]}),
    (ALL_WEEK, {"durations": []}),
    (ALL_WEEK, {"slot_minutes": 0}),
    (ALL_WEEK, {"max_days_ahead": 0}),
])
def test_invalid_availability_is_rejected(solo, weekly, extra):
    ws, tid = solo["ws"]["id"], solo["trainer_member"]["member_id"]
    body = {"slot_minutes": 30, "durations": [60], "min_notice_minutes": 0,
            "max_days_ahead": 60, "weekly": weekly, **extra}
    assert solo["trainer"].put(
        f"/workspaces/{ws}/trainers/{tid}/availability", body).status_code == 422


def test_schedule_permissions_in_a_gym(gym_setup):
    g, ws, ids = gym_setup, gym_setup["ws_id"], gym_setup["ids"]
    path = f"/workspaces/{ws}/trainers/{ids['trainer_a']}/availability"
    assert g["owner"].get(path).status_code == 200
    assert g["manager"].get(path).status_code == 200
    assert g["trainer_b"].get(path).status_code == 403  # peers cannot edit each other
    assert g["trainer_b"].put(path, {"slot_minutes": 30, "durations": [60],
                                     "min_notice_minutes": 0, "max_days_ahead": 5,
                                     "weekly": []}).status_code == 403
    assert g["client_a"].get(path).status_code == 403


def test_block_dates_and_part_days(solo_setup):
    s = solo_setup
    base = f"/workspaces/{s['ws_id']}/trainers/{s['trainer_id']}"
    d = day(5)
    out = s["trainer"].post(f"{base}/blocks", {"start_date": d.isoformat(),
                                               "end_date": (d + timedelta(days=1)).isoformat(),
                                               "reason": "Holiday"})
    assert out.status_code == 201
    block = out.json()["blocks"][0]
    assert block["local_start"].startswith(f"{d.isoformat()}T00:00")
    slots = s["trainer"].get(f"{base}/slots", params={"from": d.isoformat(),
                                                      "to": (d + timedelta(days=2)).isoformat(),
                                                      "duration": 60}).json()
    assert {x["local_start"][:10] for x in slots} == {(d + timedelta(days=2)).isoformat()}

    part = s["trainer"].post(f"{base}/blocks", {"start_date": day(8).isoformat(),
                                                "start_time": "12:00", "end_time": "14:00"})
    assert part.status_code == 201
    slots = s["trainer"].get(f"{base}/slots", params={"from": day(8).isoformat(),
                                                      "to": day(8).isoformat(),
                                                      "duration": 60}).json()
    times = [x["local_start"][11:16] for x in slots]
    assert "11:00" in times and "14:00" in times
    assert not {"11:30", "12:00", "12:30", "13:00", "13:30"} & set(times)

    block_id = s["trainer"].get(f"{base}/availability").json()["blocks"][0]["id"]
    assert s["trainer"].delete(f"{base}/blocks/{block_id}").status_code == 200
    assert len(s["trainer"].get(f"{base}/availability").json()["blocks"]) == 1


@pytest.mark.parametrize("body", [
    {"start_date": "2030-01-05", "end_date": "2030-01-01"},
    {"start_date": "2030-01-05", "start_time": "10:00"},
    {"start_date": "2030-01-05", "end_date": "2030-01-06", "start_time": "10:00",
     "end_time": "11:00"},
    {"start_date": "2030-01-05", "start_time": "11:00", "end_time": "10:00"},
])
def test_invalid_blocks_are_rejected(solo_setup, body):
    s = solo_setup
    assert s["trainer"].post(f"/workspaces/{s['ws_id']}/trainers/{s['trainer_id']}/blocks",
                             body).status_code == 422


# --------------------------------------------------------------- slots/tz


def test_slots_follow_hours_interval_duration_and_timezone(solo_setup):
    s = solo_setup
    d = day(4)
    set_hours(s["trainer"], s["ws_id"], s["trainer_id"],
              weekly=[{"weekday": d.weekday(), "start": "09:00", "end": "11:00"}])
    slots = s["clients"][0].get(f"/workspaces/{s['ws_id']}/trainers/{s['trainer_id']}/slots",
                                params={"from": d.isoformat(), "to": d.isoformat(),
                                        "duration": 60}).json()
    assert [x["local_start"][11:16] for x in slots] == ["09:00", "09:30", "10:00"]
    first = datetime.fromisoformat(slots[0]["starts_at"])
    assert first.utcoffset() == timedelta(0)
    assert first.astimezone(KL).hour == 9  # 09:00 in KL is 01:00 UTC
    other_day = s["clients"][0].get(
        f"/workspaces/{s['ws_id']}/trainers/{s['trainer_id']}/slots",
        params={"from": (d + timedelta(days=1)).isoformat(),
                "to": (d + timedelta(days=1)).isoformat(), "duration": 60}).json()
    assert other_day == []  # rest day


def test_booked_time_disappears_from_slots(solo_setup):
    s = solo_setup
    d = day()
    assert book(s["clients"][0], s["ws_id"], s["trainer_id"], at(d, "10:00")).status_code == 201
    slots = s["clients"][1].get(f"/workspaces/{s['ws_id']}/trainers/{s['trainer_id']}/slots",
                                params={"from": d.isoformat(), "to": d.isoformat(),
                                        "duration": 60}).json()
    times = {x["local_start"][11:16] for x in slots}
    assert not {"09:30", "10:00", "10:30"} & times
    assert {"09:00", "11:00"} <= times


def test_slot_range_and_duration_limits(solo_setup):
    s = solo_setup
    path = f"/workspaces/{s['ws_id']}/trainers/{s['trainer_id']}/slots"
    d = day()
    client = s["clients"][0]
    assert client.get(path, params={"from": d.isoformat(),
                                    "to": (d + timedelta(days=60)).isoformat(),
                                    "duration": 60}).status_code == 422
    assert client.get(path, params={"from": d.isoformat(), "to": d.isoformat(),
                                    "duration": 45}).status_code == 422  # not offered
    assert client.get(path, params={"from": d.isoformat(), "to": d.isoformat(),
                                    "duration": 30}).status_code == 200


# ----------------------------------------------------------- client booking


def test_client_books_assigned_trainer_and_trainer_approves(solo_setup):
    s = solo_setup
    d = day()
    response = book(s["clients"][0], s["ws_id"], s["trainer_id"], at(d, "10:00"),
                    note="Knee feels better")
    assert response.status_code == 201, response.text
    a = response.json()
    assert a["status"] == "pending" and a["client_name"] == "Ana"
    assert a["local_start"] == f"{d.isoformat()}T10:00:00"
    assert a["trainer_notes"] is None  # clients never see trainer notes
    assert [h["action"] for h in a["history"]] == ["requested"]

    pending = s["trainer"].get(f"/workspaces/{s['ws_id']}/appointments",
                               params={"status": "pending"}).json()
    assert [p["id"] for p in pending] == [a["id"]]
    approved = act(s["trainer"], s["ws_id"], a["id"], "approve").json()
    assert approved["status"] == "confirmed"
    assert [(h["action"], h["from_status"], h["to_status"]) for h in approved["history"]] == [
        ("requested", None, "pending"), ("approved", "pending", "confirmed")]
    mine = s["clients"][0].get("/me/appointments").json()
    assert [(m["id"], m["status"]) for m in mine] == [(a["id"], "confirmed")]


def test_trainer_rejects_request(solo_setup):
    s = solo_setup
    a = book(s["clients"][0], s["ws_id"], s["trainer_id"], at(day(), "10:00")).json()
    rejected = act(s["trainer"], s["ws_id"], a["id"], "reject", {"reason": "Fully booked"}).json()
    assert rejected["status"] == "rejected"
    assert rejected["history"][-1]["note"] == "Fully booked"
    # The slot is free again.
    assert book(s["clients"][1], s["ws_id"], s["trainer_id"],
                at(day(), "10:00")).status_code == 201
    assert act(s["trainer"], s["ws_id"], a["id"], "approve").status_code == 409


def test_clients_only_book_their_assigned_trainer(gym_setup):
    g, ws, ids = gym_setup, gym_setup["ws_id"], gym_setup["ids"]
    response = book(g["client_a"], ws, ids["trainer_b"], at(day(), "10:00"))
    assert response.status_code == 403
    slots = g["client_a"].get(f"/workspaces/{ws}/trainers/{ids['trainer_b']}/slots",
                              params={"from": day().isoformat(), "to": day().isoformat(),
                                      "duration": 60})
    assert slots.status_code == 404
    names = [t["name"] for t in g["client_a"].get(f"/workspaces/{ws}/bookable-trainers").json()]
    assert names == ["Adam Trainer"]

    # The gym can allow booking any trainer; only owners/managers may change it.
    assert g["trainer_a"].patch(f"/workspaces/{ws}/booking-settings",
                                {"allow_any_trainer_booking": True}).status_code == 403
    assert g["client_a"].patch(f"/workspaces/{ws}/booking-settings",
                               {"allow_any_trainer_booking": True}).status_code == 403
    out = g["manager"].patch(f"/workspaces/{ws}/booking-settings",
                             {"allow_any_trainer_booking": True})
    assert out.status_code == 200 and out.json()["allow_any_trainer_booking"] is True
    assert book(g["client_a"], ws, ids["trainer_b"], at(day(), "10:00")).status_code == 201
    names = {t["name"] for t in g["client_a"].get(f"/workspaces/{ws}/bookable-trainers").json()}
    assert names == {"Adam Trainer", "Bella Trainer"}


def test_unassigned_and_staff_users_cannot_request_as_clients(gym_setup, actor):
    g, ws, ids = gym_setup, gym_setup["ws_id"], gym_setup["ids"]
    walkin = actor("walkin")
    accept(walkin, invite(g["manager"], ws, walkin.email, "client")["id"])  # no trainer yet
    assert book(walkin, ws, ids["trainer_a"], at(day(), "10:00")).status_code == 403
    assert g["client_a"].get(f"/workspaces/{ws}/bookable-trainers").json()[0]["durations"]
    assert walkin.get(f"/workspaces/{ws}/bookable-trainers").json() == []
    # A trainer without client_member_id is not booking as a client.
    assert book(g["trainer_b"], ws, ids["trainer_a"], at(day(), "10:00")).status_code == 403


# ------------------------------------------------- availability enforcement


@pytest.mark.parametrize("when,duration,status,code", [
    ("07:00", 60, 409, "outside_hours"),
    ("19:30", 60, 409, "outside_hours"),
    ("10:15", 60, 422, "not_a_slot"),
    ("10:00", 45, 422, "duration_not_offered"),
    ("10:00", 20, 422, "duration_not_offered"),
    ("10:00", 17, 422, "bad_duration"),
    ("10:00", 300, 422, "bad_duration"),
])
def test_booking_must_fit_availability(solo_setup, when, duration, status, code):
    s = solo_setup
    response = book(s["clients"][0], s["ws_id"], s["trainer_id"], at(day(), when), duration)
    assert response.status_code == status, response.text
    assert response.json()["detail"]["code"] == code


def test_rest_days_blocks_notice_window_and_past(solo_setup):
    s = solo_setup
    d = day(4)
    set_hours(s["trainer"], s["ws_id"], s["trainer_id"],
              weekly=[w for w in ALL_WEEK if w["weekday"] != d.weekday()],
              min_notice_minutes=24 * 60, max_days_ahead=10)
    client = s["clients"][0]

    def code(start):
        return book(client, s["ws_id"], s["trainer_id"], start).json()["detail"]["code"]

    assert code(at(d, "10:00")) == "outside_hours"             # rest day
    assert code(at(day(0), "19:00")) in ("too_soon", "in_the_past")
    assert code(at(day(20), "10:00")) == "too_far"
    assert code(at(day(-2), "10:00")) == "in_the_past"
    s["trainer"].post(f"/workspaces/{s['ws_id']}/trainers/{s['trainer_id']}/blocks",
                      {"start_date": day(5).isoformat(), "reason": "Course"})
    assert code(at(day(5), "10:00")) == "blocked"
    naive = book(client, s["ws_id"], s["trainer_id"], f"{day(6).isoformat()}T10:00:00")
    assert naive.status_code == 422 and naive.json()["detail"]["code"] == "timezone_required"


def test_utc_input_is_handled(solo_setup):
    s = solo_setup
    d = day()
    utc = datetime(d.year, d.month, d.day, 10, tzinfo=KL).astimezone(timezone.utc)
    a = book(s["clients"][0], s["ws_id"], s["trainer_id"], utc.isoformat().replace("+00:00", "Z"))
    assert a.status_code == 201, a.text
    assert a.json()["local_start"] == f"{d.isoformat()}T10:00:00"


# --------------------------------------------------------- double booking


def test_no_double_or_overlapping_booking(solo_setup):
    s = solo_setup
    ws, tid = s["ws_id"], s["trainer_id"]
    d = day()
    assert book(s["clients"][0], ws, tid, at(d, "10:00")).status_code == 201
    for start, length in [("10:00", 60), ("10:30", 60), ("09:30", 60), ("10:30", 30)]:
        response = book(s["clients"][1], ws, tid, at(d, start), length)
        assert response.status_code == 409, start
        assert response.json()["detail"]["code"] == "slot_taken"
    assert book(s["clients"][1], ws, tid, at(d, "11:00")).status_code == 201  # adjacent is fine
    assert book(s["clients"][2], ws, tid, at(d, "09:00")).status_code == 201


def test_client_cannot_double_book_themselves(gym_setup):
    g, ws = gym_setup, gym_setup["ws_id"]
    g["manager"].patch(f"/workspaces/{ws}/booking-settings", {"allow_any_trainer_booking": True})
    d = day()
    assert book(g["client_a"], ws, g["ids"]["trainer_a"], at(d, "10:00")).status_code == 201
    clash = book(g["client_a"], ws, g["ids"]["trainer_b"], at(d, "10:30"))
    assert clash.status_code == 409 and clash.json()["detail"]["code"] == "client_busy"


def test_concurrent_requests_for_one_slot_create_one_booking(solo, actor, engine):
    ws, tid = solo["ws"]["id"], solo["trainer_member"]["member_id"]
    set_hours(solo["trainer"], ws, tid)
    clients = []
    for i in range(8):
        client = actor(f"race{i}")
        accept(client, invite(solo["trainer"], ws, client.email, "client")["id"])
        clients.append(client)
    start = at(day(), "10:00")
    with ThreadPoolExecutor(max_workers=8) as pool:
        codes = list(pool.map(lambda c: book(c, ws, tid, start).status_code, clients))
    assert sorted(codes) == [201] + [409] * 7, codes
    with engine.connect() as conn:
        active = conn.execute(text(
            "SELECT COUNT(*) FROM appointments WHERE trainer_member_id = :t "
            "AND status IN ('pending','confirmed')"), {"t": tid}).scalar()
    assert active == 1


def test_concurrent_overlapping_lengths_create_one_booking(solo, actor):
    ws, tid = solo["ws"]["id"], solo["trainer_member"]["member_id"]
    set_hours(solo["trainer"], ws, tid)
    clients = []
    for i in range(6):
        client = actor(f"lap{i}")
        accept(client, invite(solo["trainer"], ws, client.email, "client")["id"])
        clients.append(client)
    starts = ["10:00", "10:30", "10:00", "10:30", "10:00", "10:30"]
    d = day()
    with ThreadPoolExecutor(max_workers=6) as pool:
        codes = list(pool.map(lambda pair: book(pair[0], ws, tid, at(d, pair[1])).status_code,
                              zip(clients, starts)))
    assert codes.count(201) == 1 and codes.count(409) == 5, codes


# ------------------------------------------------ cancellation/rescheduling


def _confirmed(s, client_index=0, when="10:00", offset=3):
    a = book(s["clients"][client_index], s["ws_id"], s["trainer_id"], at(day(offset), when)).json()
    return act(s["trainer"], s["ws_id"], a["id"], "approve").json()


def test_client_withdraws_pending_request(solo_setup):
    s = solo_setup
    a = book(s["clients"][0], s["ws_id"], s["trainer_id"], at(day(), "10:00")).json()
    out = act(s["clients"][0], s["ws_id"], a["id"], "cancel", {"reason": "Changed plans"}).json()
    assert out["status"] == "cancelled" and out["history"][-1]["action"] == "withdrawn"


def test_client_requests_cancellation_and_trainer_decides(solo_setup):
    s = solo_setup
    a = _confirmed(s)
    out = act(s["clients"][0], s["ws_id"], a["id"], "cancel", {"reason": "Sick"}).json()
    assert out["status"] == "confirmed" and out["change_request"] == "cancel"
    again = act(s["clients"][0], s["ws_id"], a["id"], "cancel")
    assert again.status_code == 409
    declined = act(s["trainer"], s["ws_id"], a["id"], "respond", {"accept": False}).json()
    assert declined["status"] == "confirmed" and declined["change_request"] is None
    act(s["clients"][0], s["ws_id"], a["id"], "cancel", {"reason": "Really sick"})
    done = act(s["trainer"], s["ws_id"], a["id"], "respond", {"accept": True}).json()
    assert done["status"] == "cancelled"
    assert [h["action"] for h in done["history"]] == [
        "requested", "approved", "cancel_requested", "cancel_declined",
        "cancel_requested", "cancelled"]


def test_trainer_cancels_directly(solo_setup):
    s = solo_setup
    a = _confirmed(s)
    out = act(s["trainer"], s["ws_id"], a["id"], "cancel", {"reason": "Trainer ill"}).json()
    assert out["status"] == "cancelled"
    assert act(s["trainer"], s["ws_id"], a["id"], "cancel").status_code == 409


def test_trainer_reschedules_and_history_is_kept(solo_setup):
    s = solo_setup
    a = _confirmed(s)
    moved = act(s["trainer"], s["ws_id"], a["id"], "reschedule",
                {"starts_at": at(day(), "15:00"), "duration_minutes": 90,
                 "reason": "Clash"}).json()
    assert moved["id"] != a["id"] and moved["status"] == "confirmed"
    assert moved["rescheduled_from_id"] == a["id"]
    assert moved["local_start"].endswith("15:00:00") and moved["duration_minutes"] == 90
    old = s["trainer"].get(f"/workspaces/{s['ws_id']}/appointments/{a['id']}").json()
    assert old["status"] == "rescheduled"
    # The old time is free, the new one is taken.
    assert book(s["clients"][1], s["ws_id"], s["trainer_id"],
                at(day(), "10:00")).status_code == 201
    assert book(s["clients"][2], s["ws_id"], s["trainer_id"],
                at(day(), "15:30")).status_code == 409


def test_client_reschedule_request_holds_the_new_slot(solo_setup):
    s = solo_setup
    a = _confirmed(s)
    req = act(s["clients"][0], s["ws_id"], a["id"], "reschedule",
              {"starts_at": at(day(), "16:00"), "duration_minutes": 60}).json()
    assert req["status"] == "confirmed" and req["change_request"] == "reschedule"
    assert req["requested_local_start"].endswith("16:00:00")
    # Nobody else can take 16:00 while the request is open.
    taken = book(s["clients"][1], s["ws_id"], s["trainer_id"], at(day(), "16:00"))
    assert taken.status_code == 409
    moved = act(s["trainer"], s["ws_id"], a["id"], "respond", {"accept": True}).json()
    assert moved["status"] == "confirmed" and moved["local_start"].endswith("16:00:00")
    assert s["trainer"].get(
        f"/workspaces/{s['ws_id']}/appointments/{a['id']}").json()["status"] == "rescheduled"


def test_client_moves_pending_request_in_place(solo_setup):
    s = solo_setup
    a = book(s["clients"][0], s["ws_id"], s["trainer_id"], at(day(), "10:00")).json()
    out = act(s["clients"][0], s["ws_id"], a["id"], "reschedule",
              {"starts_at": at(day(), "12:00"), "duration_minutes": 60}).json()
    assert out["id"] == a["id"] and out["status"] == "pending"
    assert out["local_start"].endswith("12:00:00")
    bad = act(s["clients"][0], s["ws_id"], a["id"], "reschedule",
              {"starts_at": at(day(), "06:00"), "duration_minutes": 60})
    assert bad.status_code == 409


def test_complete_and_notes(solo_setup, engine):
    s = solo_setup
    a = _confirmed(s)
    assert act(s["trainer"], s["ws_id"], a["id"], "complete").status_code == 409  # not started
    with engine.begin() as conn:  # move it into the past
        past = datetime.now(timezone.utc) - timedelta(hours=2)
        conn.execute(text("UPDATE appointments SET starts_at = :s, ends_at = :e WHERE id = :i"),
                     {"s": past.replace(tzinfo=None), "e": (past + timedelta(hours=1)).replace(
                         tzinfo=None), "i": a["id"]})
    assert act(s["clients"][0], s["ws_id"], a["id"], "complete").status_code == 403
    assert act(s["trainer"], s["ws_id"], a["id"], "complete").json()["status"] == "completed"
    out = s["trainer"].put(f"/workspaces/{s['ws_id']}/appointments/{a['id']}/notes",
                           {"notes": "Squat 80kg x 5"}).json()
    assert out["trainer_notes"] == "Squat 80kg x 5"
    seen = s["clients"][0].get(f"/workspaces/{s['ws_id']}/appointments/{a['id']}").json()
    assert seen["trainer_notes"] is None
    assert s["clients"][0].put(f"/workspaces/{s['ws_id']}/appointments/{a['id']}/notes",
                               {"notes": "x"}).status_code == 403


def test_clients_cannot_approve_or_reject(solo_setup):
    s = solo_setup
    a = book(s["clients"][0], s["ws_id"], s["trainer_id"], at(day(), "10:00")).json()
    for action in ("approve", "reject"):
        assert act(s["clients"][0], s["ws_id"], a["id"], action).status_code == 403


# ------------------------------------------------------------ staff booking


def test_staff_book_for_clients_within_their_rights(gym_setup):
    g, ws, ids = gym_setup, gym_setup["ws_id"], gym_setup["ids"]
    clients = {c["display_name"]: c["member_id"]
               for c in g["manager"].get(f"/workspaces/{ws}/clients").json()}
    d = day()
    own = book(g["trainer_a"], ws, ids["trainer_a"], at(d, "10:00"),
               client_member_id=clients["Gina A"])
    assert own.status_code == 201 and own.json()["status"] == "confirmed"
    # A trainer cannot book someone else's client, or into another trainer's diary.
    assert book(g["trainer_a"], ws, ids["trainer_a"], at(d, "12:00"),
                client_member_id=clients["Greg B"]).status_code == 403
    assert book(g["trainer_a"], ws, ids["trainer_b"], at(d, "12:00"),
                client_member_id=clients["Greg B"]).status_code == 403
    # Managers can book any client with any trainer.
    assert book(g["manager"], ws, ids["trainer_b"], at(d, "12:00"),
                client_member_id=clients["Gina A"]).status_code == 201


# -------------------------------------------------------------- visibility


def test_who_sees_which_appointments(gym_setup):
    g, ws, ids = gym_setup, gym_setup["ws_id"], gym_setup["ids"]
    a = book(g["client_a"], ws, ids["trainer_a"], at(day(), "10:00")).json()
    b = book(g["client_b"], ws, ids["trainer_b"], at(day(), "10:00")).json()

    def seen(person, **params):
        return {x["id"] for x in person.get(f"/workspaces/{ws}/appointments",
                                            params=params).json()}

    assert seen(g["owner"]) == seen(g["manager"]) == {a["id"], b["id"]}
    assert seen(g["manager"], trainer_member_id=ids["trainer_b"]) == {b["id"]}
    assert seen(g["trainer_a"]) == {a["id"]}
    assert seen(g["client_a"]) == {a["id"]}
    for person, other in [(g["trainer_a"], b), (g["client_a"], b), (g["client_b"], a)]:
        assert person.get(f"/workspaces/{ws}/appointments/{other['id']}").status_code == 404
        assert act(person, ws, other["id"], "cancel").status_code == 404
    assert act(g["trainer_b"], ws, a["id"], "approve").status_code == 404
    assert act(g["manager"], ws, a["id"], "approve").json()["status"] == "confirmed"


def test_cross_workspace_isolation(gym_setup, solo_setup):
    g, s = gym_setup, solo_setup
    gym_appt = book(g["client_a"], g["ws_id"], g["ids"]["trainer_a"], at(day(), "10:00")).json()
    solo_appt = book(s["clients"][0], s["ws_id"], s["trainer_id"], at(day(), "10:00")).json()

    # Other workspace in the path: not found.
    for person in (g["owner"], g["trainer_a"], g["client_a"]):
        ws = s["ws_id"]
        assert person.get(f"/workspaces/{ws}/appointments").status_code == 404
        assert person.get(f"/workspaces/{ws}/appointments/{solo_appt['id']}").status_code == 404
        assert person.get(f"/workspaces/{ws}/trainers/{s['trainer_id']}/availability").status_code == 404
        assert book(person, ws, s["trainer_id"], at(day(), "12:00")).status_code == 404

    # Own workspace in the path, foreign IDs inside it.
    ws = g["ws_id"]
    assert g["manager"].get(f"/workspaces/{ws}/appointments/{solo_appt['id']}").status_code == 404
    assert act(g["manager"], ws, solo_appt["id"], "cancel").status_code == 404
    assert g["manager"].get(
        f"/workspaces/{ws}/trainers/{s['trainer_id']}/availability").status_code == 404
    assert g["client_a"].get(f"/workspaces/{ws}/trainers/{s['trainer_id']}/slots",
                             params={"from": day().isoformat(), "to": day().isoformat(),
                                     "duration": 60}).status_code == 404
    assert book(g["client_a"], ws, s["trainer_id"], at(day(), "12:00")).status_code == 404
    solo_client = s["trainer"].get(f"/workspaces/{s['ws_id']}/clients").json()[0]["member_id"]
    assert book(g["manager"], ws, g["ids"]["trainer_a"], at(day(), "12:00"),
                client_member_id=solo_client).status_code == 404
    block_id = s["trainer"].post(f"/workspaces/{s['ws_id']}/trainers/{s['trainer_id']}/blocks",
                                 {"start_date": day(9).isoformat()}).json()["blocks"][0]["id"]
    assert g["manager"].delete(
        f"/workspaces/{ws}/trainers/{g['ids']['trainer_a']}/blocks/{block_id}").status_code == 404
    assert {a["id"] for a in s["clients"][0].get("/me/appointments").json()} == {solo_appt["id"]}
    assert gym_appt["workspace_id"] == ws


# ------------------------------------------------- relationship cascades


def test_leaving_or_removal_cancels_future_bookings(solo_setup, gym_setup):
    s = solo_setup
    a = _confirmed(s)
    s["clients"][0].post(f"/me/workspaces/{s['ws_id']}/leave")
    out = s["trainer"].get(f"/workspaces/{s['ws_id']}/appointments/{a['id']}").json()
    assert out["status"] == "cancelled"
    assert out["history"][-1]["note"] == "Client left the workspace."

    g = gym_setup
    b = book(g["client_b"], g["ws_id"], g["ids"]["trainer_b"], at(day(), "10:00")).json()
    g["owner"].delete(f"/workspaces/{g['ws_id']}/members/{g['ids']['trainer_b']}")
    assert g["manager"].get(
        f"/workspaces/{g['ws_id']}/appointments/{b['id']}").json()["status"] == "cancelled"


def test_release_cancels_sessions_with_that_trainer(gym_setup):
    g = gym_setup
    a = book(g["client_a"], g["ws_id"], g["ids"]["trainer_a"], at(day(), "10:00")).json()
    member_id = g["trainer_a"].get(f"/workspaces/{g['ws_id']}/clients").json()[0]["member_id"]
    g["trainer_a"].post(f"/workspaces/{g['ws_id']}/clients/{member_id}/release")
    assert g["manager"].get(
        f"/workspaces/{g['ws_id']}/appointments/{a['id']}").json()["status"] == "cancelled"


# --------------------------------------------------------------- dashboard


def test_dashboards_count_bookings(gym_setup):
    g, ws, ids = gym_setup, gym_setup["ws_id"], gym_setup["ids"]
    a = book(g["client_a"], ws, ids["trainer_a"], at(day(1), "10:00")).json()
    book(g["client_b"], ws, ids["trainer_b"], at(day(2), "10:00"))
    act(g["trainer_a"], ws, a["id"], "approve")
    admin = g["owner"].get(f"/workspaces/{ws}/dashboard").json()
    assert (admin["upcoming_sessions_7d"], admin["pending_bookings"]) == (1, 1)
    trainer = g["trainer_b"].get(f"/workspaces/{ws}/dashboard").json()
    assert (trainer["upcoming_sessions_7d"], trainer["pending_bookings"]) == (0, 1)
