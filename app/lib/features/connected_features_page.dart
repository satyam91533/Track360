import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import '../api/track360_api.dart';
import 'friends_live_map_page.dart';
import 'google_maps_page.dart';
import 'voice_call_page.dart';

class ConnectedFeaturesPage extends StatefulWidget {
  const ConnectedFeaturesPage({super.key});

  @override
  State<ConnectedFeaturesPage> createState() => _ConnectedFeaturesPageState();
}

class _ConnectedFeaturesPageState extends State<ConnectedFeaturesPage> {
  final api = Track360Api.instance;
  final username = TextEditingController();
  final password = TextEditingController();
  final email = TextEditingController();
  final inviteUsername = TextEditingController();
  final fenceName = TextEditingController();
  final fenceLat = TextEditingController();
  final fenceLng = TextEditingController();
  final fenceRadius = TextEditingController(text: '250');
  final speedLimit = TextEditingController(text: '80');
  bool registerMode = false;
  bool busy = false;
  bool signedIn = false;
  int? currentUserId;
  String message = '';
  List<dynamic> shares = [];
  List<dynamic> fences = [];
  List<dynamic> alerts = [];
  Timer? callPollTimer;
  Timer? sharePollTimer;
  bool incomingDialogShowing = false;
  final Set<int> handledIncomingCalls = <int>{};
  StreamSubscription<String>? pushTokenSubscription;

  @override
  void initState() {
    super.initState();
    try {
      pushTokenSubscription = FirebaseMessaging.instance.onTokenRefresh.listen((token) {
        if (signedIn) _registerPushToken(token);
      }, onError: (_) {});
    } catch (_) {
      // Firebase is optional until Android Firebase configuration is present.
    }
    _initialize();
  }

