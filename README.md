# Track360

Track360 is a privacy-first GPS and vehicle tracking project, starting in India.

## Platforms and technology
- Flutter client: Android first; iOS, Windows and Web platform folders can be generated.
- Django REST API with JWT authentication.
- PostgreSQL in deployment; SQLite for local development.
- OpenStreetMap map tiles in the current mobile client.
- Device integration is protocol-based and requires a compatible GPS tracker with SIM/data.

## Implemented in the repository
- Android Flutter client with Home, Live Map, Vehicles, History and More navigation.
- Phone GPS permission and user-started location stream with Android foreground notification configuration for screen-off tracking.
- User-started trip recording with a route polyline and saved trip history.
- Date-filtered trip history, route preview with interactive playback, distance/duration and trip deletion.
- Local vehicle list with add/delete and registration details.
- Django API foundation: account registration/JWT login, vehicles, trips and route points, latest location, consent-based share invitations (accept/revoke), geofences and authenticated GPS device ingestion.
- GitHub Actions Android APK build workflow.

## Still being completed / not production-ready
- Physical-device verification of screen-off/background GPS, iOS Always-permission flow and battery use.
- Flutter-to-backend API integration and real-time updates.
- Date filters and route playback.
- Vehicle tracker provisioning and testing against actual tracker models/protocols.
- Geofence/overspeed/offline notifications, push notification setup.
- Ads, premium billing, Google Maps provider, privacy/account deletion flows.
- iOS and Windows packaging, signing and store publishing.
- Security, load, battery and physical-device testing.

## Privacy and hardware requirements
A phone shares its location only after the user grants OS permissions and explicitly starts tracking. Another person's location is visible only after that person accepts a share invitation; the owner can revoke it. Independent vehicle tracking requires a compatible powered GPS tracker and active SIM/data service. Track360 is not designed for covert tracking.

## API local setup
See [backend/README.md](backend/README.md). For local development, install Python dependencies in backend/, run migrations, create a superuser and start Django.

## Android APK
The latest build status and downloadable artifact (when a run succeeds) are available from [GitHub Actions](https://github.com/satyam91533/Track360/actions/workflows/android-apk.yml).

## Important
The current repository is an active development build, not a finished production tracking service. Do not use it for safety-critical or commercial fleet monitoring until background operation, server integration, hardware compatibility and security testing are complete.
