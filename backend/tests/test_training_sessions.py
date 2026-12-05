"""Training session management: exercise library, recording sessions with
set-level data, statuses and attendance, appointment links, and who can see
or change what."""

from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo

import pytest
from sqlalchemy import text

from conftest import accept, invite

KL = ZoneInfo("Asia/Kuala_Lumpur")
HOURS = {"slot_minutes": 30, "durations": [60], "min_notice_minutes": 0, "max_days_ahead": 60,
         "weekly": [{"weekday": d, "start": "06:00", "end": "22:00"} for d in range(7)]}


def ago(hours: float) -> str:
    return (datetime.now(timezone.utc) - timedelta(hours=hours)).isoformat()


def ahead(days: int, hhmm="10:00") -> str:
    d = datetime.now(KL).date() + timedelta(days=days)
    return f"{d.isoformat()}T{hhmm}:00+08:00"


def library(person, ws, q=None, category=None):
    params = {k: v for k, v in {"q": q, "category": category}.items() if v}
    response = person.get(f"/workspaces/{ws}/exercises", params=params)
    assert response.status_code == 200, response.text
    return {e["name"]: e for e in response.json()}


def new_session(person, ws, client_member_id, starts=None, minutes=60, **extra):
    return person.post(f"/workspaces/{ws}/training-sessions",
                       {"client_member_id": client_member_id, "starts_at": starts or ago(2),
                        "duration_minutes": minutes, **extra})


def save(person, ws, sid, body):
    return person.put(f"/workspaces/{ws}/training-sessions/{sid}", body)


def act(person, ws, sid, action, body=None):
    return person.post(f"/workspaces/{ws}/training-sessions/{sid}/{action}", body or {})


def client_id(person, ws, email):
    return next(c["member_id"] for c in person.get(f"/workspaces/{ws}/clients").json()
                if c["email"] == email)


@pytest.fixture
def s(solo, actor):
    ws = solo["ws"]["id"]
    client = actor("trclient", "Dina Client")
    accept(client, invite(solo["trainer"], ws, client.email, "client")["id"])
    other = actor("trother", "Omar Other")
    accept(other, invite(solo["trainer"], ws, other.email, "client")["id"])
    lib = library(solo["trainer"], ws)
    return {**solo, "ws_id": ws, "client": client, "other": other, "lib": lib,
            "cid": client_id(solo["trainer"], ws, client.email),
            "oid": client_id(solo["trainer"], ws, other.email)}


@pytest.fixture
def g(gym, actor):
    ws = gym["ws"]["id"]
    client_a, client_b = actor("tga", "Gina A"), actor("tgb", "Greg B")
    accept(client_a, invite(gym["trainer_a"], ws, client_a.email, "client")["id"])
    accept(client_b, invite(gym["trainer_b"], ws, client_b.email, "client")["id"])
    return {**gym, "ws_id": ws, "client_a": client_a, "client_b": client_b,
            "lib": library(gym["trainer_a"], ws),
            "ca": client_id(gym["manager"], ws, client_a.email),
            "cb": client_id(gym["manager"], ws, client_b.email)}


def bench_and_run(lib):
    """The spec's example: Bench Press 3 sets, then a 20-minute 2.5 km run."""
    return [
        {"exercise_id": lib["Bench Press"]["id"], "rest_seconds": 90, "notes": "Good bar path",
         "sets": [{"weight_kg": 40, "reps": 12}, {"weight_kg": 40, "reps": 10},
                  {"weight_kg": 45, "reps": 8}]},
        {"exercise_id": lib["Treadmill Run"]["id"],
         "sets": [{"duration_seconds": 1200, "distance_m": 2500}]},
    ]


# ------------------------------------------------------------ exercise library


def test_built_in_library_covers_every_category(s):
    lib = s["lib"]
    assert len(lib) >= 40
    assert {e["category"] for e in lib.values()} == {
        "chest", "back", "shoulders", "arms", "legs", "core", "cardio", "full_body"}
    bench = lib["Bench Press"]
    assert bench["measure"] == "weight_reps" and bench["custom"] is False
    assert bench["instructions"] and bench["muscle_group"] and bench["equipment"]
    assert lib["Treadmill Run"]["measure"] == "duration_distance"
    assert lib["Plank"]["measure"] == "duration"


