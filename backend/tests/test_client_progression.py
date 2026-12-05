"""Client fitness progression: measurements, strength history, goals,
progress notes, private photos with consent, and gym analytics."""

import base64
import struct
import zlib
from datetime import date, datetime, timedelta, timezone
from zoneinfo import ZoneInfo

import pytest
from sqlalchemy import text

from conftest import accept, invite

KL = ZoneInfo("Asia/Kuala_Lumpur")


def today() -> date:
    return datetime.now(KL).date()


def days_ago(n: int) -> str:
    return (today() - timedelta(days=n)).isoformat()


def png_bytes(note: bytes = b"GPS 3.14,101.69") -> bytes:
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0))
            + chunk(b"tEXt", note) + chunk(b"IDAT", zlib.compress(b"\x00\xff\x00\x00"))
            + chunk(b"IEND", b""))


def jpeg_bytes() -> bytes:
    def seg(marker, data):
        return b"\xff" + bytes([marker]) + struct.pack(">H", len(data) + 2) + data
    return (b"\xff\xd8" + seg(0xE0, b"JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00")
            + seg(0xE1, b"Exif\x00\x00GPS-LAT-3.14") + seg(0xDA, b"\x01\x01\x00\x00\x3f\x00")
            + b"\x12\x34\xff\xd9")


def b64(data: bytes) -> str:
    return base64.b64encode(data).decode()


def P(ws, cid, path=""):
    return f"/workspaces/{ws}/clients/{cid}/progress{path}"


def client_id(person, ws, email):
    return next(c["member_id"] for c in person.get(f"/workspaces/{ws}/clients").json()
                if c["email"] == email)


@pytest.fixture
def s(solo, actor):
    ws = solo["ws"]["id"]
    client = actor("pgclient", "Dina Client")
    accept(client, invite(solo["trainer"], ws, client.email, "client")["id"])
    other = actor("pgother", "Omar Other")
    accept(other, invite(solo["trainer"], ws, other.email, "client")["id"])
    lib = {e["name"]: e for e in solo["trainer"].get(f"/workspaces/{ws}/exercises").json()}
    return {**solo, "ws_id": ws, "client": client, "other": other, "lib": lib,
            "cid": client_id(solo["trainer"], ws, client.email),
            "oid": client_id(solo["trainer"], ws, other.email)}


@pytest.fixture
def g(gym, actor):
    ws = gym["ws"]["id"]
    a, b = actor("pga", "Gina A"), actor("pgb", "Greg B")
    accept(a, invite(gym["trainer_a"], ws, a.email, "client")["id"])
    accept(b, invite(gym["trainer_b"], ws, b.email, "client")["id"])
    lib = {e["name"]: e for e in gym["trainer_a"].get(f"/workspaces/{ws}/exercises").json()}
    return {**gym, "ws_id": ws, "client_a": a, "client_b": b, "lib": lib,
            "ca": client_id(gym["manager"], ws, a.email), "cb": client_id(gym["manager"], ws, b.email)}


def measure(person, ws, cid, days, **values):
    response = person.post(P(ws, cid, "/measurements"), {"measured_on": days_ago(days), **values})
    assert response.status_code == 201, response.text
    return response.json()


def record_session(trainer, ws, cid, days, exercises):
    start = (datetime.now(timezone.utc) - timedelta(days=days)).replace(hour=2, minute=0, second=0,
                                                                         microsecond=0)
    sid = trainer.post(f"/workspaces/{ws}/training-sessions",
                       {"client_member_id": cid, "starts_at": start.isoformat(),
                        "duration_minutes": 60}).json()["id"]
    saved = trainer.put(f"/workspaces/{ws}/training-sessions/{sid}", {"exercises": exercises})
    assert saved.status_code == 200, saved.text
    assert trainer.post(f"/workspaces/{ws}/training-sessions/{sid}/complete").status_code == 200
    return sid


def bench(lib, sets):
    return {"exercise_id": lib["Bench Press"]["id"],
            "sets": [{"weight_kg": w, "reps": r} for w, r in sets]}


# =========================================================== A. measurements


