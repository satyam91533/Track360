from datetime import timedelta
from unittest.mock import patch

from django.contrib.auth import get_user_model
from django.utils import timezone
from rest_framework.test import APITestCase

from .models import CallSignal, CallInvitation, LocationShare, LocationPing, Vehicle


class VideoCallTests(APITestCase):
    def setUp(self):
        users = get_user_model()
        self.caller = users.objects.create_user(username="caller")
        self.callee = users.objects.create_user(username="callee")
        self.other = users.objects.create_user(username="other")
        self.share = LocationShare.objects.create(
            owner=self.caller, viewer=self.callee, accepted_at=timezone.now(),
            expires_at=timezone.now() + timedelta(hours=4),
        )
        self.client.force_authenticate(self.caller)

    def invite(self):
        with patch("tracking.views.send_user_notification") as push:
            response = self.client.post("/api/calls/invitations/", {
                "peer_id": self.callee.id, "call_type": "video",
            }, format="json")
        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.data["call_type"], "video")
        self.assertEqual(push.call_args.args[3]["call_type"], "video")
        return response.data["id"]

    def respond(self, invitation_id, action):
        return self.client.post(f"/api/calls/invitations/{invitation_id}/respond/", {"action": action}, format="json")

    def test_offer_answer_candidates_and_end(self):
        invitation_id = self.invite()
        path = f"/api/calls/invitations/{invitation_id}/signals/"
        self.assertEqual(self.client.post(path, {"type": "offer", "sdp": "offer"}, format="json").status_code, 409)
        self.assertEqual(self.respond(invitation_id, "accept").status_code, 403)
        self.client.force_authenticate(self.other)
        self.assertEqual(self.client.get(path).status_code, 404)
        self.assertEqual(self.client.get(f"/api/calls/invitations/{invitation_id}/ice/").status_code, 404)
        self.client.force_authenticate(self.callee)
        self.assertEqual(self.respond(invitation_id, "accept").status_code, 200)
        self.assertGreater(CallInvitation.objects.get(pk=invitation_id).expires_at, timezone.now() + timedelta(hours=1))
        self.assertEqual(self.client.post(path, {"type": "offer", "sdp": "bad"}, format="json").status_code, 403)
        self.client.force_authenticate(self.caller)
        offer = self.client.post(path, {"type": "offer", "sdp": "offer"}, format="json")
        self.assertEqual(offer.status_code, 201)
        candidate = {"candidate": "candidate:example", "sdpMid": "0", "sdpMLineIndex": 0}
        ice = self.client.post(path, {"type": "ice_candidate", "candidate": candidate}, format="json")
        self.assertEqual(ice.status_code, 201)
        self.assertEqual(self.client.get(path).data["signals"], [])
        self.client.force_authenticate(self.callee)
        received = self.client.get(path).data["signals"]
        self.assertEqual([item["type"] for item in received], ["offer", "ice_candidate"])
        self.assertEqual(received[1]["candidate"], candidate)
        self.assertEqual(self.client.get(path + f"?after={offer.data['id']}").data["signals"], [received[1]])
        self.assertEqual(self.client.post(path, {"type": "answer", "sdp": "answer"}, format="json").status_code, 201)
        self.client.force_authenticate(self.caller)
        self.assertEqual(self.client.get(path).data["signals"][0]["sdp"], "answer")
        self.assertEqual(self.respond(invitation_id, "end").status_code, 200)
        self.assertEqual(self.client.get(path).data, {"status": "ended", "signals": []})
        self.assertFalse(CallSignal.objects.filter(invitation_id=invitation_id).exists())

    def test_decline_expiry_and_revocation(self):
        invitation_id = self.invite()
        self.client.force_authenticate(self.callee)
        self.assertEqual(self.respond(invitation_id, "reject").status_code, 200)
        self.assertEqual(self.respond(invitation_id, "accept").status_code, 410)
        self.client.force_authenticate(self.caller)
        invitation_id = self.invite()
        self.client.force_authenticate(self.callee)
        self.share.revoked_at = timezone.now()
        self.share.save()
        self.assertEqual(self.respond(invitation_id, "accept").status_code, 403)

    @patch.dict("os.environ", {
        "TRACK360_TURN_URLS": "turn:relay.example.org:3478,turns:relay.example.org:5349",
        "TRACK360_TURN_SHARED_SECRET": "test-only-server-secret",
    })
    def test_short_lived_turn_credentials_only_for_accepted_participants(self):
        invitation_id = self.invite()
        path = f"/api/calls/invitations/{invitation_id}/ice/"
        self.assertEqual(self.client.get(path).status_code, 409)
        self.client.force_authenticate(self.callee)
        self.assertEqual(self.respond(invitation_id, "accept").status_code, 200)
        result = self.client.get(path)
        self.assertEqual(result.status_code, 200)
        self.assertTrue(result.data["turn_configured"])
        self.assertEqual(len(result.data["ice_servers"]), 2)
        self.assertNotIn("test-only-server-secret", str(result.data))
        self.assertTrue(result.data["ice_servers"][1]["username"].endswith(f":{self.callee.id}"))
        self.assertEqual(result["Cache-Control"], "no-store")

    def test_vehicle_ping_cannot_appear_as_phone_location(self):
        old_vehicle = Vehicle.objects.create(owner=self.caller, name="Old vehicle")
        LocationPing.objects.create(owner=self.caller, vehicle=old_vehicle, latitude=1, longitude=2)
        self.client.force_authenticate(self.callee)
        self.assertEqual(self.client.get(f"/api/shares/{self.share.id}/location/").status_code, 404)
