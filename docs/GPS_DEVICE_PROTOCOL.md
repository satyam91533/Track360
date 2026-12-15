# GPS tracker integration

Track360 provides a generic authenticated HTTP ingestion adapter. It is not a claim of compatibility with every tracker.

## Device requirements

- Powered GPS tracker with a working SIM/data plan.
- A model that can send HTTPS requests to a custom server, directly or through a vendor gateway/bridge.
- A unique device ID and high-entropy device token provisioned by the server administrator.
- A documented device protocol or a tested adapter for the exact make/model/firmware.

## HTTP contract

Send a POST request to:

`https://YOUR_API_HOST/api/devices/ingest/`

Headers:

- `Content-Type: application/json`
- `X-Track360-Device: YOUR_DEVICE_ID`
- `X-Track360-Token: YOUR_DEVICE_SECRET`

JSON body:

```json
{
  "latitude": 26.8025,
  "longitude": 84.5160,
  "accuracy_m": 8,
  "speed_mps": 12.5,
  "heading": 145,
  "recorded_at": "2026-12-15T02:30:00Z"
}
```

The server validates the device ID and SHA-256 token hash, associates the ping with the vehicle owner, updates last-seen coordinates, and evaluates geofence/overspeed rules. The device secret must never be committed to the repository or embedded in a public mobile app.

## What is not yet verified

No physical tracker make/model has been supplied or tested. Many trackers use proprietary TCP protocols, binary packets, SMS commands, vendor cloud APIs, or different coordinate encodings. Such a device needs a model-specific decoder/bridge before it can send the JSON contract above. Ignition, battery, SOS and tamper signals are not claimed unless a device reports them and an adapter validates them.

Before enabling fleet use, test reconnects, stale-device detection, clock drift, duplicate packets, authentication rotation, GPS accuracy and SIM/network outages.