def test_measurements_are_kept_as_history(s):
    ws, cid = s["ws_id"], s["cid"]
    first = measure(s["trainer"], ws, cid, 30, weight_kg=82.5, body_fat_pct=24, waist_cm=92,
                    notes="Baseline")
    measure(s["trainer"], ws, cid, 15, weight_kg=81.0, body_fat_pct=23.1)
    latest = measure(s["trainer"], ws, cid, 1, weight_kg=79.4, waist_cm=89.5, chest_cm=101,
                     arm_left_cm=34, arm_right_cm=34.5, thigh_left_cm=58, thigh_right_cm=58.5,
                     hip_cm=100)
    rows = s["trainer"].get(P(ws, cid, "/measurements")).json()
    assert [r["weight_kg"] for r in rows] == [82.5, 81.0, 79.4]  # oldest first, none overwritten
    assert rows[0]["notes"] == "Baseline" and rows[0]["id"] == first["id"]
    assert latest["recorded_by_role"] == "trainer" and latest["recorded_by_name"] == "Sam Solo"

    overview = s["trainer"].get(P(ws, cid, "/overview")).json()
    weight = overview["latest"]["weight_kg"]
    assert (weight["value"], weight["previous"]) == (79.4, 81.0)
    assert overview["latest"]["body_fat_pct"]["value"] == 23.1  # latest where recorded
    assert overview["latest"]["waist_cm"]["previous"] == 92
    assert overview["latest_measurement_date"] == days_ago(1)
    assert overview["measurement_count"] == 3

    in_range = s["trainer"].get(P(ws, cid, "/measurements"),
                                params={"from": days_ago(20), "to": days_ago(5)}).json()
    assert [r["weight_kg"] for r in in_range] == [81.0]


def test_client_entries_are_identified_and_editable_only_by_their_author(s, engine):
    ws, cid = s["ws_id"], s["cid"]
    mine = measure(s["client"], ws, cid, 2, weight_kg=80.2, notes="Home scales")
    theirs = measure(s["trainer"], ws, cid, 1, weight_kg=80.0)
    rows = {r["id"]: r for r in s["client"].get(P(ws, cid, "/measurements")).json()}
    assert rows[mine["id"]]["recorded_by_role"] == "client" and rows[mine["id"]]["can_edit"]
    assert rows[theirs["id"]]["recorded_by_role"] == "trainer" and not rows[theirs["id"]]["can_edit"]

    # Each side can only correct its own entries; corrections keep the old values.
    assert s["client"].put(P(ws, cid, f"/measurements/{theirs['id']}"),
                           {"measured_on": days_ago(1), "weight_kg": 70}).status_code == 403
    assert s["trainer"].put(P(ws, cid, f"/measurements/{mine['id']}"),
                            {"measured_on": days_ago(2), "weight_kg": 70}).status_code == 403
    fixed = s["client"].put(P(ws, cid, f"/measurements/{mine['id']}"),
                            {"measured_on": days_ago(2), "weight_kg": 80.8, "notes": "Typo"})
    assert fixed.status_code == 200 and fixed.json()["weight_kg"] == 80.8
    with engine.connect() as conn:
        details = conn.execute(text(
            "SELECT details FROM audit_log WHERE action = 'measurement.corrected'")).scalar()
    assert '"weight_kg": 80.2' in details  # the previous value is preserved

    assert s["trainer"].delete(P(ws, cid, f"/measurements/{mine['id']}")).status_code == 403
    assert s["client"].delete(P(ws, cid, f"/measurements/{mine['id']}")).status_code == 204
    assert [r["id"] for r in s["client"].get(P(ws, cid, "/measurements")).json()] == [theirs["id"]]
    with engine.connect() as conn:  # soft delete: the row still exists for audit
        assert conn.execute(text("SELECT COUNT(*) FROM body_measurements")).scalar() == 2


@pytest.mark.parametrize("body", [
    {"measured_on": "2026-01-01"},                                   # no values
    {"measured_on": "2026-01-01", "weight_kg": 5},
    {"measured_on": "2026-01-01", "body_fat_pct": 90},
    {"measured_on": "2026-01-01", "waist_cm": 400},
    {"measured_on": "2026-01-01", "weight_kg": 80, "height": 180},   # unknown field
])
def test_measurement_validation(s, body):
    assert s["trainer"].post(P(s["ws_id"], s["cid"], "/measurements"), body).status_code == 422


