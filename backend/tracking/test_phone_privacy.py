from datetime import timedelta
from django.contrib.auth import get_user_model
from django.utils import timezone
from rest_framework.test import APITestCase
from .models import PhoneIdentity, LocationShare

User = get_user_model()


class PhoneNumberPrivacyTests(APITestCase):
    def setUp(self):
        self.owner = User.objects.create_user(username="privacy-owner", password="TestPass!2026")
        self.friend = User.objects.create_user(username="+919876543210", password="TestPass!2026")
        self.identity = PhoneIdentity.objects.create(
            user=self.friend, phone_number="+919876543210", display_name="",
            phone_visible_to_friends=False,
        )
        LocationShare.objects.create(
            owner=self.owner, viewer=self.friend, accepted_at=timezone.now(),
            expires_at=timezone.now() + timedelta(hours=12),
        )

    def test_phone_number_is_hidden_from_friends_until_owner_opts_in(self):
        self.client.force_authenticate(self.owner)
        hidden = self.client.get("/api/chat/contacts/")
        self.assertEqual(hidden.status_code, 200)
        self.assertEqual(hidden.data["items"][0]["username"], f"Track360 user {self.friend.id}")

        self.identity.phone_visible_to_friends = True
        self.identity.save(update_fields=["phone_visible_to_friends"])
        visible = self.client.get("/api/chat/contacts/")
        self.assertEqual(visible.data["items"][0]["username"], "+919876543210")

    def test_user_can_set_display_name_and_phone_visibility(self):
        self.client.force_authenticate(self.friend)
        saved = self.client.patch("/api/profile/", {
            "display_name": "My public name", "phone_visible_to_friends": False,
        }, format="json")
        self.assertEqual(saved.status_code, 200)
        self.assertEqual(saved.data["public_label"], "My public name")
        self.assertFalse(saved.data["phone_visible_to_friends"])
        self.assertNotIn("phone_number", saved.data)
        self.assertEqual(saved.data["username"], self.friend.username)
