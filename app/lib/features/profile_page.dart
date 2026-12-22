import 'package:flutter/material.dart';
import '../api/track360_api.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final api = Track360Api.instance;
  final displayName = TextEditingController();
  Map<String, dynamic> profile = {};
  bool loading = true;
  bool saving = false;
  String error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    displayName.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await api.getMyProfile();
      if (!mounted) return;
      setState(() {
        profile = data;
        displayName.text = data['display_name']?.toString() ?? '';
        loading = false;
        error = '';
      });
    } catch (e) {
      if (mounted) setState(() {
        loading = false;
        error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _save() async {
    setState(() { saving = true; error = ''; });
    try {
      final updated = await api.updateMyProfile(displayName: displayName.text.trim());
      if (!mounted) return;
      setState(() {
        profile = updated;
        displayName.text = updated['display_name']?.toString() ?? displayName.text.trim();
        saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated successfully.')),
      );
    } catch (e) {
      if (mounted) setState(() {
        saving = false;
        error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final username = profile['username']?.toString() ?? '';
    final email = profile['email']?.toString() ?? '';
    final initial = (displayName.text.isNotEmpty ? displayName.text : username).trim();
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Profile'),
        actions: [IconButton(onPressed: loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error.isNotEmpty && profile.isEmpty
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.account_circle_outlined, size: 58, color: Color(0xFF315BE8)),
                    const SizedBox(height: 12),
                    const Text('Profile unavailable', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    Text(error, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Try again')),
                  ]),
                ))
              : ListView(padding: const EdgeInsets.all(20), children: [
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 18),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [Color(0xFF155EEF), Color(0xFF6039D8)]),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(children: [
                      CircleAvatar(
                        radius: 42,
                        backgroundColor: Colors.white,
                        child: Text(initial.isEmpty ? 'T' : initial[0].toUpperCase(),
                          style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: Color(0xFF315BE8))),
                      ),
                      const SizedBox(height: 12),
                      Text(displayName.text.isEmpty ? username : displayName.text,
                        style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(email, style: const TextStyle(color: Colors.white70)),
                    ]),
                  ),
                  const SizedBox(height: 22),
                  const Text('ACCOUNT DETAILS', style: TextStyle(fontSize: 12, letterSpacing: 1, fontWeight: FontWeight.w900, color: Colors.blueGrey)),
                  const SizedBox(height: 10),
                  Card(child: ListTile(
                    leading: const Icon(Icons.alternate_email_rounded, color: Color(0xFF315BE8)),
                    title: const Text('Username', style: TextStyle(fontSize: 12, color: Colors.blueGrey)),
                    subtitle: Text(username.isEmpty ? 'Not available' : '@$username',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  )),
                  Card(child: ListTile(
                    leading: const Icon(Icons.email_outlined, color: Color(0xFF315BE8)),
                    title: const Text('Email address', style: TextStyle(fontSize: 12, color: Colors.blueGrey)),
                    subtitle: Text(email.isEmpty ? 'Not available' : email,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  )),
                  const SizedBox(height: 18),
                  const Text('DISPLAY NAME', style: TextStyle(fontSize: 12, letterSpacing: 1, fontWeight: FontWeight.w900, color: Colors.blueGrey)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: displayName,
                    maxLength: 40,
                    decoration: const InputDecoration(
                      hintText: 'Enter your display name',
                      prefixIcon: Icon(Icons.badge_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (error.isNotEmpty) Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(error, style: const TextStyle(color: Colors.red)),
                  ),
                  SizedBox(width: double.infinity, child: FilledButton.icon(
                    onPressed: saving ? null : _save,
                    icon: saving
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.save_rounded),
                    label: Text(saving ? 'Saving…' : 'Save profile'),
                  )),
                ]),
    );
  }
}