def test_future_measurements_are_refused(s):
    tomorrow = (today() + timedelta(days=2)).isoformat()
    response = s["trainer"].post(P(s["ws_id"], s["cid"], "/measurements"),
                                 {"measured_on": tomorrow, "weight_kg": 80})
    assert response.status_code == 422


# ===================================================== B. strength progression


def test_strength_history_matches_the_spec_example(s):
    ws, cid, lib = s["ws_id"], s["cid"], s["lib"]
    record_session(s["trainer"], ws, cid, 21, [bench(lib, [(40, 12)] * 3)])
    record_session(s["trainer"], ws, cid, 14, [bench(lib, [(45, 10)] * 3)])
    record_session(s["trainer"], ws, cid, 7, [bench(lib, [(50, 8)] * 3)])

    done = s["client"].get(P(ws, cid, "/exercises")).json()
    assert [(e["exercise_name"], e["sessions"]) for e in done] == [("Bench Press", 3)]
    h = s["client"].get(P(ws, cid, f"/exercises/{lib['Bench Press']['id']}")).json()
    assert [(r["sets"], r["reps"], r["top_weight_kg"]) for r in h["sessions"]] == [
        (3, 36, 40.0), (3, 30, 45.0), (3, 24, 50.0)]
    assert [r["volume_kg"] for r in h["sessions"]] == [1440.0, 1350.0, 1200.0]
    summary = h["summary"]
    assert (summary["previous"], summary["current"], summary["best"]) == (45.0, 50.0, 50.0)
    assert summary["best_volume_kg"] == 1440.0
    assert summary["best_estimated_1rm_kg"] == round(50 * (1 + 8 / 30), 1)
    assert [r["value"] for r in h["records"]] == [40.0, 45.0, 50.0]  # each a new personal best


def test_personal_records_only_when_beaten(s):
    ws, cid, lib = s["ws_id"], s["cid"], s["lib"]
    for days, sets in [(28, [(60, 5)]), (21, [(55, 8)]), (14, [(62.5, 3), (60, 5)]), (7, [(62.5, 2)])]:
        record_session(s["trainer"], ws, cid, days, [bench(lib, sets)])
    h = s["trainer"].get(P(ws, cid, f"/exercises/{lib['Bench Press']['id']}")).json()
    assert [r["value"] for r in h["records"]] == [60.0, 62.5]  # a tie is not a new record
    assert h["summary"]["current"] == 62.5 and h["summary"]["previous"] == 62.5


def test_incompatible_records_are_not_compared(s, engine):
    """A run is measured by distance and is never mixed with bench press;
    and if an exercise's recorded measure differs, those sessions are left out."""
    ws, cid, lib = s["ws_id"], s["cid"], s["lib"]
    record_session(s["trainer"], ws, cid, 10, [
        bench(lib, [(40, 10)]),
        {"exercise_id": lib["Treadmill Run"]["id"], "sets": [{"duration_seconds": 1200, "distance_m": 3000}]}])
    sid = record_session(s["trainer"], ws, cid, 5, [bench(lib, [(45, 10)])])
    with engine.begin() as conn:  # simulate an older record logged with another measure
        conn.execute(text("UPDATE session_exercises SET measure = 'reps' WHERE session_id = :s"),
                     {"s": sid})
    h = s["trainer"].get(P(ws, cid, f"/exercises/{lib['Bench Press']['id']}")).json()
    assert h["measure"] == "reps" and h["excluded"] == 1 and len(h["sessions"]) == 1
    run = s["trainer"].get(P(ws, cid, f"/exercises/{lib['Treadmill Run']['id']}")).json()
    assert run["summary"]["metric"] == "distance_m" and run["summary"]["best"] == 3000


