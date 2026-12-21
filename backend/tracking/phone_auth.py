import secrets
import re
from django.contrib.auth import get_user_model
from django.db import IntegrityError, transaction
from django.utils import timezone
from rest_framework.decorators import api_view, permission_classes
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework_simplejwt.tokens import RefreshToken
from firebase_admin import auth as firebase_auth
from .fcm import _firebase_app
from .models import PhoneIdentity

User = get_user_model()


@api_view(["POST"])
@permission_classes([AllowAny])
def firebase_phone_login(request):
    """Exchange a Firebase-verified phone OTP session for Track360 JWT credentials."""
    id_token = str(request.data.get("id_token", "")).strip()
    if not id_token or len(id_token) > 10000:
        return Response({"detail": "A valid phone verification token is required."}, status=400)
    app = _firebase_app()
    if app is None:
        return Response({"detail": "Phone login is not configured on the server. Firebase Admin credentials are required."}, status=503)
    try:
        claims = firebase_auth.verify_id_token(id_token, app=app, check_revoked=True)
    except Exception:
        return Response({"detail": "Phone verification expired or invalid. Please request a new OTP."}, status=401)
    phone = str(claims.get("phone_number", "")).strip()
    if not re.fullmatch(r"\+[1-9][0-9]{7,14}", phone):
        return Response({"detail": "Firebase did not return a verified international phone number."}, status=400)

    try:
        with transaction.atomic():
            identity = PhoneIdentity.objects.select_related("user").filter(phone_number=phone).first()
            if identity:
                user = identity.user
            else:
                # Do not silently take over a legacy username account that happens
                # to equal a phone number; it must be explicitly migrated/verified.
                if User.objects.filter(username=phone).exists():
                    return Response({"detail": "This number is linked to an existing legacy account. Contact support to link it safely."}, status=409)
                user = User.objects.create_user(
                    username=phone,
                    password=secrets.token_urlsafe(48),
                    email="",
                )
                PhoneIdentity.objects.create(user=user, phone_number=phone, verified_at=timezone.now())
    except IntegrityError:
        identity = PhoneIdentity.objects.select_related("user").filter(phone_number=phone).first()
        if not identity:
            return Response({"detail": "Could not create the account. Please try again."}, status=409)
        user = identity.user

    refresh = RefreshToken.for_user(user)
    return Response({
        "access": str(refresh.access_token),
        "refresh": str(refresh),
        "user_id": user.id,
        "username": user.username,
        "phone_number": phone,
        "created": not identity if "identity" in locals() else True,
    })
