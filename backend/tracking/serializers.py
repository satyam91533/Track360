from rest_framework import serializers
from .models import Trip, RoutePoint, LocationShare, Geofence, LocationPing

class RoutePointSerializer(serializers.ModelSerializer):
    class Meta:
        model = RoutePoint
        fields = ["id", "latitude", "longitude", "accuracy_m", "speed_mps", "heading", "recorded_at"]
        read_only_fields = ["id"]

class TripSerializer(serializers.ModelSerializer):
    points = RoutePointSerializer(many=True, read_only=True)
    class Meta:
        model = Trip
        fields = ["id", "source", "started_at", "ended_at", "distance_m", "is_recording", "points"]
        read_only_fields = ["id", "owner", "created_at", "source"]

class LocationShareSerializer(serializers.ModelSerializer):
    expires_at = serializers.DateTimeField(required=False)
    viewer_username = serializers.CharField(write_only=True, required=False)
    owner_username = serializers.SerializerMethodField()
    invited_username = serializers.SerializerMethodField()

    class Meta:
        model = LocationShare
        fields = ["id", "owner", "viewer", "viewer_username", "owner_username", "invited_username",
                  "accepted_at", "expires_at", "revoked_at", "created_at"]
        read_only_fields = ["id", "owner", "viewer", "owner_username", "invited_username",
                            "accepted_at", "revoked_at", "created_at"]

    def get_owner_username(self, obj):
        from .privacy import public_user_label
        return public_user_label(obj.owner, viewer=self.context.get('request').user if self.context.get('request') else None)

    def get_invited_username(self, obj):
        from .privacy import public_user_label
        return public_user_label(obj.viewer, viewer=self.context.get('request').user if self.context.get('request') else None)

    def validate(self, attrs):
        username = self.initial_data.get("viewer_username")
        if username:
            try:
                attrs["viewer"] = get_user_model().objects.get(username__iexact=username.strip())
            except get_user_model().DoesNotExist:
                raise serializers.ValidationError({"viewer_username": "No Track360 account found for this username."})
        if "viewer" not in attrs:
            raise serializers.ValidationError({"viewer_username": "Enter the invited person's Track360 username."})
        return attrs

    def create(self, validated_data):
        validated_data.pop("viewer_username", None)
        return super().create(validated_data)

class GeofenceSerializer(serializers.ModelSerializer):
    class Meta:
        model = Geofence
        fields = ["id", "name", "latitude", "longitude", "radius_m", "enabled", "created_at"]
        read_only_fields = ["id", "owner", "created_at"]

class LocationPingSerializer(serializers.ModelSerializer):
    class Meta:
        model = LocationPing
        fields = ["latitude", "longitude", "accuracy_m", "speed_mps", "heading", "recorded_at"]

from django.contrib.auth import get_user_model
from django.contrib.auth.password_validation import validate_password

class RegisterSerializer(serializers.ModelSerializer):
    password = serializers.CharField(write_only=True, min_length=8)
    class Meta:
        model = get_user_model()
        fields = ["id", "username", "email", "password"]
        read_only_fields = ["id"]
    def validate_password(self, value):
        validate_password(value)
        return value
    def create(self, validated_data):
        return get_user_model().objects.create_user(**validated_data)


from .models import AlertEvent, AlertPreference

class AlertEventSerializer(serializers.ModelSerializer):
    class Meta:
        model = AlertEvent
        fields = ["id", "kind", "message", "latitude", "longitude", "speed_kph", "acknowledged_at", "created_at"]
        read_only_fields = fields


class AlertPreferenceSerializer(serializers.ModelSerializer):
    speed_limit_kph = serializers.IntegerField(min_value=10, max_value=300)

    class Meta:
        model = AlertPreference
        fields = ["speed_limit_kph", "enabled", "updated_at"]
        read_only_fields = ["updated_at"]
