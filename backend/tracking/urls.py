from rest_framework.routers import DefaultRouter
from django.urls import path, include
from .alert_api import alerts, alert_preferences, acknowledge_alert
from .views import VehicleViewSet, TripViewSet, GeofenceViewSet, LocationShareViewSet, latest_location, my_latest_location, device_ingest, authorize_voice_call, call_invitations, respond_call_invitation, register_fcm_device, chat_contacts, chat_messages

router = DefaultRouter()
router.register("vehicles", VehicleViewSet, basename="vehicle")
router.register("trips", TripViewSet, basename="trip")
router.register("geofences", GeofenceViewSet, basename="geofence")
router.register("shares", LocationShareViewSet, basename="share")

urlpatterns = [
    path("", include(router.urls)),
    path("location/", latest_location),\n    path("chat/contacts/", chat_contacts),\n    path("chat/messages/", chat_messages),
    path("notifications/device/", register_fcm_device),
    path("calls/authorize/", authorize_voice_call),
    path("calls/invitations/", call_invitations),
    path("calls/invitations/<int:invitation_id>/respond/", respond_call_invitation),
    path("location/latest/", my_latest_location),
    path("devices/ingest/", device_ingest),
    path("alerts/", alerts),
    path("alerts/preferences/", alert_preferences),
    path("alerts/<int:alert_id>/acknowledge/", acknowledge_alert),
]
