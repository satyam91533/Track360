import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import '../api/track360_api.dart';
import 'voice_call_page.dart';
import 'video_call_page.dart';

/// One coordinator for all screens, so chat and map navigation never disables
/// incoming call prompts while the signed-in application is in the foreground.
class CallCoordinator {
  CallCoordinator._();
  static final instance = CallCoordinator._();
  final navigatorKey = GlobalKey<NavigatorState>();
  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<RemoteMessage>? _pushOpened;
  StreamSubscription<RemoteMessage>? _pushReceived;
  StreamSubscription<String>? _tokenRefresh;
  int? _pushUser;
  final api = Track360Api.instance;
  Timer? _timer;
  bool _foreground = true;
  bool _busy = false;
  bool _polling = false;
  final Set<int> _handled = {};

  void initialize() {
    _timer?.cancel();
    _foreground = true;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        _pushOpened ??= FirebaseMessaging.onMessageOpenedApp.listen((_) => _poll());
        _pushReceived ??= FirebaseMessaging.onMessage.listen((message) {
          if (message.data['type'] == 'incoming_call') unawaited(_poll());
        });
        _tokenRefresh ??= FirebaseMessaging.instance.onTokenRefresh.listen((token) {
          _pushUser = null;
          unawaited(_syncToken(token));
        }, onError: (_) {});
      } catch (_) {}
    }
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
    WidgetsBinding.instance.addPostFrameCallback((_) => _poll());
  }

  void onLifecycle(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) unawaited(_poll());
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _pushOpened?.cancel(); _pushOpened = null;
    _pushReceived?.cancel(); _pushReceived = null;
    _tokenRefresh?.cancel(); _tokenRefresh = null;
  }

  Future<void> _syncToken([String? token]) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final id = await api.currentUserId;
      if (id == null) { _pushUser = null; return; }
      if (_pushUser == id && token == null) return;
      final pushToken = token ?? await FirebaseMessaging.instance.getToken();
      if (pushToken != null && pushToken.isNotEmpty) {
        await api.registerPushToken(pushToken);
        _pushUser = id;
      }
    } catch (_) {}
  }

  void _notice(String message) {
    messengerKey.currentState?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _poll() async {
    if (!_foreground || _busy || _polling || navigatorKey.currentState == null) return;
    _polling = true;
    try {
      if (!api.isConfigured || !await api.isSignedIn) { _pushUser = null; return; }
      unawaited(_syncToken());
      final calls = await api.getCallInvitations().timeout(const Duration(seconds: 12));
      final myId = await api.currentUserId;
      if (!_foreground || _busy || myId == null) return;
      for (final raw in calls.whereType<Map>()) {
        final id = int.tryParse(raw['id'].toString());
        final expires = DateTime.tryParse(raw['expires_at'].toString());
        if (id == null || _handled.contains(id) || raw['status'] != 'pending' ||
            raw['callee_id'].toString() != myId.toString() ||
            expires == null || !expires.isAfter(DateTime.now())) continue;
        _handled.add(id);
        _busy = true;
        try {
          await _incoming(Map<String, dynamic>.from(raw), id, expires);
        } finally {
          _busy = false;
        }
        break;
      }
    } catch (_) {
      // Retry on the next foreground tick.
    } finally {
      _polling = false;
    }
  }

  bool get _videoSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> _incoming(Map<String, dynamic> call, int id, DateTime expires) async {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    final video = call['call_type'] == 'video';
    final name = call['caller_username']?.toString() ?? 'Track360 friend';
    final peerId = int.parse(call['caller_id'].toString());
    final accepted = await nav.push<bool>(MaterialPageRoute(builder: (_) => _IncomingCallPage(
      name: name, video: video, expires: expires, supported: !video || _videoSupported,
    )));
    try {
      await api.respondCallInvitation(id, accepted == true ? 'accept' : 'reject')
          .timeout(const Duration(seconds: 12));
      if (accepted == true && nav.mounted) {
        await _openCall(nav, id, call['room_id'].toString(), peerId, name, video, false);
      }
    } catch (error) {
      _notice(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> startCall(int peerId, String peerName, {bool video = false}) async {
    if (_busy) {
      _notice('A call is already in progress.');
      return;
    }
    if (video && !_videoSupported) {
      _notice('Video calling is currently available on Android.');
      return;
    }
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    _busy = true;
    int? invitationId;
    try {
      final invitation = await api.createCallInvitation(peerId, video: video)
          .timeout(const Duration(seconds: 15));
      final id = int.parse(invitation['id'].toString());
      invitationId = id;
      if (!nav.mounted) return;
      final accepted = await nav.push<bool>(MaterialPageRoute(builder: (_) => _OutgoingCallPage(
        id: id, name: peerName, video: video,
        expires: DateTime.parse(invitation['expires_at'].toString()),
      )));
      if (accepted == true && nav.mounted) {
        await _openCall(nav, id, invitation['room_id'].toString(), peerId, peerName, video, true);
      }
    } catch (error) {
      _notice(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (invitationId != null) {
        try { await api.respondCallInvitation(invitationId, 'end').timeout(const Duration(seconds: 5)); } catch (_) {}
      }
      _busy = false;
    }
  }

  Future<void> _openCall(NavigatorState nav, int id, String roomId, int peerId,
      String name, bool video, bool caller) async {
    try {
      await nav.push(MaterialPageRoute(builder: (_) => video
        ? VideoCallPage(invitationId: id, peerName: name, isCaller: caller)
        : VoiceCallPage(invitationId: id, roomId: roomId, peerId: peerId, peerName: name, isCaller: caller)));
    } finally {
      try { await api.respondCallInvitation(id, 'end').timeout(const Duration(seconds: 5)); } catch (_) {}
    }
  }
}

class _IncomingCallPage extends StatefulWidget {
  const _IncomingCallPage({required this.name, required this.video, required this.expires, required this.supported});
  final String name;
  final bool video, supported;
  final DateTime expires;
  @override
  State<_IncomingCallPage> createState() => _IncomingCallPageState();
}

class _IncomingCallPageState extends State<_IncomingCallPage> {
  Timer? timer;
  @override
  void initState() {
    super.initState();
    timer = Timer(widget.expires.difference(DateTime.now()), () {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context, false);
    });
  }
  @override
  void dispose() { timer?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Incoming ${widget.video ? 'video' : 'voice'} call')),
    body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(
      mainAxisSize: MainAxisSize.min, children: [
        CircleAvatar(radius: 46, child: Icon(widget.video ? Icons.videocam : Icons.call, size: 42)),
        const SizedBox(height: 24),
        Text(widget.name, style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 12),
        Text(widget.supported ? 'Would you like to answer?' : 'Video calling is available on Android.'),
        const SizedBox(height: 32),
        Wrap(spacing: 24, children: [
          FilledButton.tonalIcon(onPressed: () => Navigator.pop(context, false), icon: const Icon(Icons.call_end), label: const Text('Decline')),
          FilledButton.icon(onPressed: widget.supported ? () => Navigator.pop(context, true) : null,
              icon: Icon(widget.video ? Icons.videocam : Icons.call), label: const Text('Accept')),
        ]),
      ],
    ))),
  );
}

class _OutgoingCallPage extends StatefulWidget {
  const _OutgoingCallPage({required this.id, required this.name, required this.video, required this.expires});
  final int id;
  final String name;
  final bool video;
  final DateTime expires;
  @override
  State<_OutgoingCallPage> createState() => _OutgoingCallPageState();
}

class _OutgoingCallPageState extends State<_OutgoingCallPage> {
  bool done = false;
  String status = 'Ringing…';
  @override
  void initState() { super.initState(); unawaited(_waitForAnswer()); }
  Future<void> _waitForAnswer() async {
    final api = Track360Api.instance;
    while (mounted && !done && DateTime.now().isBefore(widget.expires)) {
      try {
        final calls = await api.getCallInvitations().timeout(const Duration(seconds: 10));
        if (!mounted || done) return;
        for (final raw in calls.whereType<Map>()) {
          if (raw['id'].toString() != widget.id.toString()) continue;
          if (raw['status'] == 'accepted') { _finish(true); return; }
          if (raw['status'] == 'rejected' || raw['status'] == 'ended') {
            setState(() => status = 'Call declined or ended.');
            await Future.delayed(const Duration(seconds: 1));
            _finish(false); return;
          }
        }
      } catch (_) {
        if (mounted) setState(() => status = 'Reconnecting to server…');
      }
      await Future.delayed(const Duration(seconds: 2));
    }
    _finish(false);
  }
  void _finish(bool accepted) {
    if (!mounted || done) return;
    done = true;
    Navigator.pop(context, accepted);
  }
  @override
  void dispose() { done = true; super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.video ? 'Video call' : 'Voice call')),
    body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      CircleAvatar(radius: 48, child: Icon(widget.video ? Icons.videocam : Icons.call, size: 42)),
      const SizedBox(height: 20),
      Text(widget.name, style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 12), Text(status),
      const SizedBox(height: 30),
      FilledButton.icon(onPressed: () => _finish(false), icon: const Icon(Icons.call_end), label: const Text('Cancel call')),
    ])),
  );
}
