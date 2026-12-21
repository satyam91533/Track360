from rest_framework.decorators import api_view, permission_classes
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from .models import PhoneIdentity
from .privacy import public_user_label


@api_view(["GET", "PATCH"])
@permission_classes([IsAuthenticated])
def my_profile(request):
    identity = PhoneIdentity.objects.filter(user=request.user).first()
    if identity is None:
        return Response({"detail": "This account has not completed phone verification."}, status=409)
    if request.method == "PATCH":
        if "display_name" in request.data:
            name = str(request.data.get("display_name", "")).strip()
            if len(name) > 40:
                return Response({"detail": "Display name must be 40 characters or fewer."}, status=400)
            identity.display_name = name
        if "phone_visible_to_friends" in request.data:
            value = request.data.get("phone_visible_to_friends")
            if not isinstance(value, bool):
                return Response({"detail": "phone_visible_to_friends must be true or false."}, status=400)
            identity.phone_visible_to_friends = value
        identity.save(update_fields=["display_name", "phone_visible_to_friends"])
    return Response({
        "display_name": identity.display_name,
        "public_label": public_user_label(request.user),
        "phone_number": identity.phone_number,
        "phone_visible_to_friends": identity.phone_visible_to_friends,
    })
