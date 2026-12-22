from rest_framework.decorators import api_view, permission_classes
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response


@api_view(["GET", "PATCH"])
@permission_classes([IsAuthenticated])
def my_profile(request):
    user = request.user
    if request.method == "PATCH":
        if "display_name" in request.data:
            name = str(request.data.get("display_name", "")).strip()
            if len(name) > 40:
                return Response({"detail": "Display name must be 40 characters or fewer."}, status=400)
            user.first_name = name
            user.save(update_fields=["first_name"])
    display_name = user.first_name.strip() or user.username
    return Response({
        "username": user.username,
        "email": user.email,
        "display_name": display_name,
        "public_label": display_name,
        "phone_visible_to_friends": False,
    })