def test_drafts_and_other_clients_do_not_count(s):
    ws, lib = s["ws_id"], s["lib"]
    draft = s["trainer"].post(f"/workspaces/{ws}/training-sessions",
                              {"client_member_id": s["cid"], "duration_minutes": 60,
                               "starts_at": (datetime.now(timezone.utc) - timedelta(hours=3)).isoformat()}).json()
    s["trainer"].put(f"/workspaces/{ws}/training-sessions/{draft['id']}",
                     {"exercises": [bench(lib, [(100, 1)])]})
    record_session(s["trainer"], ws, s["oid"], 3, [bench(lib, [(120, 1)])])
    h = s["trainer"].get(P(ws, s["cid"], f"/exercises/{lib['Bench Press']['id']}")).json()
    assert h["sessions"] == [] and h["summary"] is None


# ============================================================ C. fitness goals


def test_goals_compute_progress_from_real_data(s):
    ws, cid, lib = s["ws_id"], s["cid"], s["lib"]
    measure(s["trainer"], ws, cid, 30, weight_kg=85, body_fat_pct=25, waist_cm=95)
    record_session(s["trainer"], ws, cid, 20, [bench(lib, [(50, 5)])])

    def create(body):
        r = s["trainer"].post(P(ws, cid, "/goals"), body)
        assert r.status_code == 201, r.text
        return r.json()

    weight = create({"category": "body_weight", "title": "Reach 80 kg", "target_value": 80,
                     "start_date": days_ago(31)})
    assert weight["start_value"] == 85 and weight["unit"] == "kg"  # start taken from latest data
    strength = create({"category": "strength", "title": "Bench 60 kg", "target_value": 60,
                       "exercise_id": lib["Bench Press"]["id"], "start_date": days_ago(25)})
    sessions = create({"category": "sessions", "title": "12 sessions", "target_value": 12,
                       "start_date": days_ago(25)})
    general = create({"category": "general", "title": "Touch toes", "description": "Flexibility"})
    assert general["progress_pct"] is None  # no numbers, no percentage

    measure(s["trainer"], ws, cid, 1, weight_kg=82.5)
    record_session(s["trainer"], ws, cid, 2, [bench(lib, [(55, 5)])])
    goals = {x["title"]: x for x in s["trainer"].get(P(ws, cid, "/goals")).json()}
    assert goals["Reach 80 kg"]["current_value"] == 82.5
    assert goals["Reach 80 kg"]["progress_pct"] == 50.0       # 85 -> 82.5 of 85 -> 80
    assert goals["Bench 60 kg"]["start_value"] == 50.0
    assert goals["Bench 60 kg"]["progress_pct"] == 50.0       # 50 -> 55 of 50 -> 60
    assert goals["12 sessions"]["current_value"] == 2.0
    assert goals["12 sessions"]["progress_pct"] == round(2 / 12 * 100, 1)
    assert goals["Touch toes"]["current_value"] is None


def test_goal_updates_statuses_and_history(s):
    ws, cid = s["ws_id"], s["cid"]
    goal = s["trainer"].post(P(ws, cid, "/goals"), {
        "category": "general", "title": "Run 5 km", "unit": "km", "start_value": 0,
        "target_value": 5, "target_date": (today() + timedelta(days=60)).isoformat()}).json()
    out = s["trainer"].patch(P(ws, cid, f"/goals/{goal['id']}"),
                             {"manual_value": 3, "note": "Ran 3 km non-stop"}).json()
    assert out["progress_pct"] == 60.0
    out = s["trainer"].patch(P(ws, cid, f"/goals/{goal['id']}"), {"status": "paused",
                                                                   "note": "Injury"}).json()
    assert out["status"] == "paused"
    out = s["client"].post(P(ws, cid, f"/goals/{goal['id']}/notes"), {"note": "Feeling better"}).json()
    out = s["trainer"].patch(P(ws, cid, f"/goals/{goal['id']}"), {"status": "completed"}).json()
    assert out["status"] == "completed" and out["completed_at"]
    history = [(u["note"], u["from_status"], u["to_status"]) for u in out["updates"]]
    assert history == [("Goal created.", None, "in_progress"), ("Ran 3 km non-stop", None, None),
                       ("Injury", "in_progress", "paused"), ("Feeling better", None, None),
                       ("", "paused", "completed")]
    cancelled = s["trainer"].post(P(ws, cid, "/goals"), {"category": "general", "title": "Old idea"}).json()
    assert s["trainer"].patch(P(ws, cid, f"/goals/{cancelled['id']}"),
                              {"status": "cancelled"}).json()["status"] == "cancelled"
    overview = s["client"].get(P(ws, cid, "/overview")).json()
    assert (overview["active_goals"], overview["completed_goals"]) == (0, 1)


