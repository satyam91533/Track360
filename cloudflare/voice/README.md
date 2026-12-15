# Track360 Voice Signaling (Cloudflare)

Track360 voice calls use WebRTC for live audio and this Cloudflare Worker for
signaling. Voice media is not carried by the Worker.

## Current implementation

- Django creates short-lived call invitations and checks that the two accounts
  have an accepted, active location-sharing relationship.
- The Flutter app can place calls, show incoming call prompts while the
  Connected Features screen is open, and accept, reject or end calls.
- The Flutter WebRTC client exchanges offers, answers and ICE candidates through
  this Worker.
- The current client uses a public STUN server. TURN relay credentials are not
  configured, so some mobile networks or restrictive NATs may prevent audio
  connection.
- Incoming call prompts are foreground-only. Push notifications and background
  incoming-call wake-up are not implemented.

## Setup (do not deploy until the API is hosted)

1. Host the Track360 Django API on a public HTTPS origin with persistent
   PostgreSQL storage and run database migrations.
2. Set `TRACK360_API_ORIGIN` in `wrangler.jsonc` to the API origin, without
   an `/api` suffix.
3. From this directory run `npm install`, then `npm run typecheck`, then
   `npm run deploy`.
4. Add the resulting Worker URL as the GitHub repository variable
   `TRACK360_VOICE_SIGNAL_URL`. The Android, iOS and Windows build workflows
   pass this value into Flutter at build time.
5. Add the HTTPS API base ending in `/api` as the GitHub Actions secret
   `TRACK360_API_BASE_URL`.

## Manual test

1. Create two Track360 accounts on two phones.
2. Send a location-sharing invitation from one account and accept it on the
   other account.
3. Keep Track360 open on both phones and sign in.
4. Start GPS tracking on the phone whose location should be shared.
5. Place a voice call from the accepted friend connection and accept it on the
   other phone.
6. Test mute, speaker and end-call controls on real devices and different
   mobile networks.

Do not treat voice calling as production-ready until real-device tests pass,
TURN fallback is configured, and background call notifications are added if
required.
