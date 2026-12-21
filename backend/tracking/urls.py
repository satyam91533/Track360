from rest_framework.routers import DefaultRouter
from django.urls import path, include
from .video_api import video_signals, video_ice_configuration
from .alert_api import alerts, alert_preferences, acknowledge_alert
from .views import TripViewSet, GeofenceViewSet, LocationShareViewSet, latest_location, my_latest_location, authorize_voice_call, call_invitations, respond_call_invitation, register_fcm_device, chat_contacts, chat_messages

router = DefaultRouter()
router.register("trips", TripViewSet, basename="trip")
router.register("geofences", GeofenceViewSet, basename="geofence")
router.register("shares", LocationShareViewSet, basename="share")

urlpatterns = [
    path("", include(router.urls)),
    path("location/", latest_location),
    path("chat/contacts/", chat_contacts),
    path("chat/messages/", chat_messages),
    path("notifications/device/", register_fcm_device),
    path("calls/authorize/", authorize_voice_call),
    path("calls/invitations/", call_invitations),
    path("calls/invitations/<int:invitation_id>/respond/", respond_call_invitation),
    path("calls/invitations/<int:invitation_id>/signals/", video_signals),
    path("calls/invitations/<int:invitation_id>/ice/", video_ice_configuration),
    path("location/latest/", my_latest_location),
    path("alerts/", alerts),
    path("alerts/preferences/", alert_preferences),
    path("alerts/<int:alert_id>/acknowledge/", acknowledge_alert),
]
