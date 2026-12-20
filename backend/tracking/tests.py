from datetime import timedelta
from django.contrib.auth import get_user_model
from django.core.management import call_command
from django.utils import timezone
from rest_framework.test import APITestCase
from rest_framework import status
from .models import Vehicle, Trip, LocationShare, LocationPing, TrackerDevice, AlertEvent, CallInvitation

User = get_user_model()

class Track360ApiTests(APITestCase):
    def setUp(self):
        self.owner = User.objects.create_user(username="owner", password="TestPass!2026")
        self.viewer = User.objects.create_user(username="viewer", password="TestPass!2026")

    def test_registration_and_jwt_login(self):
        response = self.client.post("/api/auth/register/", {
            "username": "newuser", "email": "new@example.com",
            "password": "A-Strong-Password-2026!"
        }, format="json")
        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        token = self.client.post("/api/auth/token/", {
            "username": "newuser", "password": "A-Strong-Password-2026!"
        }, format="json")
        self.assertEqual(token.status_code, status.HTTP_200_OK)
        self.assertIn("access", token.data)

    def test_vehicle_list_is_account_scoped(self):
        Vehicle.objects.create(owner=self.owner, name="My bike")
        Vehicle.objects.create(owner=self.viewer, name="Other bike")
        self.client.force_authenticate(self.owner)
        response = self.client.get("/api/vehicles/")
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(len(response.data), 1)
        self.assertEqual(response.data[0]["name"], "My bike")

    def test_trip_route_points_and_finish(self):
        self.client.force_authenticate(self.owner)
        trip_response = self.client.post("/api/trips/", {"source": "phone"}, format="json")
        self.assertEqual(trip_response.status_code, status.HTTP_201_CREATED)
        trip_id = trip_response.data["id"]
        point_response = self.client.post(f"/api/trips/{trip_id}/points/", {
            "latitude": 26.8025, "longitude": 84.5160, "accuracy_m": 8
        }, format="json")
        self.assertEqual(point_response.status_code, status.HTTP_201_CREATED)
        finish = self.client.post(f"/api/trips/{trip_id}/finish/", {"distance_m": 1200}, format="json")
        self.assertEqual(finish.status_code, status.HTTP_200_OK)
        self.assertFalse(finish.data["is_recording"])

    def test_location_share_requires_viewer_acceptance_and_can_be_revoked(self):
        share = LocationShare.objects.create(
            owner=self.owner, viewer=self.viewer,
            expires_at=timezone.now() + timedelta(hours=12)
        )
        LocationPing.objects.create(owner=self.owner, latitude=26.8025, longitude=84.5160)
        self.client.force_authenticate(self.viewer)
        denied = self.client.get(f"/api/shares/{share.id}/location/")
        self.assertEqual(denied.status_code, status.HTTP_403_FORBIDDEN)
        accepted = self.client.post(f"/api/shares/{share.id}/accept/", {}, format="json")
        self.assertEqual(accepted.status_code, status.HTTP_200_OK)
        allowed = self.client.get(f"/api/shares/{share.id}/location/")
        self.assertEqual(allowed.status_code, status.HTTP_200_OK)
        self.client.force_authenticate(self.owner)
        revoked = self.client.post(f"/api/shares/{share.id}/revoke/", {}, format="json")
        self.assertEqual(revoked.status_code, status.HTTP_200_OK)
        self.client.force_authenticate(self.viewer)
        denied_again = self.client.get(f"/api/shares/{share.id}/location/")
        self.assertEqual(denied_again.status_code, status.HTTP_403_FORBIDDEN)


    def test_geofence_and_overspeed_alerts_are_created_from_location(self):
        from .models import Geofence, AlertEvent
        self.client.force_authenticate(self.owner)
        Geofence.objects.create(
            owner=self.owner, name="Home", latitude=26.8025, longitude=84.5160,
            radius_m=200, enabled=True
        )
        response = self.client.post("/api/location/", {
            "latitude": 26.8025, "longitude": 84.5160,
            "accuracy_m": 5, "speed_mps": 30
        }, format="json")
        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        kinds = set(AlertEvent.objects.filter(owner=self.owner).values_list("kind", flat=True))
        self.assertIn("geofence_enter", kinds)
        self.assertIn("overspeed", kinds)

    def test_alert_preferences_are_private_to_signed_in_user(self):
        self.client.force_authenticate(self.owner)
        saved = self.client.patch("/api/alerts/preferences/", {
            "speed_limit_kph": 60, "enabled": True
        }, format="json")
        self.assertEqual(saved.status_code, status.HTTP_200_OK)
        self.assertEqual(saved.data["speed_limit_kph"], 60)
        self.client.force_authenticate(self.viewer)
        other = self.client.get("/api/alerts/preferences/")
        self.assertEqual(other.status_code, status.HTTP_200_OK)
        self.assertEqual(other.data["speed_limit_kph"], 80)


    def test_location_share_can_be_invited_by_username(self):
        self.client.force_authenticate(self.owner)
        response = self.client.post("/api/shares/", {"viewer_username": "viewer"}, format="json")
        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        self.assertEqual(response.data["invited_username"], "viewer")
        self.assertIsNone(response.data["accepted_at"])

    def test_invited_viewer_can_reject_location_share(self):
        share = LocationShare.objects.create(
            owner=self.owner, viewer=self.viewer,
            expires_at=timezone.now() + timedelta(hours=12),
        )
        self.client.force_authenticate(self.viewer)
        response = self.client.post(f"/api/shares/{share.id}/reject/", {}, format="json")
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        share.refresh_from_db()
        self.assertIsNotNone(share.revoked_at)
        self.client.force_authenticate(self.owner)
        forbidden = self.client.post(f"/api/shares/{share.id}/reject/", {}, format="json")
        self.assertEqual(forbidden.status_code, status.HTTP_403_FORBIDDEN)


    def test_offline_checker_creates_only_one_alert_per_offline_period(self):
        vehicle = Vehicle.objects.create(owner=self.owner, name="Test bike")
        TrackerDevice.objects.create(
            vehicle=vehicle, device_id="tracker-test-001",
            token_hash="a" * 64, last_seen=timezone.now() - timedelta(hours=1)
        )
        call_command("check_offline_devices", minutes=15)
        call_command("check_offline_devices", minutes=15)
        self.assertEqual(
            AlertEvent.objects.filter(owner=self.owner, kind="device_offline").count(), 1
        )


    def test_shared_location_rejects_stale_location_points(self):
        share = LocationShare.objects.create(
            owner=self.owner, viewer=self.viewer,
            accepted_at=timezone.now(), expires_at=timezone.now() + timedelta(hours=12)
        )
        LocationPing.objects.create(
            owner=self.owner, latitude=26.8025, longitude=84.5160,
            recorded_at=timezone.now() - timedelta(minutes=20)
        )
        self.client.force_authenticate(self.viewer)
        response = self.client.get(f"/api/shares/{share.id}/location/")
        self.assertEqual(response.status_code, status.HTTP_404_NOT_FOUND)

    def test_voice_call_socket_requires_matching_live_invitation_and_friendship(self):
        share = LocationShare.objects.create(
            owner=self.owner, viewer=self.viewer,
            accepted_at=timezone.now(),
            expires_at=timezone.now() + timedelta(hours=12),
        )
        invitation = CallInvitation.objects.create(
            caller=self.owner, callee=self.viewer,
            expires_at=timezone.now() + timedelta(seconds=60),
        )
        self.client.force_authenticate(self.owner)
        allowed = self.client.get(
            f"/api/calls/authorize/?peer_id={self.viewer.id}&room_id={invitation.room_id}"
        )
        self.assertEqual(allowed.status_code, status.HTTP_200_OK)
        self.assertTrue(allowed.data["allowed"])

        wrong_room = self.client.get(
            f"/api/calls/authorize/?peer_id={self.viewer.id}&room_id=00000000-0000-0000-0000-000000000000"
        )
        self.assertEqual(wrong_room.status_code, status.HTTP_403_FORBIDDEN)

        share.revoked_at = timezone.now()
        share.save(update_fields=["revoked_at"])
        denied = self.client.get(
            f"/api/calls/authorize/?peer_id={self.viewer.id}&room_id={invitation.room_id}"
        )
        self.assertEqual(denied.status_code, status.HTTP_403_FORBIDDEN)

    def test_voice_call_rejects_unaccepted_friendship(self):
        LocationShare.objects.create(
            owner=self.owner, viewer=self.viewer,
            expires_at=timezone.now() + timedelta(hours=12),
        )
        invitation = CallInvitation.objects.create(
            caller=self.owner, callee=self.viewer,
            expires_at=timezone.now() + timedelta(seconds=60),
        )
        self.client.force_authenticate(self.owner)
        response = self.client.get(
            f"/api/calls/authorize/?peer_id={self.viewer.id}&room_id={invitation.room_id}"
        )
        self.assertEqual(response.status_code, status.HTTP_403_FORBIDDEN)

    def test_voice_call_socket_rejects_missing_room_id(self):
        self.client.force_authenticate(self.owner)
        response = self.client.get(f"/api/calls/authorize/?peer_id={self.viewer.id}")
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    def test_voice_call_invitation_requires_friendship_and_can_be_accepted(self):
        LocationShare.objects.create(
            owner=self.owner, viewer=self.viewer,
            accepted_at=timezone.now(),
            expires_at=timezone.now() + timedelta(hours=12),
        )
        self.client.force_authenticate(self.owner)
        created = self.client.post("/api/calls/invitations/", {
            "peer_id": self.viewer.id,
        }, format="json")
        self.assertEqual(created.status_code, status.HTTP_201_CREATED)
        invitation_id = created.data["id"]
        self.assertEqual(created.data["status"], "pending")

        self.client.force_authenticate(self.viewer)
        incoming = self.client.get("/api/calls/invitations/")
        self.assertEqual(incoming.status_code, status.HTTP_200_OK)
        self.assertEqual(incoming.data[0]["id"], invitation_id)
        accepted = self.client.post(
            f"/api/calls/invitations/{invitation_id}/respond/",
            {"action": "accept"}, format="json"
        )
        self.assertEqual(accepted.status_code, status.HTTP_200_OK)
        self.assertEqual(accepted.data["status"], "accepted")

    def test_voice_call_invitation_cannot_be_answered_by_unrelated_user(self):
        stranger = User.objects.create_user(username="stranger", password="TestPass!2026")
        invitation = CallInvitation.objects.create(
            caller=self.owner, callee=self.viewer,
            expires_at=timezone.now() + timedelta(seconds=60),
        )
        self.client.force_authenticate(stranger)
        response = self.client.post(
            f"/api/calls/invitations/{invitation.id}/respond/",
            {"action": "accept"}, format="json"
        )
        self.assertEqual(response.status_code, status.HTTP_403_FORBIDDEN)



    def test_friend_chat_persists_messages_and_seen_receipts(self):
        LocationShare.objects.create(
            owner=self.owner, viewer=self.viewer,
            accepted_at=timezone.now(), expires_at=timezone.now() + timedelta(hours=12),
        )
        self.client.force_authenticate(self.owner)
        sent = self.client.post("/api/chat/messages/", {
            "peer_id": self.viewer.id, "body": "Hello friend"
        }, format="json")
        self.assertEqual(sent.status_code, status.HTTP_201_CREATED)
        self.assertEqual(sent.data["status"], "sent")
        self.client.force_authenticate(self.viewer)
        contacts = self.client.get("/api/chat/contacts/")
        self.assertEqual(contacts.status_code, status.HTTP_200_OK)
        self.assertEqual(contacts.data["items"][0]["unread"], 1)
        received = self.client.get(f"/api/chat/messages/?peer_id={self.owner.id}")
        self.assertEqual(received.status_code, status.HTTP_200_OK)
        self.assertEqual(received.data["items"][0]["body"], "Hello friend")
        self.assertEqual(received.data["items"][0]["status"], "seen")