@pytest.mark.parametrize("body,code", [
    ({"category": "body_weight", "title": "No target"}, "target_required"),
    ({"category": "strength", "title": "Bench", "target_value": 60}, "exercise_not_found"),
    ({"category": "general", "title": "Bad dates", "start_date": "2026-12-10",
      "target_date": "2026-12-01"}, "bad_dates"),
])
def test_goal_validation(s, body, code):
    response = s["trainer"].post(P(s["ws_id"], s["cid"], "/goals"), body)
    assert response.status_code == 422 and response.json()["detail"]["code"] == code


def test_strength_goal_needs_a_weighted_exercise(s):
    response = s["trainer"].post(P(s["ws_id"], s["cid"], "/goals"), {
        "category": "strength", "title": "Run", "target_value": 5,
        "exercise_id": s["lib"]["Treadmill Run"]["id"]})
    assert response.json()["detail"]["code"] == "not_weighted"


def test_measured_goals_cannot_be_set_by_hand(s):
    measure(s["trainer"], s["ws_id"], s["cid"], 2, weight_kg=80)
    goal = s["trainer"].post(P(s["ws_id"], s["cid"], "/goals"),
                             {"category": "body_weight", "title": "75", "target_value": 75}).json()
    response = s["trainer"].patch(P(s["ws_id"], s["cid"], f"/goals/{goal['id']}"), {"manual_value": 70})
    assert response.json()["detail"]["code"] == "not_manual"


def test_clients_cannot_create_or_edit_goals(s):
    ws, cid = s["ws_id"], s["cid"]
    assert s["client"].post(P(ws, cid, "/goals"), {"category": "general", "title": "Mine"}).status_code == 403
    goal = s["trainer"].post(P(ws, cid, "/goals"), {"category": "general", "title": "Theirs"}).json()
    assert s["client"].patch(P(ws, cid, f"/goals/{goal['id']}"), {"status": "completed"}).status_code == 403


# ================================================================= notes


def test_progress_notes_visibility(s):
    ws, cid = s["ws_id"], s["cid"]
    s["trainer"].post(P(ws, cid, "/notes"), {"body": "Great squat depth this month."})
    s["trainer"].post(P(ws, cid, "/notes"), {"body": "Check sleep habits.", "visible_to_client": False})
    assert len(s["trainer"].get(P(ws, cid, "/notes")).json()) == 2
    assert [n["body"] for n in s["client"].get(P(ws, cid, "/notes")).json()] == [
        "Great squat depth this month."]
    assert s["client"].post(P(ws, cid, "/notes"), {"body": "x"}).status_code == 403


# ========================================================= D. progress photos


def test_photos_need_consent_and_are_cleaned_and_private(s, engine, _private_photo_dir):
    ws, cid = s["ws_id"], s["cid"]
    photo = {"view": "front", "taken_on": days_ago(3), "image_base64": b64(png_bytes())}
    refused = s["trainer"].post(P(ws, cid, "/photos"), photo)
    assert refused.status_code == 403 and refused.json()["detail"]["code"] == "consent_required"
    assert s["trainer"].get(P(ws, cid, "/photos")).status_code == 403
    # Only the client can give consent.
    assert s["trainer"].put(P(ws, cid, "/consent"), {"granted": True}).status_code == 403
    assert s["client"].put(P(ws, cid, "/consent"), {"granted": True}).json()["progress_photos"] is True

    up = s["trainer"].post(P(ws, cid, "/photos"), photo)
    assert up.status_code == 201, up.text
    meta = up.json()
    assert (meta["content_type"], meta["uploaded_by_role"]) == ("image/png", "trainer")
    assert "url" not in meta  # never a public link

    image = s["client"].get(P(ws, cid, f"/photos/{meta['id']}/image"))
    assert image.status_code == 200 and image.headers["content-type"] == "image/png"
    assert image.headers["cache-control"] == "private, no-store"
    assert b"GPS" not in image.content and image.content.startswith(b"\x89PNG")
    # Stored file is the cleaned one, under a random key, not in any public folder.
    files = list(_private_photo_dir.root.rglob("*"))
    stored = [f for f in files if f.is_file()]
    assert len(stored) == 1 and b"GPS" not in stored[0].read_bytes()
    with engine.connect() as conn:
        key = conn.execute(text("SELECT storage_key FROM progress_photos")).scalar()
        actions = {r[0] for r in conn.execute(text("SELECT action FROM audit_log"))}
    assert stored[0].name == key and len(key) == 40
    assert {"consent.granted", "photo.uploaded"} <= actions


