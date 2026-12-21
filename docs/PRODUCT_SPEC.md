# Track360 — Product Specification

## 1. Product goal
Build a privacy-first live location and friend communication service that works across Android, iOS and Windows, initially for users in India.

## 2. MVP modules
1. **Home** — tracking overview and quick actions.
2. **Live Tracking** — user's own location and consent-based location sharing.
3. **Chat** — one-to-one messaging, presence, voice and video calls.
4. **People** — manage location-sharing invitations and permissions.
5. **History** — saved routes, date filter, distance, duration and playback.
6. **Alerts** — geofence, overspeed and device-offline alerts.
7. **Premium** — plan comparison and subscription entry point.
8. **Settings** — account, privacy, map provider and data controls.

Each main action should open a dedicated screen rather than overcrowding one page.

## 3. Route trail
- Record timestamped GPS points while a trip is active.
- Draw the active route as a colored polyline on the map.
- Persist completed trips in trip history.
- Allow date-based trip selection and route playback.
- Show start/end markers, distance and duration.
- Let the account owner delete their own trip history.
- Filter noisy GPS points by accuracy and impossible jumps where practical.
- Explain that raw GPS traces can drift; road snapping/map matching may be added later.

## 4. Phone location sharing
- Ask for OS location permission in context.
- Show a clear sharing-on indicator and an easy stop-sharing control.
- Share another person's location only after that person accepts an invitation.
- Use expiring/revocable share links; never expose a location publicly by default.

## 5. Friend communication
- Voice and Android-first video calls, with consent and camera/microphone controls.
- Vehicle hardware tracking is retired.

## 6. Maps
- Offer OpenStreetMap-based maps and an optional Google Maps provider.
- Keep map-provider keys out of source control.
- Review provider terms, attribution, quotas and pricing before production use.

## 7. Monetization
- Free: basic tracking, limited history and clearly labeled ads.
- Premium: ad-free experience, longer history, advanced alerts.
- Future business/fleet tier: team access and fleet reporting.
- Subscription pricing, payment gateway and ad network are not configured yet.

## 8. Security and privacy
- Authentication and authorization on every API endpoint.
- TLS in production and secure credential storage on devices.
- Consent-based sharing with revocation.
- Data retention controls and user-initiated deletion.
- Do not collect location when tracking is stopped, except explicitly disclosed platform-required behavior.
- Audit access to shared location data.

## 9. Suggested architecture
- Flutter client for Android, iOS, Windows and web.
- Django REST Framework API.
- PostgreSQL for users, trips, route points, chat messages and call invitations.
- WebSockets for live location updates.
- Background location collection only with explicit permissions and platform-compliant foreground/background behavior.
- Firebase Cloud Messaging for push notifications.

## 10. Delivery milestones
1. Repository foundation and Flutter/Django scaffolds.
2. App navigation, onboarding and account/authentication.
3. Consent-based phone GPS and live map.
4. Trip recording, route trail and history playback.
5. Android-first video calls and device verification.
6. Geofence/overspeed/offline alerts.
7. Premium, ads, payments and admin tools.
8. Security review, device testing and publishing.

## 11. Current status
This document describes the agreed scope. It is not a claim that the features above are already implemented.
