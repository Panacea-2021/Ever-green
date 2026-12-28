# EverGreen

Enterprise-grade Flutter mobile application with Clean Architecture.

## Features

- 🔐 **Authentication**: JWT-based login/registration with secure token storage
- 📱 **Dashboard**: Personalized dashboard with user info and activity
- 👤 **Profile Management**: View and edit user profile
- ⚙️ **Settings**: App preferences and account management
- 🌐 **Real-time Updates**: WebSocket support for live data
- 📬 **Push Notifications**: Firebase-based notifications

## Architecture

This project follows **Clean Architecture** with a **feature-first** folder structure:

```
lib/
├── app.dart                    # App widget
├── main_dev.dart              # Dev entry point
├── main_staging.dart          # Staging entry point
├── main_prod.dart             # Production entry point
├── core/                      # Core functionality
│   ├── config/               # Environment configuration
│   ├── errors/               # Error handling & failures
│   ├── network/              # API client, interceptors
│   ├── router/               # Navigation (go_router)
│   ├── storage/              # Secure storage
│   ├── theme/                # App theme & colors
│   ├── utils/                # Validators, helpers
│   └── widgets/              # Core widgets
├── features/                  # Feature modules
│   ├── auth/
│   │   ├── data/            # Repositories implementation
│   │   ├── domain/          # Models, repositories, use cases
│   │   └── presentation/    # Screens, providers, widgets
│   ├── dashboard/
│   ├── profile/
│   └── settings/
└── shared/                    # Shared components
    ├── providers/            # Global state providers
    └── widgets/              # Reusable widgets
```

## Tech Stack

- **State Management**: flutter_riverpod
- **Navigation**: go_router
- **HTTP Client**: Dio
- **Real-time**: web_socket_channel
- **Secure Storage**: flutter_secure_storage
- **Functional Programming**: fpdart
- **Code Generation**: freezed, json_serializable
- **Push Notifications**: firebase_messaging

## Getting Started

### Prerequisites

- Flutter SDK >= 3.0.0
- Dart SDK >= 3.0.0

### Installation

1. Install dependencies:
   ```bash
   flutter pub get
   ```

2. Run code generation:
   ```bash
   dart run build_runner build --delete-conflicting-outputs
   ```

3. Run the app:
   ```bash
   # Development
   flutter run -t lib/main_dev.dart

   # Staging
   flutter run -t lib/main_staging.dart

   # Production
   flutter run -t lib/main_prod.dart
   ```

### Deploying the website

Build the web app with a base path matching where the host serves it. For a
custom domain or a site served from the domain root:

```bash
flutter build web --release --base-href /
```

For a GitHub Pages project site, use the repository name as the path:

```bash
flutter build web --release --base-href /<repository-name>/
```

For Vercel, use `/` as the base path (the repository name is not part of the
Vercel site URL), publish `build/web`, and configure a single-page-app fallback
to `index.html` for app routes. The web app uses path URLs such as `/login`
(no `/#/`). The build environment must have Flutter installed before running
the build command.

The static host must serve `index.html` for app routes such as `/services` and
`/contact` (while serving existing asset files normally). Without that
single-page-app fallback, direct links and page refreshes on those routes return
a host-level 404.

## Environment Configuration

The app uses compile-time environment variables via `--dart-define-from-file` for configuration.

### Quick Start

1. Copy the example environment file:
   ```bash
   cp .env.example .env
   ```

2. Edit `.env` with your configuration values (API URLs, Firebase credentials, etc.)

3. Run with environment file:
   ```bash
   flutter run --dart-define-from-file=.env
   ```

### Environment Files

| File | Purpose |
|------|---------|
| `.env.example` | Template with all available variables (committed to git) |
| `.env` | Your local configuration (ignored by git) |

### Available Variables

#### API Configuration
| Variable | Description | Default |
|----------|-------------|---------|
| `API_BASE_URL` | Backend API URL override for development and production, or staging when no staging URL is set | `https://evergreen-backend-lgmy.onrender.com/` |
| `STAGING_API_BASE_URL` | Backend API URL used by the staging entrypoint | `https://staging-2i9i.onrender.com/` |
| `API_KEY` | API key for auth endpoints | `evergreen_api_key` |

#### Network Timeouts
| Variable | Description | Default |
|----------|-------------|---------|
| `CONNECTION_TIMEOUT` | Connection timeout (ms) | `60000` |
| `RECEIVE_TIMEOUT` | Receive timeout (ms) | `60000` |

#### Environment Mode
| Variable | Description | Default |
|----------|-------------|---------|
| `ENVIRONMENT` | Environment mode (dev/staging/prod) | `dev` |
| `ENABLE_LOGGING` | Enable debug logging | `true` |

#### Firebase Configuration
Configure push notifications by platform:

**Android:**
- `FIREBASE_ANDROID_API_KEY`
- `FIREBASE_ANDROID_APP_ID`
- `FIREBASE_ANDROID_MESSAGING_SENDER_ID`
- `FIREBASE_ANDROID_PROJECT_ID`
- `FIREBASE_ANDROID_STORAGE_BUCKET`

**iOS:**
- `FIREBASE_IOS_API_KEY`
- `FIREBASE_IOS_APP_ID`
- `FIREBASE_IOS_MESSAGING_SENDER_ID`
- `FIREBASE_IOS_PROJECT_ID`
- `FIREBASE_IOS_STORAGE_BUCKET`
- `FIREBASE_IOS_BUNDLE_ID`

**Web:**
- `FIREBASE_WEB_API_KEY`
- `FIREBASE_WEB_APP_ID`
- `FIREBASE_WEB_MESSAGING_SENDER_ID`
- `FIREBASE_WEB_PROJECT_ID`
- `FIREBASE_WEB_AUTH_DOMAIN`
- `FIREBASE_WEB_STORAGE_BUCKET`

#### Feature Flags
| Variable | Description | Default |
|----------|-------------|---------|
| `FEATURE_SHOW_DEBUG_INFO` | Show debug info in UI | `true` |
| `FEATURE_ENABLE_ANALYTICS` | Enable analytics | `false` |
| `FEATURE_ENABLE_CRASH_REPORTING` | Enable crash reporting | `false` |

#### App Information
| Variable | Description | Default |
|----------|-------------|---------|
| `APP_NAME` | App display name | `Evergreen` |
| `APP_VERSION` | Version override | (from pubspec) |
| `URL_SCHEME` | Deep link scheme | `evergreen` |
| `WEB_APP_URL` | Web app URL for sharing | `http://localhost:8080` |

#### Development Settings
| Variable | Description | Default |
|----------|-------------|---------|
| `USE_MOCK_API` | Use mock API responses | `false` |
| `PRESERVE_STATE_ON_HOT_RELOAD` | Preserve state on reload | `true` |

### Running Different Environments

```bash
# Development (with .env file)
flutter run -t lib/main_dev.dart --dart-define-from-file=.env

# Staging
flutter run -t lib/main_staging.dart --dart-define-from-file=.env

# Production
flutter run -t lib/main_prod.dart --dart-define-from-file=.env

# Override specific variables
flutter run --dart-define-from-file=.env --dart-define=API_BASE_URL=http://localhost:3000/
```

### Building for Release

```bash
# Android
flutter build apk --dart-define-from-file=.env

# iOS
flutter build ios --dart-define-from-file=.env

# Web
flutter build web --dart-define-from-file=.env --base-href /
```

## Testing

```bash
# Run unit tests
flutter test

# Run with coverage
flutter test --coverage

# Run integration tests
flutter test integration_test
```

## License

This project is proprietary and confidential.
