import 'dart:async';
import 'package:flutter/material.dart';
import '../api/track360_api.dart';
import 'connected_features_page.dart';
import 'call_coordinator.dart';

const _chatBlue = Color(0xFF315BE8);

class ChatPage extends StatefulWidget {
  const ChatPage({super.key});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final api = Track360Api.instance;
  Timer? refreshTimer;
  List<dynamic> contacts = [];
  bool loading = true;
  String error = '';

  @override
  void initState() {
    super.initState();
    _refresh();
    refreshTimer = Timer.periodic(const Duration(seconds: 8), (_) => _refresh());
  }

  @override
  void dispose() {
    refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!api.isConfigured || !await api.isSignedIn) {
      if (mounted) setState(() { loading = false; error = 'Sign in to chat with your Track360 friends.'; });
      return;
    }
    try {
      final result = await api.getChatContacts();
      if (mounted) setState(() { contacts = result; loading = false; error = ''; });
    } catch (e) {
      if (mounted) setState(() { loading = false; error = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  String _lastSeen(dynamic value) {
    if (value == null) return 'Last seen unavailable';
    final date = DateTime.tryParse(value.toString())?.toLocal();
    if (date == null) return 'Last seen unavailable';
    final difference = DateTime.now().difference(date);
    if (difference.inMinutes < 1) return 'Last seen just now';
    if (difference.inHours < 1) return 'Last seen ${difference.inMinutes}m ago';
    if (difference.inDays < 1) return 'Last seen ${difference.inHours}h ago';
    return 'Last seen ${date.day}/${date.month}/${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error.isNotEmpty && contacts.isEmpty) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 82, height: 82, decoration: BoxDecoration(
            color: const Color(0xFFEAF0FF), borderRadius: BorderRadius.circular(26)),
            child: const Icon(Icons.forum_rounded, size: 42, color: _chatBlue)),
          const SizedBox(height: 16),
          const Text('Stay connected', style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(error, textAlign: TextAlign.center, style: TextStyle(color: Colors.blueGrey.shade700)),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConnectedFeaturesPage())).then((_) => _refresh()),
            icon: const Icon(Icons.login_rounded), label: const Text('Connect account'),
          ),
        ]),
      ));
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF315BE8), Color(0xFF6B8BFF)]),
            borderRadius: BorderRadius.circular(22),
          ),
          child: const Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Your people, one tap away', style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
              SizedBox(height: 5),
              Text('Chat and stay in touch while you travel.', style: TextStyle(color: Colors.white70)),
            ])),
            Icon(Icons.chat_bubble_rounded, color: Colors.white, size: 42),
          ]),
        ),
        const SizedBox(height: 20),
        Row(children: [
          const Expanded(child: Text('Friends', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800))),
          Text('${contacts.length} connected', style: TextStyle(color: Colors.blueGrey.shade600)),
        ]),
        const SizedBox(height: 10),
        if (contacts.isEmpty)
          const Card(child: Padding(padding: EdgeInsets.all(22), child: Column(children: [
            Icon(Icons.people_outline, size: 38, color: _chatBlue),
            SizedBox(height: 8),
            Text('No friends yet', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            SizedBox(height: 4),
            Text('Accept a location-sharing invitation to connect with a friend and start chatting.', textAlign: TextAlign.center),
          ])))
        else ...contacts.map((raw) {
          final person = Map<String, dynamic>.from(raw as Map);
          final online = person['online'] == true;
          final unread = (person['unread'] as num?)?.toInt() ?? 0;
          final typing = person['typing'] == true;
          final preview = typing ? 'typing…' : (person['last_message']?.toString().isNotEmpty == true
              ? person['last_message'].toString() : online ? 'Online now' : _lastSeen(person['last_seen']));
          return Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 9),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17), side: const BorderSide(color: Color(0xFFE8ECF5))),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              leading: Stack(children: [
                CircleAvatar(radius: 25, backgroundColor: const Color(0xFFEAF0FF),
                  child: Text(person['username'].toString().substring(0, 1).toUpperCase(),
                    style: const TextStyle(color: _chatBlue, fontWeight: FontWeight.w800, fontSize: 19))),
                Positioned(right: 0, bottom: 0, child: Container(width: 12, height: 12,
                  decoration: BoxDecoration(color: online ? Colors.green : Colors.grey, shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2)))),
              ]),
              title: Text(person['username'].toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: typing ? _chatBlue : Colors.blueGrey.shade600, fontStyle: typing ? FontStyle.italic : FontStyle.normal)),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                if (unread > 0)
                  CircleAvatar(radius: 12, backgroundColor: _chatBlue, child: Text('$unread', style: const TextStyle(color: Colors.white, fontSize: 11))),
                IconButton(
                  tooltip: 'Voice call',
                  icon: const Icon(Icons.call_rounded, color: Colors.green),
                  onPressed: () => CallCoordinator.instance.startCall(
                    (person['id'] as num).toInt(), person['username'].toString()),
                ),
                IconButton(
                  tooltip: 'Video call',
                  icon: const Icon(Icons.videocam_rounded, color: _chatBlue),
                  onPressed: () => CallCoordinator.instance.startCall(
                    (person['id'] as num).toInt(), person['username'].toString(), video: true),
                ),
                const Icon(Icons.chevron_right_rounded),
              ]),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ChatConversationPage(peerId: (person['id'] as num).toInt(), username: person['username'].toString()),
              )).then((_) => _refresh()),
            ),
          );
        }),
        if (error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error, style: const TextStyle(color: Colors.red))),
      ]),
    );
  }
}

class ChatConversationPage extends StatefulWidget {
  const ChatConversationPage({super.key, required this.peerId, required this.username});
  final int peerId;
  final String username;
  @override
  State<ChatConversationPage> createState() => _ChatConversationPageState();
}

