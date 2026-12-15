from datetime import timedelta
from django.contrib.auth import get_user_model
from django.utils import timezone
from rest_framework.test import APITestCase
from rest_framework import status
from .models import Vehicle, Trip, LocationShare, LocationPing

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
