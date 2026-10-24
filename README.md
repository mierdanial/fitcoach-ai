# FitCoach AI

**AI-Powered Fitness Coaching & Gym Management Platform**

FitCoach AI is a Flutter-based mobile application that combines personalized fitness coaching, workout tracking, AI-generated training plans, and progress analysis.

The project is being expanded into a gym management platform designed for local gyms, incorporating membership management, class bookings, trainer scheduling, and attendance tracking.

## Features

### Implemented
- Firebase Authentication (Email/Password and Google Sign-In)
- User fitness profile management
- AI-generated personalized training plans
- Workout logging and progress tracking
- Adaptive workout analysis
- Context-aware AI fitness coach
- Retrieval-Augmented Generation (RAG) using sport-science literature
- Firebase Cloud Firestore synchronization
- SQLite local data storage

### In Development
- Gym membership management
- Gym administrator dashboard
- Group fitness class scheduling
- Class booking and cancellation
- Personal training reservations
- Trainer management
- Attendance tracking
- Gym business analytics

## Technology Stack

| Component | Technology |
|---|---|
| Mobile Application | Flutter, Dart |
| Backend API | Python, FastAPI |
| Authentication | Firebase Authentication |
| Cloud Database | Cloud Firestore |
| Local Database | SQLite |
| Large Language Model | OpenRouter |
| RAG Vector Database | FAISS |
| Embeddings | SentenceTransformers |
| State Management | Riverpod |

## System Architecture

```text
Flutter Mobile Application
        |
        | Firebase Authentication
        |
        +---- SQLite (Local Data)
        |
        +---- Cloud Firestore (Cloud Sync)
        |
        +---- FastAPI Backend
                    |
                    +---- Firebase Token Verification
                    |
                    +---- FAISS Vector Search
                    |
                    +---- Sport Science Knowledge Base
                    |
                    +---- SentenceTransformers
                    |
                    +---- OpenRouter LLM
```

## Project Structure

```text
fitcoach-ai/
├── backend/
│   ├── app/
│   ├── knowledge/
│   ├── data/
│   └── requirements.txt
│
├── mobile/
│   ├── android/
│   ├── lib/
│   ├── third_party/
│   └── pubspec.yaml
│
└── README.md
```

## Getting Started

**Windows + Android:** follow the [step-by-step run guide](RUN_WINDOWS.md). See [UI_REDESIGN.md](mobile/docs/UI_REDESIGN.md) for redesigned screens and validation details.

### Backend

Install Python and create a virtual environment inside `backend/`.

```bash
python -m venv .venv
```

Activate the virtual environment and install dependencies.

```bash
pip install -r requirements.txt
```

Create a `.env` file with the required OpenRouter configuration, and provide a Firebase Admin service-account JSON file securely.

Start the backend:

```bash
python -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

### Mobile

Navigate to the `mobile/` directory.

```bash
flutter pub get
```

Run on an Android emulator:

```bash
flutter run
```

To run on a physical device connected to the same network as the backend:

```bash
flutter run --dart-define=API_BASE_URL=http://YOUR_PC_IP:8000
```

Firebase must be configured for your own Firebase project before running the application.

## Security

- Firebase ID tokens protect backend endpoints.
- Firestore security rules enforce access controls.
- Sensitive credentials are excluded from version control.
- Firebase Admin private keys and OpenRouter API keys must never be committed to GitHub.

## Development Status

FitCoach AI is an actively developed prototype. The AI coaching features and personal fitness data synchronization are implemented. Gym management and booking functionality are currently under development.

The backend currently runs locally during development and demonstration.

## Project Goal

To develop a practical AI-powered fitness and gym management solution for local gyms, supporting gym operations while making personalized fitness guidance more accessible to members.
