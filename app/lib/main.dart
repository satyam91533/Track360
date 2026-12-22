import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'features/connected_features_page.dart';
import 'features/chat_page.dart';
import 'features/profile_page.dart';
import 'features/social_suite_page.dart';
import 'features/call_coordinator.dart';
import 'features/google_maps_page.dart';
import 'api/track360_api.dart';

void main() => runApp(const Track360App());

const brand = Color(0xFF155EEF);
const historyKey = 'track360_trip_history_v1';
const activeTripKey = 'track360_active_trip_v1';
class TrackPoint {
  const TrackPoint(this.lat, this.lng, this.time);
  final double lat;
  final double lng;
  final DateTime time;
  LatLng get coordinate => LatLng(lat, lng);
  Map<String, dynamic> toJson() => {'lat': lat, 'lng': lng, 'time': time.toIso8601String()};
  factory TrackPoint.fromJson(Map<String, dynamic> json) => TrackPoint(
    (json['lat'] as num).toDouble(), (json['lng'] as num).toDouble(),
    DateTime.parse(json['time'] as String),
  );
}

class Trip {
  Trip({required this.id, required this.startedAt, required this.points, this.endedAt});
  final String id;
  final DateTime startedAt;
  DateTime? endedAt;
  final List<TrackPoint> points;
  double get distanceKm {
    var metres = 0.0;
    for (var i = 1; i < points.length; i++) {
      metres += Geolocator.distanceBetween(points[i - 1].lat, points[i - 1].lng, points[i].lat, points[i].lng);
    }
    return metres / 1000;
  }
  Duration get duration => (endedAt ?? DateTime.now()).difference(startedAt);
  Map<String, dynamic> toJson() => {
    'id': id, 'startedAt': startedAt.toIso8601String(),
    'endedAt': endedAt?.toIso8601String(), 'points': points.map((p) => p.toJson()).toList(),
  };
  factory Trip.fromJson(Map<String, dynamic> json) => Trip(
    id: json['id'] as String, startedAt: DateTime.parse(json['startedAt'] as String),
    endedAt: json['endedAt'] == null ? null : DateTime.parse(json['endedAt'] as String),
    points: (json['points'] as List).map((p) => TrackPoint.fromJson(Map<String, dynamic>.from(p))).toList(),
  );
}

class Track360App extends StatelessWidget {
  const Track360App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Track360', debugShowCheckedModeBanner: false,
    navigatorKey: CallCoordinator.instance.navigatorKey,
    scaffoldMessengerKey: CallCoordinator.instance.messengerKey,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: brand, brightness: Brightness.light),
      scaffoldBackgroundColor: const Color(0xFFF5F7FB),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFF5F7FB),
        foregroundColor: Color(0xFF17233D),
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        margin: const EdgeInsets.symmetric(vertical: 6),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: Color(0xFFE5ECFF),
        elevation: 8,
      ),
    ),
    home: const TrackHome(),
  );
}

class TrackHome extends StatefulWidget {
  const TrackHome({super.key});
  @override
  State<TrackHome> createState() => _TrackHomeState();
}

class _TrackHomeState extends State<TrackHome> with WidgetsBindingObserver {
  int tab = 0;
  bool loading = true;
  bool tracking = false;
  bool remoteSyncEnabled = false;
  String status = 'Ready to track';
  Position? current;
  StreamSubscription<Position>? positionSub;
  Trip? activeTrip;
  DateTime? historyDate;
  final List<Trip> trips = [];
  final MapController mapController = MapController();
  bool updateChecking = false;
  bool updateAvailable = false;
  bool updateCheckCompleted = false;
  bool updateDialogShown = false;
  bool updateInstallHandedOff = false;
  bool updateDownloading = false;
  double updateProgress = 0;
  String latestVersion = '';
  String updateDownloadUrl = '';
  String downloadedApkPath = '';

