import hashlib
import hmac
import os
from datetime import timedelta
from django.contrib.auth import get_user_model
from django.http import JsonResponse
from django.utils import timezone
from django.db.models import Q
from rest_framework import viewsets, status
from rest_framework.decorators import action, api_view, permission_classes
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework import generics
from .serializers import RegisterSerializer
from .models import Vehicle, Trip, RoutePoint, LocationShare, Geofence, LocationPing, TrackerDevice, CallInvitation, FCMDevice
from .alert_service import evaluate_location
from .fcm import send_user_notification
from .serializers import VehicleSerializer, TripSerializer, RoutePointSerializer, LocationShareSerializer, GeofenceSerializer, LocationPingSerializer

User = get_user_model()

class RegisterView(generics.CreateAPIView):
    serializer_class = RegisterSerializer
    permission_classes = [AllowAny]

@api_view(["GET"])
@permission_classes([AllowAny])
def health(request):
    return JsonResponse({"ok": True, "service": "Track360 API", "time": timezone.now().isoformat()})

class VehicleViewSet(viewsets.ModelViewSet):
    serializer_class = VehicleSerializer
    def get_queryset(self):
        return Vehicle.objects.filter(owner=self.request.user)
    def perform_create(self, serializer):
        serializer.save(owner=self.request.user)

class TripViewSet(viewsets.ModelViewSet):
    serializer_class = TripSerializer
    def get_queryset(self):
        return Trip.objects.filter(owner=self.request.user).prefetch_related("points")
    def perform_create(self, serializer):
        vehicle = serializer.validated_data.get("vehicle")
        if vehicle and vehicle.owner_id != self.request.user.id:
            from rest_framework.exceptions import ValidationError
            raise ValidationError({"vehicle": "Vehicle does not belong to this account."})
        serializer.save(owner=self.request.user)
    @action(detail=True, methods=["post"])
    def points(self, request, pk=None):
        trip = self.get_object()
        if not trip.is_recording:
            return Response({"detail": "Trip is already closed."}, status=400)
        payload = request.data if isinstance(request.data, list) else [request.data]
        serializer = RoutePointSerializer(data=payload, many=True)
        serializer.is_valid(raise_exception=True)
        serializer.save(trip=trip)
        return Response(serializer.data, status=201)
    @action(detail=True, methods=["post"])
    def finish(self, request, pk=None):
        trip = self.get_object()
        trip.is_recording = False
        trip.ended_at = timezone.now()
        trip.distance_m = float(request.data.get("distance_m", trip.distance_m))
        trip.save(update_fields=["is_recording", "ended_at", "distance_m"])
        return Response(self.get_serializer(trip).data)

class GeofenceViewSet(viewsets.ModelViewSet):
    serializer_class = GeofenceSerializer
    def get_queryset(self):
        return Geofence.objects.filter(owner=self.request.user)
    def perform_create(self, serializer):
        serializer.save(owner=self.request.user)

class LocationShareViewSet(viewsets.ModelViewSet):
    serializer_class = LocationShareSerializer
    http_method_names = ["get", "post", "delete", "head", "options"]
    def get_queryset(self):
        return LocationShare.objects.filter(Q(owner=self.request.user) | Q(viewer=self.request.user)).select_related("owner", "viewer")
    def perform_create(self, serializer):
        viewer = serializer.validated_data["viewer"]
        if viewer.id == self.request.user.id:
            from rest_framework.exceptions import ValidationError
            raise ValidationError({"viewer": "You cannot share location with yourself."})
        serializer.save(owner=self.request.user, expires_at=serializer.validated_data.get("expires_at", timezone.now() + timedelta(hours=24)))
    @action(detail=True, methods=["post"])
    def accept(self, request, pk=None):
        share = self.get_object()
        if share.viewer_id != request.user.id:
            return Response({"detail": "Only the invited person can accept."}, status=403)
        if share.revoked_at or share.expires_at <= timezone.now():
            return Response({"detail": "This invitation is no longer active."}, status=400)
        share.accepted_at = timezone.now()
        share.save(update_fields=["accepted_at"])
        return Response({"accepted": True})

    @action(detail=True, methods=["post"])
    def reject(self, request, pk=None):
        share = self.get_object()
        if share.viewer_id != request.user.id:
            return Response({"detail": "Only the invited person can reject."}, status=403)
        if share.accepted_at is not None:
            return Response({"detail": "An accepted invitation must be revoked by its owner."}, status=400)
        if share.revoked_at or share.expires_at <= timezone.now():
            return Response({"detail": "This invitation is no longer active."}, status=400)
        share.revoked_at = timezone.now()
        share.save(update_fields=["revoked_at"])
        return Response({"rejected": True})

    @action(detail=True, methods=["get"])
    def location(self, request, pk=None):
        share = self.get_object()
        if share.viewer_id != request.user.id or not share.active:
            return Response({"detail": "An accepted, active invitation is required."}, status=403)
        ping = LocationPing.objects.filter(owner=share.owner).first()
        if not ping:
            return Response({"detail": "No location is available yet."}, status=404)
        if ping.recorded_at < timezone.now() - timedelta(minutes=10):
            return Response({"detail": "The shared location is stale; the owner may have stopped tracking."}, status=404)
        return Response(LocationPingSerializer(ping).data)

    @action(detail=True, methods=["post"])
    def revoke(self, request, pk=None):
        share = self.get_object()
        if share.owner_id != request.user.id:
            return Response({"detail": "Only the owner can revoke this share."}, status=403)
        share.revoked_at = timezone.now()
        share.save(update_fields=["revoked_at"])
        return Response({"revoked": True})

