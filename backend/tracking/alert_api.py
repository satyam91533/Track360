from django.utils import timezone
from rest_framework.decorators import api_view, permission_classes
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response

from .models import AlertEvent, AlertPreference
from .serializers import AlertEventSerializer, AlertPreferenceSerializer


@api_view(["GET"])
@permission_classes([IsAuthenticated])
def alerts(request):
    items = AlertEvent.objects.filter(owner=request.user).exclude(kind="device_offline")[:100]
    return Response(AlertEventSerializer(items, many=True).data)


@api_view(["GET", "PUT", "PATCH"])
@permission_classes([IsAuthenticated])
def alert_preferences(request):
    preference, _ = AlertPreference.objects.get_or_create(owner=request.user)
    if request.method == "GET":
        return Response(AlertPreferenceSerializer(preference).data)
    serializer = AlertPreferenceSerializer(preference, data=request.data, partial=request.method == "PATCH")
    serializer.is_valid(raise_exception=True)
    serializer.save()
    return Response(serializer.data)


@api_view(["POST"])
@permission_classes([IsAuthenticated])
def acknowledge_alert(request, alert_id):
    try:
        event = AlertEvent.objects.get(id=alert_id, owner=request.user)
    except AlertEvent.DoesNotExist:
        return Response({"detail": "Alert not found."}, status=404)
    event.acknowledged_at = timezone.now()
    event.save(update_fields=["acknowledged_at"])
    return Response({"acknowledged": True})
