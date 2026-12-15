from datetime import timedelta

from django.core.management.base import BaseCommand
from django.utils import timezone

from tracking.models import AlertEvent, TrackerDevice


class Command(BaseCommand):
    help = "Create one device-offline alert when an active GPS tracker has not checked in."

    def add_arguments(self, parser):
        parser.add_argument("--minutes", type=int, default=15)

    def handle(self, *args, **options):
        threshold = timezone.now() - timedelta(minutes=max(1, options["minutes"]))
        devices = TrackerDevice.objects.select_related("vehicle__owner").filter(
            is_active=True, last_seen__lt=threshold, offline_alerted_at__isnull=True
        )
        count = 0
        for device in devices.iterator():
            AlertEvent.objects.create(
                owner=device.vehicle.owner,
                kind="device_offline",
                message=f"GPS tracker {device.device_id} has not checked in.",
            )
            device.offline_alerted_at = timezone.now()
            device.save(update_fields=["offline_alerted_at"])
            count += 1
        self.stdout.write(self.style.SUCCESS(f"Created {count} device-offline alert(s)."))