@api_view(["POST"])
@permission_classes([IsAuthenticated])
def latest_location(request):
    serializer = LocationPingSerializer(data=request.data)
    serializer.is_valid(raise_exception=True)
    ping = serializer.save(owner=request.user)
    evaluate_location(ping)
    return Response({"id": ping.id, "recorded_at": ping.recorded_at}, status=201)

@api_view(["GET"])
@permission_classes([IsAuthenticated])
def my_latest_location(request):
    ping = LocationPing.objects.filter(owner=request.user).first()
    if not ping:
        return Response({"detail": "No location has been shared."}, status=404)
    return Response(LocationPingSerializer(ping).data)

@api_view(["POST"])
@permission_classes([AllowAny])
def device_ingest(request):
    device_id = request.headers.get("X-Track360-Device")
    token = request.headers.get("X-Track360-Token", "")
    if not device_id or not token:
        return Response({"detail": "Device credentials required."}, status=401)
    try:
        device = TrackerDevice.objects.select_related("vehicle__owner").get(device_id=device_id, is_active=True)
    except TrackerDevice.DoesNotExist:
        return Response({"detail": "Unknown device."}, status=401)
    digest = hashlib.sha256(token.encode()).hexdigest()
    if not hmac.compare_digest(digest, device.token_hash):
        return Response({"detail": "Invalid device credentials."}, status=401)
    serializer = LocationPingSerializer(data=request.data)
    serializer.is_valid(raise_exception=True)
    ping = serializer.save(owner=device.vehicle.owner, vehicle=device.vehicle)
    evaluate_location(ping)
    device.last_latitude = ping.latitude
    device.last_longitude = ping.longitude
    device.last_seen = timezone.now()
    device.offline_alerted_at = None
    device.save(update_fields=["last_latitude", "last_longitude", "last_seen", "offline_alerted_at"])
    return Response({"accepted": True, "received_at": device.last_seen}, status=201)


@api_view(["GET"])
@permission_classes([IsAuthenticated])
def authorize_voice_call(request):
    """Authorize a socket only for the two accounts named by its live call invitation."""
    peer_id = request.query_params.get("peer_id")
    room_id = request.query_params.get("room_id")
    try:
        peer_id = int(peer_id)
    except (TypeError, ValueError):
        return Response({"detail": "A valid peer_id is required."}, status=400)
    if peer_id == request.user.id:
        return Response({"detail": "You cannot call your own account."}, status=400)
    if not room_id:
        return Response({"detail": "A valid room_id is required."}, status=400)
    now = timezone.now()
    invitation = CallInvitation.objects.filter(
        Q(caller=request.user, callee_id=peer_id) | Q(caller_id=peer_id, callee=request.user),
        room_id=room_id,
        status__in=["pending", "accepted"],
        expires_at__gt=now,
    ).first()
    if invitation is None:
        return Response({"detail": "This call room is not assigned to these accounts or has expired."}, status=403)
    allowed = LocationShare.objects.filter(
        Q(owner=request.user, viewer_id=peer_id) | Q(owner_id=peer_id, viewer=request.user),
        accepted_at__isnull=False,
        revoked_at__isnull=True,
        expires_at__gt=now,
    ).exists()
    if not allowed:
        return Response({"detail": "Voice calls are allowed only between friends with an accepted, active connection."}, status=403)
    return Response({"caller_id": request.user.id, "peer_id": peer_id, "allowed": True})

