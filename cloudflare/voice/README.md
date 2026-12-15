# Track360 Voice Signaling (Cloudflare)

This Worker is the WebRTC signaling transport only. It does not carry voice media.
Audio is intended to flow peer-to-peer using WebRTC; a TURN relay may be needed on
some mobile networks and must be configured separately.

## Setup

1. Deploy the Track360 Django API over HTTPS (not Render unless explicitly chosen).
2. Set `TRACK360_API_ORIGIN` in `wrangler.jsonc` to that API origin.
3. Run `npm install` and `npx wrangler deploy` from this directory.
4. The Worker checks each WebSocket connection against Django's
   `/api/calls/authorize/?peer_id=...` endpoint. Only accepted, unrevoked,
   unexpired friend connections are authorized.
5. Configure the app with the resulting `wss://...` signaling URL.

## Current limitations

- Both people must have Track360 open and join the same call room.
- This signaling transport does not yet provide push notifications or background
  incoming-call alerts.
- The mobile WebRTC client, call invitation lifecycle, TURN credentials and
  real-device call tests are separate required integration steps.
- Do not treat this service as production-ready until those steps are complete.
