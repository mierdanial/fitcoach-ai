# FitCoach AI mobile

Flutter Android application with a navy, blue and purple interface for authentication, Home, training plans, workout logging, Progress, Profile and AI Coach.

Use the [Windows run guide](../RUN_WINDOWS.md) for backend setup, emulator and phone instructions. Existing Firebase configuration and vendored Firebase packages are retained.

With the backend running and an Android emulator open:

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