@api_view(["GET", "POST"])
@permission_classes([IsAuthenticated])
def call_invitations(request):
    """List this account's recent calls or create a short-lived friend call invite."""
    if request.method == "GET":
        calls = CallInvitation.objects.filter(
            Q(caller=request.user) | Q(callee=request.user)
        ).select_related("caller", "callee").order_by("-created_at")[:20]
        return Response([{
            "id": call.id,
            "room_id": str(call.room_id),
            "caller_id": call.caller_id,
            "caller_username": call.caller.username,
            "callee_id": call.callee_id,
            "callee_username": call.callee.username,
            "status": call.status,
            "expires_at": call.expires_at,
        } for call in calls])

    try:
        peer_id = int(request.data.get("peer_id"))
    except (TypeError, ValueError):
        return Response({"detail": "A valid peer_id is required."}, status=400)
    if peer_id == request.user.id:
        return Response({"detail": "You cannot call your own account."}, status=400)
    now = timezone.now()
    allowed = LocationShare.objects.filter(
        Q(owner=request.user, viewer_id=peer_id) | Q(owner_id=peer_id, viewer=request.user),
        accepted_at__isnull=False,
        revoked_at__isnull=True,
        expires_at__gt=now,
    ).exists()
    if not allowed:
        return Response({"detail": "Calls are allowed only between friends with an accepted, active sharing connection."}, status=403)
    try:
        peer = User.objects.get(id=peer_id)
    except User.DoesNotExist:
        return Response({"detail": "Track360 friend not found."}, status=404)
    CallInvitation.objects.filter(
        caller=request.user, callee=peer, status="pending", expires_at__gt=now
    ).update(status="ended")
    invitation = CallInvitation.objects.create(
        caller=request.user, callee=peer, expires_at=now + timedelta(seconds=60)
    )
    send_user_notification(
        peer, f"Incoming call from {request.user.username}", "Open Track360 to answer the call.",
        {"type": "incoming_call", "invitation_id": invitation.id, "room_id": str(invitation.room_id)},
    )
    return Response({
        "id": invitation.id,
        "room_id": str(invitation.room_id),
        "caller_id": invitation.caller_id,
        "callee_id": invitation.callee_id,
        "status": invitation.status,
        "expires_at": invitation.expires_at,
    }, status=201)


@api_view(["POST"])
@permission_classes([IsAuthenticated])
def respond_call_invitation(request, invitation_id):
    try:
        invitation = CallInvitation.objects.select_related("caller", "callee").get(id=invitation_id)
    except CallInvitation.DoesNotExist:
        return Response({"detail": "Call invitation not found."}, status=404)
    if request.user.id not in (invitation.caller_id, invitation.callee_id):
        return Response({"detail": "This call invitation does not belong to your account."}, status=403)
    action_name = str(request.data.get("action", "")).lower()
    if action_name in ("accept", "reject"):
        if request.user.id != invitation.callee_id:
            return Response({"detail": "Only the invited friend can answer this call."}, status=403)
        if invitation.status != "pending" or invitation.expires_at <= timezone.now():
            return Response({"detail": "This call invitation has expired or is no longer pending."}, status=410)
        invitation.status = "accepted" if action_name == "accept" else "rejected"
    elif action_name == "end":
        invitation.status = "ended"
    else:
        return Response({"detail": "Action must be accept, reject or end."}, status=400)
    invitation.save(update_fields=["status"])
    return Response({"id": invitation.id, "room_id": str(invitation.room_id), "status": invitation.status})



@api_view(["POST", "DELETE"])
@permission_classes([IsAuthenticated])
def register_fcm_device(request):
    """Register or remove this signed-in user's Firebase Cloud Messaging token."""
    if request.method == "DELETE":
        token = str(request.data.get("token", "")).strip()
        if token:
            FCMDevice.objects.filter(user=request.user, token=token).delete()
        return Response({"registered": False})
    token = str(request.data.get("token", "")).strip()
    platform = str(request.data.get("platform", "android")).lower()
    if not token or len(token) > 4096:
        return Response({"detail": "A valid FCM token is required."}, status=400)
    if platform not in ("android", "ios"):
        return Response({"detail": "Platform must be android or ios."}, status=400)
    device, _ = FCMDevice.objects.update_or_create(
        token=token, defaults={"user": request.user, "platform": platform}
    )
    return Response({"registered": True, "platform": device.platform})


