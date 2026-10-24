from collections import Counter, defaultdict
from datetime import date, timedelta

from .schemas import (
    OverloadResult,
    StatsResponse,
    WorkoutEntry,
)


def calculate_stats(
    workouts: list[WorkoutEntry],
    today: date,
) -> StatsResponse:

    if not workouts:
        return StatsResponse(
            sessions=0,
            volume=0,
            average_volume=0,
            streak=0,
            weekly_sessions=0,
            top_exercise=None,
            categories={},
            personal_records={},
        )

    total_volume = round(
        sum(item.volume for item in workouts),
        1,
    )

    average_volume = round(
        total_volume / len(workouts),
        1,
    )

    categories = dict(
        Counter(
            item.category
            for item in workouts
        )
    )

    exercise_volumes: dict[str, float] = defaultdict(float)

    for item in workouts:
        exercise_volumes[item.exercise] += item.volume

    top_exercise = (
        max(
            exercise_volumes,
            key=exercise_volumes.get,
        )
        if exercise_volumes
        else None
    )

    workout_dates = {
        item.date
        for item in workouts
    }

    streak = 0

    while today - timedelta(days=streak) in workout_dates:
        streak += 1

    week_start = today - timedelta(
        days=today.weekday()
    )

    weekly_sessions = sum(
        1
        for item in workouts
        if week_start <= item.date <= today
    )

    personal_records: dict[str, float] = {}

    for item in workouts:
        if item.weight <= 0:
            continue

        current = personal_records.get(
            item.exercise,
            0,
        )

        if item.weight > current:
            personal_records[item.exercise] = item.weight

    return StatsResponse(
        sessions=len(workouts),
        volume=total_volume,
        average_volume=average_volume,
        streak=streak,
        weekly_sessions=weekly_sessions,
        top_exercise=top_exercise,
        categories=categories,
        personal_records=personal_records,
    )


def overload_analysis(
    workouts: list[WorkoutEntry],
) -> list[OverloadResult]:

    strength_logs: dict[str, list[WorkoutEntry]] = defaultdict(list)

    for workout in workouts:
        if workout.category == "Strength":
            strength_logs[workout.exercise].append(workout)

    results: list[OverloadResult] = []

    for exercise, entries in strength_logs.items():

        entries.sort(
            key=lambda item: (
                item.date,
                item.id or 0,
            )
        )

        # Fix from original Streamlit version:
        # actually require three sessions OF THIS EXERCISE.
        if len(entries) < 3:
            continue

        previous = entries[-2]
        current = entries[-1]

        difference = round(
            current.volume - previous.volume,
            1,
        )

        if difference > 0:
            status = "progressing"

        elif difference < 0:
            status = "regressing"

        else:
            status = "plateau"

        results.append(
            OverloadResult(
                exercise=exercise,
                status=status,
                previous_volume=previous.volume,
                current_volume=current.volume,
                difference=difference,
            )
        )

    return results