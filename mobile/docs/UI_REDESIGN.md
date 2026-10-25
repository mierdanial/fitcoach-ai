# FitCoach AI · Coach Ring UI

The selected Coach Ring logo now guides the app's colours across welcome, sign-in, registration, password reset, verification, Home, training plans, workout logging, Progress, Profile and AI Coach.

## Palette

| Role | Colour | Use |
| --- | --- | --- |
| Logo orange | `#FF5A36` | Primary actions, progress and selected controls |
| Charcoal | `#141312` | App and native startup backgrounds |
| Warm surface | `#211F1C` | Cards, dialogs and sheets |
| Ivory | `#F9F5F0` | Primary text |
| Soft coral | `#FF997A` | Links, focus outlines and navigation accents |
| Peach | `#F2BE97` | Secondary highlights and chart gradients |
| Muted sage | `#B8CCAF` | Completion states and supporting chart categories |

Primary actions use near-black labels (`#0F100D`) on orange for a measured 6.15:1 contrast ratio. Body text, links and muted labels retain at least 4.5:1 contrast on the main card and raised surfaces. Error and warning colours retain their separate meanings.

## Preview

Rendered from the actual Flutter widgets at 390 × 844 with synthetic test data. These are UI previews, not a user's health records or a physical-device recording.

| Welcome | Home | Training plan |
| --- | --- | --- |
| ![Welcome](ui/welcome.png) | ![Home](ui/home.png) | ![Plan](ui/plan.png) |

| AI Coach | Progress | Profile |
| --- | --- | --- |
| ![Coach](ui/coach.png) | ![Progress](ui/progress.png) | ![Profile](ui/profile.png) |

### Animated startup

![Coach Ring startup animation](ui/startup.gif)

Android first displays the native Coach Ring artwork on charcoal while the Flutter engine starts. Flutter then rotates the ring and coach dot around the gently pulsing sparkle while Firebase initializes. The 1.2-second introduction runs concurrently with initialization; the app never builds Firebase-dependent screens before initialization succeeds.

The existing authentication gate still chooses welcome, email verification or the signed-in app. Session restoration and training-data loading use the same branded loading view. Initialization failures show a retry action. Backgrounding pauses the animation; reduced motion shows the static mark and skips the introduction delay and transition. Initialization runs once per app startup and does not replay when switching tabs.

## Existing behaviour

- Bottom navigation, drawer destinations and setup prerequisites are preserved.
- Training plans retain day selection, exercise cues, nutrition, recovery, generation/regeneration and retrieved sources. Per-exercise logging still prefills the exercise, sets and reps, asks for weight, and restores today's completion from saved workout entries.
- Workout history, Strength/Cardio/Flexibility/Recovery entry, deletion, weekly/monthly/yearly progress and personal records retain their existing calculations.
- AI Coach retains suggestions, Markdown replies, saved chat, confirmation before clearing and source evidence.
- Firebase Authentication, Google sign-in, email verification, Firestore, SQLite, FastAPI and RAG keep their existing configuration, storage and request formats.
- No production dependency, backend change or data migration is introduced.

## Validation

Validated with Flutter 3.47.8 / Dart 3.13.7:

- Dart analysis: no issues.
- 53 tests passed, including initialization gating, startup retry, reduced motion, background pause/resume, disposal and the existing UI/API/workout regression suite.
- Debug Dart bundle compilation succeeded.
- Android resources compiled and linked with AAPT2 and API 36.
- Main screens visually checked from Flutter renders; existing tests cover 320-pixel screens at 1.3× text, and startup retry is checked at 320 × 568 with 2× text.

A full APK build and physical-device run were not performed for this update. Live Firebase sign-in and backend/RAG calls still require a configured device and credentials.

Run the complete Android build in your configured local environment:

```sh
cd mobile
flutter pub get
flutter analyze --no-pub lib test
flutter test --no-pub
flutter build apk --debug --no-pub
```

After pulling, fully stop and relaunch the app through the [Windows run guide](../../RUN_WINDOWS.md). Hot reload does not replay startup or update the native launch background.