def test_search_and_filter(s):
    ws = s["ws_id"]
    assert set(library(s["trainer"], ws, q="press")) >= {"Bench Press", "Overhead Press", "Leg Press"}
    assert set(library(s["trainer"], ws, q="BENCH")) >= {"Bench Press"}
    legs = library(s["trainer"], ws, category="legs")
    assert legs and all(e["category"] == "legs" for e in legs.values())
    assert set(library(s["trainer"], ws, q="hamstring")) >= {"Romanian Deadlift", "Leg Curl"}


def test_custom_exercises(s, g):
    ws = s["ws_id"]
    body = {"name": "Sled Push", "category": "full_body", "measure": "duration_distance",
            "muscle_group": "Legs", "equipment": "Sled", "instructions": "Drive low."}
    created = s["trainer"].post(f"/workspaces/{ws}/exercises", body)
    assert created.status_code == 201 and created.json()["custom"] is True
    assert "Sled Push" in library(s["trainer"], ws)
    # Custom exercises stay inside their workspace.
    assert "Sled Push" not in library(g["trainer_a"], g["ws_id"])
    dup = s["trainer"].post(f"/workspaces/{ws}/exercises", {**body, "name": "sled  PUSH"})
    assert dup.status_code == 409
    builtin = s["trainer"].post(f"/workspaces/{ws}/exercises",
                                {"name": "bench press", "category": "chest"})
    assert builtin.status_code == 409
    eid = created.json()["id"]
    renamed = s["trainer"].put(f"/workspaces/{ws}/exercises/{eid}", {**body, "name": "Prowler Push"})
    assert renamed.json()["name"] == "Prowler Push"
    assert s["trainer"].delete(f"/workspaces/{ws}/exercises/{eid}").status_code == 204
    assert "Prowler Push" not in library(s["trainer"], ws)
    bench = s["lib"]["Bench Press"]["id"]
    assert s["trainer"].put(f"/workspaces/{ws}/exercises/{bench}", body).status_code == 403
    assert s["trainer"].delete(f"/workspaces/{ws}/exercises/{bench}").status_code == 403


@pytest.mark.parametrize("body", [
    {"name": "X", "category": "chest"},
    {"name": "Good Name", "category": "neck"},
    {"name": "Good Name", "category": "chest", "measure": "kilos"},
])
def test_invalid_exercises(s, body):
    assert s["trainer"].post(f"/workspaces/{s['ws_id']}/exercises", body).status_code == 422


def test_clients_cannot_use_the_library(s):
    assert s["client"].get(f"/workspaces/{s['ws_id']}/exercises").status_code == 403
    assert s["client"].post(f"/workspaces/{s['ws_id']}/exercises",
                            {"name": "Mine", "category": "core"}).status_code == 403


# ------------------------------------------------------------ trainer workflow


def test_trainer_records_draft_then_completes_and_client_sees_it(s):
    ws = s["ws_id"]
    created = new_session(s["trainer"], ws, s["cid"], minutes=60)
    assert created.status_code == 201, created.text
    sid = created.json()["id"]
    assert created.json()["status"] == "in_progress" and created.json()["attendance"] == "unknown"
    # Draft is invisible to the client.
    assert s["client"].get(f"/workspaces/{ws}/training-sessions/{sid}").status_code == 404
    assert s["client"].get("/me/training").json()["sessions"] == []

    out = save(s["trainer"], ws, sid, {"exercises": bench_and_run(s["lib"]),
                                       "notes": "Upper body + conditioning",
                                       "trainer_feedback": "Great control on the last set.",
                                       "private_notes": "Watch left shoulder."})
    assert out.status_code == 200, out.text
    body = out.json()
    bench, run = body["exercises"]
    assert [(x["weight_kg"], x["reps"]) for x in bench["sets"]] == [(40, 12), (40, 10), (45, 8)]
    assert [x["set_number"] for x in bench["sets"]] == [1, 2, 3]
    assert (run["sets"][0]["duration_seconds"], run["sets"][0]["distance_m"]) == (1200, 2500)
    assert body["set_count"] == 4 and body["total_volume_kg"] == 40 * 12 + 40 * 10 + 45 * 8

    done = act(s["trainer"], ws, sid, "complete", {"attendance": "late"}).json()
    assert (done["status"], done["attendance"], done["shared_with_client"]) == (
        "completed", "late", True)

    mine = s["client"].get("/me/training").json()
    [seen] = mine["sessions"]
    assert seen["trainer_feedback"] == "Great control on the last set."
    assert seen["private_notes"] is None  # private notes never reach the client
    assert seen["exercises"][0]["sets"][2] == {"set_number": 3, "reps": 8, "weight_kg": 45.0,
                                               "duration_seconds": None, "distance_m": None}
    assert mine["consistency"]["total_completed"] == 1
    assert mine["consistency"]["weekly_counts"][-1] + mine["consistency"]["weekly_counts"][-2] >= 1
    # And other clients see nothing of it.
    assert s["other"].get("/me/training").json()["sessions"] == []
    assert s["other"].get(f"/workspaces/{ws}/training-sessions/{sid}").status_code == 404


