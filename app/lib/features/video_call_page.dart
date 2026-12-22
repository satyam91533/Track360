import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../api/track360_api.dart';

/// Direct WebRTC media with authenticated HTTP signaling via the Railway API.
/// Media is not sent through Django; restrictive networks need a TURN relay.
class VideoCallPage extends StatefulWidget {
  const VideoCallPage({super.key, required this.invitationId, required this.peerName, required this.isCaller});
  final int invitationId;
  final String peerName;
  final bool isCaller;
  @override
  State<VideoCallPage> createState() => _VideoCallPageState();
}

class _VideoCallPageState extends State<VideoCallPage> with WidgetsBindingObserver {
  final api = Track360Api.instance;
  final localRenderer = RTCVideoRenderer();
  final remoteRenderer = RTCVideoRenderer();
  RTCPeerConnection? pc;
  MediaStream? local;
  final localCandidates = <RTCIceCandidate>[];
  final remoteCandidates = <RTCIceCandidate>[];
  late Future<void> setup;
  Future<void>? release;
  bool localRendererReady = false, remoteRendererReady = false;
  bool closed = false, connected = false, muted = false, cameraOff = false;
  bool disposing = false;
  bool localDescriptionSent = false, remoteDescriptionSet = false, sendingCandidates = false;
  bool hasVideo = false, turnConfigured = false, switching = false;
  bool frontCamera = true;
  String status = 'Preparing camera and microphone…';
  int cursor = 0;
  int failures = 0;
  Timer? connectionTimeout;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    setup = _setup();
  }

  void _update(String message) {
    if (mounted) setState(() => status = message);
  }

  Future<void> _setup() async {
    try {
      final permissions = await [Permission.camera, Permission.microphone].request();
      if (permissions[Permission.camera]?.isGranted != true ||
          permissions[Permission.microphone]?.isGranted != true) {
        throw Exception('Camera and microphone permission are required. Enable them in Settings.');
      }
      if (closed) return;
      final ice = await api.getVideoIce(widget.invitationId);
      if (closed) return;
      final servers = (ice['ice_servers'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      turnConfigured = ice['turn_configured'] == true;
      await localRenderer.initialize();
      localRendererReady = true;
      if (closed) return;
      await remoteRenderer.initialize();
      remoteRendererReady = true;
      if (closed) return;
      local = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': {'facingMode': 'user', 'width': 640, 'height': 480, 'frameRate': 24},
      });
      if (closed) return;
      if (local!.getVideoTracks().isEmpty || local!.getAudioTracks().isEmpty) {
        throw Exception('Could not start camera or microphone.');
      }
      localRenderer.srcObject = local;
      pc = await createPeerConnection({
        'iceServers': servers,
        'sdpSemantics': 'unified-plan',
      });
      if (closed) return;
      pc!.onTrack = (event) {
        if (closed || event.streams.isEmpty) return;
        remoteRenderer.srcObject = event.streams.first;
        if (event.track.kind == 'video' && mounted) setState(() => hasVideo = true);
      };
      pc!.onIceCandidate = (candidate) {
        if (closed || candidate.candidate == null || candidate.candidate!.isEmpty) return;
        localCandidates.add(candidate);
        unawaited(_flushLocalCandidates());
      };
      pc!.onConnectionState = (state) {
        if (closed || !mounted) return;
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          connectionTimeout?.cancel();
          setState(() { connected = true; status = 'Connected'; });
        } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          unawaited(_finish('Connection failed. ${turnConfigured ? 'Check your internet connection.' : 'A TURN relay may be required on this network.'}'));
        } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
          setState(() { connected = false; status = 'Connection interrupted…'; });
          _startTimeout();
        }
      };
      for (final track in local!.getTracks()) {
        if (closed) return;
        await pc!.addTrack(track, local!);
      }
      if (closed) return;
      try { await Helper.setSpeakerphoneOn(true); } catch (_) {}
      if (closed) return;
      _update('Connecting with ${widget.peerName}…');
      _startTimeout();
      if (widget.isCaller) {
        final offer = await pc!.createOffer();
        if (closed) return;
        await _sendDescription(offer, 'offer');
      }
      if (!closed) unawaited(_poll());
    } catch (error) {
      if (!closed) unawaited(_finish(error.toString().replaceFirst('Exception: ', '')));
    }
  }

  void _startTimeout() {
    connectionTimeout?.cancel();
    connectionTimeout = Timer(const Duration(seconds: 50), () {
      if (!connected && !closed) unawaited(_finish(
        turnConfigured ? 'Could not connect. Please try again.' :
          'Could not connect. A TURN relay may be required on this network.'));
    });
  }

  Future<void> _sendDescription(RTCSessionDescription description, String type) async {
    await pc!.setLocalDescription(description);
    if (closed) return;
    await api.sendVideoSignal(widget.invitationId, {'type': type, 'sdp': description.sdp});
    if (closed) return;
    localDescriptionSent = true;
    await _flushLocalCandidates();
  }

  Future<void> _flushLocalCandidates() async {
    if (closed || !localDescriptionSent || sendingCandidates) return;
    sendingCandidates = true;
    try {
      while (!closed && localCandidates.isNotEmpty) {
        final candidate = localCandidates.removeAt(0);
        await api.sendVideoSignal(widget.invitationId, {'type': 'ice_candidate', 'candidate': candidate.toMap()});
      }
    } catch (_) {
      if (!closed) unawaited(_finish('Unable to exchange connection information.'));
    } finally {
      sendingCandidates = false;
    }
  }

  Future<void> _poll() async {
    while (!closed) {
      try {
        final result = await api.pollVideoSignals(widget.invitationId, cursor);
        if (closed) return;
        if (result['status'] != 'accepted') {
          unawaited(_finish('The call has ended.', notifyServer: false));
          return;
        }
        for (final signal in (result['signals'] as List).whereType<Map>()) {
          if (closed) return;
          await _handleSignal(signal);
          cursor = (signal['id'] as num).toInt();
        }
        // Reset only after the entire batch is handled successfully.
        failures = 0;
      } catch (_) {
        if (closed) return;
        if (++failures >= 3) {
          unawaited(_finish('Call signaling was interrupted. Please try again.'));
          return;
        }
      }
      await Future.delayed(const Duration(seconds: 1));
    }
  }

  Future<void> _handleSignal(Map signal) async {
    final type = signal['type'];
    if (type == 'offer' && !widget.isCaller || type == 'answer' && widget.isCaller) {
      if (!remoteDescriptionSet) {
        await pc!.setRemoteDescription(RTCSessionDescription(signal['sdp'] as String, type as String));
        remoteDescriptionSet = true;
      }
      // A previous attempt may have set the description but failed while
      // processing queued ICE candidates. Retry only the remaining candidates.
      while (!closed && remoteCandidates.isNotEmpty) {
        await pc!.addCandidate(remoteCandidates.first);
        remoteCandidates.removeAt(0);
      }
      if (type == 'offer' && !localDescriptionSent && !closed) {
        final answer = await pc!.createAnswer();
        await _sendDescription(answer, 'answer');
      }
    } else if (type == 'ice_candidate') {
      final data = signal['candidate'] as Map;
      final candidate = RTCIceCandidate(data['candidate'] as String,
        data['sdpMid'] as String?, (data['sdpMLineIndex'] as num?)?.toInt());
      if (!remoteDescriptionSet) {
        remoteCandidates.add(candidate);
      } else {
        await pc!.addCandidate(candidate);
      }
    }
  }

  void _toggleMicrophone() {
    if (closed || local == null) return;
    setState(() {
      muted = !muted;
      for (final track in local!.getAudioTracks()) { track.enabled = !muted; }
    });
  }
  void _toggleCamera() {
    if (closed || local == null) return;
    setState(() {
      cameraOff = !cameraOff;
      for (final track in local!.getVideoTracks()) { track.enabled = !cameraOff; }
    });
  }
  Future<void> _switchCamera() async {
    if (closed || switching || cameraOff || local == null) return;
    final tracks = local!.getVideoTracks();
    if (tracks.isEmpty) return;
    setState(() => switching = true);
    try {
      await Helper.switchCamera(tracks.first);
      if (mounted && !closed) setState(() => frontCamera = !frontCamera);
    } catch (_) {
      if (mounted && !closed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not switch camera.')),
        );
      }
    } finally {
      if (mounted && !closed) setState(() => switching = false);
    }
  }

  Future<void> _releaseMedia() async {
    // Wait for any partially-created native resources before releasing them.
    await setup;
    if (localRendererReady) localRenderer.srcObject = null;
    if (remoteRendererReady) remoteRenderer.srcObject = null;
    final stream = local;
    local = null;
    for (final track in stream?.getTracks() ?? <MediaStreamTrack>[]) {
      try { await track.stop(); } catch (_) {}
    }
    try { await stream?.dispose(); } catch (_) {}
    final connection = pc;
    pc = null;
    try { await connection?.close(); } catch (_) {}
    try { await connection?.dispose(); } catch (_) {}
    if (localRendererReady) { try { await localRenderer.dispose(); } catch (_) {} }
    if (remoteRendererReady) { try { await remoteRenderer.dispose(); } catch (_) {} }
  }

  Future<void> _finish(String message, {bool notifyServer = true}) async {
    if (closed) return;
    closed = true;
    connectionTimeout?.cancel();
    if (mounted && !disposing) setState(() { connected = false; status = message; });
    release ??= _releaseMedia();
    if (notifyServer) {
      try { await api.respondCallInvitation(widget.invitationId, 'end').timeout(const Duration(seconds: 5)); } catch (_) {}
    }
    await release;
  }

  Future<void> _endAndLeave() async {
    await _finish('Call ended');
    if (mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && !closed && local != null && !cameraOff) {
      _toggleCamera(); // Require an explicit tap to turn camera back on.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    disposing = true;
    connectionTimeout?.cancel();
    if (!closed) unawaited(_finish('Call ended'));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WillPopScope(
    onWillPop: () async { await _finish('Call ended'); return true; },
    child: Scaffold(
      backgroundColor: const Color(0xFF101827),
      appBar: AppBar(backgroundColor: const Color(0xFF101827), foregroundColor: Colors.white,
        title: Text(widget.peerName), automaticallyImplyLeading: false),
      body: SafeArea(child: Column(children: [
        Expanded(child: Stack(fit: StackFit.expand, children: [
          if (!closed && hasVideo && remoteRendererReady)
            RTCVideoView(remoteRenderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
          else Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const CircleAvatar(radius: 52, child: Icon(Icons.person, size: 56)),
            const SizedBox(height: 16),
            Text(widget.peerName, style: const TextStyle(color: Colors.white, fontSize: 22)),
          ])),
          if (!closed && localRendererReady && local != null)
            Positioned(top: 12, right: 12, width: 112, height: 150,
              child: ClipRRect(borderRadius: BorderRadius.circular(16),
                child: ColoredBox(color: const Color(0xFF26364D), child: cameraOff
                  ? const Icon(Icons.videocam_off, color: Colors.white)
                  : RTCVideoView(localRenderer, mirror: frontCamera, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)))),
          Positioned(left: 12, right: 12, bottom: 16, child: DecoratedBox(
            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
            child: Padding(padding: const EdgeInsets.all(12),
              child: Text(status, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white))))),
        ])),
        Padding(padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
          child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
            if (!closed) ...[
              _control(muted ? Icons.mic_off : Icons.mic, muted ? 'Unmute' : 'Mute', local == null ? null : _toggleMicrophone),
              _control(cameraOff ? Icons.videocam_off : Icons.videocam, cameraOff ? 'Camera on' : 'Camera off', local == null ? null : _toggleCamera),
              _control(Icons.cameraswitch, 'Flip', local == null || cameraOff || switching ? null : _switchCamera),
            ],
            _control(Icons.call_end, closed ? 'Close' : 'End', _endAndLeave, color: Colors.red),
          ])),
      ])),
    ),
  );

  Widget _control(IconData icon, String label, VoidCallback? action, {Color color = const Color(0xFF26364D)}) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        Material(color: color, shape: const CircleBorder(),
          child: IconButton(icon: Icon(icon), color: Colors.white, disabledColor: Colors.white38,
            tooltip: label, onPressed: action, padding: const EdgeInsets.all(16))),
        const SizedBox(height: 5), Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ]);
}
