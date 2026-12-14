# Elder Care — Project Architecture

This document describes the folder architecture for the **elder_care** Flutter application. The project follows a **Feature-based Clean Architecture** designed for **Android**, **iOS**, and **Web**, with responsive cross-platform UI and a decoupled data layer (mock data initially, transitioning to REST API integration).

---

## Top-Level Structure

- **`assets/`**: Static resources bundled with the application.
  - `images/`: Raster and vector image assets (photos, illustrations, backgrounds).
  - `icons/`: Custom app and UI icon assets.
  - `fonts/`: Custom typography font files.
  - `animations/`: Animation assets (e.g., Lottie/Rive files).
  - `mock_data/`: Static JSON or fixture files used as mock backend data during initial development.

- **`lib/`**: Primary Dart source code directory.
  - `main.dart`: Application entry point.
  - `app/`: Application-wide shell, wiring, and top-level configuration.
  - `core/`: Cross-cutting infrastructure, utilities, and platform-level abstractions.
  - `shared/`: Reusable UI components, models, providers, and layouts shared across multiple features.
  - `features/`: Independent, self-contained feature modules.

- **`test/`**: Unit and widget tests.
- **`integration_test/`**: End-to-end integration tests across Android, iOS, and Web.
- **`docs/`**: Project and architecture documentation.

---

## `lib/app/` — Application Shell

- **`routes/`**: Application routing table, route names, and navigation configuration.
- **`theme/`**: Global `ThemeData`, color palettes, typography scales, and spacing tokens (including accessibility-friendly contrast and sizing for elder care).
- **`config/`**: Environment configuration, feature flags, and app-level initialization settings (e.g., toggling mock vs. REST API data sources).

---

## `lib/core/` — Core Infrastructure

- **`constants/`**: App-wide constant values (API endpoints, timeouts, storage keys, asset paths).
- **`network/`**: HTTP client setup, interceptors, request/response wrappers, and connectivity handling for future REST API integration.
- **`services/`**: Core application services (logging, notifications, permissions, analytics, etc.).
- **`storage/`**: Local persistence abstractions (key-value preferences, secure storage, local cache).
- **`utils/`**: Pure helper functions, formatters, validators, and Dart extensions.
- **`errors/`**: Custom failure/exception types and centralized error mapping.
- **`responsive/`**: Breakpoints, screen-size helpers, and adaptive scaling utilities for Android, iOS, and Web.

---

## `lib/shared/` — Shared Components

- **`widgets/`**: Reusable, feature-agnostic UI widgets (buttons, cards, inputs, loading/error states).
- **`models/`**: Common domain/data models shared by multiple features (e.g., pagination, API response envelopes, shared entities).
- **`providers/`**: Global or cross-feature state providers.
- **`layouts/`**: Reusable responsive page scaffolds and shell layouts (mobile, tablet, and web/desktop).

---

## `lib/features/` — Feature Modules

Each feature added here should be self-contained and follow Clean Architecture layers internally:

```text
features/<feature_name>/
  data/          # Data sources (mock & remote), DTOs, repository implementations
  domain/        # Entities, repository interfaces, use cases
  presentation/  # Screens/pages, feature-specific widgets, state controllers/providers
```

Keeping data sources behind domain repository interfaces allows seamless switching from `assets/mock_data/` to live REST API endpoints in `core/network/` without modifying presentation or domain logic.
