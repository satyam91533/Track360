import math
from datetime import timedelta

from django.utils import timezone

from .models import AlertEvent, AlertPreference, Geofence
from .fcm import send_user_notification


def distance_m(lat1, lon1, lat2, lon2):
    radius = 6371000
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = math.radians(lat2 - lat1)
    dl = math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * radius * math.atan2(math.sqrt(a), math.sqrt(1 - a))


def evaluate_location(ping):
    """Create server-side alert events from authenticated location updates."""
    now = timezone.now()
    previous = (
        ping.owner.location_pings.filter(recorded_at__lt=ping.recorded_at)
        .order_by("-recorded_at").first()
    )
    for fence in Geofence.objects.filter(owner=ping.owner, enabled=True):
        current_inside = distance_m(
            ping.latitude, ping.longitude, fence.latitude, fence.longitude
        ) <= fence.radius_m
        previous_inside = False
        if previous:
            previous_inside = distance_m(
                previous.latitude, previous.longitude, fence.latitude, fence.longitude
            ) <= fence.radius_m
        if current_inside != previous_inside:
            event = AlertEvent.objects.create(
                owner=ping.owner,
                geofence=fence,
                kind="geofence_enter" if current_inside else "geofence_exit",
                message=f"{fence.name}: {'entered' if current_inside else 'exited'}",
                latitude=ping.latitude,
                longitude=ping.longitude,
            )
            send_user_notification(ping.owner, "Track360 location alert", event.message, {"type": "location_alert", "alert_id": event.id, "kind": event.kind})

    preference, _ = AlertPreference.objects.get_or_create(owner=ping.owner)
    if preference.enabled and ping.speed_mps is not None:
        speed_kph = ping.speed_mps * 3.6
        if speed_kph > preference.speed_limit_kph:
            recent = AlertEvent.objects.filter(
                owner=ping.owner, kind="overspeed", created_at__gte=now - timedelta(minutes=5)
            ).exists()
            if not recent:
                event = AlertEvent.objects.create(
                    owner=ping.owner,
                    kind="overspeed",
                    message=f"Speed limit exceeded: {speed_kph:.1f} km/h",
                    latitude=ping.latitude,
                    longitude=ping.longitude,
                    speed_kph=speed_kph,
                )
                send_user_notification(ping.owner, "Track360 overspeed alert", event.message, {"type": "location_alert", "alert_id": event.id, "kind": event.kind})
