from rest_framework import serializers
from .models import Vehicle, Trip, RoutePoint, LocationShare, Geofence, LocationPing

class VehicleSerializer(serializers.ModelSerializer):
    class Meta:
        model = Vehicle
        fields = ["id", "name", "registration_number", "vehicle_type", "created_at"]
        read_only_fields = ["id", "created_at"]

class RoutePointSerializer(serializers.ModelSerializer):
    class Meta:
        model = RoutePoint
        fields = ["id", "latitude", "longitude", "accuracy_m", "speed_mps", "heading", "recorded_at"]
        read_only_fields = ["id"]

class TripSerializer(serializers.ModelSerializer):
    points = RoutePointSerializer(many=True, read_only=True)
    class Meta:
        model = Trip
        fields = ["id", "vehicle", "source", "started_at", "ended_at", "distance_m", "is_recording", "points"]
        read_only_fields = ["id", "owner", "created_at"]

class LocationShareSerializer(serializers.ModelSerializer):
    expires_at = serializers.DateTimeField(required=False)
    class Meta:
        model = LocationShare
        fields = ["id", "viewer", "accepted_at", "expires_at", "revoked_at", "created_at"]
        read_only_fields = ["id", "owner", "accepted_at", "revoked_at", "created_at"]

class GeofenceSerializer(serializers.ModelSerializer):
    class Meta:
        model = Geofence
        fields = ["id", "name", "latitude", "longitude", "radius_m", "enabled", "created_at"]
        read_only_fields = ["id", "owner", "created_at"]

class LocationPingSerializer(serializers.ModelSerializer):
    class Meta:
        model = LocationPing
        fields = ["latitude", "longitude", "accuracy_m", "speed_mps", "heading", "recorded_at"]
