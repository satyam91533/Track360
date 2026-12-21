import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import '../api/track360_api.dart';
import 'friends_live_map_page.dart';
import 'google_maps_page.dart';
import 'call_coordinator.dart';

class ConnectedFeaturesPage extends StatefulWidget {
  const ConnectedFeaturesPage({super.key});
  @override
  State<ConnectedFeaturesPage> createState() => _ConnectedFeaturesPageState();
}

class _ConnectedFeaturesPageState extends State<ConnectedFeaturesPage> {
  final api = Track360Api.instance;
  final phone = TextEditingController(text: '+91');
  final otp = TextEditingController();
  final invitePhone = TextEditingController();
  String? verificationId;
  bool busy = false;
  bool signedIn = false;
  int? currentUserId;
  String message = '';
  List<dynamic> shares = [];
  Timer? sharePollTimer;
  StreamSubscription<String>? pushTokenSubscription;

  @override
  void initState() {
    super.initState();
    try {
      pushTokenSubscription = FirebaseMessaging.instance.onTokenRefresh.listen((token) {
        if (signedIn) _registerPushToken(token);
      }, onError: (_) {});
    } catch (_) {}
    _initialize();
  }

  @override
  void dispose() {
    phone.dispose();
    otp.dispose();
    invitePhone.dispose();
    sharePollTimer?.cancel();
    pushTokenSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initialize() async {
    if (!api.isConfigured) {
      if (mounted) setState(() => message = 'The API server URL is not configured in this build.');
      return;
    }
    final hasToken = await api.isSignedIn;
    if (hasToken && mounted) {
      setState(() => signedIn = true);
      await _registerPushToken();
      await _refresh();
      _startSharePolling();
    }
  }

  Future<void> _startPhoneVerification() async {
    final number = phone.text.trim().replaceAll(RegExp(r'\s+'), '');
    if (!RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(number)) {
      setState(() => message = 'Enter a valid number with country code, for example +919876543210.');
      return;
    }
    setState(() { busy = true; message = ''; verificationId = null; });
    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: number,
        timeout: const Duration(seconds: 60),
        verificationCompleted: (credential) async => _finishPhoneCredential(credential),
        verificationFailed: (error) {
          if (mounted) setState(() {
            busy = false;
            message = error.message ?? 'Phone verification failed. Check Firebase Phone Authentication settings.';
          });
        },
        codeSent: (id, resendToken) {
          if (mounted) setState(() {
            verificationId = id;
            busy = false;
            message = 'OTP sent. Enter the verification code.';
          });
        },
        codeAutoRetrievalTimeout: (id) {
          if (mounted) setState(() => verificationId = id);
        },
      );
    } catch (error) {
      if (mounted) setState(() {
        busy = false;
        message = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _verifyPhoneOtp() async {
    final id = verificationId;
    final code = otp.text.trim();
    if (id == null || code.length < 6) {
      setState(() => message = 'Enter the 6-digit OTP sent to your phone.');
      return;
    }
    setState(() { busy = true; message = ''; });
    try {
      await _finishPhoneCredential(PhoneAuthProvider.credential(verificationId: id, smsCode: code));
    } catch (error) {
      if (mounted) setState(() {
        busy = false;
        message = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _finishPhoneCredential(PhoneAuthCredential credential) async {
    try {
      final result = await FirebaseAuth.instance.signInWithCredential(credential);
      final token = await result.user?.getIdToken();
      if (token == null) throw Exception('Firebase did not return a verified phone token.');
      await api.signInWithFirebasePhoneToken(token);
      if (!mounted) return;
      setState(() { signedIn = true; busy = false; message = 'Phone number verified. Track360 account connected.'; });
      await _registerPushToken();
      await _refresh();
      _startSharePolling();
    } catch (error) {
      if (mounted) setState(() {
        busy = false;
        message = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _startSharePolling() {
    sharePollTimer?.cancel();
    sharePollTimer = Timer.periodic(const Duration(seconds: 10), (_) => _refresh());
  }

  Future<void> _refresh() async {
    if (!signedIn || !mounted) return;
    try {
      final latest = await api.getShares();
      final myId = await api.currentUserId;
      if (!mounted) return;
      setState(() { shares = latest; currentUserId = myId; });
    } catch (e) {
      if (mounted) setState(() => message = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _registerPushToken([String? refreshedToken]) async {
    if (!signedIn) return;
    try {
      final token = refreshedToken ?? await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) await api.registerPushToken(token, platform: 'android');
    } catch (_) {}
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    if (mounted) setState(() { busy = true; message = ''; });
    try {
      await action();
      if (mounted) setState(() => message = success);
    } catch (e) {
      if (mounted) setState(() => message = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _sendCurrentLocation() async {
    await _run(() async {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        throw Exception('Location permission is required.');
      }
      if (!await Geolocator.isLocationServiceEnabled()) throw Exception('Turn on device location services first.');
      final p = await Geolocator.getCurrentPosition();
      await api.submitLocation(latitude: p.latitude, longitude: p.longitude, accuracy: p.accuracy,
        speedMps: p.speed, heading: p.heading);
    }, 'Your current location was shared.');
    await _refresh();
  }

  Future<void> _editProfilePrivacy() async {
    try {
      final profile = await api.getMyProfile();
      if (!mounted) return;
      final name = TextEditingController(text: profile['display_name']?.toString() ?? '');
      var showPhone = profile['phone_visible_to_friends'] == true;
      await showDialog<void>(context: context, builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Profile & phone privacy'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, maxLength: 40, decoration: const InputDecoration(labelText: 'Display name')),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: showPhone,
              onChanged: (value) => setDialogState(() => showPhone = value),
              title: const Text('Show my phone number to friends'),
              subtitle: const Text('Off by default. Only accepted friends can see it when enabled.'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
            FilledButton(onPressed: () async {
              Navigator.pop(dialogContext);
              await _run(() => api.updateMyProfile(
                displayName: name.text.trim(), phoneVisibleToFriends: showPhone,
              ), 'Profile privacy updated.');
            }, child: const Text('Save')),
          ],
        ),
      ));
      name.dispose();
    } catch (e) {
      if (mounted) setState(() => message = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _inviteFriend() async {
    final number = invitePhone.text.trim().replaceAll(RegExp(r'\s+'), '');
    if (number.isEmpty) return;
    await _run(() => api.createShare(number), 'Friend invitation sent. They must accept it.');
    invitePhone.clear();
    await _refresh();
  }

  Future<void> _startCall(int peerId, String peerName, {bool video = false}) =>
      CallCoordinator.instance.startCall(peerId, peerName, video: video);

  Future<void> _logout() async {
    sharePollTimer?.cancel();
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await api.unregisterPushToken(token);
    } catch (_) {}
    await api.signOut();
    try { await FirebaseAuth.instance.signOut(); } catch (_) {}
    if (mounted) setState(() { signedIn = false; shares = []; message = 'Signed out.'; });
  }

  @override
  Widget build(BuildContext context) {
    if (!api.isConfigured) {
      return Scaffold(
        appBar: AppBar(title: const Text('Connected Features')),
        body: const Center(child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Server connection is not configured. Build with TRACK360_API_BASE_URL and deploy the HTTPS backend.'),
        )),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Connected Features'),
        actions: [
          if (signedIn) IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh)),
          if (signedIn) IconButton(onPressed: _logout, icon: const Icon(Icons.logout)),
        ],
      ),
      body: busy ? const Center(child: CircularProgressIndicator()) : signedIn ? _connectedBody() : _authBody(),
    );
  }

  Widget _authBody() => ListView(padding: const EdgeInsets.all(20), children: [
    const Icon(Icons.phone_iphone_rounded, size: 52, color: Colors.blue),
    const SizedBox(height: 12),
    const Text('Your number is your identity', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
    const SizedBox(height: 8),
    const Text('Sign in securely with a one-time SMS code. Your verified phone number becomes your unique Track360 username.'),
    const SizedBox(height: 18),
    TextField(
      controller: phone, keyboardType: TextInputType.phone, enabled: verificationId == null,
      decoration: const InputDecoration(labelText: 'Phone number with country code',
        hintText: '+919876543210', prefixIcon: Icon(Icons.phone), border: OutlineInputBorder()),
    ),
    const SizedBox(height: 12),
    if (verificationId != null) ...[
      TextField(controller: otp, keyboardType: TextInputType.number, maxLength: 6,
        decoration: const InputDecoration(labelText: '6-digit OTP', prefixIcon: Icon(Icons.lock_outline), border: OutlineInputBorder())),
      FilledButton.icon(onPressed: busy ? null : _verifyPhoneOtp,
        icon: const Icon(Icons.verified_user), label: const Text('Verify and continue')),
      TextButton(onPressed: busy ? null : () => setState(() { verificationId = null; otp.clear(); message = ''; }),
        child: const Text('Change phone number')),
    ] else
      FilledButton.icon(onPressed: busy ? null : _startPhoneVerification,
        icon: const Icon(Icons.sms_outlined), label: const Text('Send OTP')),
    const SizedBox(height: 10),
    const Text('Your number is private by default. You can choose to show it to accepted friends in profile settings.',
      style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
    if (message.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12),
      child: Text(message, style: TextStyle(color: message.contains('sent') ? Colors.green : Colors.red))),
  ]);

  Widget _connectedBody() => RefreshIndicator(
    onRefresh: _refresh,
    child: ListView(padding: const EdgeInsets.all(16), children: [
      Card(child: ListTile(
        leading: const Icon(Icons.cloud_done, color: Colors.green),
        title: const Text('Account connected'),
        subtitle: const Text('Your verified phone number is your unique login. Phone visibility is controlled by you.'),
        trailing: IconButton(onPressed: _sendCurrentLocation, icon: const Icon(Icons.my_location), tooltip: 'Share current location'),
      )),
      OutlinedButton.icon(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => FriendsLiveMapPage(shares: shares, currentUserId: currentUserId ?? -1),
        )),
        icon: const Icon(Icons.people_alt_outlined), label: const Text('Show friends on live map'),
      ),
      OutlinedButton.icon(onPressed: _editProfilePrivacy,
        icon: const Icon(Icons.privacy_tip_outlined), label: const Text('Profile & phone privacy')),
      if (message.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(message, style: const TextStyle(color: Colors.blueGrey))),
      _section('Voice & video calls', Icons.call, [
        if (!shares.any((item) => item is Map && item['accepted_at'] != null && item['revoked_at'] == null))
          const Text('No connected friends yet. Invite a friend below.')
        else
          ...shares.where((item) => item is Map && item['accepted_at'] != null && item['revoked_at'] == null).map((item) {
            final incoming = item['viewer']?.toString() == currentUserId?.toString();
            final peerId = int.tryParse((incoming ? item['owner'] : item['viewer']).toString());
            final peerName = (incoming ? item['owner_username'] : item['invited_username'])?.toString() ?? 'Track360 friend';
            return ListTile(
              contentPadding: EdgeInsets.zero, leading: const CircleAvatar(child: Icon(Icons.person)),
              title: Text(peerName), subtitle: const Text('Connected friend'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'Voice call', icon: const Icon(Icons.call),
                  onPressed: peerId == null ? null : () => _startCall(peerId, peerName)),
                IconButton(tooltip: 'Video call', icon: const Icon(Icons.videocam),
                  onPressed: peerId == null ? null : () => _startCall(peerId, peerName, video: true)),
              ]),
            );
          }),
      ]),
      _section('Friends & sharing', Icons.people, [
        TextField(controller: invitePhone, keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Invite by phone number', hintText: '+919876543210')),
        const SizedBox(height: 8),
        FilledButton(onPressed: busy ? null : _inviteFriend, child: const Text('Send friend invitation')),
        if (shares.isEmpty) const Text('No invitations yet.')
        else ...shares.map((raw) {
          final item = Map<String, dynamic>.from(raw as Map);
          final id = (item['id'] as num).toInt();
          final incoming = item['viewer']?.toString() == currentUserId?.toString();
          final accepted = item['accepted_at'] != null;
          final revoked = item['revoked_at'] != null;
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('\${item['owner_username']} → \${item['invited_username']}'),
            subtitle: Text(revoked ? 'Revoked' : accepted ? 'Accepted' : 'Waiting for acceptance'),
            trailing: Wrap(spacing: 0, children: [
              if (incoming && !accepted && !revoked) ...[
                IconButton(tooltip: 'Accept', icon: const Icon(Icons.check_circle_outline),
                  onPressed: () async { await _run(() => api.acceptShare(id), 'Invitation accepted.'); await _refresh(); }),
                IconButton(tooltip: 'Reject', icon: const Icon(Icons.cancel_outlined),
                  onPressed: () async { await _run(() => api.rejectShare(id), 'Invitation rejected.'); await _refresh(); }),
              ],
              if (incoming && accepted && !revoked) IconButton(tooltip: 'Open shared location', icon: const Icon(Icons.location_on),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SharedLiveMapPage(shareId: id)))),
              if (!incoming && !revoked) IconButton(tooltip: 'Revoke sharing', icon: const Icon(Icons.block),
                onPressed: () async { await _run(() => api.revokeShare(id), 'Sharing revoked.'); await _refresh(); }),
            ]),
          );
        }),
      ]),
    ]),
  );

  Widget _section(String title, IconData icon, List<Widget> children) => Card(
    margin: const EdgeInsets.only(top: 12),
    child: Padding(padding: const EdgeInsets.all(14), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Icon(icon, color: Colors.blue), const SizedBox(width: 8),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)))]),
        const SizedBox(height: 10), ...children,
      ],
    )),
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
  final mapController = MapController();
  Timer? timer;
  LatLng? location;
  DateTime? updatedAt;
  bool loading = true;
  bool fetching = false;
  String status = 'Connecting to shared location…';

  @override
  void initState() {
    super.initState();
    _loadLocation();
    timer = Timer.periodic(const Duration(seconds: 5), (_) => _loadLocation());
  }

  @override
  void dispose() { timer?.cancel(); super.dispose(); }

  Future<void> _loadLocation() async {
    if (fetching) return;
    fetching = true;
    try {
      final result = await api.getSharedLocation(widget.shareId);
      if (!mounted) return;
      final point = LatLng((result['latitude'] as num).toDouble(), (result['longitude'] as num).toDouble());
      setState(() {
        location = point;
        updatedAt = DateTime.tryParse(result['recorded_at'].toString())?.toLocal();
        status = 'Refreshing every 5 seconds';
        loading = false;
      });
      mapController.move(point, 16);
    } catch (e) {
      if (mounted) setState(() { status = e.toString().replaceFirst('Exception: ', ''); loading = false; });
    } finally { fetching = false; }
  }

  @override
  Widget build(BuildContext context) {
    final center = location ?? const LatLng(20.5937, 78.9629);
    return Scaffold(
      appBar: AppBar(title: const Text('Shared live location'), actions: [
        TextButton.icon(onPressed: location == null ? null : () => openGoogleMaps(context, location),
          icon: const Icon(Icons.map_outlined), label: const Text('Google Maps')),
      ]),
      body: Column(children: [
        Expanded(child: FlutterMap(
          mapController: mapController,
          options: MapOptions(initialCenter: center, initialZoom: location == null ? 5 : 16),
          children: [
            TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.track360.app'),
            if (location != null) MarkerLayer(markers: [Marker(point: location!, width: 48, height: 48,
              child: const Icon(Icons.location_on, color: Colors.red, size: 42))]),
          ],
        )),
        Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [const Icon(Icons.sync, color: Colors.green), const SizedBox(width: 8),
            Expanded(child: Text(status, style: const TextStyle(fontWeight: FontWeight.w600))),
            IconButton(onPressed: _loadLocation, icon: const Icon(Icons.refresh))]),
          if (updatedAt != null) Text('Last GPS update: \${updatedAt!.toString()}'),
          if (loading) const LinearProgressIndicator(),
          const Text('Location access ends when the invitation is revoked or expires.'),
        ])),
      ]),
    );
  }
}
