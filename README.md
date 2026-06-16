# 💳 PaymentTracker — Zero-Trust Financial Telemetry System

A privacy-first, end-to-end encrypted payment monitoring system built as a **three-component monorepo**:

| Component | Stack | Role |
|---|---|---|
| **Backend** | Node.js · Express · Prisma · SQLite | Blind ingest & storage server |
| **Mobile App** | Flutter (Android) | SMS interceptor · Edge encryptor |
| **Desktop App** | Flutter (Windows / Linux / macOS) | Decryption dashboard · AI categoriser |

> **Security principle:** The server is *cryptographically blind*. It stores only AES-256-GCM ciphertext and never sees plaintext financial data. Decryption happens exclusively on your local desktop, in your possession.

---

## Table of Contents

- [Architecture Overview](#architecture-overview)
- [Repository Structure](#repository-structure)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
  - [1 — Backend Server](#1--backend-server)
  - [2 — Mobile App (Android)](#2--mobile-app-android)
  - [3 — Desktop App](#3--desktop-app)
- [How It Works](#how-it-works)
  - [Key Exchange](#key-exchange)
  - [SMS Ingestion Pipeline](#sms-ingestion-pipeline)
  - [Desktop Decryption & AI Categorisation](#desktop-decryption--ai-categorisation)
- [API Reference](#api-reference)
- [Security Model](#security-model)
- [Configuration](#configuration)
- [Development](#development)
- [Contributing](#contributing)
- [License](#license)

---

## Architecture Overview

```
┌──────────────────────────────────────────────────────────────────┐
│  Android Phone                                                   │
│                                                                  │
│  ① Bank SMS arrives                                              │
│       ↓                                                          │
│  ② SmsParser   — extracts amount, merchant, type                 │
│       ↓                                                          │
│  ③ EncryptionService — AES-256-GCM with key from Keystore        │
│       ↓  (ciphertext only — phone never sends plaintext)         │
│  ④ IngestClient — POST /api/ingest  ──────────────────────────┐  │
└──────────────────────────────────────────────────────────────────┘
                                                                   │
┌──────────────────────────────────────────────────────────────────┤
│  Backend (Node.js + Express + Prisma)                            │
│                                                                  │
│  POST /api/ingest   — blindly stores { encryptedData, iv, tag }  │
│  GET  /api/transactions — returns paginated ciphertext           │
│  PATCH /api/transactions/:id — saves AI category label          │
│  DELETE /api/transactions/bulk — purges decrypted records        │
└───────────────────────────────────┬──────────────────────────────┘
                                    │
┌───────────────────────────────────▼──────────────────────────────┐
│  Desktop App (Flutter — Windows / Linux / macOS)                 │
│                                                                  │
│  ① Polls GET /api/transactions                                   │
│  ② DecryptionService — AES-256-GCM with locally-held key         │
│  ③ CategorizationAgent — calls local Ollama LLM (optional)       │
│  ④ PATCH /api/transactions/:id — writes category back            │
│  ⑤ Dashboard — charts, table, export                             │
└──────────────────────────────────────────────────────────────────┘
```

---

## Repository Structure

```
PaymentTracker/                  ← Monorepo root
│
├── src/                         ← Backend (TypeScript / Express)
│   ├── index.ts                 ← Server entry point
│   ├── lib/
│   │   └── prisma.ts            ← Prisma client singleton
│   ├── routes/
│   │   ├── ingest.route.ts      ← POST /api/ingest
│   │   └── transactions.route.ts← GET / PATCH / DELETE /api/transactions
│   └── schemas/
│       └── telemetry.schema.ts  ← Zod validation schema
│
├── prisma/
│   ├── schema.prisma            ← Database schema (Transaction model)
│   └── migrations/              ← Prisma migration history
│
├── payment_tracker_app/         ← Flutter Android App
│   └── lib/
│       ├── main.dart            ← App entry point & permission bootstrap
│       ├── services/
│       │   ├── background_service.dart   ← Foreground service isolate
│       │   ├── encryption_service.dart   ← AES-256-GCM wrapper
│       │   ├── ingest_client.dart        ← HTTP upload with retry
│       │   ├── key_exchange_service.dart ← QR-based key provisioning
│       │   ├── secure_key_store.dart     ← Android Keystore interface
│       │   ├── sms_parser.dart           ← Regex-based SMS parser
│       │   └── telemetry_pipeline.dart   ← Orchestration (parse→encrypt→upload)
│       └── ui/
│           ├── home_screen.dart          ← Status & manual trigger
│           └── qr_scan_screen.dart       ← QR key import screen
│
├── payment_tracker_desktop/     ← Flutter Desktop App
│   └── lib/
│       ├── main.dart            ← App entry point & theming
│       ├── services/
│       │   ├── categorization_agent.dart ← AI categorisation orchestrator
│       │   ├── decryption_service.dart   ← AES-256-GCM decryption
│       │   ├── desktop_key_service.dart  ← Key management (desktop side)
│       │   ├── llm_inference_engine.dart ← Abstract LLM interface
│       │   ├── ollama_inference_engine.dart← Ollama local-LLM backend
│       │   ├── secure_key_store.dart     ← flutter_secure_storage wrapper
│       │   └── transaction_client.dart   ← Backend REST client
│       └── ui/
│           ├── startup_screen.dart       ← Key setup & server config
│           ├── dashboard_screen.dart     ← Charts, table, AI actions
│           └── widgets/                 ← Reusable UI components
│
├── package.json                 ← Backend npm scripts & dependencies
├── tsconfig.json                ← TypeScript compiler config
├── prisma.config.ts             ← Prisma datasource config
├── .env.example                 ← Environment variable template
└── README.md                    ← This file
```

---

## Prerequisites

### Backend
| Tool | Version | Install |
|---|---|---|
| Node.js | ≥ 20 LTS | [nodejs.org](https://nodejs.org) |
| npm | ≥ 10 | Bundled with Node |

### Mobile App
| Tool | Version | Notes |
|---|---|---|
| Flutter SDK | ≥ 3.22 | [flutter.dev](https://flutter.dev/docs/get-started/install) |
| Dart SDK | ≥ 3.8.1 | Bundled with Flutter |
| Android SDK | API 26+ | Via Android Studio |
| Physical Android device | — | SMS interception **does not work on emulators** |

### Desktop App
| Tool | Version | Notes |
|---|---|---|
| Flutter SDK | ≥ 3.22 | Same install as above |
| Windows 10+ / Linux / macOS | — | Desktop target must be enabled |
| [Ollama](https://ollama.com) *(optional)* | latest | For local AI categorisation |

---

## Quick Start

### 1 — Backend Server

```bash
# Clone the repo
git clone https://github.com/<your-username>/PaymentTracker.git
cd PaymentTracker

# Install dependencies
npm install

# Copy and edit environment variables
cp .env.example .env
# Edit .env: set DATABASE_URL to your desired SQLite path

# Run database migrations
npm run db:migrate

# Start the development server (hot-reload)
npm run dev
```

The server starts on **http://localhost:3000** by default.

Verify with:
```bash
curl http://localhost:3000/health
# → {"status":"ok","timestamp":"..."}
```

**Production build:**
```bash
npm run build          # Compile TypeScript → dist/
node dist/index.js     # Run compiled server
```

---

### 2 — Mobile App (Android)

> ⚠️ A **physical Android device** is required. SMS broadcast interception is disabled on emulators.

```bash
cd payment_tracker_app

# Fetch Flutter dependencies
flutter pub get

# Connect your Android device (USB debugging enabled)
# then run:
flutter run
```

**First-time setup on the phone:**
1. Grant all requested permissions: **SMS**, **Notifications**, **Battery Optimisation** exemption.
2. Tap **Scan QR Code** on the home screen.
3. On the desktop app, navigate to **Startup → Export Key as QR** and scan it with the phone.

The app will now automatically intercept bank SMS messages in the background, parse financial data, encrypt it on-device, and upload ciphertext to the backend.

**Android permissions required** (declared in `AndroidManifest.xml`):
- `RECEIVE_SMS` / `READ_SMS`
- `INTERNET`
- `FOREGROUND_SERVICE` + `FOREGROUND_SERVICE_DATA_SYNC`
- `POST_NOTIFICATIONS` (Android 13+)
- `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`

---

### 3 — Desktop App

```bash
cd payment_tracker_desktop

# Fetch Flutter dependencies
flutter pub get

# Run on Windows (or linux / macos)
flutter run -d windows
```

**First-time setup:**
1. On the **Startup** screen, enter your backend server URL (e.g. `http://192.168.1.10:3000`).
2. Generate or import an AES-256 encryption key.
3. Export the key as a QR code to provision the mobile app (see step 2 above).

**With AI categorisation (optional):**
```bash
# Install Ollama: https://ollama.com
ollama pull llama3.2   # or any model you prefer
ollama serve           # starts on localhost:11434
```
Then in the desktop app, enable **AI Categorisation** in settings and select your model.

---

## How It Works

### Key Exchange

```
Desktop App                          Mobile App
    │                                    │
    │── Generates AES-256 key ──────────►│
    │   (stored in flutter_secure_storage│ (stored in Android Keystore)
    │                                    │
    │── Exports key as QR code ─────────►│
    │                                    │── Scans QR ──►  Key stored
```

The symmetric AES-256 key is generated **once** on the desktop, exported as a QR code, and scanned by the phone. The key **never transits the network**.

### SMS Ingestion Pipeline

```
Android SMS_RECEIVED broadcast
    │
    ▼
SmsParser.looksLikeBankSms(sender)    ← Filter non-bank senders
    │
    ▼ (bank sender confirmed)
SmsParser.parse(sender, body)          ← Extract amount, merchant, type
    │
    ▼ (ParsedSmsData)
EncryptionService.encrypt(json)        ← AES-256-GCM → {encryptedData, iv, authTag}
    │
    ▼
IngestClient.post()                    ← POST /api/ingest  (ciphertext only)
    │
    ▼
Backend stores opaque blob             ← Server is blind to plaintext
```

The pipeline runs in a **dedicated foreground service isolate** so it continues even when the phone screen is off.

### Desktop Decryption & AI Categorisation

```
GET /api/transactions   ← Fetch ciphertext records
    │
    ▼
DecryptionService       ← AES-256-GCM decrypt with local key
    │
    ▼
Parsed transaction data  ← Amount, merchant, type — visible ONLY on your desktop
    │
    ▼ (optional)
CategorizationAgent     ← Sends merchant name to local Ollama LLM
    │
    ▼
PATCH /api/transactions/:id  ← Saves category label back to server
```

---

## API Reference

### `GET /health`
Liveness probe.

**Response:**
```json
{ "status": "ok", "timestamp": "2025-01-01T00:00:00.000Z" }
```

---

### `POST /api/ingest`
Blindly stores an encrypted telemetry envelope.

**Request body:**
```json
{
  "encryptedData": "<base64 AES-256-GCM ciphertext>",
  "iv":            "<base64 12-byte IV>",
  "authTag":       "<base64 16-byte GCM auth tag>"
}
```

**Response `201`:**
```json
{
  "status": "ok",
  "message": "Telemetry envelope persisted.",
  "data": { "id": "clx...", "createdAt": "...", "isEncrypted": true }
}
```

---

### `GET /api/transactions`
Paginated retrieval of all stored records.

**Query params:**
| Param | Default | Max | Description |
|---|---|---|---|
| `page` | `1` | — | Page number |
| `limit` | `50` | `200` | Records per page |

**Response `200`:**
```json
{
  "status": "ok",
  "data": [ { "id": "...", "encryptedData": "...", "iv": "...", "authTag": "...", "isEncrypted": true, "createdAt": "..." } ],
  "pagination": { "page": 1, "limit": 50, "total": 120, "totalPages": 3 }
}
```

---

### `PATCH /api/transactions/:id`
Saves an AI or manual category label to a record.

**Request body:**
```json
{ "category": "Food & Dining" }
```

**Response `200`:**
```json
{ "status": "ok", "data": { "id": "...", "category": "Food & Dining", "updatedAt": "..." } }
```

---

### `DELETE /api/transactions/bulk`
Purges records the desktop has already decrypted and stored locally, reducing the server's attack surface.

**Request body:**
```json
{ "ids": ["clx...", "clx..."] }
```

**Response `200`:**
```json
{ "status": "ok", "deleted": 2 }
```

---

## Security Model

| Threat | Mitigation |
|---|---|
| **Server compromise** | Server stores only AES-256-GCM ciphertext. Attacker gains no financial data without the key. |
| **Network interception (phone → server)** | Only ciphertext + IV + auth tag travel over the network. Plaintext never leaves the device. |
| **Key theft from phone** | Encryption key is stored in the **Android Keystore** (hardware-backed on modern devices). Never written to disk in plaintext. |
| **Key theft from desktop** | Key is stored in **flutter_secure_storage** (Windows Credential Manager / Linux Secret Service / macOS Keychain). |
| **Replay attacks** | Each SMS produces a fresh random 12-byte IV; GCM auth tag ensures integrity. |
| **Fake bank SMS injection** | `SmsParser.looksLikeBankSms()` filters by sender ID format. Only alphanumeric 6-char originators are processed. |

> **Note:** The `/api/ingest` endpoint is currently unauthenticated at the application layer. For production deployments, add a reverse proxy (e.g. nginx) with an API key or mTLS.

---

## Configuration

### Backend — `.env`
```dotenv
DATABASE_URL="file:./dev.db"   # SQLite file path
PORT=3000                       # HTTP port (default: 3000)
```

### Mobile App — `lib/config/`
The backend ingest URL is set at runtime via the QR key-exchange flow. For development, the default URL can be changed in `ingest_client.dart`.

### Desktop App — Startup Screen
- **Server URL** — set via the UI on first launch and persisted in secure storage.
- **Encryption key** — generated or imported via the UI.
- **Ollama URL** — defaults to `http://localhost:11434`.

---

## Development

### Backend

```bash
# Type-check without emitting
npm run typecheck

# Prisma Studio — visual DB browser
npm run db:studio

# Reset database (WARNING: deletes all data)
npm run db:reset
```

### Flutter (mobile & desktop)

```bash
# Analyse for lint errors
flutter analyze

# Run tests
flutter test

# Format code
dart format .
```

### Database migrations

```bash
# Create a new migration after editing schema.prisma
npm run db:migrate

# Regenerate the Prisma client after schema changes
npm run db:generate
```

---

## Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.

1. Fork the repository.
2. Create a feature branch: `git checkout -b feat/your-feature`
3. Commit your changes using [Conventional Commits](https://www.conventionalcommits.org/).
4. Push and open a pull request against `main`.

---

## License

This project is licensed under the **MIT License** — see [LICENSE](LICENSE) for details.
