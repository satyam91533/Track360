from datetime import timedelta
from django.contrib.auth import get_user_model
from django.utils import timezone
from rest_framework.test import APITestCase
from rest_framework import status
from .models import LiveSpace, LiveCircle, TogetherBoard, TimeCapsule

User = get_user_model()


class SocialSuiteApiTests(APITestCase):
    def setUp(self):
        self.owner = User.objects.create_user(username="owner-social", password="TestPass!2026")
        self.friend = User.objects.create_user(username="+919876543210", password="TestPass!2026")
        self.client.force_authenticate(self.owner)

    def test_live_space_is_invitation_only_and_members_can_post(self):
        created = self.client.post("/api/spaces/", {"name": "Weekend room"}, format="json")
        self.assertEqual(created.status_code, status.HTTP_201_CREATED)
        space_id = created.data["id"]
        code = created.data["invite_code"]
        self.client.force_authenticate(self.friend)
        denied = self.client.get(f"/api/spaces/{space_id}/posts/")
        self.assertEqual(denied.status_code, status.HTTP_403_FORBIDDEN)
        joined = self.client.post("/api/spaces/join/", {"invite_code": code}, format="json")
        self.assertEqual(joined.status_code, status.HTTP_200_OK)
        sent = self.client.post(f"/api/spaces/{space_id}/posts/", {"body": "Hello space"}, format="json")
        self.assertEqual(sent.status_code, status.HTTP_201_CREATED)
        self.assertEqual(sent.data["body"], "Hello space")

    def test_live_circle_locations_are_private_to_members(self):
        created = self.client.post("/api/circles/", {"name": "Trip circle"}, format="json")
        circle_id, code = created.data["id"], created.data["invite_code"]
        self.client.force_authenticate(self.friend)
        self.assertEqual(self.client.get(f"/api/circles/{circle_id}/locations/").status_code, status.HTTP_403_FORBIDDEN)
        self.client.post("/api/circles/join/", {"invite_code": code}, format="json")
        updated = self.client.post(f"/api/circles/{circle_id}/locations/", {
            "latitude": 26.8, "longitude": 84.5, "accuracy_m": 10
        }, format="json")
        self.assertEqual(updated.status_code, status.HTTP_200_OK)
        locations = self.client.get(f"/api/circles/{circle_id}/locations/")
        self.assertEqual(locations.status_code, status.HTTP_200_OK)
        self.assertEqual(locations.data[0]["user_id"], self.friend.id)

    def test_together_board_requires_membership_and_supports_tasks(self):
        created = self.client.post("/api/boards/", {"title": "Trip plan"}, format="json")
        board_id, code = created.data["id"], created.data["invite_code"]
        self.client.force_authenticate(self.friend)
        denied = self.client.get(f"/api/boards/{board_id}/items/")
        self.assertEqual(denied.status_code, status.HTTP_403_FORBIDDEN)
        self.client.post("/api/boards/join/", {"invite_code": code}, format="json")
        item = self.client.post(f"/api/boards/{board_id}/items/", {
            "kind": "task", "content": {"text": "Book tickets"}
        }, format="json")
        self.assertEqual(item.status_code, status.HTTP_201_CREATED)
        done = self.client.patch(f"/api/boards/{board_id}/items/{item.data['id']}/", {"completed": True}, format="json")
        self.assertTrue(done.data["completed"])

    def test_time_capsule_stays_locked_until_unlock_time(self):
        future = timezone.now() + timedelta(days=2)
        created = self.client.post("/api/capsules/", {
            "title": "Future me", "message": "A note", "unlock_at": future.isoformat(),
            "recipient_usernames": [self.friend.username],
        }, format="json")
        self.assertEqual(created.status_code, status.HTTP_201_CREATED)
        capsule_id = created.data["id"]
        self.client.force_authenticate(self.friend)
        locked = self.client.post(f"/api/capsules/{capsule_id}/open/")
        self.assertEqual(locked.status_code, 423)
        capsule = TimeCapsule.objects.get(id=capsule_id)
        capsule.unlock_at = timezone.now() - timedelta(seconds=1)
        capsule.save(update_fields=["unlock_at"])
        opened = self.client.post(f"/api/capsules/{capsule_id}/open/")
        self.assertEqual(opened.status_code, status.HTTP_200_OK)
        self.assertEqual(opened.data["message"], "A note")
