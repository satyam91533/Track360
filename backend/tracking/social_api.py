from datetime import datetime, timedelta
from django.contrib.auth import get_user_model
from django.utils import timezone
from rest_framework.decorators import api_view, permission_classes
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from .models import LiveCircle, CircleLocation, LiveSpace, SpacePost, TogetherBoard, BoardItem, TimeCapsule
from .privacy import public_user_label

User = get_user_model()


def _member(queryset, user):
    return queryset.filter(members=user)


@api_view(["GET", "POST"])
@permission_classes([IsAuthenticated])
def live_spaces(request):
    if request.method == "GET":
        rows = _member(LiveSpace.objects.filter(expires_at__gt=timezone.now()), request.user).prefetch_related("members")
        return Response([{"id": x.id, "name": x.name, "invite_code": str(x.invite_code),
                          "expires_at": x.expires_at, "member_count": x.members.count(),
                          "owner_id": x.owner_id} for x in rows])
    name = str(request.data.get("name", "")).strip()[:80]
    if not name:
        return Response({"detail": "A space name is required."}, status=400)
    try:
        hours = max(1, min(int(request.data.get("duration_hours", 4)), 24))
    except (TypeError, ValueError):
        return Response({"detail": "Duration must be a number of hours."}, status=400)
    space = LiveSpace.objects.create(owner=request.user, name=name, expires_at=timezone.now()+timedelta(hours=hours))
    space.members.add(request.user)
    return Response({"id": space.id, "name": space.name, "invite_code": str(space.invite_code),
                     "expires_at": space.expires_at, "member_count": 1, "owner_id": space.owner_id}, status=201)


@api_view(["POST"])
@permission_classes([IsAuthenticated])
def join_live_space(request):
    code = str(request.data.get("invite_code", "")).strip()
    space = LiveSpace.objects.filter(invite_code=code, expires_at__gt=timezone.now()).first()
    if not space:
        return Response({"detail": "This Live Space invitation is invalid or expired."}, status=404)
    space.members.add(request.user)
    return Response({"joined": True, "id": space.id, "name": space.name})


@api_view(["GET", "POST"])
@permission_classes([IsAuthenticated])
def live_space_posts(request, space_id):
    space = _member(LiveSpace.objects.filter(expires_at__gt=timezone.now()), request.user).filter(id=space_id).first()
    if not space:
        return Response({"detail": "You are not a member of this active space."}, status=403)
    if request.method == "GET":
        posts = space.posts.select_related("author").all()[:200]
        return Response([{"id": p.id, "author": public_user_label(p.author, viewer=request.user), "author_id": p.author_id,
                          "body": p.body, "post_type": p.post_type, "created_at": p.created_at} for p in posts])
    body = str(request.data.get("body", "")).strip()
    post_type = request.data.get("post_type", "message")
    if not body or len(body) > 3000 or post_type not in ("message", "activity"):
        return Response({"detail": "Enter a valid message or activity."}, status=400)
    post = SpacePost.objects.create(space=space, author=request.user, body=body, post_type=post_type)
    return Response({"id": post.id, "author": public_user_label(request.user, viewer=request.user), "author_id": request.user.id,
                     "body": post.body, "post_type": post.post_type, "created_at": post.created_at}, status=201)


@api_view(["GET", "POST"])
@permission_classes([IsAuthenticated])
def live_circles(request):
    if request.method == "GET":
        rows = _member(LiveCircle.objects.filter(expires_at__gt=timezone.now()), request.user)
        return Response([{"id": x.id, "name": x.name, "invite_code": str(x.invite_code),
                          "expires_at": x.expires_at, "member_count": x.members.count()} for x in rows])
    name = str(request.data.get("name", "")).strip()[:80]
    if not name:
        return Response({"detail": "A circle name is required."}, status=400)
    try:
        hours = max(1, min(int(request.data.get("duration_hours", 2)), 24))
    except (TypeError, ValueError):
        return Response({"detail": "Duration must be a number of hours."}, status=400)
    circle = LiveCircle.objects.create(owner=request.user, name=name, expires_at=timezone.now()+timedelta(hours=hours))
    circle.members.add(request.user)
    return Response({"id": circle.id, "name": circle.name, "invite_code": str(circle.invite_code),
                     "expires_at": circle.expires_at, "member_count": 1}, status=201)


