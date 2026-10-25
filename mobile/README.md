# FitCoach AI mobile

Flutter Android application with a Coach Ring palette: warm charcoal, logo orange, ivory, peach and muted sage across authentication, Home, training plans, workout logging, Progress, Profile and AI Coach.

Use the [Windows run guide](../RUN_WINDOWS.md) for backend setup, emulator and phone instructions. Existing Firebase configuration and vendored Firebase packages are retained.

After setting up the backend environment and credentials, start an emulator or connect a USB phone and run from the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\run_android.ps1
```

The launcher starts or reuses the backend, checks health and maps the Android connection automatically. See the run guide for startup logs and multiple-device selection.

For manual emulator setup, with the backend running, run from `mobile`:

```powershell
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

To check the app:

```powershell
flutter analyze --no-pub lib test
flutter test --no-pub
flutter build apk --debug
```

See [UI previews and validation](docs/UI_REDESIGN.md).

## Coach Ring logo

The selected orange Coach Ring mark appears in the welcome, sign-in, registration, app header, account menu and AI Coach welcome view. Android uses the same artwork for its launcher and startup screen, with adaptive icons and an Android 13 themed-icon variant. Orange actions and warm neutral surfaces carry the logo's palette throughout the app.

At startup, the ring and coach dot orbit the centre sparkle while Firebase initializes. A brief 1.2-second introduction runs alongside initialization, followed by a fade into the existing authentication flow. Session restoration and local training-data loading use the same branded screen. Initialization errors offer **Try again**. Reduced-motion settings keep the logo still and skip the introduction delay and fade; animation pauses when the app leaves the foreground. No external animation package or network asset is required.

After pulling the update, stop the app completely and run the Windows launcher again. A full build and relaunch is needed to update native icons; hot reload alone does not refresh them. Existing accounts and local workout data are retained. If the launcher keeps showing an old cached icon, restart the device before considering any reinstall.

Editable artwork and regeneration instructions are in [assets/branding/README.md](assets/branding/README.md).

## Log exercises from your plan

1. Open **Workouts** and select the training day.
2. Tap **Log exercise** on an exercise, or **Log next exercise** to follow the day's order.
3. The exercise name is filled in automatically. Confirm the completed sets and reps, enter the weight in kg, and tap **Save exercise**. Use 0 kg for bodyweight exercises.
4. The exercise shows **Logged today**, and **Log next exercise** moves to the next unfinished exercise. Saved entries appear in the existing workout history and progress screens.

Exact sets and reps are prefilled. If the plan gives a range such as 8–12 reps, enter the actual reps completed. Timed exercises use activity type and total duration in whole minutes instead of treating seconds as repetitions.

Check marks belong to the selected day's exercise and today's date. They are restored from saved workout entries when the app reopens; deleting the matching entry from workout history makes that exercise available again. **Open workout log** still opens the manual logger.

After pulling this update, fully stop and relaunch the app so the SQLite version 3 upgrade runs. It preserves existing workouts, profile and chat. Plan links are stored in SQLite and Firestore without changing the workout payload sent to FastAPI.

