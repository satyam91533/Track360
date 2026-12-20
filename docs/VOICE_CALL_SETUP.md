# Track360 voice calling network setup

Track360 uses WebRTC for internet voice calls. Google STUN helps discover public network addresses, but STUN alone cannot relay audio when a carrier or Wi-Fi network blocks peer-to-peer connectivity.

## Configure TURN

1. Create a TURN service account with a WebRTC provider such as Metered or Twilio Network Traversal Service.
2. Generate time-limited TURN credentials where supported.
3. In GitHub repository Settings → Secrets and variables → Actions, add the repository secret `TRACK360_ICE_SERVERS_JSON`.
4. Store a JSON array in the secret using the exact ICE server format supplied by your provider. Example shape only; replace all placeholders and never commit real credentials:

```json
[
  {
    "urls": ["turn:turn.example.com:3478?transport=udp", "turns:turn.example.com:5349?transport=tcp"],
    "username": "TEMPORARY_USERNAME",
    "credential": "TEMPORARY_PASSWORD"
  }
]
```

5. Run the Android APK workflow again. The build injects the secret as `TRACK360_ICE_SERVERS_JSON`.

If the secret is absent or malformed, Track360 falls back to Google STUN. That fallback is not a substitute for TURN and cannot guarantee calls on restrictive networks.

## Security

A TURN username/password embedded in a mobile APK can be extracted. Prefer short-lived credentials minted by an authenticated backend endpoint. Never use a permanent provider master secret as the client TURN password.

## Incoming calls while the app is closed

The current incoming-call prompt is polled while the Connected Features screen is active. Background and terminated-app incoming call alerts need Firebase Cloud Messaging (FCM), Android Firebase app registration, service-account credentials stored securely on the backend, and Android Firebase configuration. Those account-specific credentials must be supplied before push delivery can be enabled and tested.