@api_view(["POST"])
@permission_classes([IsAuthenticated])
def join_live_circle(request):
    code = str(request.data.get("invite_code", "")).strip()
    circle = LiveCircle.objects.filter(invite_code=code, expires_at__gt=timezone.now()).first()
    if not circle:
        return Response({"detail": "This Live Circle invitation is invalid or expired."}, status=404)
    circle.members.add(request.user)
    return Response({"joined": True, "id": circle.id, "name": circle.name})


@api_view(["GET", "POST"])
@permission_classes([IsAuthenticated])
def circle_locations(request, circle_id):
    circle = _member(LiveCircle.objects.filter(expires_at__gt=timezone.now()), request.user).filter(id=circle_id).first()
    if not circle:
        return Response({"detail": "You are not a member of this active circle."}, status=403)
    if request.method == "POST":
        try:
            lat, lng = float(request.data["latitude"]), float(request.data["longitude"])
            accuracy = request.data.get("accuracy_m")
            accuracy = float(accuracy) if accuracy is not None else None
        except (KeyError, TypeError, ValueError):
            return Response({"detail": "Valid latitude and longitude are required."}, status=400)
        if not (-90 <= lat <= 90 and -180 <= lng <= 180):
            return Response({"detail": "Coordinates are out of range."}, status=400)
        CircleLocation.objects.update_or_create(circle=circle, user=request.user, defaults={
            "latitude": lat, "longitude": lng, "accuracy_m": accuracy, "recorded_at": timezone.now()
        })
        return Response({"updated": True})
    rows = circle.locations.select_related("user").filter(recorded_at__gte=timezone.now()-timedelta(minutes=10))
    return Response([{"user": public_user_label(x.user, viewer=request.user), "user_id": x.user_id, "latitude": x.latitude,
                      "longitude": x.longitude, "accuracy_m": x.accuracy_m, "recorded_at": x.recorded_at}
                     for x in rows])


@api_view(["GET", "POST"])
@permission_classes([IsAuthenticated])
def together_boards(request):
    if request.method == "GET":
        rows = _member(TogetherBoard.objects.all(), request.user)
        return Response([{"id": x.id, "title": x.title, "invite_code": str(x.invite_code),
                          "member_count": x.members.count(), "owner_id": x.owner_id} for x in rows])
    title = str(request.data.get("title", "")).strip()[:100]
    if not title:
        return Response({"detail": "A board title is required."}, status=400)
    board = TogetherBoard.objects.create(owner=request.user, title=title)
    board.members.add(request.user)
    return Response({"id": board.id, "title": board.title, "invite_code": str(board.invite_code),
                     "member_count": 1, "owner_id": board.owner_id}, status=201)


@api_view(["POST"])
@permission_classes([IsAuthenticated])
def join_together_board(request):
    code = str(request.data.get("invite_code", "")).strip()
    board = TogetherBoard.objects.filter(invite_code=code).first()
    if not board:
        return Response({"detail": "This board invitation is invalid."}, status=404)
    board.members.add(request.user)
    return Response({"joined": True, "id": board.id, "title": board.title})


@api_view(["GET", "POST"])
@permission_classes([IsAuthenticated])
def board_items(request, board_id):
    board = _member(TogetherBoard.objects.all(), request.user).filter(id=board_id).first()
    if not board:
        return Response({"detail": "You are not a member of this board."}, status=403)
    if request.method == "GET":
        rows = board.items.select_related("author").all()[:300]
        return Response([{"id": x.id, "author": public_user_label(x.author, viewer=request.user), "kind": x.kind,
                          "content": x.content, "completed": x.completed, "created_at": x.created_at,
                          "updated_at": x.updated_at} for x in rows])
    kind = request.data.get("kind", "note")
    content = request.data.get("content", {})
    if kind not in ("note", "task", "drawing", "link") or not isinstance(content, dict):
        return Response({"detail": "Invalid board item."}, status=400)
    if len(str(content)) > 12000:
        return Response({"detail": "Board item is too large."}, status=400)
    item = BoardItem.objects.create(board=board, author=request.user, kind=kind, content=content)
    return Response({"id": item.id, "author": public_user_label(request.user, viewer=request.user), "kind": item.kind,
                     "content": item.content, "completed": item.completed, "created_at": item.created_at}, status=201)


