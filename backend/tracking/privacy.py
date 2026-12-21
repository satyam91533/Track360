from .models import PhoneIdentity


def public_user_label(user):
    """Never expose a phone-based username as a display name."""
    identity = PhoneIdentity.objects.filter(user=user).only("display_name").first()
    if identity:
        return identity.display_name.strip() or f"Track360 user {user.pk}"
    return user.username


def phone_visible_to(user, viewer):
    if user.pk == viewer.pk:
        identity = PhoneIdentity.objects.filter(user=user).only("phone_visible_to_friends", "phone_number").first()
        return identity.phone_number if identity else None
    identity = PhoneIdentity.objects.filter(user=user).only("phone_visible_to_friends", "phone_number").first()
    if not identity or not identity.phone_visible_to_friends:
        return None
    return identity.phone_number
