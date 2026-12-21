from django.core.management.base import BaseCommand

class Command(BaseCommand):
    help = "Deprecated: vehicle tracking is disabled."

    def add_arguments(self, parser):
        parser.add_argument("--minutes", type=int, default=15)

    def handle(self, *args, **options):
        self.stdout.write("Vehicle tracking is disabled; no tracker alerts created.")
