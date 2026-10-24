# Run FitCoach AI on Windows

Run FastAPI and the Android application in two separate PowerShell terminals. The navy, blue and purple UI uses the existing Firebase Authentication, Firestore, SQLite, training plans, workout logging and AI Coach integrations.

## 1. Download the finished code

```powershell
cd C:\Users\USER\Desktop\Fitcoach-AI
git fetch origin
git switch main
git pull --ff-only origin main
```

Replace the path if your project is elsewhere. If Git reports conflicting local edits, save them in a commit or stash before switching; do not reset or delete them. Your ignored `.env`, Firebase Admin JSON and local databases are not part of this update.

## 2. Check the tools

- Flutter 3.47.8 was used for validation. Run `flutter --version` and `flutter doctor`. Keep the Flutter SDK on PATH.
- Android Studio with Android SDK Platforms **36 and 34**, Build-Tools, Platform-Tools and Command-line Tools. The app compiles against 36; the existing vendored Firebase packages use 34. Use **Device Manager** to start an Android emulator. An emulator with Google Play supports testing Google sign-in. Android Studio supplies a JDK; a standalone Java runtime without `javac` cannot compile the app.
- Keep your existing working Python installation and virtual environment. The repository records Python 3.14.3 in `backend/.python-version` and pins its ML packages in `backend/requirements.txt`.

If needed, follow the [Flutter Android setup guide](https://docs.flutter.dev/platform-integration/android/setup). This repository contains an Android application: select an Android emulator or phone when running it.

## 3. Start the backend — terminal 1

```powershell
cd C:\Users\USER\Desktop\Fitcoach-AI\backend
if (!(Test-Path .venv\Scripts\python.exe)) { python -m venv .venv }
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
```

Keep the credentials you already use. For a fresh setup, copy `.env.example` to `.env` and set your real `OPENROUTER_API_KEY`. Put the Firebase Admin service-account JSON for the same Firebase project as the mobile app at `backend/firebase-service-account.json`. This is different from Android's `google-services.json`. Both credential files stay local and are excluded from Git.

For hosting, `FIREBASE_SERVICE_ACCOUNT_JSON` can be set as an actual environment variable instead of using the local Admin JSON file.

Start the server without activating the virtual environment:

```powershell
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

Leave this terminal running. The first start may download the embedding model. Wait for `Application startup complete`.

Open [the health endpoint](http://127.0.0.1:8000/api/v1/health). Expect `status: "ok"`, a positive `knowledge_chunks` count and `openrouter_configured: true`. The last field confirms a key is present; a successful plan or coach request confirms it is valid. [Swagger UI](http://127.0.0.1:8000/docs) lists the API endpoints.

## 4. Start the Android app — terminal 2

Start an Android emulator in Android Studio, then run:

```powershell
cd C:\Users\USER\Desktop\Fitcoach-AI\mobile
flutter pub get
flutter devices
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

If asked, select the Android emulator. `10.0.2.2` is the emulator's address for your Windows computer. Do not append `/api/v1`; the app adds it. For multiple attached devices, add `-d DEVICE_ID` using the ID from `flutter devices`.

### Physical Android phone over USB

Enable Developer options and USB debugging, connect the phone and accept its debugging prompt. With Android Platform-Tools on PATH:

```powershell
adb reverse tcp:8000 tcp:8000
flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

Alternatively, connect the phone and PC to the same Wi-Fi. Use `ipconfig` to find your PC's Wi-Fi IPv4 address, then replace the example below:

```powershell
flutter run --dart-define=API_BASE_URL=http://192.168.1.20:8000
```

If Windows Firewall prompts, allow the backend on your private network. Changing `API_BASE_URL` requires stopping and rerunning the app; hot reload does not change a compile-time setting.

## 5. Try the complete flow

1. Sign in with your existing account, or register and verify your email.
2. Open **Profile** and save your goals.
3. Open **Workouts** and generate a plan.
4. Expand an exercise to view sets, reps, rest and coaching cues. Use **Log this workout** to record training.
5. Open **Progress** and switch Week, Month and Year.
6. Open **Coach**, send a question and inspect the retrieved sources.
7. Restart the app to check saved records. Check offline workout storage and subsequent cloud sync on your device.

The existing Android Firebase configuration and Google client ID are retained. If Google sign-in fails on a new computer, add that computer's debug signing SHA-1/SHA-256 to the same Firebase Android app and refresh `google-services.json`. Email/password login remains available if enabled in Firebase.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Old UI | Confirm you pulled `main`, stop the app and run it again. |
| Firebase credentials missing | Put the Admin JSON at `backend/firebase-service-account.json`, or set the hosting environment variable. |
| Server unreachable | Keep terminal 1 running. Use `10.0.2.2` for the emulator, USB reverse with `127.0.0.1`, or the PC's LAN address for Wi-Fi. |
| API returns 401 or 403 | Sign in again, verify the email and check that mobile and backend use the same Firebase project. |
| OpenRouter error | Check your local `.env` key, account credit and model. |
| Android toolchain/license error | Run `flutter doctor` and complete the Android setup it reports. |

## Checks and APK build

From `mobile`:

```powershell
flutter analyze --no-pub lib test
flutter test --no-pub
flutter build apk --debug
```

The APK is written to `mobile/build/app/outputs/flutter-apk/app-debug.apk`. Its default backend address is for an emulator. For an APK used on a phone over Wi-Fi, include `--dart-define=API_BASE_URL=http://YOUR_PC_IP:8000` in the build command. For a deployed backend, use its HTTPS address.

From `backend`, run the Firebase startup tests:

```powershell
.\.venv\Scripts\python.exe -m pytest -q
```

See [UI_REDESIGN.md](mobile/docs/UI_REDESIGN.md) for previews and the exact validation scope.
