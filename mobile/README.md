# FitCoach AI mobile

Flutter Android application with a navy, blue and purple interface for authentication, Home, training plans, workout logging, Progress, Profile and AI Coach.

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