def test_jpeg_metadata_is_stripped(s):
    ws, cid = s["ws_id"], s["cid"]
    s["client"].put(P(ws, cid, "/consent"), {"granted": True})
    meta = s["client"].post(P(ws, cid, "/photos"), {"view": "side", "taken_on": days_ago(1),
                                                    "image_base64": b64(jpeg_bytes())}).json()
    image = s["trainer"].get(P(ws, cid, f"/photos/{meta['id']}/image")).content
    assert b"Exif" not in image and image.startswith(b"\xff\xd8") and image.endswith(b"\xff\xd9")


@pytest.mark.parametrize("payload,status", [
    (b"GIF89a fake", 422), (b"\x89PNG\r\n\x1a\nbroken", 422), (b"<svg onload=alert(1)>", 422),
])
def test_only_real_images_are_accepted(s, payload, status):
    s["client"].put(P(s["ws_id"], s["cid"], "/consent"), {"granted": True})
    response = s["client"].post(P(s["ws_id"], s["cid"], "/photos"),
                                {"view": "front", "taken_on": days_ago(1), "image_base64": b64(payload)})
    assert response.status_code == status


def test_gallery_comparison_and_deletion_rules(s, _private_photo_dir):
    ws, cid = s["ws_id"], s["cid"]
    s["client"].put(P(ws, cid, "/consent"), {"granted": True})
    early = s["client"].post(P(ws, cid, "/photos"), {"view": "front", "taken_on": days_ago(60),
                                                     "image_base64": b64(png_bytes(b"a"))}).json()
    later = s["trainer"].post(P(ws, cid, "/photos"), {"view": "front", "taken_on": days_ago(1),
                                                      "image_base64": b64(png_bytes(b"b"))}).json()
    custom = s["client"].post(P(ws, cid, "/photos"), {"view": "custom", "custom_label": "Posing",
                                                      "taken_on": days_ago(30),
                                                      "image_base64": b64(png_bytes(b"c"))}).json()
    gallery = s["client"].get(P(ws, cid, "/photos")).json()
    assert [p["id"] for p in gallery] == [early["id"], custom["id"], later["id"]]  # chronological
    assert gallery[1]["custom_label"] == "Posing"
    # Trainers may delete only what they uploaded; clients may delete any of theirs.
    assert s["trainer"].delete(P(ws, cid, f"/photos/{early['id']}")).status_code == 403
    assert s["trainer"].delete(P(ws, cid, f"/photos/{later['id']}")).status_code == 204
    assert s["client"].delete(P(ws, cid, f"/photos/{early['id']}")).status_code == 204
    assert [p["id"] for p in s["client"].get(P(ws, cid, "/photos")).json()] == [custom["id"]]
    assert len([f for f in _private_photo_dir.root.rglob("*") if f.is_file()]) == 1
    assert s["client"].get(P(ws, cid, f"/photos/{early['id']}/image")).status_code == 404


def test_withdrawing_consent_blocks_trainer_and_can_erase_photos(s, _private_photo_dir):
    ws, cid = s["ws_id"], s["cid"]
    s["client"].put(P(ws, cid, "/consent"), {"granted": True})
    photo = s["client"].post(P(ws, cid, "/photos"), {"view": "back", "taken_on": days_ago(2),
                                                     "image_base64": b64(png_bytes())}).json()
    s["client"].put(P(ws, cid, "/consent"), {"granted": False})
    assert s["trainer"].get(P(ws, cid, f"/photos/{photo['id']}/image")).status_code == 403
    assert s["client"].get(P(ws, cid, f"/photos/{photo['id']}/image")).status_code == 200
    s["client"].put(P(ws, cid, "/consent"), {"granted": False, "delete_photos": True})
    assert s["client"].get(P(ws, cid, "/photos")).json() == []
    assert not [f for f in _private_photo_dir.root.rglob("*") if f.is_file()]


