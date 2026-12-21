import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../api/track360_api.dart';
import 'connected_features_page.dart';

const _socialBlue = Color(0xFF315BE8);

class SocialSuitePage extends StatefulWidget {
  const SocialSuitePage({super.key});
  @override
  State<SocialSuitePage> createState() => _SocialSuitePageState();
}

class _SocialSuitePageState extends State<SocialSuitePage> {
  final api = Track360Api.instance;
  bool loading = true;
  String error = '';
  List<dynamic> spaces = [], circles = [], boards = [], capsules = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (!await api.isSignedIn) {
      if (mounted) setState(() { loading = false; error = 'Sign in with your phone number to use Social Studio.'; });
      return;
    }
    try {
      final results = await Future.wait([
        api.getLiveSpaces(), api.getLiveCircles(), api.getTogetherBoards(), api.getTimeCapsules(),
      ]);
      if (mounted) setState(() {
        spaces = results[0]; circles = results[1]; boards = results[2]; capsules = results[3];
        loading = false; error = '';
      });
    } catch (e) {
      if (mounted) setState(() { loading = false; error = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  Future<String?> _ask(String title, String hint) async {
    final controller = TextEditingController();
    final value = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(controller: controller, autofocus: true, decoration: InputDecoration(hintText: hint)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Continue')),
      ],
    ));
    controller.dispose();
    return value;
  }

  Future<void> _createSpace() async {
    final name = await _ask('Create Live Space', 'e.g. Weekend Hangout');
    if (name == null || name.isEmpty) return;
    try { await api.createLiveSpace(name); await _load(); } catch (e) { _showError(e); }
  }
  Future<void> _joinSpace() async {
    final code = await _ask('Join Live Space', 'Paste invitation code');
    if (code == null || code.isEmpty) return;
    try { await api.joinLiveSpace(code); await _load(); } catch (e) { _showError(e); }
  }
  Future<void> _createCircle() async {
    final name = await _ask('Create Live Circle', 'e.g. Friends trip');
    if (name == null || name.isEmpty) return;
    try { await api.createLiveCircle(name); await _load(); } catch (e) { _showError(e); }
  }
  Future<void> _joinCircle() async {
    final code = await _ask('Join Live Circle', 'Paste invitation code');
    if (code == null || code.isEmpty) return;
    try { await api.joinLiveCircle(code); await _load(); } catch (e) { _showError(e); }
  }
  Future<void> _createBoard() async {
    final title = await _ask('Create Together Board', 'e.g. Trip plan');
    if (title == null || title.isEmpty) return;
    try { await api.createTogetherBoard(title); await _load(); } catch (e) { _showError(e); }
  }
  Future<void> _joinBoard() async {
    final code = await _ask('Join Together Board', 'Paste invitation code');
    if (code == null || code.isEmpty) return;
    try { await api.joinTogetherBoard(code); await _load(); } catch (e) { _showError(e); }
  }
  Future<void> _createCapsule() async {
    final title = await _ask('New Time Capsule', 'Give this memory a title');
    if (title == null || title.isEmpty) return;
    final message = await _ask('Write your message', 'A note for the future');
    if (message == null || message.isEmpty) return;
    final attachment = await _ask('Media link (optional)', 'Paste an HTTPS photo or video link') ?? '';
    final recipients = await _ask('Recipients (optional)', 'Phone usernames separated by commas') ?? '';
    final date = await showDatePicker(
      context: context, firstDate: DateTime.now().add(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
      initialDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (date == null) return;
    final unlock = DateTime(date.year, date.month, date.day, 9);
    try {
      await api.createTimeCapsule(
        title: title, message: message, unlockAt: unlock,
        recipientUsernames: recipients.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList(),
      );
      await _load();
    } catch (e) { _showError(e); }
  }

  void _showError(Object e) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error.isNotEmpty && spaces.isEmpty && circles.isEmpty && boards.isEmpty && capsules.isEmpty) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.hub_outlined, size: 54, color: _socialBlue),
          const SizedBox(height: 12), const Text('Track360 Social Studio', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8), Text(error, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ConnectedFeaturesPage())).then((_) => _load()),
            icon: const Icon(Icons.phone_android), label: const Text('Connect with phone OTP')),
        ]),
      ));
    }
    return RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(16), children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF142B62), Color(0xFF315BE8)]),
          borderRadius: BorderRadius.circular(22),
        ),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.hub_rounded, color: Colors.white, size: 34),
          SizedBox(height: 10),
          Text('Beyond messaging.', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
          SizedBox(height: 5),
          Text('Create shared spaces, move together, build ideas and unlock memories in the future.', style: TextStyle(color: Colors.white70)),
        ]),
      ),
      const SizedBox(height: 18),
      _featureHeader('Live Space', 'A temporary room for shared conversations and activities', Icons.forum_rounded),
      Row(children: [
        Expanded(child: FilledButton.icon(onPressed: _createSpace, icon: const Icon(Icons.add), label: const Text('Create'))),
        const SizedBox(width: 8), Expanded(child: OutlinedButton.icon(onPressed: _joinSpace, icon: const Icon(Icons.login), label: const Text('Join'))),
      ]),
      ...spaces.map((raw) {
        final x = Map<String, dynamic>.from(raw as Map);
        return Card(child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.forum_outlined)),
          title: Text(x['name'].toString()),
          subtitle: Text('${x['member_count']} members • Invite code: ${x['invite_code']}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SpaceRoomPage(id: (x['id'] as num).toInt(), name: x['name'].toString()))).then((_) => _load()),
        ));
      }),
      const SizedBox(height: 12),
      _featureHeader('Live Circle', 'Share your live position with a temporary trusted group', Icons.radar_rounded),
      Row(children: [
        Expanded(child: FilledButton.icon(onPressed: _createCircle, icon: const Icon(Icons.add), label: const Text('Create'))),
        const SizedBox(width: 8), Expanded(child: OutlinedButton.icon(onPressed: _joinCircle, icon: const Icon(Icons.login), label: const Text('Join'))),
      ]),
      ...circles.map((raw) {
        final x = Map<String, dynamic>.from(raw as Map);
        return Card(child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.location_on_outlined)),
          title: Text(x['name'].toString()),
          subtitle: Text('${x['member_count']} members • Invite code: ${x['invite_code']}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CircleRoomPage(id: (x['id'] as num).toInt(), name: x['name'].toString()))),
        ));
      }),
      const SizedBox(height: 12),
      _featureHeader('Together Board', 'Collaborate on notes, tasks and ideas', Icons.dashboard_customize_rounded),
      Row(children: [
        Expanded(child: FilledButton.icon(onPressed: _createBoard, icon: const Icon(Icons.add), label: const Text('Create'))),
        const SizedBox(width: 8), Expanded(child: OutlinedButton.icon(onPressed: _joinBoard, icon: const Icon(Icons.login), label: const Text('Join'))),
      ]),
      ...boards.map((raw) {
        final x = Map<String, dynamic>.from(raw as Map);
        return Card(child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.dashboard_outlined)),
          title: Text(x['title'].toString()),
          subtitle: Text('${x['member_count']} collaborators • Invite code: ${x['invite_code']}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BoardRoomPage(id: (x['id'] as num).toInt(), title: x['title'].toString()))),
        ));
      }),
      const SizedBox(height: 12),
      _featureHeader('Time Capsule', 'Lock a memory until a future date', Icons.hourglass_bottom_rounded),
      FilledButton.icon(onPressed: _createCapsule, icon: const Icon(Icons.lock_clock), label: const Text('Create Time Capsule')),
      ...capsules.map((raw) {
        final x = Map<String, dynamic>.from(raw as Map);
        final unlocked = x['is_unlocked'] == true;
        return Card(child: ListTile(
          leading: Icon(unlocked ? Icons.lock_open_rounded : Icons.lock_rounded, color: unlocked ? Colors.green : _socialBlue),
          title: Text(x['title'].toString()),
          subtitle: Text(unlocked ? 'Ready to open' : 'Unlocks: ${x['unlock_at']}'),
          trailing: unlocked ? const Icon(Icons.chevron_right) : null,
          onTap: unlocked ? () async {
            try {
              final item = await api.openTimeCapsule((x['id'] as num).toInt());
              if (!context.mounted) return;
              showDialog<void>(context: context, builder: (ctx) => AlertDialog(
                title: Text(item['title'].toString()),
                content: SingleChildScrollView(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(item['message'].toString()),
                    if ((item['attachment_url'] ?? '').toString().isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text('Attached media link', style: TextStyle(fontWeight: FontWeight.bold)),
                      SelectableText(item['attachment_url'].toString()),
                    ],
                  ],
                )),
                actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
              ));
            } catch (e) { _showError(e); }
          } : null,
        ));
      }),
      const SizedBox(height: 20),
    ]));
  }

  Widget _featureHeader(String title, String subtitle, IconData icon) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(children: [
      Icon(icon, color: _socialBlue, size: 25), const SizedBox(width: 9),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        Text(subtitle, style: const TextStyle(fontSize: 12, color: Colors.blueGrey)),
      ])),
    ]),
  );
}

