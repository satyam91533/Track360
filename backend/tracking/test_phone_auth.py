from unittest.mock import patch
from django.contrib.auth import get_user_model
from rest_framework.test import APITestCase
from rest_framework import status
from .models import PhoneIdentity

User = get_user_model()


class PhoneOtpAuthTests(APITestCase):
    @patch("tracking.phone_auth.firebase_auth.verify_id_token")
    @patch("tracking.phone_auth._firebase_app")
    def test_verified_firebase_phone_creates_phone_username_and_reuses_account(self, firebase_app, verify_token):
        firebase_app.return_value = object()
        verify_token.return_value = {"phone_number": "+919876543210", "uid": "firebase-user-1"}

        first = self.client.post("/api/auth/phone/", {"id_token": "verified-firebase-token"}, format="json")
        self.assertEqual(first.status_code, status.HTTP_200_OK)
        self.assertEqual(first.data["username"], "+919876543210")
        self.assertIn("access", first.data)
        self.assertTrue(PhoneIdentity.objects.filter(phone_number="+919876543210").exists())

        second = self.client.post("/api/auth/phone/", {"id_token": "verified-firebase-token"}, format="json")
        self.assertEqual(second.status_code, status.HTTP_200_OK)
        self.assertEqual(second.data["user_id"], first.data["user_id"])
        self.assertEqual(User.objects.filter(username="+919876543210").count(), 1)

    @patch("tracking.phone_auth._firebase_app", return_value=None)
    def test_phone_auth_requires_server_firebase_credentials(self, firebase_app):
        response = self.client.post("/api/auth/phone/", {"id_token": "token"}, format="json")
        self.assertEqual(response.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