  Timer? presenceHeartbeat;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    CallCoordinator.instance.initialize();
    presenceHeartbeat = Timer.periodic(const Duration(seconds: 45), (_) => _sendPresenceHeartbeat());
    WidgetsBinding.instance.addPostFrameCallback((_) => _sendPresenceHeartbeat());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    CallCoordinator.instance.onLifecycle(state);
    if (state == AppLifecycleState.resumed) {
      _sendPresenceHeartbeat();
      unawaited(_reconcileInstalledUpdate());
    }
  }

  Future<void> _reconcileInstalledUpdate() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android || !updateInstallHandedOff) return;
    // Android returns to the app whether the user installed or cancelled.
    // Drop the old APK path so the UI never keeps saying "Tap to install".
    updateInstallHandedOff = false;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      final file = downloadedApkPath;
      if (file.isNotEmpty) {
        try { await File(file).delete(); } catch (_) {}
      }
      setState(() {
        downloadedApkPath = '';
        updateDialogShown = true; // Don't automatically download again after installer returns.
        updateDownloading = false;
        updateProgress = 0;
      });
      // Always compare against the release currently published by GitHub.
      await _checkForUpdates(showWhenCurrent: false);
      // If installation succeeded, the freshly read installed version matches
      // the release and updateAvailable becomes false. If cancelled, it stays true.
      if (info.version.isEmpty) return;
    } catch (_) {
      // Update reconciliation must never interrupt the app.
    }
  }

  Future<void> _sendPresenceHeartbeat() async {
    try {
      if (await Track360Api.instance.isSignedIn) {
        await Track360Api.instance.heartbeatChatPresence();
      }
    } catch (_) {
      // Presence is best-effort; it must never interrupt tracking or navigation.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    presenceHeartbeat?.cancel();
    CallCoordinator.instance.dispose();
    positionSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(historyKey);
      if (raw != null) {
        final decoded = jsonDecode(raw) as List;
        trips.addAll(decoded.map((e) => Trip.fromJson(Map<String, dynamic>.from(e))));
      }
      // Recover a trip that was interrupted by the app being closed or the phone restarting.
      final interruptedRaw = prefs.getString(activeTripKey);
      if (interruptedRaw != null) {
        final interrupted = Trip.fromJson(
          Map<String, dynamic>.from(jsonDecode(interruptedRaw) as Map),
        );
        if (interrupted.points.isNotEmpty &&
            !trips.any((trip) => trip.id == interrupted.id)) {
          interrupted.endedAt = DateTime.now();
          trips.insert(0, interrupted);
          status = 'Recovered an interrupted trip from this device';
        }
        await prefs.remove(activeTripKey);
        await prefs.setString(
          historyKey,
          jsonEncode(trips.map((trip) => trip.toJson()).toList()),
        );
      }
    } catch (_) { status = 'Could not read saved trip history'; }
    if (mounted) setState(() => loading = false);
    unawaited(_checkForUpdates());
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    // Save the completed history and the currently recording trip separately.
    // This prevents losing a route if Android closes Track360 before Stop is tapped.
    await prefs.setString(historyKey, jsonEncode(trips.map((t) => t.toJson()).toList()));
    if (activeTrip != null && activeTrip!.points.isNotEmpty) {
      await prefs.setString(activeTripKey, jsonEncode(activeTrip!.toJson()));
    } else {
      await prefs.remove(activeTripKey);
    }
  }


  Future<void> _checkForUpdates({bool showWhenCurrent = false}) async {
    if (updateChecking) return;
    updateChecking = true;
    try {
      final response = await http.get(
        Uri.parse('https://api.github.com/repos/satyam91533/Track360/releases/latest'),
        headers: const {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        if (showWhenCurrent && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not check updates. Please try again later.')),
          );
        }
        return;
      }
      final release = jsonDecode(response.body) as Map<String, dynamic>;
      final assets = release['assets'] as List? ?? [];
      final apk = assets.whereType<Map>().cast<Map<String, dynamic>>().where(
        (asset) => asset['name']?.toString().toLowerCase().endsWith('.apk') == true,
      ).firstOrNull;
      if (apk == null) return;
      final info = await PackageInfo.fromPlatform();
      final current = info.version.split('+').first;
      final latest = release['tag_name']?.toString().replaceFirst(RegExp(r'^v'), '').split('+').first ?? '';
      final download = apk['browser_download_url']?.toString() ?? '';
      final newer = _isVersionNewer(latest, current);
      if (!mounted) return;
      setState(() {
        updateCheckCompleted = true;
        latestVersion = latest;
        updateDownloadUrl = download;
        updateAvailable = newer && download.startsWith('https://');
      });
      if (newer && download.startsWith('https://') && !updateDialogShown) {
        updateDialogShown = true;
        // Download in the background automatically; ask only before installation.
        await _downloadUpdate();
      } else if (showWhenCurrent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(newer ? 'Update available: $latestVersion' : 'Track360 is up to date.')),
        );
      }
    } catch (_) {
      if (showWhenCurrent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Update check failed. Check your internet connection.')),
        );
      }
    } finally {
      updateChecking = false;
    }
  }

  bool _isVersionNewer(String latest, String current) {
    List<int> parts(String value) => value.split('.').map((part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9].*'), '')) ?? 0).toList();
    final a = parts(latest);
    final b = parts(current);
    for (var i = 0; i < (a.length > b.length ? a.length : b.length); i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      if (av != bv) return av > bv;
    }
    return false;
  }

  Future<void> _downloadUpdate() async {
    if (updateDownloading || updateDownloadUrl.isEmpty) return;
    final uri = Uri.tryParse(updateDownloadUrl);
    if (uri == null || uri.scheme != 'https') return;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (mounted && !opened) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the update link.')),
        );
      }
      return;
    }

    setState(() {
      updateDownloading = true;
      updateProgress = 0;
    });
    http.Client? client;
    IOSink? sink;
    try {
      final directory = await getApplicationSupportDirectory();
      final file = File('${directory.path}/Track360-update-$latestVersion.apk');
      if (await file.exists() && await file.length() > 1024 * 1024) {
        downloadedApkPath = file.path;
      } else {
        if (await file.exists()) await file.delete();
        client = http.Client();
        final response = await client.send(http.Request('GET', uri))
            .timeout(const Duration(seconds: 30));
        if (response.statusCode != 200) {
          throw Exception('APK download returned HTTP ${response.statusCode}');
        }
        final total = response.contentLength ?? 0;
        var received = 0;
        sink = file.openWrite();
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (mounted && total > 0) {
            setState(() => updateProgress = (received / total).clamp(0.0, 1.0));
          }
        }
        await sink.flush();
        await sink.close();
        sink = null;
        client.close();
        client = null;
        if (await file.length() < 1024 * 1024) {
          await file.delete();
          throw Exception('Downloaded APK is incomplete.');
        }
        downloadedApkPath = file.path;
      }
      if (!mounted) return;
      setState(() {
        updateDownloading = false;
        updateProgress = 1;
      });
      await _showInstallUpdateDialog();
    } catch (error) {
      await sink?.close();
      client?.close();
      if (mounted) {
        setState(() => updateDownloading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Update download failed. Please retry.')),
        );
      }
    }
  }

  Future<void> _showInstallUpdateDialog() async {
    if (!mounted || downloadedApkPath.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Update downloaded'),
        content: Text('Track360 $latestVersion is downloaded. Install it now?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Later'),
          ),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(dialogContext);
              updateInstallHandedOff = true;
              await OpenFilex.open(
                downloadedApkPath,
                type: 'application/vnd.android.package-archive',
              );
            },
            icon: const Icon(Icons.system_update_alt),
            label: const Text('Install update'),
          ),
        ],
      ),
    );
  }

  Future<bool> _checkPermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      setState(() => status = 'Turn on device location services');
      await Geolocator.openLocationSettings();
      return false;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      setState(() => status = permission == LocationPermission.deniedForever
        ? 'Location permission blocked. Enable it in app settings.' : 'Location permission is required');
      if (permission == LocationPermission.deniedForever) await Geolocator.openAppSettings();
      return false;
    }
    return true;
  }

  Future<void> _start() async {
    if (!await _checkPermission()) return;
    remoteSyncEnabled = Track360Api.instance.isConfigured && await Track360Api.instance.isSignedIn;
    try {
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high));
      final now = DateTime.now();
      activeTrip = Trip(id: now.microsecondsSinceEpoch.toString(), startedAt: now,
        points: [TrackPoint(pos.latitude, pos.longitude, now)]);
      current = pos;
      late final LocationSettings trackingSettings;
      if (defaultTargetPlatform == TargetPlatform.android) {
        trackingSettings = AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
          intervalDuration: const Duration(seconds: 5),
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'Track360 is recording your trip',
            notificationText: 'Your route is being saved. Tap to return to Track360.',
            enableWakeLock: true,
          ),
        );
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        trackingSettings = AppleSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
          allowBackgroundLocationUpdates: true,
          showBackgroundLocationIndicator: true,
        );
      } else {
        trackingSettings = const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
        );
      }
      positionSub = Geolocator.getPositionStream(locationSettings: trackingSettings).listen((p) {
        if (!mounted || !tracking) return;
        current = p;
        if (remoteSyncEnabled) {
          unawaited(Track360Api.instance.submitLocation(
            latitude: p.latitude,
            longitude: p.longitude,
            accuracy: p.accuracy,
            speedMps: p.speed,
            heading: p.heading,
          ).catchError((_) {}));
        }
        final point = TrackPoint(p.latitude, p.longitude, DateTime.now());
        if (activeTrip != null) {
          final last = activeTrip!.points.last;
          final gap = Geolocator.distanceBetween(last.lat, last.lng, p.latitude, p.longitude);
          if (gap >= 3 && p.accuracy <= 80) {
            activeTrip!.points.add(point);
            // Save every accepted route point so interrupted recordings can be recovered.
            unawaited(_save());
          }
        }
        setState(() {});
        mapController.move(LatLng(p.latitude, p.longitude), 17);
      }, onError: (_) { if (mounted) setState(() => status = 'GPS signal interrupted'); });
      setState(() { tracking = true; status = 'Recording your route'; tab = 1; });
      // Persist the first GPS fix immediately; don't wait for the next stream update.
      await _save();
      if (remoteSyncEnabled) {
        unawaited(Track360Api.instance.submitLocation(
          latitude: pos.latitude, longitude: pos.longitude, accuracy: pos.accuracy,
          speedMps: pos.speed, heading: pos.heading,
        ).catchError((_) {}));
      }
      mapController.move(LatLng(pos.latitude, pos.longitude), 17);
    } catch (e) {
      setState(() => status = 'Unable to get GPS location. Try again.');
    }
  }

  Future<void> _stop() async {
    await positionSub?.cancel();
    positionSub = null;
    if (activeTrip != null) {
      activeTrip!.endedAt = DateTime.now();
      // Keep even a short trip with one valid GPS fix in the history.
      if (activeTrip!.points.isNotEmpty) {
        trips.removeWhere((trip) => trip.id == activeTrip!.id);
        trips.insert(0, activeTrip!);
      }
      activeTrip = null;
      await _save();
    }
    setState(() { tracking = false; status = 'Trip saved on this device'; });
  }

  Future<void> _locate() async {
    if (!await _checkPermission()) return;
    try {
      final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high));
      setState(() { current = p; status = 'Current location updated'; });
      mapController.move(LatLng(p.latitude, p.longitude), 16);
    } catch (_) { setState(() => status = 'Could not get current location'); }
  }

  Future<void> _shareLocation() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Share my location'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, 'link'),
            child: const ListTile(
              leading: Icon(Icons.link), title: Text('Copy current location link'),
              subtitle: Text('One-time Google Maps link for any messaging app.'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, 'live'),
            child: const ListTile(
              leading: Icon(Icons.people_outline), title: Text('Manage live sharing'),
              subtitle: Text('Invite a Track360 friend. You can revoke access.'),
            ),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'live') {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => const ConnectedFeaturesPage(),
      ));
      return;
    }
    try {
      if (!await _checkPermission() || !mounted) return;
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20),
        ),
      );
      if (!mounted) return;
      final point = LatLng(position.latitude, position.longitude);
      setState(() { current = position; status = 'Current location updated'; });
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Copy location link?'),
          content: const Text('Anyone who receives this link can view the coordinates. '
              'It shares only this position, not live updates, and cannot be revoked after sending.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Copy link')),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      await Clipboard.setData(ClipboardData(text: googleMapsUrl(point).toString()));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Location link copied. Paste it into WhatsApp, email or another chat.')),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not get or copy your current location. Check device location settings and retry.')),
      );
    }
  }

  Future<void> _deleteTrip(Trip trip) async {
    setState(() => trips.removeWhere((t) => t.id == trip.id));
    await _save();
  }

  String _duration(Duration d) => '${d.inHours.toString().padLeft(2, '0')}:${(d.inMinutes % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final pages = [
      _dashboard(), _mapPage(), const ChatPage(), _historyPage(), _morePage(),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          Container(width: 34, height: 34, decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(10)),
            child: const Icon(Icons.near_me_rounded, color: Colors.white)),
          const SizedBox(width: 10), const Text('Track360', style: TextStyle(fontWeight: FontWeight.w800)),
        ]),
        actions: [IconButton(onPressed: _locate, tooltip: 'Find my location', icon: const Icon(Icons.my_location))],
      ),
      body: loading ? const Center(child: CircularProgressIndicator()) : IndexedStack(index: tab, children: pages),
      bottomNavigationBar: NavigationBar(selectedIndex: tab, onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map), label: 'Live Map'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline_rounded), selectedIcon: Icon(Icons.chat_rounded), label: 'Chat'),
          NavigationDestination(icon: Icon(Icons.route_outlined), selectedIcon: Icon(Icons.route), label: 'History'),
          NavigationDestination(icon: Icon(Icons.menu), label: 'More'),
        ]),
    );
  }

  Widget _dashboard() => ListView(
    padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
    children: [
      const Text('Good to see you!', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: Color(0xFF17233D))),
      const SizedBox(height: 4),
      Text('Everything you need, in one place.', style: TextStyle(color: Colors.blueGrey.shade600, fontSize: 14)),
      const SizedBox(height: 18),
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF155EEF), Color(0xFF6039D8)],
            begin: Alignment.topLeft, end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [BoxShadow(color: brand.withValues(alpha: .18), blurRadius: 18, offset: const Offset(0, 8))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.radar_rounded, color: Colors.white, size: 26),
            const SizedBox(width: 10),
            Expanded(child: Text(tracking ? 'Your journey is being recorded' : 'Ready for your next journey',
              style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800))),
            Container(width: 9, height: 9, decoration: BoxDecoration(
              color: tracking ? const Color(0xFF62F5B0) : Colors.white70, shape: BoxShape.circle)),
          ]),
          const SizedBox(height: 8),
          Text(tracking ? 'GPS is active • ${activeTrip?.points.length ?? 0} location points' : 'Start tracking whenever you are ready.',
            style: const TextStyle(color: Colors.white70, fontSize: 13)),
          const SizedBox(height: 18),
          SizedBox(width: double.infinity, child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white, foregroundColor: const Color(0xFF244CCB),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: tracking ? _stop : _start,
            icon: Icon(tracking ? Icons.stop_rounded : Icons.play_arrow_rounded),
            label: Text(tracking ? 'Stop and save journey' : 'Start live tracking',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          )),
        ]),
      ),
      const SizedBox(height: 18),
      Row(children: [
        Expanded(child: _statCard('Saved journeys', '${trips.length}', Icons.route_rounded)),
        const SizedBox(width: 12),
        Expanded(child: _statCard('GPS status', tracking ? 'Active' : 'Off', Icons.gps_fixed_rounded)),
      ]),
      const SizedBox(height: 20),
      const Text('Quick access', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF17233D))),
      const SizedBox(height: 10),
      GridView.count(
        crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: 1.85,
        children: [
          _quickAction('Live map', 'View your location', Icons.map_rounded, () => setState(() => tab = 1)),
          _quickAction('Friends & chat', 'Message your people', Icons.chat_rounded, () => setState(() => tab = 2)),
          _quickAction('Trip history', 'Your saved routes', Icons.history_rounded, () => setState(() => tab = 3)),
          _quickAction('Social Studio', 'Plan together', Icons.hub_rounded, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SocialSuitePage()))),
        ],
      ),
      const SizedBox(height: 20),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Text('Recent journeys', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF17233D))),
        TextButton(onPressed: () => setState(() => tab = 3), child: const Text('See all')),
      ]),
      if (trips.isEmpty)
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
          Container(width: 44, height: 44, decoration: BoxDecoration(color: const Color(0xFFEAF0FF), borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.route_outlined, color: brand)),
          const SizedBox(width: 12),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('No journeys yet', style: TextStyle(fontWeight: FontWeight.w800)),
            SizedBox(height: 3), Text('Your recorded routes will appear here.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
          ])),
        ])))
      else ...trips.take(2).map(_tripTile),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: const Color(0xFFEFF4FF), borderRadius: BorderRadius.circular(18)),
        child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.shield_outlined, color: brand, size: 21), SizedBox(width: 10),
          Expanded(child: Text('Your privacy matters. Location tracking starts only when you choose.',
            style: TextStyle(color: Color(0xFF34466B), fontSize: 12, height: 1.4))),
        ]),
      ),
    ],
  );

  Widget _quickAction(String title, String subtitle, IconData icon, VoidCallback onTap) =>
    Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap, borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFE8EDF5))),
          child: Row(children: [
            Container(width: 40, height: 40, decoration: BoxDecoration(color: const Color(0xFFEAF0FF), borderRadius: BorderRadius.circular(13)),
              child: Icon(icon, color: brand, size: 21)),
            const SizedBox(width: 10),
            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
              const SizedBox(height: 3),
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.blueGrey.shade600, fontSize: 10)),
            ])),
          ]),
        ),
      ),
    );

  Widget _statCard(String label, String value, IconData icon) => Card(child: Padding(padding: const EdgeInsets.all(15),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: brand), const SizedBox(height: 8), Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      Text(label, style: TextStyle(color: Colors.blueGrey.shade700)),
    ])));

  Widget _mapPage() {
    final points = activeTrip?.points ?? [];
    final center = current == null ? const LatLng(28.6139, 77.2090) : LatLng(current!.latitude, current!.longitude);
    final line = points.map((p) => p.coordinate).toList();
    return Column(children: [
      Expanded(child: FlutterMap(mapController: mapController, options: MapOptions(initialCenter: center, initialZoom: 5),
        children: [
          TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.track360.app'),
          if (line.length > 1) PolylineLayer(polylines: [Polyline(points: line, strokeWidth: 5, color: brand)]),
          if (current != null) MarkerLayer(markers: [Marker(point: LatLng(current!.latitude, current!.longitude),
            width: 48, height: 48, child: const Icon(Icons.my_location, color: brand, size: 34))]),
        ])),
      Container(color: Colors.white, padding: const EdgeInsets.fromLTRB(16, 12, 16, 14), child: Column(children: [
        Row(children: [Expanded(child: Text(tracking ? 'Recording route • ${points.length} GPS points' : 'Live map • tracking stopped',
          style: const TextStyle(fontWeight: FontWeight.w700))),
          Text(tracking ? 'LIVE' : 'READY', style: TextStyle(color: tracking ? Colors.green : Colors.blueGrey, fontWeight: FontWeight.bold))]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 4, alignment: WrapAlignment.center, children: [
          OutlinedButton.icon(
            onPressed: () => openGoogleMaps(context,
              current == null ? null : LatLng(current!.latitude, current!.longitude),
              onShare: _shareLocation,
            ),
            icon: const Icon(Icons.map_outlined), label: const Text('Google Maps'),
          ),
          OutlinedButton.icon(onPressed: _shareLocation,
            icon: const Icon(Icons.share_location), label: const Text('Share location')),
        ]),
        const SizedBox(height: 8), SizedBox(width: double.infinity, child: FilledButton.icon(
          onPressed: tracking ? _stop : _start, icon: Icon(tracking ? Icons.stop : Icons.play_arrow),
          label: Text(tracking ? 'Stop and save trip' : 'Start recording route'))),
      ])),
    ]);
  }

  Future<void> _chooseHistoryDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: historyDate ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (selected != null) setState(() => historyDate = selected);
  }


  Future<void> _printHistory(List<Trip> history) async {
    if (history.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('There is no trip history to print.')),
      );
      return;
    }
    final document = pw.Document();
    final generatedAt = DateTime.now();
    String dateText(DateTime value) {
      final d = value.toLocal();
      return '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }
    document.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      header: (context) => pw.Container(
        padding: const pw.EdgeInsets.only(bottom: 10),
        decoration: pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: PdfColors.blue, width: 1.5)),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('TRACK360', style: pw.TextStyle(fontSize: 19, fontWeight: pw.FontWeight.bold, color: PdfColors.blue900)),
            pw.Text('TRIP HISTORY REPORT', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
          ],
        ),
      ),
      footer: (context) => pw.Container(
        alignment: pw.Alignment.centerRight,
        margin: const pw.EdgeInsets.only(top: 10),
        child: pw.Text('Page ${context.pageNumber} of ${context.pagesCount}', style: pw.TextStyle(fontSize: 9, color: PdfColors.grey)),
      ),
      build: (context) => [
        pw.SizedBox(height: 16),
        pw.Text('Journey History', style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 5),
        pw.Text('Generated: ${dateText(generatedAt)}', style: pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
        pw.SizedBox(height: 12),
        pw.Text('Total journeys: ${history.length}', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 10),
        pw.TableHelper.fromTextArray(
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8),
          headerDecoration: pw.BoxDecoration(color: PdfColors.blue900),
          cellStyle: const pw.TextStyle(fontSize: 7.5),
          cellPadding: const pw.EdgeInsets.all(5),
          border: pw.TableBorder.all(color: PdfColors.grey400, width: .5),
          headers: ['#', 'Start time', 'End time', 'Distance', 'Duration', 'GPS points'],
          data: [
            for (var i = 0; i < history.length; i++)
              [
                '${i + 1}',
                dateText(history[i].startedAt),
                history[i].endedAt == null ? 'In progress' : dateText(history[i].endedAt!),
                '${history[i].distanceKm.toStringAsFixed(2)} km',
                _duration(history[i].duration),
                '${history[i].points.length}',
              ],
          ],
        ),
        pw.SizedBox(height: 14),
        pw.Text('Note: This report contains trip summaries saved on this device. GPS route points are available inside the app under Trip History.', style: pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
      ],
    ));
    await Printing.layoutPdf(
      onLayout: (format) async => document.save(),
      name: 'Track360_Trip_History.pdf',
    );
  }

  Widget _historyPage() {
    final visibleTrips = historyDate == null
        ? trips
        : trips.where((trip) =>
            trip.startedAt.year == historyDate!.year &&
            trip.startedAt.month == historyDate!.month &&
            trip.startedAt.day == historyDate!.day).toList();
    return ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Trip History', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: Text(historyDate == null
            ? '${trips.length} saved journeys on this device'
            : 'Trips on ${historyDate!.day.toString().padLeft(2, '0')}-${historyDate!.month.toString().padLeft(2, '0')}-${historyDate!.year}')),
        OutlinedButton.icon(
          onPressed: _chooseHistoryDate,
          icon: const Icon(Icons.calendar_month),
          label: const Text('Date'),
        ),
        if (historyDate != null)
          IconButton(
            tooltip: 'Clear date filter',
            onPressed: () => setState(() => historyDate = null),
            icon: const Icon(Icons.clear),
          ),
      ]),
      const SizedBox(height: 8),
      SizedBox(width: double.infinity, child: FilledButton.icon(
        onPressed: visibleTrips.isEmpty ? null : () => _printHistory(visibleTrips),
        icon: const Icon(Icons.print),
        label: Text(historyDate == null ? 'Print all history / Save PDF' : 'Print filtered history / Save PDF'),
      )),
      const SizedBox(height: 12),
      if (visibleTrips.isEmpty)
        Card(child: ListTile(
          leading: const Icon(Icons.route),
          title: Text(historyDate == null ? 'No journey history' : 'No trips on this date'),
          subtitle: const Text('Recorded trips will appear here.'),
        ))
      else ...visibleTrips.map(_tripTile),
    ]);
  }

  Widget _tripTile(Trip trip) => Card(child: ListTile(
    leading: const CircleAvatar(backgroundColor: Color(0xFFEAF0FF), child: Icon(Icons.route, color: brand)),
    title: Text('${trip.distanceKm.toStringAsFixed(2)} km • ${_duration(trip.duration)}'),
    subtitle: Text('${trip.startedAt.toLocal()}  •  ${trip.points.length} points'),
    trailing: PopupMenuButton<String>(onSelected: (v) {
      if (v == 'delete') _deleteTrip(trip);
      if (v == 'view') _showTrip(trip);
    }, itemBuilder: (_) => const [
      PopupMenuItem(value: 'view', child: Text('View route')),
      PopupMenuItem(value: 'delete', child: Text('Delete trip')),
    ]),
    onTap: () => _showTrip(trip),
  ));

  void _showTrip(Trip trip) {
    Timer? playbackTimer;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        var playbackIndex = 0;
        var playing = false;
        return StatefulBuilder(builder: (ctx, setSheetState) {
          final visiblePoints = trip.points.take(playbackIndex + 1).map((p) => p.coordinate).toList();
          final currentPoint = trip.points.isEmpty ? null : trip.points[playbackIndex];
          return SizedBox(
            height: MediaQuery.sizeOf(ctx).height * .78,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                child: Text('Journey • ${trip.distanceKm.toStringAsFixed(2)} km',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              Expanded(child: FlutterMap(options: MapOptions(
                initialCenter: trip.points.isEmpty ? const LatLng(20.5937, 78.9629) : trip.points.first.coordinate,
                initialZoom: 14,
              ), children: [
                TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.track360.app'),
                if (visiblePoints.length > 1)
                  PolylineLayer(polylines: [Polyline(points: visiblePoints, color: brand, strokeWidth: 5)]),
                if (trip.points.isNotEmpty) MarkerLayer(markers: [
                  Marker(point: trip.points.first.coordinate, width: 30, height: 30,
                    child: const Icon(Icons.flag, color: Colors.green, size: 28)),
                  Marker(point: trip.points.last.coordinate, width: 30, height: 30,
                    child: const Icon(Icons.location_on, color: Colors.red, size: 28)),
                  if (currentPoint != null) Marker(point: currentPoint.coordinate, width: 40, height: 40,
                    child: const Icon(Icons.navigation, color: brand, size: 32)),
                ]),
              ])),
              if (trip.points.isNotEmpty) Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
                child: Column(children: [
                  Text(currentPoint!.time.toLocal().toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
                  Row(children: [
                    IconButton(
                      tooltip: playing ? 'Pause playback' : 'Play route',
                      icon: Icon(playing ? Icons.pause_circle : Icons.play_circle, size: 34, color: brand),
                      onPressed: () {
                        if (playing) {
                          playbackTimer?.cancel();
                          setSheetState(() => playing = false);
                          return;
                        }
                        if (playbackIndex >= trip.points.length - 1) playbackIndex = 0;
                        setSheetState(() => playing = true);
                        playbackTimer = Timer.periodic(const Duration(milliseconds: 650), (timer) {
                          if (playbackIndex >= trip.points.length - 1) {
                            timer.cancel();
                            setSheetState(() => playing = false);
                          } else {
                            setSheetState(() => playbackIndex++);
                          }
                        });
                      },
                    ),
                    Expanded(child: Slider(
                      min: 0,
                      max: (trip.points.length - 1).toDouble().clamp(1, double.infinity).toDouble(),
                      value: playbackIndex.toDouble().clamp(0, (trip.points.length - 1).toDouble()).toDouble(),
                      onChanged: (value) {
                        playbackTimer?.cancel();
                        setSheetState(() {
                          playing = false;
                          playbackIndex = value.round();
                        });
                      },
                    )),
                    Text('${playbackIndex + 1}/${trip.points.length}'),
                  ]),
                  Text('Route playback • drag the slider or press play', style: TextStyle(color: Colors.blueGrey.shade700)),
                ]),
              ),
            ]),
          );
        });
      },
    ).whenComplete(() => playbackTimer?.cancel());
  }

  Widget _morePage() => ListView(
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
    children: [
      const Text('More', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: Color(0xFF17233D))),
      const SizedBox(height: 4),
      Text('Your tools and app preferences.', style: TextStyle(color: Colors.blueGrey.shade600)),
      const SizedBox(height: 20),
      _moreSection('ACCOUNT', [
        _moreTile(Icons.account_circle_rounded, 'My Profile', 'View your username, email and account details',
          () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfilePage()))),
      ]),
      _moreSection('SOCIAL', [
        _moreTile(Icons.hub_rounded, 'Social Studio', 'Spaces, circles, shared boards and capsules',
          () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SocialSuitePage()))),
        _moreTile(Icons.people_alt_rounded, 'Connected features', 'Account, location sharing and alerts',
          () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectedFeaturesPage()))),
      ]),
      _moreSection('APP', [
        Card(child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          leading: Container(width: 42, height: 42, decoration: BoxDecoration(color: const Color(0xFFEAF0FF), borderRadius: BorderRadius.circular(13)),
            child: Icon(updateAvailable ? Icons.system_update_rounded : Icons.system_update_alt_rounded, color: brand)),
          title: Text(updateAvailable ? 'Update available • $latestVersion' : updateCheckCompleted ? 'You are up to date' : 'App updates',
            style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(updateDownloading
            ? 'Downloading update: ${(updateProgress * 100).round()}%'
            : downloadedApkPath.isNotEmpty ? 'Update downloaded. Tap to install.'
            : updateAvailable ? 'A new version is ready.'
            : updateCheckCompleted ? 'You are using the latest version.'
            : 'Check for the latest Track360 version.'),
          trailing: updateDownloading
            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.chevron_right),
          onTap: () {
            if (downloadedApkPath.isNotEmpty) {
              _showInstallUpdateDialog();
            } else if (updateAvailable) {
              _downloadUpdate();
            } else {
              _checkForUpdates(showWhenCurrent: true);
            }
          },
        )),
        _moreTile(Icons.workspace_premium_rounded, 'Premium & ads', 'Subscription and ad options',
          () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Premium options are coming soon.')))),
      ]),
      _moreSection('ABOUT & SETTINGS', [
        _moreTile(Icons.person_rounded, 'About the developer', 'Learn about the person behind Track360',
          () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AboutDeveloperPage()))),
        _moreTile(Icons.privacy_tip_outlined, 'Settings & privacy', 'Tracking and location-sharing information',
          () => showDialog<void>(context: context, builder: (ctx) => AlertDialog(
            title: const Text('Privacy & settings'),
            content: const Text('Location permission is requested when you start tracking. Trip history stays on this device. Shared location is visible only to people you approve.'),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
          ))),
        _moreTile(Icons.gps_fixed_rounded, 'GPS permissions', 'Manage location access on this device',
          () => Geolocator.openAppSettings()),
      ]),
      const SizedBox(height: 14),
      Center(child: Text('TRACK360  •  YOUR JOURNEY, YOUR WAY', style: TextStyle(color: Colors.blueGrey.shade400, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1))),
    ],
  );

  Widget _moreSection(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text(title, style: TextStyle(color: Colors.blueGrey.shade500, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.1))),
      ...children,
    ]),
  );

  Widget _moreTile(IconData icon, String title, String subtitle, VoidCallback onTap) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Container(width: 42, height: 42,
        decoration: BoxDecoration(color: const Color(0xFFEAF0FF), borderRadius: BorderRadius.circular(13)),
        child: Icon(icon, color: brand, size: 21)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
      trailing: const Icon(Icons.chevron_right_rounded, color: Colors.blueGrey),
      onTap: onTap,
    ),
  );
}

