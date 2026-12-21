# Track360 deployment and provider setup

## 1. Deploy the Django API

Deploy the `backend/` directory as a Python web service. Use a persistent PostgreSQL database; do not use ephemeral local SQLite for production. Configure:

- `DJANGO_SECRET_KEY`: a unique random secret
- `DEBUG=false`
- `DATABASE_URL`: PostgreSQL connection string
- `ALLOWED_HOSTS`: the API host, without scheme
- `CORS_ALLOWED_ORIGINS`: optional browser origins if a web client is hosted separately

Run `python manage.py migrate`, create an admin account, and verify `/api/health/` over HTTPS.

Use the existing Railway service and deploy from the main branch after CI checks.

## 2. Connect mobile builds

Set the GitHub Actions repository secret `TRACK360_API_BASE_URL` to the API base ending in `/api`, for example `https://your-api-host.example/api`. The Android, iOS and Windows workflows pass this value into the Flutter build. If it is unset, the app intentionally shows that remote features are not configured.

## 3. Video calling

See [VIDEO_CALL_SETUP.md](VIDEO_CALL_SETUP.md) for Railway signaling and TURN configuration. Vehicle tracking is retired; remove any old tracker-offline scheduler.

## 4. Push notifications

The current app displays server-generated alert events after refresh. Push delivery is not enabled yet. It requires a Firebase project, Android Firebase configuration, iOS APNs/Firebase setup, and server-side Firebase Admin credentials. Keep service-account credentials in the hosting provider's secret store, never in Git.

## 6. Ads and Premium

Ad serving and subscription billing are not active. To complete them, configure the ad-network app IDs/ad unit IDs and the store/payment provider products, test accounts, policy disclosures and app-store billing flows. Never put private payment keys or service credentials in the Flutter app or repository. Test purchases and ads must use provider test mode until release approval.

## 7. Platform releases

GitHub Actions builds Android APK, Windows desktop and an unsigned iOS app. iOS distribution requires Apple signing certificates/provisioning and an Apple Developer account. Windows distribution still needs installer packaging and signing. The generated CI artifacts are engineering builds, not store-ready signed releases.
