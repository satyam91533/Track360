# Android video calling

Track360 0.6 adds one-to-one, consent-based WebRTC video calls. Open Chat, select an accepted friend and tap the video camera. The other phone must accept before camera and microphone permissions are requested. Both endpoints use the existing JWT-authenticated Railway API.

- Call invitations are valid for 60 seconds; accepted calls have a two-hour upper limit.
- Offer, answer and ICE signals are exchanged over authenticated HTTPS. Only the two participants in an accepted, unexpired invitation with an active friendship can access signals.
- The video/audio media goes over WebRTC directly or through TURN, not through the Django backend. TURN relays encrypted WebRTC packets.
- Android: allow camera and microphone, and notifications for incoming-call alerts. Opening the alert brings the app to the pending incoming call. Native full-screen ringing from a terminated app is not implemented.
- Voice calling uses the existing signaling provider and remains separate. This release's video calls are Android-first.

## Railway

The normal backend deploy applies migration 0008. First verify backend checks and /api/health/. No changes to Firebase, JWT, or database secrets are needed.

For reliable calls across carrier networks, provision a public coturn-compatible TURN service with TCP/UDP media relay ports and TLS where supported. Set these variables in the Railway backend service (not the APK or GitHub source):

- TRACK360_TURN_URLS: comma-separated turn/turns URLs for the provisioned relay.
- TRACK360_TURN_SHARED_SECRET: the relay's REST shared authentication secret.

The server issues temporary HMAC credentials only for accepted video calls. The app never receives the shared secret. If these variables are not configured, the API returns STUN only, so calls may fail across restrictive NATs or mobile carriers. A valid provisioned TURN relay and checked connectivity are required before claiming reliable cross-network calls. Do not reuse a static build-time secret for video.

## Device acceptance tests

1. Install the same new APK on two Android phones; sign into two accounts and accept the friend connection.
2. Send a chat message; verify seen and online status still work.
3. Start a video call from chat; accept on the second phone. Verify camera and microphone permission prompts.
4. Verify both video feeds and both audio directions, microphone mute, camera off/on, camera flip, cancel/reject, and hang-up from either side.
5. Repeat on different Wi-Fi/cellular networks with TURN configured. Test notification opening with the receiving app backgrounded.
6. Test camera/mic denial, interruption, and permission revocation, and verify live location and existing voice calls.
7. Check that vehicle menu/hardware ingestion are absent and phone-only location still works.

CI tests the API and builds the APK; it cannot verify two real camera feeds, network NAT traversal, or call notifications on physical phones.