@api_view(["GET", "POST"])
@permission_classes([IsAuthenticated])
def chat_contacts(request):
    from .models import UserPresence, ChatMessage
    now = timezone.now()
    if request.method == "POST":
        typing_to = request.data.get("typing_to")
        peer = None
        if typing_to:
            try:
                peer_id = int(typing_to)
            except (TypeError, ValueError):
                return Response({"detail": "Invalid typing recipient."}, status=400)
            allowed = LocationShare.objects.filter(
                Q(owner=request.user, viewer_id=peer_id) | Q(owner_id=peer_id, viewer=request.user),
                accepted_at__isnull=False, revoked_at__isnull=True, expires_at__gt=now,
            ).exists()
            if not allowed:
                return Response({"detail": "Typing status is available only with an accepted friend."}, status=403)
            peer = User.objects.filter(id=peer_id).first()
        presence_defaults = {"last_seen": now}
        # A heartbeat without typing_to refreshes online status but preserves
        # an active typing indicator from the open conversation.
        if "typing_to" in request.data:
            presence_defaults.update({"typing_to": peer, "typing_at": now if peer else None})
        UserPresence.objects.update_or_create(user=request.user, defaults=presence_defaults)
        return Response({"online": True, "last_seen": now})
    UserPresence.objects.update_or_create(user=request.user, defaults={"last_seen": now})
    ChatMessage.objects.filter(recipient=request.user, delivered_at__isnull=True).update(delivered_at=now)
    shares = LocationShare.objects.filter(
        Q(owner=request.user) | Q(viewer=request.user),
        accepted_at__isnull=False, revoked_at__isnull=True, expires_at__gt=now,
    ).select_related("owner", "viewer")
    peers = {}
    for share in shares:
        peer = share.viewer if share.owner_id == request.user.id else share.owner
        presence = UserPresence.objects.filter(user=peer).first()
        latest = ChatMessage.objects.filter(
            Q(sender=request.user, recipient=peer) | Q(sender=peer, recipient=request.user)
        ).order_by("-created_at").first()
        peers[peer.id] = {
            "id": peer.id, "username": peer.username,
            "online": bool(presence and presence.last_seen >= now - timedelta(minutes=2)),
            "typing": bool(presence and presence.typing_to_id == request.user.id and presence.typing_at and presence.typing_at >= now - timedelta(seconds=8)),
            "last_seen": presence.last_seen if presence else None,
            "last_message": latest.body if latest else "",
            "last_message_at": latest.created_at if latest else None,
            "unread": ChatMessage.objects.filter(sender=peer, recipient=request.user, seen_at__isnull=True).count(),
        }
    return Response({"items": sorted(peers.values(), key=lambda item: item["username"].lower())})


@api_view(["GET", "POST"])
@permission_classes([IsAuthenticated])
def chat_messages(request):
    from .models import ChatMessage
    try:
        peer_id = int(request.query_params.get("peer_id") if request.method == "GET" else request.data.get("peer_id"))
    except (TypeError, ValueError):
        return Response({"detail": "A valid peer_id is required."}, status=400)
    now = timezone.now()
    connected = LocationShare.objects.filter(
        Q(owner=request.user, viewer_id=peer_id) | Q(owner_id=peer_id, viewer=request.user),
        accepted_at__isnull=False, revoked_at__isnull=True, expires_at__gt=now,
    ).exists()
    if not connected:
        return Response({"detail": "Chat is available only with an accepted Track360 friend."}, status=403)
    if request.method == "POST":
        body = str(request.data.get("body", "")).strip()
        if not body or len(body) > 4000:
            return Response({"detail": "Message must contain 1 to 4000 characters."}, status=400)
        try:
            recipient = User.objects.get(id=peer_id)
        except User.DoesNotExist:
            return Response({"detail": "Friend not found."}, status=404)
        msg = ChatMessage.objects.create(sender=request.user, recipient=recipient, body=body)
        send_user_notification(recipient, f"New message from {request.user.username}", body[:120], {
            "type": "chat_message", "sender_id": request.user.id, "message_id": msg.id,
        })
        return Response({
            "id": msg.id, "sender_id": msg.sender_id, "recipient_id": msg.recipient_id,
            "body": msg.body, "created_at": msg.created_at, "delivered_at": None, "seen_at": None,
            "status": "sent",
        }, status=201)
    ChatMessage.objects.filter(sender_id=peer_id, recipient=request.user, seen_at__isnull=True).update(
        delivered_at=now, seen_at=now
    )
    messages = ChatMessage.objects.filter(
        Q(sender=request.user, recipient_id=peer_id) | Q(sender_id=peer_id, recipient=request.user)
    ).order_by("-created_at")[:200]
    return Response({"items": [{
        "id": msg.id, "sender_id": msg.sender_id, "recipient_id": msg.recipient_id,
        "body": msg.body, "created_at": msg.created_at, "delivered_at": msg.delivered_at,
        "seen_at": msg.seen_at,
        "status": "seen" if msg.seen_at else "delivered" if msg.delivered_at else "sent",
    } for msg in reversed(list(messages))]})