  @override
  void dispose() {
    username.dispose();
    password.dispose();
    email.dispose();
    inviteUsername.dispose();
    fenceName.dispose();
    fenceLat.dispose();
    fenceLng.dispose();
    fenceRadius.dispose();
    speedLimit.dispose();
    callPollTimer?.cancel();
    sharePollTimer?.cancel();
    pushTokenSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initialize() async {
    if (!api.isConfigured) {
      setState(() => message = 'The API server URL has not been configured for this build.');
      return;
    }
    final hasToken = await api.isSignedIn;
    if (hasToken && mounted) {
      setState(() => signedIn = true);
      await _registerPushToken();
      await _refresh();
      _startCallPolling();
      _startSharePolling();
    }
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    setState(() { busy = true; message = ''; });
    try {
      await action();
      if (mounted) setState(() => message = success);
    } catch (e) {
      if (mounted) setState(() => message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _authenticate() async {
    await _run(() async {
      if (registerMode) {
        await api.register(username.text.trim(), email.text.trim(), password.text);
      } else {
        await api.signIn(username.text.trim(), password.text);
      }
      if (mounted) setState(() => signedIn = true);
      await _registerPushToken();
      await _refresh();
      _startCallPolling();
      _startSharePolling();
    }, 'Connected to Track360 server.');
  }

  void _startSharePolling() {
    sharePollTimer?.cancel();
    sharePollTimer = Timer.periodic(const Duration(seconds: 10), (_) => _refreshSharesOnly());
  }

  Future<void> _refreshSharesOnly() async {
    if (!signedIn || !mounted) return;
    try {
      final latest = await api.getShares();
      if (mounted) setState(() => shares = latest);
    } catch (_) {
      // Preserve the current invitation list during temporary network failures.
    }
  }

  Future<void> _refresh() async {
    try {
      final results = await Future.wait([
        api.getShares(), api.getGeofences(), api.getAlerts(), api.getAlertPreferences(),
      ]);
      final myId = await api.currentUserId;
      if (!mounted) return;
      setState(() {
        currentUserId = myId;
        shares = results[0] as List<dynamic>;
        fences = results[1] as List<dynamic>;
        alerts = results[2] as List<dynamic>;
        speedLimit.text = (results[3] as Map<String, dynamic>)['speed_limit_kph'].toString();
      });
    } catch (e) {
      if (mounted) setState(() => message = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _registerPushToken([String? refreshedToken]) async {
    if (!signedIn) return;
    try {
      final token = refreshedToken ?? await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await api.registerPushToken(token, platform: 'android');
      }
    } catch (_) {
      // Push setup is optional; core tracking remains available if Firebase is unavailable.
    }
  }

  Future<void> _sendCurrentLocation() async {
    await _run(() async {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        final requested = await Geolocator.requestPermission();
        if (requested == LocationPermission.denied || requested == LocationPermission.deniedForever) {
          throw Exception('Location permission is required to share your location.');
        }
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception('Turn on device location services first.');
      }
      final position = await Geolocator.getCurrentPosition();
      await api.submitLocation(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
        speedMps: position.speed,
        heading: position.heading,
      );
    }, 'Your current location was sent to your Track360 account.');
    await _refresh();
  }



  void _startCallPolling() {
    callPollTimer?.cancel();
    callPollTimer = Timer.periodic(const Duration(seconds: 3), (_) => _pollIncomingCalls());
    _pollIncomingCalls();
  }

  Future<void> _pollIncomingCalls() async {
    if (!signedIn || incomingDialogShowing || !mounted) return;
    try {
      final calls = await api.getCallInvitations();
      final myId = currentUserId ?? await api.currentUserId;
      if (myId == null || !mounted) return;
      for (final raw in calls) {
        if (raw is! Map) continue;
        final call = Map<String, dynamic>.from(raw);
        final id = int.tryParse(call['id'].toString());
        final calleeId = int.tryParse(call['callee_id'].toString());
        final expires = DateTime.tryParse(call['expires_at'].toString());
        if (id == null || calleeId != myId || call['status'] != 'pending' ||
            handledIncomingCalls.contains(id) || expires == null ||
            !expires.isAfter(DateTime.now().toUtc())) continue;
        handledIncomingCalls.add(id);
        await _showIncomingCall(call);
        break;
      }
    } catch (_) {
      // A temporary network failure should not interrupt the connected-features screen.
    }
  }

  Future<void> _showIncomingCall(Map<String, dynamic> call) async {
    if (!mounted || incomingDialogShowing) return;
    incomingDialogShowing = true;
    final callerName = call['caller_username']?.toString() ?? 'Track360 friend';
    final answer = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Incoming Track360 call'),
        content: Text('$callerName is calling you.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Decline'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.call),
            label: const Text('Accept'),
          ),
        ],
      ),
    );
    incomingDialogShowing = false;
    final id = int.tryParse(call['id'].toString());
    final peerId = int.tryParse(call['caller_id'].toString());
    if (id == null || peerId == null || !mounted) return;
    try {
      if (answer == true) {
        await api.respondCallInvitation(id, 'accept');
        if (!mounted) return;
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => VoiceCallPage(
            invitationId: id,
            roomId: call['room_id'].toString(),
            peerId: peerId,
            peerName: callerName,
            isCaller: false,
          ),
        ));
      } else {
        await api.respondCallInvitation(id, 'reject');
      }
    } catch (e) {
      if (mounted) setState(() => message = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _startCall(int peerId, String peerName) async {
    if (peerId <= 0) {
      setState(() => message = 'Could not identify this friend account.');
      return;
    }
    try {
      final invite = await api.createCallInvitation(peerId);
      final id = int.parse(invite['id'].toString());
      final roomId = invite['room_id'].toString();
      if (!mounted) return;
      setState(() => message = 'Calling $peerName… waiting for them to answer.');
      for (var attempt = 0; attempt < 30 && mounted; attempt++) {
        await Future.delayed(const Duration(seconds: 2));
        final calls = await api.getCallInvitations();
        Map<String, dynamic>? current;
        for (final raw in calls) {
          if (raw is Map && raw['id'].toString() == id.toString()) {
            current = Map<String, dynamic>.from(raw);
            break;
          }
        }
        if (current == null) break;
        final state = current['status']?.toString();
        if (state == 'accepted') {
          if (!mounted) return;
          setState(() => message = 'Call accepted. Connecting…');
          await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => VoiceCallPage(
              invitationId: id,
              roomId: roomId,
              peerId: peerId,
              peerName: peerName,
              isCaller: true,
            ),
          ));
          if (mounted) setState(() => message = '');
          return;
        }
        if (state == 'rejected' || state == 'ended') {
          if (mounted) setState(() => message = '$peerName declined or ended the call.');
          return;
        }
      }
      try { await api.respondCallInvitation(id, 'end'); } catch (_) {}
      if (mounted) setState(() => message = 'No answer from $peerName. Call ended.');
    } catch (e) {
      if (mounted) setState(() => message = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _createFence() async {
    final lat = double.tryParse(fenceLat.text.trim());
    final lng = double.tryParse(fenceLng.text.trim());
    final radius = int.tryParse(fenceRadius.text.trim());
    if (fenceName.text.trim().isEmpty || lat == null || lng == null || radius == null ||
        lat < -90 || lat > 90 || lng < -180 || lng > 180 || radius < 50 || radius > 50000) {
      setState(() => message = 'Enter a name, valid coordinates and radius (50–50000 m).');
      return;
    }
    await _run(() => api.createGeofence(
      name: fenceName.text.trim(), latitude: lat, longitude: lng, radiusM: radius,
    ), 'Geofence saved.');
    await _refresh();
  }

  Future<void> _showSharedLocation(int id) async {
    await _run(() async {
      final location = await api.getSharedLocation(id);
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Shared live location'),
          content: Text('Latitude: ${location['latitude']}\nLongitude: ${location['longitude']}\nLast update: ${location['recorded_at']}'),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
        ),
      );
    }, 'Location loaded.');
  }

  @override
  Widget build(BuildContext context) {
    if (!api.isConfigured) {
      return Scaffold(
        appBar: AppBar(title: const Text('Connected Features')),
        body: const Padding(
          padding: EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.cloud_off, size: 42),
            SizedBox(height: 12),
            Text('Server connection is not configured', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            SizedBox(height: 8),
            Text('The API URL must be set at build time using --dart-define=TRACK360_API_BASE_URL=https://your-server.example/api. Deploy the Django backend over HTTPS before enabling remote sharing.'),
          ]),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Connected Features'),
        actions: [
          if (signedIn) IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh)),
          if (signedIn) IconButton(onPressed: () async {
            callPollTimer?.cancel();
            sharePollTimer?.cancel();
            await api.signOut();
            if (mounted) setState(() { signedIn = false; message = 'Signed out.'; });
          }, icon: const Icon(Icons.logout)),
        ],
      ),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : signedIn ? _connectedBody() : _authBody(),
    );
  }

  Widget _authBody() => ListView(padding: const EdgeInsets.all(20), children: [
    const Icon(Icons.cloud_sync, size: 48, color: Colors.blue),
    const SizedBox(height: 12),
    Text(registerMode ? 'Create Track360 account' : 'Sign in to Track360',
      style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
    const SizedBox(height: 8),
    const Text('Sign in to sync your location, manage sharing and receive server-generated alerts.'),
    const SizedBox(height: 16),
    TextField(controller: username, decoration: const InputDecoration(labelText: 'Username')),
    if (registerMode) TextField(controller: email, keyboardType: TextInputType.emailAddress,
      decoration: const InputDecoration(labelText: 'Email')),
    TextField(controller: password, obscureText: true,
      decoration: const InputDecoration(labelText: 'Password (minimum 8 characters)')),
    const SizedBox(height: 14),
    FilledButton(onPressed: _authenticate, child: Text(registerMode ? 'Create account' : 'Sign in')),
    TextButton(onPressed: () => setState(() => registerMode = !registerMode),
      child: Text(registerMode ? 'Already registered? Sign in' : 'New to Track360? Create account')),
    if (message.isNotEmpty) Text(message, style: const TextStyle(color: Colors.red)),
  ]);

  Widget _connectedBody() => RefreshIndicator(
    onRefresh: _refresh,
    child: ListView(padding: const EdgeInsets.all(16), children: [
      Card(child: ListTile(
        leading: const Icon(Icons.cloud_done, color: Colors.green),
        title: const Text('Account connected'),
        subtitle: const Text('Remote features use your signed-in Track360 account. Sharing is permission-based and can be revoked.'),
        trailing: IconButton(onPressed: _sendCurrentLocation, icon: const Icon(Icons.my_location), tooltip: 'Send current location'),
      )),
      OutlinedButton.icon(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => FriendsLiveMapPage(shares: shares, currentUserId: currentUserId ?? -1),
        )),
        icon: const Icon(Icons.people_alt_outlined),
        label: const Text('Show all friends on live map'),
      ),
      if (message.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(message, style: const TextStyle(color: Colors.blueGrey))),
      _section('Voice calling', Icons.call, [
        const Text('Make an internet voice call to a friend after your sharing invitation is accepted.'),
        const SizedBox(height: 8),
        if (!shares.any((item) => item is Map && item['accepted_at'] != null && item['revoked_at'] == null))
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.info_outline),
            title: Text('No connected friends available'),
            subtitle: Text('Invite a Track360 username below. Once they accept, their Call button will appear here.'),
          )
        else
          ...shares.where((item) => item is Map && item['accepted_at'] != null && item['revoked_at'] == null).map((item) {
            final isIncoming = item['viewer']?.toString() == currentUserId?.toString();
            final peerId = int.tryParse((isIncoming ? item['owner'] : item['viewer']).toString());
            final peerName = (isIncoming ? item['owner_username'] : item['invited_username'])?.toString() ?? 'Track360 friend';
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(child: Icon(Icons.person)),
              title: Text(peerName),
              subtitle: const Text('Connected Track360 friend'),
              trailing: FilledButton.icon(
                onPressed: peerId == null ? null : () => _startCall(peerId, peerName),
                icon: const Icon(Icons.call),
                label: const Text('Call'),
              ),
            );
          }),
      ]),
      _section('People sharing', Icons.people, [
        TextField(controller: inviteUsername, decoration: const InputDecoration(
          labelText: 'Invite by Track360 username', helperText: 'The other person must have a Track360 account.')),
        const SizedBox(height: 8),
        FilledButton(onPressed: () async {
          if (inviteUsername.text.trim().isEmpty) return;
          await _run(() => api.createShare(inviteUsername.text.trim()), 'Invitation sent. The other person must accept it.');
          inviteUsername.clear();
          await _refresh();
        }, child: const Text('Send invitation')),
        if (shares.isEmpty) const Text('No sharing invitations yet.')
        else ...shares.map((item) {
          final id = int.tryParse(item['id'].toString()) ?? 0;
          final owner = item['owner_username'] ?? 'Account';
          final invited = item['invited_username'] ?? 'User';
          final accepted = item['accepted_at'] != null;
          final revoked = item['revoked_at'] != null;
          final isIncoming = item['viewer']?.toString() == currentUserId?.toString();
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('$owner → $invited'),
            subtitle: Text(revoked ? 'Revoked' : accepted ? 'Accepted' : 'Waiting for acceptance'),
            trailing: Wrap(spacing: 2, children: [
              if (isIncoming && !accepted && !revoked) ...[
                IconButton(icon: const Icon(Icons.check_circle_outline), tooltip: 'Accept invitation',
                  onPressed: () async { await _run(() => api.acceptShare(id), 'Invitation accepted.'); await _refresh(); }),
                IconButton(icon: const Icon(Icons.cancel_outlined), tooltip: 'Reject invitation',
                  onPressed: () async { await _run(() => api.rejectShare(id), 'Invitation rejected.'); await _refresh(); }),
              ],
              if (isIncoming && accepted && !revoked) IconButton(icon: const Icon(Icons.location_on), tooltip: 'Open live shared map',
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => SharedLiveMapPage(shareId: id),
                ))),
              if (accepted && !revoked) IconButton(
                icon: const Icon(Icons.call, color: Colors.green),
                tooltip: 'Call friend over the internet',
                onPressed: () {
                  final ownerId = int.tryParse(item['owner'].toString());
                  final viewerId = int.tryParse(item['viewer'].toString());
                  final peerId = isIncoming ? ownerId : viewerId;
                  final peerName = isIncoming ? owner.toString() : invited.toString();
                  if (peerId != null) _startCall(peerId, peerName);
                },
              ),
              if (!isIncoming && !revoked) IconButton(icon: const Icon(Icons.block), tooltip: 'Revoke sharing',
                onPressed: () async { await _run(() => api.revokeShare(id), 'Sharing revoked.'); await _refresh(); }),
            ]),
          );
        }),
      ]),
      _section('Geofences', Icons.fence, [
        TextField(controller: fenceName, decoration: const InputDecoration(labelText: 'Place name')),
        Row(children: [
          Expanded(child: TextField(controller: fenceLat, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: const InputDecoration(labelText: 'Latitude'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: fenceLng, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: const InputDecoration(labelText: 'Longitude'))),
        ]),
        TextField(controller: fenceRadius, keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Radius in metres')),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: () async {
          final p = await Geolocator.getCurrentPosition();
          setState(() { fenceLat.text = p.latitude.toStringAsFixed(6); fenceLng.text = p.longitude.toStringAsFixed(6); });
        }, icon: const Icon(Icons.my_location), label: const Text('Use current location')),
        FilledButton(onPressed: _createFence, child: const Text('Save geofence')),
        if (fences.isEmpty) const Text('No geofences configured.')
        else ...fences.map((f) => ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(f['name'].toString()),
          subtitle: Text('${f['latitude']}, ${f['longitude']} • ${f['radius_m']} m radius'),
          trailing: IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Delete geofence',
            onPressed: () async {
              final id = int.tryParse(f['id'].toString());
              if (id != null) await _run(() => api.deleteGeofence(id), 'Geofence deleted.');
              await _refresh();
            },
          ),
        )),
      ]),
      _section('Speed alerts & notifications', Icons.speed, [
        TextField(controller: speedLimit, keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Overspeed limit (km/h)')),
        FilledButton(onPressed: () async {
          final limit = int.tryParse(speedLimit.text);
          if (limit == null || limit < 10 || limit > 300) {
            setState(() => message = 'Enter a speed limit between 10 and 300 km/h.');
            return;
          }
          await _run(() => api.updateAlertPreferences(limit), 'Speed alert limit saved.');
        }, child: const Text('Save speed limit')),
        if (alerts.isEmpty) const Text('No alerts yet. New alerts appear after location updates reach the server.')
        else ...alerts.map((a) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(a['kind'] == 'overspeed' ? Icons.speed : Icons.fence),
          title: Text(a['message'].toString()),
          subtitle: Text(a['created_at'].toString()),
          trailing: a['acknowledged_at'] == null ? IconButton(
            icon: const Icon(Icons.done), tooltip: 'Acknowledge',
            onPressed: () async {
              final id = int.tryParse(a['id'].toString());
              if (id != null) await _run(() => api.acknowledgeAlert(id), 'Alert acknowledged.');
              await _refresh();
            },
          ) : const Icon(Icons.check_circle, color: Colors.green),
        )),
      ]),
      _section('Vehicle GPS hardware', Icons.sensors, const [
        Text('The backend accepts authenticated tracker data using a device ID and secret token. A compatible powered GPS tracker and active SIM/data plan are required. Device provisioning and protocol validation must be completed for the exact tracker model before live vehicle tracking can be enabled.'),
      ]),
      _section('Premium & Ads', Icons.workspace_premium, const [
        Text('Free and Premium plan structure is reserved in the product design. Subscription billing and ad serving remain disabled until payment and ad-network accounts, app IDs and policy disclosures are configured. No fake purchases or ads are shown.'),
      ]),
    ]),
  );

  Widget _section(String title, IconData icon, List<Widget> children) => Card(
    margin: const EdgeInsets.only(top: 12),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Icon(icon, color: Colors.blue), const SizedBox(width: 8),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)))]),
        const SizedBox(height: 10),
        ...children,
      ]),
    ),
  );
}


