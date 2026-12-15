# Track360

Track360 is a privacy-first GPS and vehicle tracking project, starting in India.

## Planned platforms
- Android and iOS mobile apps
- Windows desktop app
- Web build for browser access

## Product scope
- Consent-based live phone location sharing
- Compatible GPS hardware tracker integration for bikes, cars and fleets
- Live map with current route trail
- Saved trip history, date filtering and route playback
- Geofence, overspeed and device-offline alerts
- Free tier with ads and optional Premium subscription

## Technology direction
- **Client:** Flutter
- **Backend:** Django + Django REST Framework
- **Database:** PostgreSQL
- **Live updates:** WebSockets
- **Maps:** OpenStreetMap by default; Google Maps as an optional provider
- **Notifications:** Firebase Cloud Messaging (to be configured)

## Important tracking requirements
A phone can share its location only after the user grants the required permissions and starts sharing. Tracking a vehicle independently of a phone requires a compatible GPS tracker installed in that vehicle, with a working SIM/data connection and supported device protocol. Track360 will not enable covert tracking.

## Repository layout (planned)
- `app/` — Flutter client
- `backend/` — Django API and realtime services
- `docs/` — product and engineering documentation

## Development status
**Stage 0 — repository and product foundation.** Live GPS, hardware integrations, accounts, alerts, payments and production deployment are not yet implemented.

## Local setup
Flutter and Python/Django setup instructions will be added as the application scaffold is committed. Start with the [official Flutter project guide](https://docs.flutter.dev/reference/create-new-app).
