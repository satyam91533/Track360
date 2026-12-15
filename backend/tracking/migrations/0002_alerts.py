from django.conf import settings
from django.db import migrations, models
import django.db.models.deletion


class Migration(migrations.Migration):
    dependencies = [
        ("tracking", "0001_initial"),
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
    ]

    operations = [
        migrations.CreateModel(
            name="AlertPreference",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("speed_limit_kph", models.PositiveIntegerField(default=80)),
                ("enabled", models.BooleanField(default=True)),
                ("updated_at", models.DateTimeField(auto_now=True)),
                ("owner", models.OneToOneField(on_delete=django.db.models.deletion.CASCADE, related_name="alert_preference", to=settings.AUTH_USER_MODEL)),
            ],
        ),
        migrations.CreateModel(
            name="AlertEvent",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("kind", models.CharField(choices=[("geofence_enter", "Geofence entered"), ("geofence_exit", "Geofence exited"), ("overspeed", "Overspeed"), ("device_offline", "Device offline")], max_length=24)),
                ("message", models.CharField(max_length=240)),
                ("latitude", models.FloatField(blank=True, null=True)),
                ("longitude", models.FloatField(blank=True, null=True)),
                ("speed_kph", models.FloatField(blank=True, null=True)),
                ("acknowledged_at", models.DateTimeField(blank=True, null=True)),
                ("created_at", models.DateTimeField(auto_now_add=True)),
                ("geofence", models.ForeignKey(blank=True, null=True, on_delete=django.db.models.deletion.SET_NULL, to="tracking.geofence")),
                ("owner", models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name="alert_events", to=settings.AUTH_USER_MODEL)),
            ],
            options={"ordering": ["-created_at"]},
        ),
        migrations.AddIndex(
            model_name="alertevent",
            index=models.Index(fields=["owner", "-created_at"], name="tracking_al_owner_i_31b8a1_idx"),
        ),
    ]
