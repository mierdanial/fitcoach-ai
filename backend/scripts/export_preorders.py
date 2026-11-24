"""Export preorder reservations from Firestore and print a demand summary.

Usage (from backend/, with the usual Firebase Admin credentials):
    python -m scripts.export_preorders            # summary + preorders.csv
    python -m scripts.export_preorders --out x.csv
"""

import argparse
import csv
from collections import Counter
from pathlib import Path

from firebase_admin import firestore

from app.firebase_setup import initialize_firebase_admin

FIELDS = [
    "createdAt", "type", "source", "name", "role", "email", "phone",
    "gymName", "city", "country", "memberCount", "locations",
    "currentSoftware", "interests", "willingToPay", "priceExpectation",
    "platform", "goal", "notes",
]

STRONG = {"yes_now"}
POSITIVE = {"yes_now", "yes_later"}


def load_rows():
    initialize_firebase_admin()
    docs = firestore.client().collection("preorders").stream()
    rows = []
    for doc in docs:
        data = doc.to_dict()
        if isinstance(data.get("interests"), list):
            data["interests"] = ";".join(data["interests"])
        if data.get("createdAt") is not None:
            data["createdAt"] = data["createdAt"].isoformat()
        rows.append(data)
    rows.sort(key=lambda r: r.get("createdAt") or "")
    return rows


def summarize(rows):
    gyms = [r for r in rows if r.get("type") == "gym"]
    people = [r for r in rows if r.get("type") == "individual"]

    def pct(part, whole):
        return f"{(100 * part / whole):.0f}%" if whole else "-"

    print(f"Total reservations: {len(rows)}")
    for label, group in (("Gyms", gyms), ("Individuals", people)):
        pay = Counter(r.get("willingToPay") for r in group)
        strong = sum(pay[k] for k in STRONG)
        positive = sum(pay[k] for k in POSITIVE)
        print(f"\n{label}: {len(group)}")
        print(f"  Would pay now:        {strong} ({pct(strong, len(group))})")
        print(f"  Would pay (any yes):  {positive} ({pct(positive, len(group))})")
        print(f"  Answers: {dict(pay)}")
        print(f"  Top countries: {Counter(r.get('country', '?') for r in group).most_common(5)}")
        print(f"  Top sources:   {Counter(r.get('source', '?') for r in group).most_common(5)}")

    if gyms:
        interests = Counter(
            i for r in gyms for i in (r.get("interests") or "").split(";") if i
        )
        print(f"\nGym feature demand: {interests.most_common()}")
        print(f"Gym sizes: {Counter(r.get('memberCount') for r in gyms).most_common()}")

    named = Counter(
        r["gymName"].strip().lower() for r in people if r.get("gymName")
    )
    if named:
        print(f"\nGyms named by members (warm sales leads): {named.most_common(10)}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="preorders.csv")
    args = parser.parse_args()

    rows = load_rows()
    with Path(args.out).open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=FIELDS, extrasaction="ignore")
        writer.writeheader()
        writer.writerows(rows)

    summarize(rows)
    print(f"\nWrote {len(rows)} rows to {args.out} (contains personal data; do not commit).")


if __name__ == "__main__":
    main()
