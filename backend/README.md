# Track360 API

Django REST API foundation for Track360. All account endpoints use JWT bearer authentication. Hardware ingestion is separate and requires a device ID plus a high-entropy token whose SHA-256 hash is stored in `TrackerDevice.token_hash`.

## Run locally

```bash
cd backend
python -m venv .venv
# Windows: .venv\\Scripts\\activate
# macOS/Linux: source .venv/bin/activate
pip install -r requirements.txt
python manage.py migrate
python manage.py createsuperuser
python manage.py runserver
```

## Endpoints

- `GET /api/health/` public health check
- `POST /api/auth/register/` create an account with username, email and password
- `POST /api/auth/token/` obtain JWT (username/password)
- `POST /api/auth/token/refresh/` refresh JWT
- `GET/POST /api/vehicles/` own vehicles
- `GET/POST /api/trips/` own trips
- `POST /api/trips/{id}/points/` append route points to an active trip
- `POST /api/trips/{id}/finish/` finish a trip
- `POST /api/location/` submit the signed-in user's location
- `GET /api/location/latest/` own latest location
- `GET/POST /api/geofences/` own geofences
- `GET/POST /api/shares/` create/list share invitations
- `POST /api/shares/{id}/accept/` accept an invitation as the invited viewer
- `GET /api/shares/{id}/location/` view the owner's latest location after acceptance
- `POST /api/shares/{id}/revoke/` revoke an invitation as its owner
- `POST /api/devices/ingest/` hardware GPS ingest with `X-Track360-Device` and `X-Track360-Token` headers

## Deployment notes

Set `DJANGO_SECRET_KEY`, `DATABASE_URL`, `ALLOWED_HOSTS`, `CORS_ALLOWED_ORIGINS`, and `DEBUG=false`. Run migrations and create an admin account before use. Serve only over HTTPS. Device tokens must be random, stored hashed, and never committed to source control.

This is an API foundation, not a production deployment. The mobile client must be connected to these endpoints; real tracker protocols, WebSocket fan-out, push alerts, payment and ad credentials remain integration work. The API test suite is in tracking/tests.py.