def test_add_edit_remove_and_reorder_exercises(s):
    ws, lib = s["ws_id"], s["lib"]
    sid = new_session(s["trainer"], ws, s["cid"]).json()["id"]
    save(s["trainer"], ws, sid, {"exercises": bench_and_run(lib)})
    squat = {"exercise_id": lib["Back Squat"]["id"], "sets": [{"weight_kg": 60, "reps": 5}]}
    reordered = [squat, bench_and_run(lib)[0]]  # run removed, squat added first
    reordered[1]["sets"].append({"weight_kg": 47.5, "reps": 6})
    out = save(s["trainer"], ws, sid, {"exercises": reordered}).json()
    assert [e["exercise_name"] for e in out["exercises"]] == ["Back Squat", "Bench Press"]
    assert [e["position"] for e in out["exercises"]] == [0, 1]
    assert len(out["exercises"][1]["sets"]) == 4
    with_db = s["trainer"].get(f"/workspaces/{ws}/training-sessions/{sid}").json()
    assert with_db["exercises"] == out["exercises"]  # persisted, not just echoed


@pytest.mark.parametrize("exercise,sets,code", [
    ("Bench Press", [{"weight_kg": 40}], "incomplete_set"),
    ("Push-Up", [{"weight_kg": 10}], "incomplete_set"),
    ("Plank", [{"reps": 3}], "incomplete_set"),
    ("Treadmill Run", [{"reps": 3}], "incomplete_set"),
])
def test_sets_must_match_how_the_exercise_is_measured(s, exercise, sets, code):
    sid = new_session(s["trainer"], s["ws_id"], s["cid"]).json()["id"]
    response = save(s["trainer"], s["ws_id"], sid,
                    {"exercises": [{"exercise_id": s["lib"][exercise]["id"], "sets": sets}]})
    assert response.status_code == 422 and response.json()["detail"]["code"] == code


@pytest.mark.parametrize("set_body", [
    {"reps": -1}, {"reps": 1001}, {"weight_kg": -5, "reps": 5}, {"weight_kg": 1001, "reps": 5},
    {"duration_seconds": -1}, {"reps": 5, "extra": 1},
])
def test_set_values_are_validated(s, set_body):
    sid = new_session(s["trainer"], s["ws_id"], s["cid"]).json()["id"]
    response = save(s["trainer"], s["ws_id"], sid,
                    {"exercises": [{"exercise_id": s["lib"]["Bench Press"]["id"], "sets": [set_body]}]})
    assert response.status_code == 422


def test_unknown_or_foreign_exercises_are_refused(s, g):
    custom = g["trainer_a"].post(f"/workspaces/{g['ws_id']}/exercises",
                                 {"name": "Gym Secret Lift", "category": "back"}).json()
    sid = new_session(s["trainer"], s["ws_id"], s["cid"]).json()["id"]
    for eid in (custom["id"], "nope"):
        response = save(s["trainer"], s["ws_id"], sid,
                        {"exercises": [{"exercise_id": eid, "sets": [{"reps": 5}]}]})
        assert response.status_code == 422 and response.json()["detail"]["code"] == "exercise_not_found"


