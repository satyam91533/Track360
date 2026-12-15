from django.contrib import admin
from .models import Vehicle, TrackerDevice, Trip, RoutePoint, LocationShare, Geofence, LocationPing

admin.site.register([Vehicle, TrackerDevice, Trip, RoutePoint, LocationShare, Geofence, LocationPing])
