from django.db.models import Q
from django.utils import timezone
from datetime import timedelta
from .models import PhoneIdentity, LocationShare


def public_user_label(user, viewer=None):
    """Never expose a phone-based username unless the owner opted in and viewer is a friend."""
    identity = PhoneIdentity.objects.filter(user=user).only(
        "display_name", "phone_visible_to_friends", "phone_number"
    ).first()
    if not identity:
        return user.username
    if viewer is not None and viewer.pk != user.pk and identity.phone_visible_to_friends:
        now = timezone.now()
        connected = LocationShare.objects.filter(
            Q(owner=user, viewer=viewer) | Q(owner=viewer, viewer=user),
            accepted_at__isnull=False, revoked_at__isnull=True, expires_at__gt=now,
        ).exists()
        if connected:
            return identity.phone_number
    return identity.display_name.strip() or f"Track360 user {user.pk}"