def test_completion_rules(s):
    ws = s["ws_id"]
    sid = new_session(s["trainer"], ws, s["cid"]).json()["id"]
    empty = act(s["trainer"], ws, sid, "complete")
    assert empty.status_code == 422 and empty.json()["detail"]["code"] == "no_exercises"
    future = new_session(s["trainer"], ws, s["cid"], starts=ahead(3)).json()
    assert future["status"] == "scheduled"
    save(s["trainer"], ws, future["id"], {"exercises": bench_and_run(s["lib"])})
    assert act(s["trainer"], ws, future["id"], "complete").status_code == 409
    assert act(s["trainer"], ws, future["id"], "missed").status_code == 409
    assert act(s["trainer"], ws, future["id"], "start").json()["status"] == "in_progress"
    bad = act(s["trainer"], ws, sid, "complete", {"attendance": "no_show"})
    assert bad.status_code == 422


def test_missed_and_cancelled_sessions(s):
    ws = s["ws_id"]
    missed = new_session(s["trainer"], ws, s["cid"]).json()["id"]
    out = act(s["trainer"], ws, missed, "missed").json()
    assert (out["status"], out["attendance"]) == ("missed", "no_show")
    assert act(s["trainer"], ws, missed, "complete").status_code == 409
    assert save(s["trainer"], ws, missed, {"notes": "x"}).status_code == 409
    # Not in the client's history until the trainer shares it.
    assert s["client"].get("/me/training").json()["sessions"] == []
    assert act(s["trainer"], ws, missed, "share").json()["shared_with_client"] is True
    assert [x["status"] for x in s["client"].get("/me/training").json()["sessions"]] == ["missed"]

    cancelled = new_session(s["trainer"], ws, s["cid"], starts=ahead(2)).json()["id"]
    out = act(s["trainer"], ws, cancelled, "cancel").json()
    assert (out["status"], out["attendance"]) == ("cancelled", "cancelled")
    draft = new_session(s["trainer"], ws, s["cid"]).json()["id"]
    assert act(s["trainer"], ws, draft, "share").status_code == 409


def test_completed_sessions_can_be_corrected_by_their_trainer(s):
    ws = s["ws_id"]
    sid = new_session(s["trainer"], ws, s["cid"]).json()["id"]
    save(s["trainer"], ws, sid, {"exercises": bench_and_run(s["lib"])})
    act(s["trainer"], ws, sid, "complete")
    out = save(s["trainer"], ws, sid, {"trainer_feedback": "Updated after review"}).json()
    assert out["trainer_feedback"] == "Updated after review" and out["status"] == "completed"
    assert save(s["trainer"], ws, sid, {"starts_at": ahead(5)}).status_code == 422


@pytest.mark.parametrize("body", [
    {"starts_at": ago(2), "duration_minutes": 2},
    {"starts_at": ago(2), "duration_minutes": 600},
    {"starts_at": ago(24 * 400), "duration_minutes": 60},
    {"starts_at": "2026-12-01T10:00:00", "duration_minutes": 60},
    {"duration_minutes": 60},
])
def test_session_time_validation(s, body):
    response = s["trainer"].post(f"/workspaces/{s['ws_id']}/training-sessions",
                                 {"client_member_id": s["cid"], **body})
    assert response.status_code == 422


def test_session_history_search_by_client_and_date(s):
    ws = s["ws_id"]
    a = new_session(s["trainer"], ws, s["cid"], starts=ago(24 * 10)).json()["id"]
    b = new_session(s["trainer"], ws, s["oid"], starts=ago(24 * 3)).json()["id"]
    c = new_session(s["trainer"], ws, s["cid"], starts=ago(2)).json()["id"]

    def ids(**params):
        return [x["id"] for x in s["trainer"].get(f"/workspaces/{ws}/training-sessions",
                                                  params=params).json()]

    assert ids() == [c, b, a]  # newest first
    assert ids(client_member_id=s["cid"]) == [c, a]
    assert ids(**{"from": ago(24 * 5)}) == [c, b]
    assert ids(**{"from": ago(24 * 12), "to": ago(24 * 5)}) == [a]
    assert ids(status="in_progress") == [c, b, a]


# --------------------------------------------------------- appointment links


