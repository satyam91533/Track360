"""Authenticated WebRTC signaling over Railway's existing Django API."""

import base64
import hashlib
import hmac
import os
import time

from django.db import transaction
from django.db.models import Q
from django.utils import timezone
from rest_framework.decorators import api_view, permission_classes
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from .models import CallInvitation, CallSignal, LocationShare


def _invitation(request, invitation_id, lock=False):
    calls = CallInvitation.objects.filter(id=invitation_id, call_type="video").filter(
        Q(caller=request.user) | Q(callee=request.user)
    )
    return (calls.select_for_update() if lock else calls).first()


def _active(call):
    now = timezone.now()
    return (call.status == "accepted" and call.expires_at > now and
            LocationShare.objects.filter(
                Q(owner_id=call.caller_id, viewer_id=call.callee_id) |
                Q(owner_id=call.callee_id, viewer_id=call.caller_id),
                accepted_at__isnull=False, revoked_at__isnull=True, expires_at__gt=now,
            ).exists())


@api_view(["GET", "POST"])
@permission_classes([IsAuthenticated])
@transaction.atomic
def video_signals(request, invitation_id):
    call = _invitation(request, invitation_id, lock=True)
    if call is None:
        return Response({"detail": "Video call not found."}, status=404)
    if not _active(call):
        if request.method == "GET":
            if call.status != "pending" or call.expires_at <= timezone.now():
                call.signals.all().delete()
            return Response({"status": "ended", "signals": []})
        return Response({"detail": "Video call is not active."}, status=409)
    if request.method == "GET":
        try:
            after = int(request.query_params.get("after", "0"))
            if after < 0:
                raise ValueError()
        except (TypeError, ValueError):
            return Response({"detail": "Invalid cursor."}, status=400)
        signals = call.signals.filter(id__gt=after).exclude(sender=request.user).order_by("id")[:100]
        return Response({"status": "accepted", "signals": [
            {"id": signal.id, "type": signal.kind, **signal.payload} for signal in signals
        ]})
    if not isinstance(request.data, dict):
        return Response({"detail": "Invalid signal payload."}, status=400)
    kind = request.data.get("type")
    if kind in ("offer", "answer"):
        if (kind == "offer") != (request.user.id == call.caller_id):
            return Response({"detail": "Invalid negotiation role."}, status=403)
        sdp = request.data.get("sdp")
        if not isinstance(sdp, str) or not sdp or len(sdp) > 65536:
            return Response({"detail": "Invalid session description."}, status=400)
        if kind == "answer" and not call.signals.filter(kind="offer").exists():
            return Response({"detail": "Offer is required before answer."}, status=409)
        payload = {"sdp": sdp}
        if call.signals.filter(kind=kind).exists():
            return Response({"detail": "Session description already submitted."}, status=409)
    elif kind == "ice_candidate":
        candidate = request.data.get("candidate")
        if not isinstance(candidate, dict):
            return Response({"detail": "Invalid ICE candidate."}, status=400)
        value, mid, index = candidate.get("candidate"), candidate.get("sdpMid"), candidate.get("sdpMLineIndex")
        if not isinstance(value, str) or not value or len(value) > 4096 or not (
            mid is None or isinstance(mid, str) and len(mid) <= 128
        ) or not (index is None or type(index) is int and 0 <= index <= 128):
            return Response({"detail": "Invalid ICE candidate."}, status=400)
        payload = {"candidate": {"candidate": value, "sdpMid": mid, "sdpMLineIndex": index}}
    else:
        return Response({"detail": "Unknown signal type."}, status=400)
    if call.signals.count() >= 512:
        return Response({"detail": "Negotiation signal limit exceeded."}, status=429)
    signal = CallSignal.objects.create(invitation=call, sender=request.user, kind=kind, payload=payload)
    return Response({"id": signal.id}, status=201)


@api_view(["GET"])
@permission_classes([IsAuthenticated])
def video_ice_configuration(request, invitation_id):
    call = _invitation(request, invitation_id)
    if call is None:
        return Response({"detail": "Video call not found."}, status=404)
    if not _active(call):
        return Response({"detail": "Video call is not active."}, status=409)
    servers = [{"urls": "stun:stun.l.google.com:19302"}]
    # Optional coturn REST credentials. Never return the shared secret itself.
    urls = [url.strip() for url in os.getenv("TRACK360_TURN_URLS", "").split(",")
            if url.strip().startswith(("turn:", "turns:"))]
    secret = os.getenv("TRACK360_TURN_SHARED_SECRET", "")
    if urls and secret:
        username = f"{int(time.time()) + 7800}:{request.user.id}"
        credential = base64.b64encode(hmac.new(
            secret.encode(), username.encode(), hashlib.sha1
        ).digest()).decode()
        servers.append({"urls": urls, "username": username, "credential": credential})
    response = Response({"ice_servers": servers, "turn_configured": bool(urls and secret)})
    response["Cache-Control"] = "no-store"
    return response
