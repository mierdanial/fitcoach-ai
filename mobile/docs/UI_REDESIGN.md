# FitCoach AI · Slate UI and clearer Progress

A restrained fitness interface uses charcoal and slate surfaces, soft-white text, muted blue actions and a small amount of teal. The approved Coach Ring logo remains orange, including its startup animation. Branding colours are independent of the interface palette.

## Palette

| Role | Colour | Use |
| --- | --- | --- |
| Charcoal | `#111419` | App and native startup backgrounds |
| Slate | `#1A2029` | Cards, dialogs and sheets |
| Soft blue | `#8DAEDB` | Primary actions and progress |
| Blue highlight | `#A1BCE1` | Links, focus outlines and selected navigation |
| Soft white | `#EDF1F7` | Primary text |
| Muted teal | `#8EBEB4` | Supporting activity categories |
| Logo orange | `#FF5A36` | Coach Ring artwork |

Primary actions use dark labels (`#111A27`) on soft blue for a measured 7.67:1 contrast ratio. Secondary text and muted labels exceed 4.5:1 on the main card and raised surfaces. Matte buttons, subtle card gradients and neutral shadows keep large surfaces subdued. Error and warning colours keep their separate meanings.

## Preview

Rendered from actual Flutter widgets at 390 × 844 using synthetic test data. These are UI previews, not a user's health records or a physical-device recording.

| Welcome | Home | Training plan |
| --- | --- | --- |
| ![Welcome](ui/welcome.png) | ![Home](ui/home.png) | ![Plan](ui/plan.png) |

| AI Coach | Progress | Profile |
| --- | --- | --- |
| ![Coach](ui/coach.png) | ![Progress](ui/progress.png) | ![Profile](ui/profile.png) |

## Progress in plain language

- **Days trained** counts dates with a saved workout. **Activities logged** counts individual saved exercises and activities. Several exercises on one date still count as one training day.
- **Time logged** totals entered durations. If no minutes were recorded, it says **Not tracked**. Sets and reps never invent a session duration.
- **Week / Month / Year** changes the summary, activity chart, category breakdown and lifting totals. A weekly goal appears when the profile includes training days.
- **Log a workout** opens the manual logger. The next action opens the user's plan, plan creation or profile setup as appropriate.
- **How this works** explains the save-and-review flow, sets/reps, activity counts, time, weight records and the AI review.
- Activity bars display counts and full day/month abbreviations. Year uses two readable rows with one shared vertical scale. Monthly labels respect the number of days in that month.
- Category rows show names and activity counts. **Your heaviest weights** is explicitly marked **all time**, even when another date range is selected.
- **Review my progress** unlocks after 3 saved activities. It uses the existing adaptive review endpoint and full training history. Report sections use plain-language headings.
- **Lifting details** is collapsed initially. It explains sets × reps × weight with a concrete example, labels the date and kg axes, identifies each activity in a tooltip and excludes zero-weight activities from the lifting chart. Existing all-time totals remain available here.

| Activity and records | Help guide |
| --- | --- |
| ![Activity details](ui/progress_details.png) | ![Progress help](ui/progress_help.png) |

| First use | Optional lifting details |
| --- | --- |
| ![Empty progress](ui/progress_empty.png) | ![Lifting details](ui/progress_lifting.png) |

## Smooth startup

![Coach Ring loading and fade into Home](ui/startup.gif)

Widget-rendered preview with sample data and simulated initialization. Device startup times vary.

Android displays the native Coach Ring on charcoal while the Flutter engine starts. Flutter animates the ring and coach dot around the gently pulsing sparkle. There is no artificial minimum logo duration: the transition starts as soon as initialization and the destination are ready.

One startup cover stays visible while the authentication gate chooses welcome, email verification or the signed-in app and training data loads. `StartupReady` reports the destination's first rendered frame, including recoverable error views. A 500 ms eased fade then removes the cover over the already-built screen. Input and destination semantics become available when the fade finishes. Later training-data loads also fade into their destination.

Training startup loads profile, plan, workouts and chat concurrently, with a three-second cloud budget per record. A timeout or cloud error uses the saved SQLite value and exposes **Retry sync** in a compact notice. Empty cloud workout/chat lists still mean an intentional clear, while missing documents still upload existing local data. Write guards prevent timed-out operations or account changes from starting stale data writes; accepted SQLite changes finish before the app receives its state. Account metadata sync runs separately and does not hold the screen open. The cloud budget is not a total launch-time guarantee: engine startup, Firebase/auth restoration and local storage still take time.

Firebase consumers remain gated until initialization succeeds. Initialization failures offer retry. Reduced motion keeps the logo still and skips the fade; backgrounding pauses the logo animation. Startup does not replay when switching tabs.

## Preserved functionality

Authentication, Google sign-in, email verification, Firestore, SQLite, workout and per-exercise plan logging, progress calculations, AI Coach, FastAPI and RAG retain their existing services, configuration, storage and request formats. No production dependency, backend change or data migration is introduced.

## Validation

Validated with Flutter 3.47.8 / Dart 3.13.7:

- Dart analysis: no issues.
- 74 app tests passed, covering concurrent startup reads, timeout fallback, late-response write guards, intentional cloud clears, sync retry transitions, startup readiness, immediate fade timing and input, reduced motion, lifecycle/disposal, Progress explanations and setup actions, date scope, coach-review eligibility, chart data and existing UI/API/workout regressions.
- Debug Dart bundle compiled successfully.
- Android resources are unchanged by the startup-speed fix; the preceding UI update compiled and linked them with AAPT2 / API 36.
- Main screens and loading-to-Home transition checked from Flutter renders. Small-screen tests cover 320-pixel widths, larger text, the help sheet and startup errors.

A full APK build and physical-device run were not performed for this update. Live Firebase sign-in and backend/RAG calls require a configured device and credentials.

To run the complete Android build locally:

```sh
cd mobile
flutter pub get
flutter analyze --no-pub lib test
flutter test --no-pub
flutter build apk --debug --no-pub
```

After pulling, fully stop and relaunch the app through the [Windows run guide](../../RUN_WINDOWS.md). Hot reload does not replay startup or update the native launch background.
