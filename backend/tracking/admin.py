from django.contrib import admin
from .models import Trip, RoutePoint, LocationShare, Geofence, LocationPing, AlertEvent, AlertPreference

admin.site.register([Trip, RoutePoint, LocationShare, Geofence, LocationPing, AlertEvent, AlertPreference])
