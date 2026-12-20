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
import 'features/google_maps_page.dart';
import 'api/track360_api.dart';

void main() => runApp(const Track360App());

const brand = Color(0xFF155EEF);
const historyKey = 'track360_trip_history_v1';
const activeTripKey = 'track360_active_trip_v1';
const vehiclesKey = 'track360_vehicles_v1';

class VehicleInfo {
  const VehicleInfo({required this.id, required this.name, required this.registration, required this.type});
  final String id;
  final String name;
  final String registration;
  final String type;
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'registration': registration, 'type': type};
  factory VehicleInfo.fromJson(Map<String, dynamic> json) => VehicleInfo(
    id: json['id'] as String, name: json['name'] as String,
    registration: json['registration'] as String? ?? '', type: json['type'] as String? ?? 'Bike',
  );
}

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
  final List<VehicleInfo> vehicles = [];
  final MapController mapController = MapController();
  bool updateChecking = false;
  bool updateAvailable = false;
  bool updateDialogShown = false;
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
    presenceHeartbeat = Timer.periodic(const Duration(seconds: 45), (_) => _sendPresenceHeartbeat());
    WidgetsBinding.instance.addPostFrameCallback((_) => _sendPresenceHeartbeat());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sendPresenceHeartbeat();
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
      final savedVehicles = prefs.getString(vehiclesKey);
      if (savedVehicles != null) {
        final decodedVehicles = jsonDecode(savedVehicles) as List;
        vehicles.addAll(decodedVehicles.map((e) => VehicleInfo.fromJson(Map<String, dynamic>.from(e))));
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

  Widget _dashboard() => ListView(padding: const EdgeInsets.all(18), children: [
    const Text('Your world, connected.', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800)),
    const SizedBox(height: 6), Text('Track your journeys, share your location and chat with friends.', style: TextStyle(color: Colors.blueGrey.shade700)),
    const SizedBox(height: 18),
    Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [const Icon(Icons.radar, color: brand, size: 28), const SizedBox(width: 10),
        Expanded(child: Text(tracking ? 'GPS tracking is active' : 'Ready when you are', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
        Icon(Icons.circle, size: 10, color: tracking ? Colors.green : Colors.grey)],
      ),
      const SizedBox(height: 8), Text(status, style: TextStyle(color: Colors.blueGrey.shade700)),
      const SizedBox(height: 16), SizedBox(width: double.infinity, child: FilledButton.icon(
        onPressed: tracking ? _stop : _start,
        icon: Icon(tracking ? Icons.stop : Icons.play_arrow),
        label: Text(tracking ? 'Stop and save trip' : 'Start live tracking'),
      )),
      const SizedBox(height: 8), OutlinedButton.icon(onPressed: () => setState(() => tab = 1),
        icon: const Icon(Icons.map_outlined), label: const Text('Open live map')),
    ]))),
    const SizedBox(height: 12),
    Row(children: [
      Expanded(child: _statCard('Saved trips', '${trips.length}', Icons.route)),
      const SizedBox(width: 10), Expanded(child: _statCard('GPS status', tracking ? 'Active' : 'Off', Icons.gps_fixed)),
    ]),
    const SizedBox(height: 18), const Text('Recent journeys', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
    const SizedBox(height: 8),
    if (trips.isEmpty) const Card(child: ListTile(leading: Icon(Icons.history), title: Text('No trips saved yet'), subtitle: Text('Start tracking to record your first route.')))
    else ...trips.take(3).map(_tripTile),
    const SizedBox(height: 12),
    Card(child: ListTile(leading: const Icon(Icons.chat_rounded, color: brand), title: const Text('Chat with friends'), subtitle: const Text('Send messages and see when friends are online.'), trailing: const Icon(Icons.chevron_right), onTap: () => setState(() => tab = 2))),
    const Card(child: ListTile(leading: Icon(Icons.privacy_tip_outlined, color: brand),
      title: Text('Privacy first'), subtitle: Text('Tracking starts only when you choose. If connected to an account, GPS updates sync while tracking is active; another person can view them only after you accept sharing.'))),
  ]);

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

  Future<void> _addVehicle() async {
    final nameController = TextEditingController();
    final registrationController = TextEditingController();
    String type = 'Bike';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, dialogSetState) => AlertDialog(
        title: const Text('Add a vehicle'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: nameController, textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Vehicle name', hintText: 'My bike')),
          const SizedBox(height: 10),
          TextField(controller: registrationController, textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Registration number (optional)')),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: type,
            decoration: const InputDecoration(labelText: 'Vehicle type'),
            items: const ['Bike', 'Car', 'Truck', 'Other'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => dialogSetState(() => type = v ?? 'Bike'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Save vehicle')),
        ],
      )),
    );
    final name = nameController.text.trim();
    final registration = registrationController.text.trim().toUpperCase();
    nameController.dispose();
    registrationController.dispose();
    if (accepted == true && name.isNotEmpty) {
      final vehicle = VehicleInfo(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: name, registration: registration, type: type,
      );
      setState(() => vehicles.insert(0, vehicle));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(vehiclesKey, jsonEncode(vehicles.map((v) => v.toJson()).toList()));
    }
  }

  Future<void> _deleteVehicle(VehicleInfo vehicle) async {
    setState(() => vehicles.removeWhere((v) => v.id == vehicle.id));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(vehiclesKey, jsonEncode(vehicles.map((v) => v.toJson()).toList()));
  }

  Widget _vehiclesPage() => ListView(padding: const EdgeInsets.all(18), children: [
    Row(children: [
      const Expanded(child: Text('My Vehicles', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800))),
      FilledButton.icon(onPressed: _addVehicle, icon: const Icon(Icons.add), label: const Text('Add')),
    ]),
    const SizedBox(height: 10),
    if (vehicles.isEmpty)
      const Card(child: ListTile(leading: Icon(Icons.directions_car, color: brand),
        title: Text('No vehicles added'), subtitle: Text('Add your bike, car or other vehicle to organise tracking.')))
    else ...vehicles.map((vehicle) => Card(child: ListTile(
      leading: CircleAvatar(child: Icon(vehicle.type == 'Bike' ? Icons.two_wheeler : Icons.directions_car)),
      title: Text(vehicle.name),
      subtitle: Text(vehicle.registration.isEmpty ? vehicle.type : '${vehicle.type} • ${vehicle.registration}'),
      trailing: PopupMenuButton<String>(
        onSelected: (value) { if (value == 'delete') _deleteVehicle(vehicle); },
        itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('Delete vehicle'))],
      ),
    ))),
    const SizedBox(height: 10),
    const Card(child: ListTile(leading: Icon(Icons.sim_card), title: Text('Independent vehicle tracking'),
      subtitle: Text('A compatible GPS tracker with active SIM/data is needed to see a vehicle when your phone is not with it. Device pairing will be connected in the next integration stage.'))),
  ]);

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

  Widget _morePage() => ListView(padding: const EdgeInsets.all(18), children: [
    const Text('More', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
    Card(child: ListTile(
      leading: Icon(updateAvailable ? Icons.system_update : Icons.system_update_alt, color: brand),
      title: Text(updateAvailable ? 'Update available • $latestVersion' : 'App updates'),
      subtitle: Text(updateDownloading
        ? 'Downloading update: ${(updateProgress * 100).round()}%'
        : downloadedApkPath.isNotEmpty
          ? 'Update downloaded. Tap to install.'
          : updateAvailable
            ? 'Update found. Download will start automatically.'
            : 'Updates are checked automatically when the app starts.'),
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
    Card(child: ListTile(
      leading: const Icon(Icons.cloud_sync, color: brand),
      title: const Text('Connect Track360 account'),
      subtitle: const Text('Sign in, share location with accepted invitations, configure geofences and speed alerts.'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => const ConnectedFeaturesPage(),
      )),
    )),
    const Card(child: ListTile(leading: Icon(Icons.workspace_premium), title: Text('Premium & Ads'),
      subtitle: Text('Plan and monetization options are being prepared. Billing and ad delivery are not active until provider accounts are configured.'))),
    Card(child: ListTile(
      leading: const CircleAvatar(child: Text('SD', style: TextStyle(fontWeight: FontWeight.w800, color: brand))),
      title: const Text('About the Developer'),
      subtitle: const Text('Meet the founder and learn about the vision behind Track360.'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => const AboutDeveloperPage(),
      )),
    )),
    const Card(child: ListTile(leading: Icon(Icons.settings), title: Text('Settings & privacy'),
      subtitle: Text('Location permission is requested when you start tracking. Trip history is stored locally; signed-in GPS updates are synced while tracking is active. You can revoke sharing invitations.'))),
    Card(child: ListTile(leading: const Icon(Icons.gps_fixed), title: const Text('GPS permission settings'),
      onTap: () => Geolocator.openAppSettings())),
  ]);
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