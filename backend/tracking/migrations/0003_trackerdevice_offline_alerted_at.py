from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [("tracking", "0002_alerts")]
    operations = [
        migrations.AddField(
            model_name="trackerdevice",
            name="offline_alerted_at",
            field=models.DateTimeField(blank=True, null=True),
        ),
    ]
