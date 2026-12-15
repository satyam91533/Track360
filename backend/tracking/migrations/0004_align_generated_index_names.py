from django.db import migrations


class Migration(migrations.Migration):
    dependencies = [("tracking", "0003_trackerdevice_offline_alerted_at")]

    operations = [
        migrations.RenameIndex(
            model_name="alertevent",
            old_name="tracking_al_owner_i_31b8a1_idx",
            new_name="tracking_al_owner_i_5ab6bd_idx",
        ),
        migrations.RenameIndex(
            model_name="locationping",
            old_name="tracking_lo_owner_i_9f1e8d_idx",
            new_name="tracking_lo_owner_i_2ce5af_idx",
        ),
        migrations.RenameIndex(
            model_name="routepoint",
            old_name="tracking_ro_trip_id_2f7c6e_idx",
            new_name="tracking_ro_trip_id_844356_idx",
        ),
    ]
