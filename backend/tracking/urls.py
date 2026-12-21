from rest_framework.routers import DefaultRouter
from django.urls import path, include
from .video_api import video_signals, video_ice_configuration
from .alert_api import alerts, alert_preferences, acknowledge_alert
from .profile_api import my_profile
from .social_api import live_spaces, join_live_space, live_space_posts, live_circles, join_live_circle, circle_locations, together_boards, join_together_board, board_items, update_board_item, time_capsules, open_time_capsule
from .views import TripViewSet, GeofenceViewSet, LocationShareViewSet, latest_location, my_latest_location, authorize_voice_call, call_invitations, respond_call_invitation, register_fcm_device, chat_contacts, chat_messages

router = DefaultRouter()
router.register("trips", TripViewSet, basename="trip")
router.register("geofences", GeofenceViewSet, basename="geofence")
router.register("shares", LocationShareViewSet, basename="share")

urlpatterns = [
    path("", include(router.urls)),
    path("profile/", my_profile),
    path("spaces/", live_spaces),
    path("spaces/join/", join_live_space),
    path("spaces/<int:space_id>/posts/", live_space_posts),
    path("circles/", live_circles),
    path("circles/join/", join_live_circle),
    path("circles/<int:circle_id>/locations/", circle_locations),
    path("boards/", together_boards),
    path("boards/join/", join_together_board),
    path("boards/<int:board_id>/items/", board_items),
    path("boards/<int:board_id>/items/<int:item_id>/", update_board_item),
    path("capsules/", time_capsules),
    path("capsules/<int:capsule_id>/open/", open_time_capsule),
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
