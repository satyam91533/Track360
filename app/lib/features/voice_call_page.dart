import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../api/track360_api.dart';

class VoiceCallPage extends StatefulWidget {
  const VoiceCallPage({
    super.key,
    required this.invitationId,
    required this.roomId,
    required this.peerId,
    required this.peerName,
    required this.isCaller,
  });

  final int invitationId;
  final String roomId;
  final int peerId;
  final String peerName;
  final bool isCaller;

  @override
  State<VoiceCallPage> createState() => _VoiceCallPageState();
}

class _VoiceCallPageState extends State<VoiceCallPage> {
  final api = Track360Api.instance;
  RTCPeerConnection? peerConnection;
  MediaStream? localStream;
  WebSocketChannel? channel;
  StreamSubscription? signalingSubscription;
  final List<RTCIceCandidate> pendingCandidates = [];
  bool muted = false;
  bool speakerOn = true;
  bool connecting = true;
  bool offerCreated = false;
  bool ending = false;
  String callStatus = 'Connecting securely…';

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    try {
      final signalUrl = Track360Api.voiceSignalUrl.trim();
      final token = await api.accessToken;
      if (signalUrl.isEmpty) {
        throw Exception('Voice calling server is not configured in this build.');
      }
      if (token == null || token.isEmpty) {
        throw Exception('Please sign in to Track360 again.');
      }

      localStream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': false,
      });
      await Helper.setSpeakerphoneOn(true);
      peerConnection = await createPeerConnection({
        'iceServers': [
          {'urls': 'stun:stun.l.google.com:19302'},
        ],
        'sdpSemantics': 'unified-plan',
      });
      for (final track in localStream!.getTracks()) {
        await peerConnection!.addTrack(track, localStream!);
      }
      peerConnection!.onIceCandidate = (candidate) {
        if (candidate.candidate != null) {
          _send({
            'type': 'ice_candidate',
            'candidate': candidate.toMap(),
          });
        }
      };
      peerConnection!.onConnectionState = (state) {
        if (!mounted) return;
        setState(() {
          callStatus = state.toString().split('.').last;
          connecting = !state.toString().toLowerCase().endsWith('stateconnected');
        });
      };

      final baseUri = Uri.parse(signalUrl);
      if (baseUri.scheme != 'https' && baseUri.scheme != 'wss' &&
          baseUri.scheme != 'http' && baseUri.scheme != 'ws') {
        throw Exception('Voice calling server URL must use HTTPS or WSS.');
      }
      final socketScheme = baseUri.scheme == 'https'
          ? 'wss'
          : baseUri.scheme == 'http'
              ? 'ws'
              : baseUri.scheme;
      final basePath = baseUri.path.replaceFirst(RegExp(r'/+
      channel = IOWebSocketChannel.connect(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      );
      signalingSubscription = channel!.stream.listen(
        (event) {
          if (event is String) {
            _handleSignal(jsonDecode(event) as Map<String, dynamic>);
          }
        },
        onError: (Object error) {
          if (mounted) setState(() => callStatus = 'Signaling connection failed: $error');
        },
        onDone: () {
          if (mounted && !ending) setState(() => callStatus = 'Call connection closed');
        },
      );
      if (mounted) setState(() => callStatus = 'Waiting for your friend to connect…');
    } catch (error) {
      if (mounted) {
        setState(() {
          connecting = false;
          callStatus = error.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  void _send(Map<String, dynamic> message) {
    try {
      channel?.sink.add(jsonEncode(message));
    } catch (_) {
      if (mounted) setState(() => callStatus = 'Unable to send call signal.');
    }
  }

  Future<void> _handleSignal(Map<String, dynamic> data) async {
    try {
      switch (data['type']) {
        case 'peer_joined':
          if (widget.isCaller && !offerCreated) await _createOffer();
          break;
        case 'offer':
          final sdp = data['sdp']?.toString();
          if (sdp == null || peerConnection == null) return;
          await peerConnection!.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
          final answer = await peerConnection!.createAnswer();
          await peerConnection!.setLocalDescription(answer);
          _send({'type': 'answer', 'sdp': answer.sdp, 'sdpType': answer.type});
          await _flushCandidates();
          break;
        case 'answer':
          final sdp = data['sdp']?.toString();
          if (sdp == null || peerConnection == null) return;
          await peerConnection!.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
          await _flushCandidates();
          break;
        case 'ice_candidate':
          final candidateData = data['candidate'];
          if (candidateData is Map) {
            final candidate = RTCIceCandidate(
              candidateData['candidate']?.toString(),
              candidateData['sdpMid']?.toString(),
              (candidateData['sdpMLineIndex'] as num?)?.toInt(),
            );
            final remoteDescription = await peerConnection?.getRemoteDescription();
            if (remoteDescription == null) {
              pendingCandidates.add(candidate);
            } else {
              await peerConnection?.addCandidate(candidate);
            }
          }
          break;
        case 'hangup':
        case 'peer_disconnected':
          if (mounted) setState(() {
            connecting = false;
            callStatus = 'Your friend ended the call.';
          });
          await _closeMedia();
          break;
        case 'error':
          if (mounted) setState(() => callStatus = data['detail']?.toString() ?? 'Call signaling error.');
          break;
      }
    } catch (error) {
      if (mounted) setState(() => callStatus = 'Call setup error: $error');
    }
  }

  Future<void> _createOffer() async {
    if (peerConnection == null || offerCreated) return;
    offerCreated = true;
    final offer = await peerConnection!.createOffer();
    await peerConnection!.setLocalDescription(offer);
    _send({'type': 'offer', 'sdp': offer.sdp, 'sdpType': offer.type});
  }

  Future<void> _flushCandidates() async {
    final queued = List<RTCIceCandidate>.from(pendingCandidates);
    pendingCandidates.clear();
    for (final candidate in queued) {
      await peerConnection?.addCandidate(candidate);
    }
  }

  Future<void> _toggleMute() async {
    muted = !muted;
    for (final track in localStream?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = !muted;
    }
    if (mounted) setState(() {});
  }

  Future<void> _toggleSpeaker() async {
    speakerOn = !speakerOn;
    await Helper.setSpeakerphoneOn(speakerOn);
    if (mounted) setState(() {});
  }

  Future<void> _closeMedia() async {
    await signalingSubscription?.cancel();
    signalingSubscription = null;
    await channel?.sink.close();
    channel = null;
    await peerConnection?.close();
    peerConnection = null;
    for (final track in localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      await track.stop();
    }
    await localStream?.dispose();
    localStream = null;
  }

  Future<void> _endCall() async {
    if (ending) return;
    ending = true;
    _send({'type': 'hangup'});
    try {
      await api.respondCallInvitation(widget.invitationId, 'end');
    } catch (_) {}
    await _closeMedia();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    signalingSubscription?.cancel();
    channel?.sink.close();
    peerConnection?.close();
    for (final track in localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      track.stop();
    }
    localStream?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF101827),
        appBar: AppBar(
          backgroundColor: const Color(0xFF101827),
          foregroundColor: Colors.white,
          title: const Text('Track360 Voice Call'),
        ),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const CircleAvatar(
                    radius: 52,
                    backgroundColor: Color(0xFF24364F),
                    child: Icon(Icons.person, color: Colors.white, size: 54),
                  ),
                  const SizedBox(height: 20),
                  Text(widget.peerName,
                      style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  Text(callStatus,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontSize: 15)),
                  if (connecting) ...[
                    const SizedBox(height: 22),
                    const CircularProgressIndicator(color: Colors.white),
                  ],
                  const Spacer(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _control(
                        icon: muted ? Icons.mic_off : Icons.mic,
                        label: muted ? 'Unmute' : 'Mute',
                        onTap: _toggleMute,
                      ),
                      _control(
                        icon: speakerOn ? Icons.volume_up : Icons.hearing,
                        label: speakerOn ? 'Speaker' : 'Earpiece',
                        onTap: _toggleSpeaker,
                      ),
                      _control(
                        icon: Icons.call_end,
                        label: 'End',
                        color: Colors.red,
                        onTap: _endCall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 30),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _control({
    required IconData icon,
    required String label,
    required Future<void> Function() onTap,
    Color color = const Color(0xFF26364D),
  }) =>
      Column(
        children: [
          Material(
            color: color,
            shape: const CircleBorder(),
            child: IconButton(
              onPressed: onTap,
              icon: Icon(icon, color: Colors.white, size: 28),
              padding: const EdgeInsets.all(18),
            ),
          ),
          const SizedBox(height: 8),
          Text(label, style: const TextStyle(color: Colors.white70)),
        ],
      );
}
), '');
      final uri = baseUri.replace(
        scheme: socketScheme,
        path: '$basePath/ws/${widget.peerId}/${widget.roomId}',
        query: null,
        fragment: null,
      );
      channel = IOWebSocketChannel.connect(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      );
      signalingSubscription = channel!.stream.listen(
        (event) {
          if (event is String) {
            _handleSignal(jsonDecode(event) as Map<String, dynamic>);
          }
        },
        onError: (Object error) {
          if (mounted) setState(() => callStatus = 'Signaling connection failed: $error');
        },
        onDone: () {
          if (mounted && !ending) setState(() => callStatus = 'Call connection closed');
        },
      );
      if (mounted) setState(() => callStatus = 'Waiting for your friend to connect…');
    } catch (error) {
      if (mounted) {
        setState(() {
          connecting = false;
          callStatus = error.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  void _send(Map<String, dynamic> message) {
    try {
      channel?.sink.add(jsonEncode(message));
    } catch (_) {
      if (mounted) setState(() => callStatus = 'Unable to send call signal.');
    }
  }

  Future<void> _handleSignal(Map<String, dynamic> data) async {
    try {
      switch (data['type']) {
        case 'peer_joined':
          if (widget.isCaller && !offerCreated) await _createOffer();
          break;
        case 'offer':
          final sdp = data['sdp']?.toString();
          if (sdp == null || peerConnection == null) return;
          await peerConnection!.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
          final answer = await peerConnection!.createAnswer();
          await peerConnection!.setLocalDescription(answer);
          _send({'type': 'answer', 'sdp': answer.sdp, 'sdpType': answer.type});
          await _flushCandidates();
          break;
        case 'answer':
          final sdp = data['sdp']?.toString();
          if (sdp == null || peerConnection == null) return;
          await peerConnection!.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
          await _flushCandidates();
          break;
        case 'ice_candidate':
          final candidateData = data['candidate'];
          if (candidateData is Map) {
            final candidate = RTCIceCandidate(
              candidateData['candidate']?.toString(),
              candidateData['sdpMid']?.toString(),
              (candidateData['sdpMLineIndex'] as num?)?.toInt(),
            );
            final remoteDescription = await peerConnection?.getRemoteDescription();
            if (remoteDescription == null) {
              pendingCandidates.add(candidate);
            } else {
              await peerConnection?.addCandidate(candidate);
            }
          }
          break;
        case 'hangup':
        case 'peer_disconnected':
          if (mounted) setState(() {
            connecting = false;
            callStatus = 'Your friend ended the call.';
          });
          await _closeMedia();
          break;
        case 'error':
          if (mounted) setState(() => callStatus = data['detail']?.toString() ?? 'Call signaling error.');
          break;
      }
    } catch (error) {
      if (mounted) setState(() => callStatus = 'Call setup error: $error');
    }
  }

  Future<void> _createOffer() async {
    if (peerConnection == null || offerCreated) return;
    offerCreated = true;
    final offer = await peerConnection!.createOffer();
    await peerConnection!.setLocalDescription(offer);
    _send({'type': 'offer', 'sdp': offer.sdp, 'sdpType': offer.type});
  }

  Future<void> _flushCandidates() async {
    final queued = List<RTCIceCandidate>.from(pendingCandidates);
    pendingCandidates.clear();
    for (final candidate in queued) {
      await peerConnection?.addCandidate(candidate);
    }
  }

  Future<void> _toggleMute() async {
    muted = !muted;
    for (final track in localStream?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = !muted;
    }
    if (mounted) setState(() {});
  }

  Future<void> _toggleSpeaker() async {
    speakerOn = !speakerOn;
    await Helper.setSpeakerphoneOn(speakerOn);
    if (mounted) setState(() {});
  }

  Future<void> _closeMedia() async {
    await signalingSubscription?.cancel();
    signalingSubscription = null;
    await channel?.sink.close();
    channel = null;
    await peerConnection?.close();
    peerConnection = null;
    for (final track in localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      await track.stop();
    }
    await localStream?.dispose();
    localStream = null;
  }

  Future<void> _endCall() async {
    if (ending) return;
    ending = true;
    _send({'type': 'hangup'});
    try {
      await api.respondCallInvitation(widget.invitationId, 'end');
    } catch (_) {}
    await _closeMedia();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    signalingSubscription?.cancel();
    channel?.sink.close();
    peerConnection?.close();
    for (final track in localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      track.stop();
    }
    localStream?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF101827),
        appBar: AppBar(
          backgroundColor: const Color(0xFF101827),
          foregroundColor: Colors.white,
          title: const Text('Track360 Voice Call'),
        ),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const CircleAvatar(
                    radius: 52,
                    backgroundColor: Color(0xFF24364F),
                    child: Icon(Icons.person, color: Colors.white, size: 54),
                  ),
                  const SizedBox(height: 20),
                  Text(widget.peerName,
                      style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  Text(callStatus,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontSize: 15)),
                  if (connecting) ...[
                    const SizedBox(height: 22),
                    const CircularProgressIndicator(color: Colors.white),
                  ],
                  const Spacer(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _control(
                        icon: muted ? Icons.mic_off : Icons.mic,
                        label: muted ? 'Unmute' : 'Mute',
                        onTap: _toggleMute,
                      ),
                      _control(
                        icon: speakerOn ? Icons.volume_up : Icons.hearing,
                        label: speakerOn ? 'Speaker' : 'Earpiece',
                        onTap: _toggleSpeaker,
                      ),
                      _control(
                        icon: Icons.call_end,
                        label: 'End',
                        color: Colors.red,
                        onTap: _endCall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 30),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _control({
    required IconData icon,
    required String label,
    required Future<void> Function() onTap,
    Color color = const Color(0xFF26364D),
  }) =>
      Column(
        children: [
          Material(
            color: color,
            shape: const CircleBorder(),
            child: IconButton(
              onPressed: onTap,
              icon: Icon(icon, color: Colors.white, size: 28),
              padding: const EdgeInsets.all(18),
            ),
          ),
          const SizedBox(height: 8),
          Text(label, style: const TextStyle(color: Colors.white70)),
        ],
      );
}