class _ChatConversationPageState extends State<ChatConversationPage> {
  final api = Track360Api.instance;
  final input = TextEditingController();
  final scroll = ScrollController();
  Timer? pollTimer;
  List<dynamic> messages = [];
  int? myId;
  bool loading = true;
  bool sending = false;
  bool peerTyping = false;
  String error = '';

  @override
  void initState() {
    super.initState();
    _initialize();
    pollTimer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
    input.addListener(_typingChanged);
  }

  Future<void> _initialize() async {
    myId = await api.currentUserId;
    await _refresh();
  }

  void _typingChanged() {
    api.updateChatPresence(typingTo: input.text.trim().isEmpty ? null : widget.peerId).catchError((_) {});
  }

  @override
  void dispose() {
    pollTimer?.cancel();
    input.removeListener(_typingChanged);
    input.dispose();
    scroll.dispose();
    api.updateChatPresence().catchError((_) {});
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      await api.updateChatPresence(typingTo: input.text.trim().isEmpty ? null : widget.peerId);
      final data = await api.getChatMessages(widget.peerId);
      final friends = await api.getChatContacts();
      final friend = friends.cast<Map>().where((person) => (person['id'] as num).toInt() == widget.peerId).firstOrNull;
      if (!mounted) return;
      setState(() {
        messages = data;
        peerTyping = friend?['typing'] == true;
        loading = false;
        error = '';
      });
      if (scroll.hasClients) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
        });
      }
    } catch (e) {
      if (mounted) setState(() { loading = false; error = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  Future<void> _send() async {
    final body = input.text.trim();
    if (body.isEmpty || sending) return;
    setState(() => sending = true);
    input.clear();
    try {
      await api.sendChatMessage(widget.peerId, body);
      await _refresh();
    } catch (e) {
      input.text = body;
      if (mounted) setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  String _time(dynamic raw) {
    final date = DateTime.tryParse(raw.toString())?.toLocal();
    if (date == null) return '';
    return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF4F6FB),
    appBar: AppBar(
      title: Row(children: [
        CircleAvatar(backgroundColor: const Color(0xFFEAF0FF), child: Text(widget.username.substring(0, 1).toUpperCase(), style: const TextStyle(color: _chatBlue))),
        const SizedBox(width: 10),
        Expanded(child: Text(widget.username, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
      ]),
      actions: [
        IconButton(tooltip: 'Voice call', icon: const Icon(Icons.call),
          onPressed: () => CallCoordinator.instance.startCall(widget.peerId, widget.username)),
        IconButton(tooltip: 'Video call', icon: const Icon(Icons.videocam),
          onPressed: () => CallCoordinator.instance.startCall(widget.peerId, widget.username, video: true)),
      ],
    ),
    body: Column(children: [
      Expanded(child: loading
        ? const Center(child: CircularProgressIndicator())
        : ListView.builder(
            controller: scroll,
            padding: const EdgeInsets.all(14),
            itemCount: messages.length + (peerTyping ? 1 : 0),
            itemBuilder: (context, index) {
              if (peerTyping && index == messages.length) {
                return const Align(alignment: Alignment.centerLeft, child: Padding(
                  padding: EdgeInsets.all(8), child: Text('Typing…', style: TextStyle(color: _chatBlue, fontStyle: FontStyle.italic))));
              }
              final msg = Map<String, dynamic>.from(messages[index] as Map);
              final mine = (msg['sender_id'] as num).toInt() == myId;
              final status = msg['status']?.toString() ?? 'sent';
              return Align(
                alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.fromLTRB(13, 9, 11, 7),
                  decoration: BoxDecoration(
                    color: mine ? const Color(0xFF315BE8) : Colors.white,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(17), topRight: const Radius.circular(17),
                      bottomLeft: Radius.circular(mine ? 17 : 4), bottomRight: Radius.circular(mine ? 4 : 17)),
                    boxShadow: const [BoxShadow(color: Color(0x0A15234A), blurRadius: 5, offset: Offset(0, 2))],
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Align(alignment: Alignment.centerLeft, child: Text(msg['body'].toString(),
                      style: TextStyle(color: mine ? Colors.white : const Color(0xFF172033), fontSize: 15))),
                    const SizedBox(height: 4),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(_time(msg['created_at']), style: TextStyle(color: mine ? Colors.white70 : Colors.blueGrey, fontSize: 10)),
                      if (mine) ...[
                        const SizedBox(width: 4),
                        Icon(status == 'seen' ? Icons.done_all : status == 'delivered' ? Icons.done_all : Icons.check,
                          size: 14, color: status == 'seen' ? const Color(0xFF9EE7FF) : Colors.white70),
                        if (status == 'seen') const Padding(padding: EdgeInsets.only(left: 3), child: Text('Seen', style: TextStyle(color: Colors.white70, fontSize: 9))),
                      ],
                    ]),
                  ]),
                ),
              );
            },
          )),
      if (error.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(error, style: const TextStyle(color: Colors.red, fontSize: 12))),
      SafeArea(top: false, child: Container(
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
        color: Colors.white,
        child: Row(children: [
          Expanded(child: TextField(
            controller: input, minLines: 1, maxLines: 4,
            decoration: InputDecoration(
              hintText: 'Write a message…', filled: true, fillColor: const Color(0xFFF2F4FA),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
            ),
            onSubmitted: (_) => _send(),
          )),
          const SizedBox(width: 8),
          IconButton.filled(
            onPressed: sending ? null : _send,
            style: IconButton.styleFrom(backgroundColor: _chatBlue, foregroundColor: Colors.white),
            icon: sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send_rounded),
          ),
        ]),
      )),
    ]),
  );
}