def test_photos_are_erased_when_the_client_leaves(s, _private_photo_dir):
    ws, cid = s["ws_id"], s["cid"]
    s["client"].put(P(ws, cid, "/consent"), {"granted": True})
    s["client"].post(P(ws, cid, "/photos"), {"view": "front", "taken_on": days_ago(2),
                                             "image_base64": b64(png_bytes())})
    s["client"].post(f"/me/workspaces/{ws}/leave")
    assert not [f for f in _private_photo_dir.root.rglob("*") if f.is_file()]


def test_trainer_photo_views_are_audited(s, engine):
    ws, cid = s["ws_id"], s["cid"]
    s["client"].put(P(ws, cid, "/consent"), {"granted": True})
    photo = s["client"].post(P(ws, cid, "/photos"), {"view": "front", "taken_on": days_ago(2),
                                                     "image_base64": b64(png_bytes())}).json()
    s["trainer"].get(P(ws, cid, f"/photos/{photo['id']}/image"))
    s["client"].get(P(ws, cid, f"/photos/{photo['id']}/image"))
    with engine.connect() as conn:
        views = conn.execute(text("SELECT COUNT(*) FROM audit_log WHERE action = 'photo.viewed'")).scalar()
    assert views == 1  # trainer views are logged; the client's own are not


# ================================================================ E. security


def test_only_the_client_and_their_trainer_see_progress(g):
    ws, ca = g["ws_id"], g["ca"]
    allowed = [(g["client_a"], 200), (g["trainer_a"], 200)]
    refused = [(g["trainer_b"], 403), (g["manager"], 403), (g["owner"], 403), (g["client_b"], 403)]
    for path in ["/overview", "/measurements", "/exercises", "/goals", "/notes", "/consent"]:
        for person, status in allowed + refused:
            assert person.get(P(ws, ca, path)).status_code == status, (person.email, path)
    refused_write = [g["trainer_b"], g["manager"], g["owner"], g["client_b"]]
    for person in refused_write:
        assert person.post(P(ws, ca, "/measurements"),
                           {"measured_on": days_ago(1), "weight_kg": 70}).status_code == 403
    # The admin message explains why, without data.
    message = g["manager"].get(P(ws, ca, "/overview")).json()["detail"]["message"]
    assert "private" in message


def test_access_follows_reassignment(g):
    ws, ca = g["ws_id"], g["ca"]
    measure(g["trainer_a"], ws, ca, 3, weight_kg=70)
    g["manager"].put(f"/workspaces/{ws}/clients/{ca}/trainer",
                     {"trainer_member_id": g["trainer_b_member"]["member_id"]})
    assert g["trainer_a"].get(P(ws, ca, "/measurements")).status_code == 403
    rows = g["trainer_b"].get(P(ws, ca, "/measurements")).json()
    assert [r["weight_kg"] for r in rows] == [70]  # history stays with the client


def test_cross_workspace_progress_is_invisible(g, s, engine):
    before = engine.connect().execute(text("SELECT COUNT(*) FROM body_measurements")).scalar()
    for person in (g["trainer_a"], g["manager"], g["client_a"]):
        for path in ["/overview", "/measurements", "/goals", "/photos"]:
            assert person.get(P(s["ws_id"], s["cid"], path)).status_code == 404
        # Own workspace in the path, foreign client id inside it.
        assert person.get(P(g["ws_id"], s["cid"], "/overview")).status_code == 404
        assert person.post(P(g["ws_id"], s["cid"], "/measurements"),
                           {"measured_on": days_ago(1), "weight_kg": 70}).status_code == 404
    s["client"].put(P(s["ws_id"], s["cid"], "/consent"), {"granted": True})
    photo = s["client"].post(P(s["ws_id"], s["cid"], "/photos"),
                             {"view": "front", "taken_on": days_ago(1), "image_base64": b64(png_bytes())}).json()
    # A photo id from another client cannot be read through your own client path.
    g["client_a"].put(P(g["ws_id"], g["ca"], "/consent"), {"granted": True})
    assert g["client_a"].get(P(g["ws_id"], g["ca"], f"/photos/{photo['id']}/image")).status_code == 404
    assert s["other"].get(P(s["ws_id"], s["cid"], f"/photos/{photo['id']}/image")).status_code == 403
    after = engine.connect().execute(text("SELECT COUNT(*) FROM body_measurements")).scalar()
    assert before == after