def _past_confirmed_appointment(owner, ws, trainer_id, client, engine, hours_ago=3):
    owner.put(f"/workspaces/{ws}/trainers/{trainer_id}/availability", HOURS)
    a = client.post(f"/workspaces/{ws}/appointments",
                    {"trainer_member_id": trainer_id, "starts_at": ahead(2), "duration_minutes": 60})
    assert a.status_code == 201, a.text
    a = a.json()
    owner.post(f"/workspaces/{ws}/appointments/{a['id']}/approve")
    past = datetime.now(timezone.utc) - timedelta(hours=hours_ago)
    with engine.begin() as conn:
        conn.execute(text("UPDATE appointments SET starts_at = :s, ends_at = :e WHERE id = :i"),
                     {"s": past.replace(tzinfo=None),
                      "e": (past + timedelta(hours=1)).replace(tzinfo=None), "i": a["id"]})
    return a["id"]


def test_session_from_appointment_links_once_and_completes_both(s, engine):
    ws, tid = s["ws_id"], s["trainer_member"]["member_id"]
    aid = _past_confirmed_appointment(s["trainer"], ws, tid, s["client"], engine)
    summary = s["trainer"].get(f"/workspaces/{ws}/training-summary").json()
    assert [r["appointment_id"] for r in summary["to_record"]] == [aid]
    assert s["trainer"].get(f"/workspaces/{ws}/dashboard").json()["sessions_to_record"] == 1

    created = s["trainer"].post(f"/workspaces/{ws}/training-sessions", {"appointment_id": aid})
    assert created.status_code == 201
    session = created.json()
    assert session["appointment_id"] == aid and session["client_name"] == "Dina Client"
    assert session["duration_minutes"] == 60

    again = s["trainer"].post(f"/workspaces/{ws}/training-sessions", {"appointment_id": aid})
    assert again.status_code == 409
    assert again.json()["detail"] == {"code": "session_exists", "session_id": session["id"],
                                      "message": "This appointment already has a training record."}
    assert s["trainer"].get(f"/workspaces/{ws}/training-summary").json()["to_record"] == []

    save(s["trainer"], ws, session["id"], {"exercises": bench_and_run(s["lib"])})
    act(s["trainer"], ws, session["id"], "complete")
    appointment = s["trainer"].get(f"/workspaces/{ws}/appointments/{aid}").json()
    assert appointment["status"] == "completed"
    assert appointment["training_session_id"] == session["id"]
    assert appointment["attendance"] == "attended"
    assert appointment["history"][-1]["note"] == "Completed with its training record."
    with engine.connect() as conn:
        assert conn.execute(text("SELECT COUNT(*) FROM training_sessions WHERE appointment_id = :a"),
                            {"a": aid}).scalar() == 1


def test_no_show_keeps_appointment_and_records_attendance(s, engine):
    ws, tid = s["ws_id"], s["trainer_member"]["member_id"]
    aid = _past_confirmed_appointment(s["trainer"], ws, tid, s["client"], engine)
    sid = s["trainer"].post(f"/workspaces/{ws}/training-sessions", {"appointment_id": aid}).json()["id"]
    act(s["trainer"], ws, sid, "missed")
    appointment = s["trainer"].get(f"/workspaces/{ws}/appointments/{aid}").json()
    # Booked and not cancelled: the appointment stays confirmed; attendance shows the no-show.
    assert (appointment["status"], appointment["attendance"]) == ("confirmed", "no_show")
    # The client sees attendance only once the trainer shares the record.
    assert s["client"].get(f"/workspaces/{ws}/appointments/{aid}").json()["attendance"] is None


@pytest.mark.parametrize("state", ["pending", "cancelled"])
def test_only_confirmed_or_completed_appointments_can_be_recorded(s, state):
    ws, tid = s["ws_id"], s["trainer_member"]["member_id"]
    s["trainer"].put(f"/workspaces/{ws}/trainers/{tid}/availability", HOURS)
    a = s["client"].post(f"/workspaces/{ws}/appointments",
                         {"trainer_member_id": tid, "starts_at": ahead(2),
                          "duration_minutes": 60}).json()
    if state == "cancelled":
        s["trainer"].post(f"/workspaces/{ws}/appointments/{a['id']}/cancel")
    response = s["trainer"].post(f"/workspaces/{ws}/training-sessions", {"appointment_id": a["id"]})
    assert response.status_code == 409


