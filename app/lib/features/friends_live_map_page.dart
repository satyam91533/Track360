import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../api/track360_api.dart';
import 'google_maps_page.dart';

class FriendsLiveMapPage extends StatefulWidget {
  const FriendsLiveMapPage({super.key, required this.shares, required this.currentUserId});
  final List<dynamic> shares;
  final int currentUserId;

  @override
  State<FriendsLiveMapPage> createState() => _FriendsLiveMapPageState();
}

class _FriendsLiveMapPageState extends State<FriendsLiveMapPage> {
  final api = Track360Api.instance;
  final MapController mapController = MapController();
  final Map<int, Map<String, dynamic>> locations = {};
  final Map<int, String> errors = {};
  Timer? timer;
  bool loading = true;
  bool fetching = false;
  String status = 'Loading friends’ locations…';

  List<Map<String, dynamic>> get friends => widget.shares
      .whereType<Map>()
      .where((s) => s['viewer']?.toString() == widget.currentUserId.toString() &&
          s['accepted_at'] != null && s['revoked_at'] == null)
      .map((s) => Map<String, dynamic>.from(s))
      .toList();

  @override
  void initState() {
    super.initState();
    _refreshLocations();
    timer = Timer.periodic(const Duration(seconds: 5), (_) => _refreshLocations());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _refreshLocations() async {
    if (fetching) return;
    fetching = true;
    final activeFriends = friends;
    for (final friend in activeFriends) {
      final id = int.tryParse(friend['id'].toString());
      if (id == null) continue;
      try {
        final result = await api.getSharedLocation(id);
        if (!mounted) return;
        locations[id] = result;
        errors.remove(id);
      } catch (e) {
        if (!mounted) return;
        locations.remove(id);
        errors[id] = e.toString().replaceFirst('Exception: ', '');
      }
    }
    if (mounted) {
      setState(() {
        loading = false;
        status = 'Auto-refresh every 5 seconds • ${locations.length} friend(s) online';
      });
      if (locations.isNotEmpty) {
        final first = locations.values.first;
        mapController.move(
          LatLng((first['latitude'] as num).toDouble(),
              (first['longitude'] as num).toDouble()),
          13,
        );
      }
    }
    fetching = false;
  }

  String _friendName(Map<String, dynamic> share) =>
      (share['owner_username'] ?? 'Track360 friend').toString();

  @override
  Widget build(BuildContext context) {
    final points = <Marker>[];
    for (final share in friends) {
      final id = int.tryParse(share['id'].toString());
      final location = id == null ? null : locations[id];
      if (location == null) continue;
      points.add(Marker(
        point: LatLng((location['latitude'] as num).toDouble(),
            (location['longitude'] as num).toDouble()),
        width: 56,
        height: 58,
        child: Column(children: [
          const Icon(Icons.location_on, color: Colors.red, size: 36),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(5)),
            child: Text(_friendName(share), maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold)),
          ),
        ]),
      ));
    }
    final center = locations.isEmpty
        ? const LatLng(20.5937, 78.9629)
        : LatLng((locations.values.first['latitude'] as num).toDouble(),
            (locations.values.first['longitude'] as num).toDouble());

    return Scaffold(
      appBar: AppBar(
        title: const Text('Friends Live Location'),
        actions: [IconButton(onPressed: _refreshLocations,
            icon: const Icon(Icons.refresh), tooltip: 'Refresh now')],
      ),
      body: Column(children: [
        Expanded(child: FlutterMap(
          mapController: mapController,
          options: MapOptions(initialCenter: center, initialZoom: locations.isEmpty ? 5 : 13),
          children: [
            TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.track360.app'),
            if (points.isNotEmpty) MarkerLayer(markers: points),
          ],
        )),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Text(status, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        SizedBox(
          height: 190,
          child: friends.isEmpty
              ? const Center(child: Text('No accepted friends yet. Invite a friend and ask them to accept.'))
              : ListView(
                  children: friends.map((share) {
                    final id = int.tryParse(share['id'].toString());
                    final location = id == null ? null : locations[id];
                    final error = id == null ? 'Invalid invitation' : errors[id];
                    final updated = location?['recorded_at']?.toString();
                    return ListTile(
                      leading: CircleAvatar(child: Icon(location == null ? Icons.person_outline : Icons.person_pin_circle)),
                      title: Text(_friendName(share)),
                      subtitle: Text(location != null
                          ? 'Live • Updated: ${updated ?? 'just now'}'
                          : (error ?? (loading ? 'Getting location…' : 'Location unavailable'))),
                      trailing: location == null ? const Icon(Icons.cloud_off) : IconButton(
                        icon: const Icon(Icons.map_outlined),
                        tooltip: 'Open location in Google Maps',
                        onPressed: () => openGoogleMaps(context, LatLng(
                          (location['latitude'] as num).toDouble(),
                          (location['longitude'] as num).toDouble(),
                        )),
                      ),
                      onTap: location == null ? null : () {
                        mapController.move(
                          LatLng((location['latitude'] as num).toDouble(),
                              (location['longitude'] as num).toDouble()),
                          16,
                        );
                      },
                    );
                  }).toList(),
                ),
        ),
        if (loading) const LinearProgressIndicator(),
      ]),
    );
  }
}