def test_ids_from_another_client_are_refused(s):
    ws = s["ws_id"]
    m = measure(s["trainer"], ws, s["cid"], 2, weight_kg=80)
    goal = s["trainer"].post(P(ws, s["cid"], "/goals"), {"category": "general", "title": "Mobility"}).json()
    assert s["trainer"].put(P(ws, s["oid"], f"/measurements/{m['id']}"),
                            {"measured_on": days_ago(2), "weight_kg": 81}).status_code == 404
    assert s["trainer"].get(P(ws, s["oid"], f"/goals/{goal['id']}")).status_code == 404


# ============================================================== gym analytics


def test_gym_analytics_are_totals_only(g):
    ws, lib = g["ws_id"], g["lib"]
    record_session(g["trainer_a"], ws, g["ca"], 3, [bench(lib, [(40, 10)])])
    record_session(g["trainer_a"], ws, g["ca"], 10, [bench(lib, [(40, 10)])])
    measure(g["trainer_a"], ws, g["ca"], 1, weight_kg=72)
    g["trainer_a"].post(P(ws, g["ca"], "/goals"), {"category": "body_weight", "title": "70",
                                                   "target_value": 70})
    done = g["trainer_b"].post(P(ws, g["cb"], "/goals"), {"category": "general", "title": "Habit"}).json()
    g["trainer_b"].patch(P(ws, g["cb"], f"/goals/{done['id']}"), {"status": "completed"})

    for person in (g["owner"], g["manager"]):
        a = person.get(f"/workspaces/{ws}/progress-analytics").json()
        assert (a["total_clients"], a["clients_trained_30d"]) == (2, 1)
        assert (a["clients_with_active_goals"], a["active_goals"], a["completed_goals"]) == (1, 1, 1)
        assert a["sessions_completed_30d"] == 2 and a["avg_sessions_per_active_client_30d"] == 2.0
        assert len(a["weekly_completed"]) == 8 and sum(a["weekly_completed"]) == 2
        rows = {r["name"]: r for r in a["trainers"]}
        assert rows["Adam Trainer"]["clients_with_active_goals"] == 1
        assert rows["Bella Trainer"]["goals_completed"] == 1
        # Only aggregate fields: no measurements, photos or per-client rows.
        assert set(a) == {"total_clients", "clients_trained_30d", "clients_with_active_goals",
                          "active_goals", "completed_goals", "completed_goals_90d",
                          "sessions_completed_30d", "avg_sessions_per_active_client_30d",
                          "weekly_completed", "weekly_no_shows", "trainers"}
        assert set(a["trainers"][0]) == {"member_id", "name", "clients", "clients_with_active_goals",
                                         "goals_completed", "sessions_completed_30d",
                                         "avg_sessions_per_client_30d"}
        assert 72 not in [v for row in a["trainers"] for v in row.values()]
    assert g["trainer_a"].get(f"/workspaces/{ws}/progress-analytics").status_code == 403
    assert g["client_a"].get(f"/workspaces/{ws}/progress-analytics").status_code == 403


def test_progress_survives_a_fresh_database_session(s, engine):
    from sqlalchemy.orm import sessionmaker
    from app.models import BodyMeasurement, FitnessGoal
    measure(s["trainer"], s["ws_id"], s["cid"], 1, weight_kg=80)
    s["trainer"].post(P(s["ws_id"], s["cid"], "/goals"), {"category": "general", "title": "Keep"})
    with sessionmaker(bind=engine)() as fresh:
        assert fresh.query(BodyMeasurement).count() == 1 and fresh.query(FitnessGoal).count() == 1