def test_cannot_record_another_trainers_appointment(g, engine):
    ws = g["ws_id"]
    tid = g["trainer_a_member"]["member_id"]
    aid = _past_confirmed_appointment(g["trainer_a"], ws, tid, g["client_a"], engine)
    assert g["trainer_b"].post(f"/workspaces/{ws}/training-sessions",
                               {"appointment_id": aid}).status_code == 404
    assert g["manager"].post(f"/workspaces/{ws}/training-sessions",
                             {"appointment_id": aid}).status_code == 403


# --------------------------------------------------------------- permissions


def test_manual_sessions_only_for_your_own_current_clients(g, s):
    ws = g["ws_id"]
    assert new_session(g["trainer_a"], ws, g["ca"]).status_code == 201
    assert new_session(g["trainer_a"], ws, g["cb"]).status_code == 403   # trainer B's client
    assert new_session(g["trainer_a"], ws, s["cid"]).status_code == 404  # another workspace
    assert new_session(g["manager"], ws, g["ca"]).status_code == 403     # admins don't record
    assert new_session(g["client_a"], ws, g["ca"]).status_code == 403
    trainer_b_member = g["trainer_b_member"]["member_id"]
    assert new_session(g["trainer_a"], ws, trainer_b_member).status_code == 404  # not a client
    # After reassignment the old trainer can no longer start new records.
    g["manager"].put(f"/workspaces/{ws}/clients/{g['ca']}/trainer",
                     {"trainer_member_id": trainer_b_member})
    assert new_session(g["trainer_a"], ws, g["ca"]).status_code == 403
    assert new_session(g["trainer_b"], ws, g["ca"]).status_code == 201


def test_clients_and_other_staff_cannot_change_records(g):
    ws = g["ws_id"]
    sid = new_session(g["trainer_a"], ws, g["ca"]).json()["id"]
    save(g["trainer_a"], ws, sid, {"exercises": bench_and_run(g["lib"])})
    act(g["trainer_a"], ws, sid, "complete")
    for person, status in [(g["client_a"], 403), (g["trainer_b"], 404), (g["manager"], 403),
                           (g["owner"], 403), (g["client_b"], 404)]:
        assert save(person, ws, sid, {"notes": "hacked"}).status_code == status, person.email
        for action in ("cancel", "share", "missed"):
            assert act(person, ws, sid, action).status_code == status
    assert g["trainer_a"].get(f"/workspaces/{ws}/training-sessions/{sid}").json()["notes"] == ""


def test_gym_admins_see_activity_but_not_private_notes_unless_allowed(g):
    ws = g["ws_id"]
    for trainer, client, who in ((g["trainer_a"], g["ca"], "a"), (g["trainer_b"], g["cb"], "b")):
        sid = new_session(trainer, ws, client).json()["id"]
        save(trainer, ws, sid, {"exercises": bench_and_run(g["lib"]), "private_notes": f"secret {who}"})
        act(trainer, ws, sid, "complete")
    missed = new_session(g["trainer_b"], ws, g["cb"]).json()["id"]
    act(g["trainer_b"], ws, missed, "missed")

    listed = g["manager"].get(f"/workspaces/{ws}/training-sessions").json()
    assert len(listed) == 3 and all(x["private_notes"] is None for x in listed)
    detail = g["owner"].get(f"/workspaces/{ws}/training-sessions/{listed[0]['id']}").json()
    assert detail["private_notes"] is None and detail["can_edit"] is False
    by_trainer = g["manager"].get(f"/workspaces/{ws}/training-sessions",
                                  params={"trainer_member_id": g["trainer_b_member"]["member_id"]}).json()
    assert len(by_trainer) == 2
    by_client = g["manager"].get(f"/workspaces/{ws}/training-sessions",
                                 params={"client_member_id": g["ca"]}).json()
    assert [x["client_name"] for x in by_client] == ["Gina A"]

    summary = g["manager"].get(f"/workspaces/{ws}/training-summary").json()
    assert (summary["total"], summary["completed"], summary["missed"]) == (3, 2, 1)
    assert (summary["attended"], summary["no_show"]) == (2, 1)
    assert summary["attendance_rate"] == round(2 / 3, 3)
    trainers = {r["name"]: (r["completed"], r["missed"]) for r in summary["by_trainer"]}
    assert trainers == {"Adam Trainer": (1, 0), "Bella Trainer": (1, 1)}
    assert {r["name"] for r in summary["by_client"]} == {"Gina A", "Greg B"}

    # Managers cannot grant themselves access; the owner can.
    assert g["manager"].patch(f"/workspaces/{ws}/training-settings",
                              {"admins_see_private_notes": True}).status_code == 403
    out = g["owner"].patch(f"/workspaces/{ws}/training-settings", {"admins_see_private_notes": True})
    assert out.status_code == 200 and out.json()["admins_see_private_notes"] is True
    assert g["manager"].get(f"/workspaces/{ws}").json()["admins_see_private_notes"] is True
    notes = {x["private_notes"] for x in g["manager"].get(f"/workspaces/{ws}/training-sessions").json()}
    assert notes == {"secret a", "secret b", ""}
    # Trainers never see each other's records, private or not.
    assert {x["trainer_name"] for x in g["trainer_a"].get(
        f"/workspaces/{ws}/training-sessions").json()} == {"Adam Trainer"}


