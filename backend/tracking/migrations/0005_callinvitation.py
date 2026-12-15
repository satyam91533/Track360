import uuid
from django.conf import settings
from django.db import migrations, models
import django.db.models.deletion


class Migration(migrations.Migration):
    dependencies = [
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
        ("tracking", "0004_align_generated_index_names"),
    ]

    operations = [
        migrations.CreateModel(
            name="CallInvitation",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("room_id", models.UUIDField(default=uuid.uuid4, editable=False, unique=True)),
                ("status", models.CharField(choices=[("pending", "Pending"), ("accepted", "Accepted"), ("rejected", "Rejected"), ("ended", "Ended")], default="pending", max_length=12)),
                ("created_at", models.DateTimeField(auto_now_add=True)),
                ("expires_at", models.DateTimeField()),
                ("callee", models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name="incoming_call_invitations", to=settings.AUTH_USER_MODEL)),
                ("caller", models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name="outgoing_call_invitations", to=settings.AUTH_USER_MODEL)),
            ],
        ),
    ]
