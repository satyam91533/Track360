# Track360

Track360 is a privacy-first GPS and vehicle tracking project, starting in India.

## Platforms and technology
- Flutter client: Android first; iOS, Windows and Web platform folders can be generated.
- Django REST API with JWT authentication.
- PostgreSQL in deployment; SQLite for local development.
- OpenStreetMap live tracking and routes; Google Maps location snapshots inside Track360 on Android, iOS and Windows.
- Device integration is protocol-based and requires a compatible GPS tracker with SIM/data.

## Implemented in the repository
- Android Flutter client with Home, Live Map, Vehicles, History and More navigation.
- Phone GPS permission and user-started location stream with Android foreground notification configuration for screen-off tracking.
- User-started trip recording with a route polyline and saved trip history.
- Date-filtered trip history, route preview with interactive playback, distance/duration and trip deletion.
- Local vehicle list with add/delete and registration details.
- Django API: account registration/JWT login, vehicles, trips and route points, latest location, username-based consent sharing invitations (accept/revoke), geofences, authenticated GPS device ingestion, server-side geofence/overspeed alert events and per-user speed thresholds.\n- Connected Features screen: account sign-in/registration, sharing invitations, accepted-location view, geofence setup, speed-alert settings and alert history.\n- Signed-in phone tracking can sync GPS pings to the configured backend.\n- Windows and unsigned iOS CI build workflows (release signing is not included).
- GitHub Actions Android APK build workflow.

## Still being completed / not production-ready
- Physical-device verification of screen-off/background GPS, iOS Always-permission flow and battery use.
- Production backend deployment and configuration of `TRACK360_API_BASE_URL` for mobile builds; realtime/WebSocket location fan-out.
- Date filters and route playback.
- Vehicle tracker provisioning and testing against actual tracker models/protocols.
- Push notifications (FCM/APNs), automated device-offline monitoring and delivery. Server-side geofence/overspeed event creation is implemented, but it is not yet push-delivered.
- Ads, premium billing, native Google Maps live tracking provider, privacy/account deletion flows.
- iOS and Windows builds are CI workflows; Apple signing, Windows installer packaging and store publishing remain.
- Security, load, battery and physical-device testing.

## Maps and sharing

Open **Live Map → Google Maps** to browse the Google Maps website inside Track360 or view your last GPS fix. Android and iOS use their system WebView; Windows 10 (1809+) and Windows 11 use Edge WebView2. No external Maps application is launched. The in-app view requires internet access and a compatible system WebView. This is a location snapshot, not a replacement for the Track360 live route map.

For the officially supported Google Maps Embed API view, enable Maps Embed API in a Google Cloud project, then set the GitHub Actions secret `TRACK360_GOOGLE_MAPS_EMBED_KEY` to a dedicated client API key restricted to that API. Users should understand that API keys in distributed client builds can be extracted; never use a server credential. The optional configured embed centers the map on the selected GPS fix. Without the key, the app tries the public Maps website in its built-in WebView; actual website behavior on each device must be verified. If Google content cannot load, return to Track360's live map rather than opening any outside app.

**Live Map → Share location** provides two choices: copy a fresh GPS fix as a Google Maps link (no Track360 account required; anyone who receives it can see the snapshot), or manage permission-based live sharing with a Track360 friend (a configured HTTPS backend and sign-in are required). Start tracking after signing in to send ongoing updates. Google Maps receives coordinates only when the user confirms opening a location in Maps; copied links cannot be revoked after sending.

## Privacy and hardware requirements
A phone shares its location only after the user grants OS permissions and explicitly starts tracking. Another person's location is visible only after that person accepts a share invitation; the owner can revoke it. Independent vehicle tracking requires a compatible powered GPS tracker and active SIM/data service. Track360 is not designed for covert tracking.

## API local setup
See [backend/README.md](backend/README.md). For production setup, mobile API configuration, scheduled offline checks, hardware, push notification and monetization requirements, see [docs/DEPLOYMENT_AND_PROVIDERS.md](docs/DEPLOYMENT_AND_PROVIDERS.md). For supported tracker HTTP payloads and hardware compatibility limits, see [docs/GPS_DEVICE_PROTOCOL.md](docs/GPS_DEVICE_PROTOCOL.md). For local development, install Python dependencies in backend/, run migrations, create a superuser and start Django.

## Android APK
The latest build status and downloadable artifact (when a run succeeds) are available from [GitHub Actions](https://github.com/satyam91533/Track360/actions/workflows/android-apk.yml).

## Important
The current repository is an active development build, not a finished production tracking service. Do not use it for safety-critical or commercial fleet monitoring until background operation, server integration, hardware compatibility and security testing are complete.
