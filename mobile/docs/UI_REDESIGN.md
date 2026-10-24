# FitCoach AI · Navy UI

The existing Flutter app now uses the navy, blue and purple design reference across welcome, sign-in, registration, password reset, verification, home, training plans, workout logging, progress, profile and AI Coach.

## Preview

Rendered from Flutter at 390 × 844 with synthetic test data. These are UI previews, not a user's health records.

| Welcome | Home | Training plan | Progress |
| --- | --- | --- | --- |
| ![Welcome](ui/welcome.png) | ![Home](ui/home.png) | ![Plan](ui/plan.png) | ![Progress](ui/progress.png) |

## Behavior

- Bottom navigation: Home, Workouts, Coach, Progress and Profile. The drawer still exposes every destination, including the workout log and sign-out.
- Home actions and the shell use the same navigation provider. Missing profile or plan requirements lead to the appropriate setup screen. Previously visited screens retain their state when switching bottom destinations.
- Training plans offer selectable days and expandable exercises with sets, reps, rest and coaching cues. Nutrition, recovery, overload, milestones, coach notes, generation, regeneration and retrieved sources remain accessible.
- Workout logging retains Strength, Cardio, Flexibility and Recovery. History has its own tab with deletion and overload summaries.
- Progress supports week, month and year filters. The weekly ring counts distinct training dates against the profile's weekly day target. Several exercises logged on one day count as one training day. Charts count workout entries; duration is recorded minutes only; volume is recorded weight volume. Personal records are highest logged weights, not estimated one-repetition maxima.
- AI Coach retains suggested prompts, Markdown replies, saved chat, clear-chat confirmation and retrieved evidence. Source text opens in a scrollable sheet.
- Firebase authentication, Google sign-in, email verification, Firestore, SQLite, API routes and RAG payloads remain wired to the existing services. The controller has a syntax repair in its catch clause and two awaited reloads so errors stay inside their existing fallback handlers.
- The dumbbell illustration and progress ring are native Flutter painting; no runtime image downloads or new production dependencies are required.
- Android's launch background now uses the same navy in light/dark mode, including Android 12+. The application label is FitCoach AI and internet permission is declared for every build variant.
- Backend Firebase Admin startup now has one implementation. It reuses an existing app, accepts a hosting environment credential, or loads the existing local service-account file. A duplicate function previously disabled the environment option. API routes, request schemas and RAG behavior are unchanged.

## Validation

Validated with Flutter 3.47.8 / Dart 3.13.7, JDK 17 and Android SDK Platforms 34 and 36:

```sh
cd mobile
flutter pub get
flutter analyze --no-pub lib test
flutter test --no-pub
flutter build apk --debug --no-pub
```

Results: no Flutter analysis issues, all 16 Flutter tests passed, and the full debug Android APK compiled successfully, including the native Firebase plugins. The packaged manifest was checked for the FitCoach AI label and internet permission.

The regression suite covers navigation, plan day selection, exercise cues, workout submission, chat submission and evidence, sign-in validation, empty progress, date aggregation, and all six main screens at 320 × 640 with 130% text scaling. UI tests use mocked Firebase initialization and an in-memory controller.

Backend validation on Python 3.12.14: all six credential-selection tests passed and all Python application/test files compiled. From `backend`:

```sh
python -m pytest -q
python -m compileall -q app tests
```

These tests cover existing-app reuse, environment precedence, the local credential file, missing credentials, malformed JSON and invalid certificates without making live Firebase calls.

Live email/Google sign-in, Firestore sync, offline SQLite persistence and FastAPI/OpenRouter/RAG responses still require a signed-in device and your local credentials; they were not exercised against a real account here. Release signing and iOS packaging were not tested. Follow [the Windows run guide](../../RUN_WINDOWS.md) to start the existing backend and redesigned Android app.