class SharedLiveMapPage extends StatefulWidget {
  const SharedLiveMapPage({super.key, required this.shareId});
  final int shareId;

  @override
  State<SharedLiveMapPage> createState() => _SharedLiveMapPageState();
}

class _SharedLiveMapPageState extends State<SharedLiveMapPage> {
  final api = Track360Api.instance;
  Timer? timer;
  final MapController mapController = MapController();
  bool fetching = false;
  LatLng? location;
  DateTime? updatedAt;
  String status = 'Connecting to shared location…';
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _loadLocation();
    timer = Timer.periodic(const Duration(seconds: 5), (_) => _loadLocation());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _loadLocation() async {
    if (fetching) return;
    fetching = true;
    try {
      final result = await api.getSharedLocation(widget.shareId);
      if (!mounted) return;
      final nextLocation = LatLng(
        (result['latitude'] as num).toDouble(),
        (result['longitude'] as num).toDouble(),
      );
      setState(() {
        location = nextLocation;
        updatedAt = DateTime.tryParse(result['recorded_at'].toString())?.toLocal();
        status = 'Refreshing every 5 seconds';
        loading = false;
      });
      mapController.move(nextLocation, 16);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        location = null;
        updatedAt = null;
        status = e.toString().replaceFirst('Exception: ', '');
        loading = false;
      });
    } finally {
      fetching = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final center = location ?? const LatLng(20.5937, 78.9629);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Shared live location'),
        actions: [
          TextButton.icon(
            onPressed: location == null ? null : () => openGoogleMaps(context, location),
            icon: const Icon(Icons.map_outlined), label: const Text('Google Maps'),
          ),
        ],
      ),
      body: Column(children: [
        Expanded(child: FlutterMap(
          mapController: mapController,
          options: MapOptions(initialCenter: center, initialZoom: location == null ? 5 : 16),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.track360.app',
            ),
            if (location != null) MarkerLayer(markers: [
              Marker(
                point: location!,
                width: 48,
                height: 48,
                child: const Icon(Icons.location_on, color: Colors.red, size: 42),
              ),
            ]),
          ],
        )),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          color: Theme.of(context).colorScheme.surface,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.sync, color: Colors.green),
              const SizedBox(width: 8),
              Expanded(child: Text(status, style: const TextStyle(fontWeight: FontWeight.w600))),
              IconButton(onPressed: _loadLocation, icon: const Icon(Icons.refresh)),
            ]),
            if (updatedAt != null) Text('Last GPS update: ${updatedAt!.toString()}'),
            if (loading) const LinearProgressIndicator(),
            const SizedBox(height: 4),
            const Text('The owner must keep Track360 tracking active. Location access ends when the invitation is revoked or expires.'),
          ]),
        ),
      ]),
    );
  }
}