class AboutDeveloperPage extends StatelessWidget {
  const AboutDeveloperPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('About the Developer')),
    body: ListView(padding: const EdgeInsets.all(24), children: [
      const SizedBox(height: 12),
      Center(child: Container(width: 112, height: 112, decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF315BE8), Color(0xFF80A0FF)]), borderRadius: BorderRadius.circular(36)), child: const Center(child: Text('SD', style: TextStyle(color: Colors.white, fontSize: 38, fontWeight: FontWeight.w900))))),
      const SizedBox(height: 18),
      const Center(child: Text('Satyam Dwivedi', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800))),
      const Center(child: Text('Founder & Developer of Track360', style: TextStyle(color: Colors.blueGrey))),
      const SizedBox(height: 24),
      const Text('Hello! I’m Satyam Dwivedi, the creator of Track360. I believe technology should make everyday life smarter, safer, and more convenient.', style: TextStyle(fontSize: 16, height: 1.55)),
      const SizedBox(height: 14),
      const Text('Track360 is built to bring live location sharing, real-time friend chat, trip history, route tracking, and personal safety tools together in one simple platform.', style: TextStyle(fontSize: 16, height: 1.55)),
      const SizedBox(height: 14),
      const Text('My goal is to create reliable, user-friendly technology that helps people stay connected, informed, and in control of their journeys.', style: TextStyle(fontSize: 16, height: 1.55)),
      const SizedBox(height: 14),
      const Text('I am continuously working to improve Track360 by introducing new features, strengthening privacy and security, and delivering a better user experience.', style: TextStyle(fontSize: 16, height: 1.55)),
      const SizedBox(height: 20),
      const Card(child: Padding(padding: EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('MY VISION', style: TextStyle(fontWeight: FontWeight.w800, color: brand)),
        SizedBox(height: 6),
        Text('To make every journey smarter, safer, and more connected.', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      ]))),
      const SizedBox(height: 18),
      const Center(child: Text('Built with passion. Driven by innovation.', style: TextStyle(fontWeight: FontWeight.w700))),
      const SizedBox(height: 8),
      const Center(child: Text('Thank you for being a part of the Track360 journey!', textAlign: TextAlign.center)),
    ]),
  );
}