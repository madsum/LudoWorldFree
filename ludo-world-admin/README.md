# ludo-world-admin

Android-first Flutter companion app for the Ludo World Free admin portal. It uses the existing Spring Boot admin API and Cloud SQL data; it does not create another backend.

## Features

- Admin username/password sign-in with the JWT stored in Android secure storage.
- Overview cards for live players, active announcements, unread feedback, recent broadcasts, and unread inbox items.
- Online player search and profile details, including country, sign-in provider, game modes, connection count, and timestamps.
- Announcement templates, category, title/message validation, 1 hour/24 hour/7 day expiry, mailbox delivery, preview, history filters, details, resend, and deactivation.
- Feedback inbox filters and search, conversation history polling, player replies, internal notes, resolve/reopen, and delete.
- Dashboard refresh every 12 seconds and refresh on app resume.
- Launcher icon uses `ludo-world-admin.png`.

## Build and run

From this directory:

```sh
flutter pub get
flutter run --dart-define=API_BASE_URL=https://ludo-websocket-backend-7rhnb54xmq-ew.a.run.app/api/v1
```

The production API URL above is the default. Override it for another environment with `--dart-define=API_BASE_URL=...`.

Build the Europe backend-configured release APK and install it on a connected Android phone:

```bash
./build-release-apk-eu.sh
./install-apk-released.sh
```

The build script reads the deployed `europe-west1` Cloud Run URL from `gcloud` (project `ludo-world-free3` by default) and configures the app to use its `/api/v1` API. Override `PROJECT_ID`, `REGION`, or `BACKEND_SERVICE` if needed. The install script uses the APK at `build/app/outputs/flutter-apk/app-release.apk`; connect a phone with USB debugging enabled and confirm it appears in `adb devices` first.

Admin credentials are supplied at sign-in; no admin password or JWT signing key is bundled in the app.