class SpaceRoomPage extends StatefulWidget {
  const SpaceRoomPage({super.key, required this.id, required this.name});
  final int id; final String name;
  @override
  State<SpaceRoomPage> createState() => _SpaceRoomPageState();
}
class _SpaceRoomPageState extends State<SpaceRoomPage> {
  final api = Track360Api.instance;
  final input = TextEditingController();
  List<dynamic> posts = []; bool busy = false; Timer? refreshTimer;
  @override
  void initState() { super.initState(); _load(); refreshTimer = Timer.periodic(const Duration(seconds: 4), (_) => _load()); }
  @override
  void dispose() { refreshTimer?.cancel(); input.dispose(); super.dispose(); }
  Future<void> _load() async { try { final x = await api.getLiveSpacePosts(widget.id); if (mounted) setState(() => posts = x); } catch (_) {} }
  Future<void> _send() async { final body = input.text.trim(); if (body.isEmpty || busy) return; setState(() => busy = true); try { await api.addLiveSpacePost(widget.id, body); input.clear(); await _load(); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); } finally { if (mounted) setState(() => busy = false); } }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.name), actions: [IconButton(onPressed: () => showDialog<void>(context: context, builder: (ctx) => AlertDialog(title: const Text('Invite code'), content: const SelectableText('Share the invite code shown in Social Studio.'), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))])), icon: const Icon(Icons.info_outline))]),
    body: Column(children: [
      Expanded(child: RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(14), children: posts.map((raw) {
        final x = Map<String, dynamic>.from(raw as Map);
        return Card(child: ListTile(title: Text(x['body'].toString()), subtitle: Text('${x['author']} • ${x['created_at']}')));
      }).toList()))),
      SafeArea(top: false, child: Padding(padding: const EdgeInsets.all(10), child: Row(children: [
        Expanded(child: TextField(controller: input, decoration: const InputDecoration(hintText: 'Share something in this space', border: OutlineInputBorder()))),
        IconButton.filled(onPressed: busy ? null : _send, icon: const Icon(Icons.send)),
      ]))),
    ]),
  );
}