@api_view(["PATCH"])
@permission_classes([IsAuthenticated])
def update_board_item(request, board_id, item_id):
    board = _member(TogetherBoard.objects.all(), request.user).filter(id=board_id).first()
    if not board:
        return Response({"detail": "You are not a member of this board."}, status=403)
    item = BoardItem.objects.filter(board=board, id=item_id).first()
    if not item:
        return Response({"detail": "Board item not found."}, status=404)
    if "completed" in request.data:
        item.completed = bool(request.data["completed"])
    if "content" in request.data and isinstance(request.data["content"], dict):
        item.content = request.data["content"]
    item.save(update_fields=["completed", "content", "updated_at"])
    return Response({"id": item.id, "completed": item.completed, "content": item.content})


@api_view(["GET", "POST"])
@permission_classes([IsAuthenticated])
def time_capsules(request):
    if request.method == "GET":
        rows = TimeCapsule.objects.filter(recipients=request.user) | TimeCapsule.objects.filter(owner=request.user)
        return Response([{"id": x.id, "title": x.title, "unlock_at": x.unlock_at,
                          "is_unlocked": x.unlock_at <= timezone.now(),
                          "is_owner": x.owner_id == request.user.id, "opened_at": x.opened_at}
                         for x in rows.distinct()])
    title = str(request.data.get("title", "")).strip()[:100]
    message = str(request.data.get("message", ""))[:5000]
    attachment = str(request.data.get("attachment_url", "")).strip()[:1000]
    try:
        unlock_at = datetime.fromisoformat(str(request.data.get("unlock_at", "")).replace("Z", "+00:00"))
    except (TypeError, ValueError):
        return Response({"detail": "A valid future unlock date is required."}, status=400)
    if timezone.is_naive(unlock_at):
        from django.utils.timezone import make_aware
        unlock_at = make_aware(unlock_at)
    if not title or unlock_at <= timezone.now() or (not message and not attachment):
        return Response({"detail": "Add a title and message or attachment, with a future unlock date."}, status=400)
    if attachment and not attachment.startswith("https://"):
        return Response({"detail": "Attachments must use a secure HTTPS URL."}, status=400)
    capsule = TimeCapsule.objects.create(owner=request.user, title=title, message=message,
                                         attachment_url=attachment, unlock_at=unlock_at)
    recipients = request.data.get("recipient_usernames", [])
    if isinstance(recipients, list):
        for username in recipients[:20]:
            recipient = User.objects.filter(username__iexact=str(username).strip()).first()
            if recipient and recipient.id != request.user.id:
                capsule.recipients.add(recipient)
    return Response({"id": capsule.id, "title": capsule.title, "unlock_at": capsule.unlock_at}, status=201)


@api_view(["POST"])
@permission_classes([IsAuthenticated])
def open_time_capsule(request, capsule_id):
    capsule = TimeCapsule.objects.filter(id=capsule_id).first()
    if not capsule or (capsule.owner_id != request.user.id and not capsule.recipients.filter(id=request.user.id).exists()):
        return Response({"detail": "This capsule is not shared with your account."}, status=404)
    if capsule.unlock_at > timezone.now():
        return Response({"detail": "This Time Capsule is still locked.", "unlock_at": capsule.unlock_at}, status=423)
    if capsule.opened_at is None:
        capsule.opened_at = timezone.now()
        capsule.save(update_fields=["opened_at"])
    return Response({"id": capsule.id, "title": capsule.title, "message": capsule.message,
                     "attachment_url": capsule.attachment_url, "unlock_at": capsule.unlock_at,
                     "opened_at": capsule.opened_at})
