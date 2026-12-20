import json
import logging
import os

import firebase_admin
from firebase_admin import credentials, messaging

logger = logging.getLogger(__name__)


def _firebase_app():
    raw = os.environ.get("FIREBASE_SERVICE_ACCOUNT_JSON", "").strip()
    if not raw:
        return None
    try:
        try:
            return firebase_admin.get_app()
        except ValueError:
            return firebase_admin.initialize_app(credentials.Certificate(json.loads(raw)))
    except Exception:
        logger.exception("Firebase Admin initialization failed")
        return None


def send_user_notification(user, title, body, data=None):
    """Best-effort FCM push; API requests continue if push is unavailable."""
    app = _firebase_app()
    if app is None:
        return 0
    from .models import FCMDevice
    devices = list(FCMDevice.objects.filter(user=user).only("id", "token"))
    sent = 0
    for device in devices:
        try:
            message = messaging.Message(
                notification=messaging.Notification(title=title, body=body),
                data={str(k): str(v) for k, v in (data or {}).items()},
                token=device.token,
            )
            messaging.send(message, app=app)
            sent += 1
        except messaging.UnregisteredError:
            device.delete()
        except Exception:
            logger.exception("FCM send failed for device %s", device.pk)
    return sent