def test_trainer_summary_is_their_own(g):
    ws = g["ws_id"]
    sid = new_session(g["trainer_b"], ws, g["cb"]).json()["id"]
    act(g["trainer_b"], ws, sid, "missed")
    assert g["trainer_a"].get(f"/workspaces/{ws}/training-summary").json()["total"] == 0
    assert g["client_a"].get(f"/workspaces/{ws}/training-summary").status_code == 403


def test_cross_workspace_isolation(g, s):
    gid = new_session(g["trainer_a"], g["ws_id"], g["ca"]).json()["id"]
    sid = new_session(s["trainer"], s["ws_id"], s["cid"]).json()["id"]
    for person in (g["owner"], g["manager"], g["trainer_a"], g["client_a"]):
        assert person.get(f"/workspaces/{s['ws_id']}/training-sessions").status_code == 404
        assert person.get(f"/workspaces/{s['ws_id']}/training-sessions/{sid}").status_code == 404
        assert person.get(f"/workspaces/{s['ws_id']}/exercises").status_code == 404
        # Own workspace in the path, foreign session id inside it.
        assert person.get(f"/workspaces/{g['ws_id']}/training-sessions/{sid}").status_code == 404
        assert save(person, g["ws_id"], sid, {"notes": "x"}).status_code == 404
    assert s["trainer"].get(f"/workspaces/{g['ws_id']}/training-sessions/{gid}").status_code == 404


def test_records_survive_relationship_changes(g):
    """History stays with the workspace: a released client's completed
    sessions remain visible to the trainer who recorded them and to the gym."""
    ws = g["ws_id"]
    sid = new_session(g["trainer_a"], ws, g["ca"]).json()["id"]
    save(g["trainer_a"], ws, sid, {"exercises": bench_and_run(g["lib"])})
    act(g["trainer_a"], ws, sid, "complete")
    g["trainer_a"].post(f"/workspaces/{ws}/clients/{g['ca']}/release")
    assert g["trainer_a"].get(f"/workspaces/{ws}/training-sessions/{sid}").status_code == 200
    assert g["manager"].get(f"/workspaces/{ws}/training-sessions/{sid}").status_code == 200
    assert len(g["client_a"].get("/me/training").json()["sessions"]) == 1


def test_data_persists_across_a_new_api_instance(s, engine):
    """Records live in the database, not in process memory."""
    from sqlalchemy.orm import sessionmaker
    from app.models import ExerciseSet, TrainingSession
    sid = new_session(s["trainer"], s["ws_id"], s["cid"]).json()["id"]
    save(s["trainer"], s["ws_id"], sid, {"exercises": bench_and_run(s["lib"])})
    with sessionmaker(bind=engine)() as fresh:
        stored = fresh.get(TrainingSession, sid)
        assert [e.exercise_name for e in stored.exercises] == ["Bench Press", "Treadmill Run"]
        assert fresh.query(ExerciseSet).count() == 4


def test_dashboard_training_counts(s):
    ws = s["ws_id"]
    done = new_session(s["trainer"], ws, s["cid"]).json()["id"]
    save(s["trainer"], ws, done, {"exercises": bench_and_run(s["lib"])})
    act(s["trainer"], ws, done, "complete")
    new_session(s["trainer"], ws, s["oid"])
    dash = s["trainer"].get(f"/workspaces/{ws}/dashboard").json()
    assert (dash["sessions_completed_30d"], dash["draft_sessions"]) == (1, 1)