class CircleRoomPage extends StatefulWidget {
  const CircleRoomPage({super.key, required this.id, required this.name});
  final int id; final String name;
  @override
  State<CircleRoomPage> createState() => _CircleRoomPageState();
}
class _CircleRoomPageState extends State<CircleRoomPage> {
  final api = Track360Api.instance;
  List<dynamic> locations = []; bool busy = false; bool sharing = false; String status = ''; Timer? refreshTimer; StreamSubscription<Position>? locationSub;
  Future<void> _load() async { try { final x = await api.getCircleLocations(widget.id); if (mounted) setState(() { locations = x; status = ''; }); } catch (e) { if (mounted) setState(() => status = e.toString()); } }
  Future<void> _share() async {
    if (sharing) {
      await locationSub?.cancel();
      locationSub = null;
      if (mounted) setState(() { sharing = false; status = 'Live location sharing stopped.'; });
      return;
    }
    setState(() => busy = true);
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        throw Exception('Location permission is required.');
      }
      if (!await Geolocator.isLocationServiceEnabled()) throw Exception('Turn on device location services first.');
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
      await api.updateCircleLocation(widget.id, p.latitude, p.longitude, accuracy: p.accuracy);
      locationSub = Geolocator.getPositionStream(locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high, distanceFilter: 10,
      )).listen((position) {
        api.updateCircleLocation(widget.id, position.latitude, position.longitude, accuracy: position.accuracy)
            .catchError((_) {});
      });
      if (mounted) setState(() {
        sharing = true;
        status = 'Sharing while this screen is open. Tap Stop to end sharing.';
      });
      await _load();
    } catch (e) {
      if (mounted) setState(() => status = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  @override
  void initState() { super.initState(); _load(); refreshTimer = Timer.periodic(const Duration(seconds: 8), (_) => _load()); }
  @override
  void dispose() { refreshTimer?.cancel(); locationSub?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.name), actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))]),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      FilledButton.icon(onPressed: busy ? null : _share, icon: Icon(sharing ? Icons.stop_circle_outlined : Icons.my_location), label: Text(sharing ? 'Stop live sharing' : 'Start live sharing')),
      const SizedBox(height: 8),
      const Text('Live sharing runs while this screen stays open. Close the screen or tap Stop to end it; background sharing is not enabled.'),
      if (status.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(status)),
      const SizedBox(height: 12),
      ...locations.map((raw) { final x = Map<String, dynamic>.from(raw as Map); return Card(child: ListTile(
        leading: const Icon(Icons.location_on, color: Colors.green),
        title: Text(x['user'].toString()),
        subtitle: Text('${x['latitude']}, ${x['longitude']}\nUpdated: ${x['recorded_at']}'),
        isThreeLine: true,
      )); }),
    ]),
  );
}

class BoardRoomPage extends StatefulWidget {
  const BoardRoomPage({super.key, required this.id, required this.title});
  final int id; final String title;
  @override
  State<BoardRoomPage> createState() => _BoardRoomPageState();
}
class _BoardRoomPageState extends State<BoardRoomPage> {
  final api = Track360Api.instance;
  List<dynamic> items = []; bool busy = false; Timer? refreshTimer;
  Future<void> _load() async { try { final x = await api.getBoardItems(widget.id); if (mounted) setState(() => items = x); } catch (_) {} }
  Future<void> _add(String kind) async {
    final controller = TextEditingController();
    final text = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: Text(kind == 'task' ? 'New shared task' : 'New board note'),
      content: TextField(controller: controller, autofocus: true, maxLines: 4, decoration: const InputDecoration(hintText: 'Write your idea…')),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Add'))],
    ));
    controller.dispose();
    if (text == null || text.isEmpty) return;
    try { await api.addBoardItem(widget.id, kind, {'text': text}); await _load(); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); }
  }
  @override
  void initState() { super.initState(); _load(); refreshTimer = Timer.periodic(const Duration(seconds: 5), (_) => _load()); }
  @override
  void dispose() { refreshTimer?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title), actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))]),
    floatingActionButton: PopupMenuButton<String>(
      onSelected: _add,
      itemBuilder: (_) => const [PopupMenuItem(value: 'note', child: Text('Add note')), PopupMenuItem(value: 'task', child: Text('Add task'))],
      child: FloatingActionButton(onPressed: null, child: const Icon(Icons.add)),
    ),
    body: RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(14), children: items.map((raw) {
      final x = Map<String, dynamic>.from(raw as Map);
      final text = (x['content'] as Map?)?['text']?.toString() ?? 'Board item';
      final task = x['kind'] == 'task';
      return Card(child: CheckboxListTile(
        value: x['completed'] == true, onChanged: task ? (v) async { await api.updateBoardItem(widget.id, (x['id'] as num).toInt(), completed: v ?? false); await _load(); } : null,
        title: Text(text), subtitle: Text('${x['kind']} • ${x['author']}'),
        controlAffinity: ListTileControlAffinity.leading,
      ));
    }).toList())),
  );
}
