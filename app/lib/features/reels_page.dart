import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:webview_flutter/webview_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class ReelsPage extends StatefulWidget {
  const ReelsPage({super.key});
  @override
  State<ReelsPage> createState() => _ReelsPageState();
}

class _Reel {
  const _Reel({required this.title, required this.identifier, required this.videoUrl,
    required this.sourceUrl, required this.license, required this.duration});
  final String title;
  final String identifier;
  final String videoUrl;
  final String sourceUrl;
  final String license;
  final double duration;
}

class _ReelsPageState extends State<ReelsPage> {
  bool loading = true;
  String error = '';
  List<_Reel> reels = [];
  final Map<int, WebViewController> players = {};

  @override
  void initState() {
    super.initState();
    _loadReels();
  }

  Future<void> _loadReels() async {
    if (mounted) setState(() { loading = true; error = ''; });
    try {
      // Internet Archive provides an open metadata API. Only openly licensed
      // videos are shown; this is not a scraper for Instagram or YouTube.
      final searchUri = Uri.https('archive.org', '/advancedsearch.php', {
        'q': 'mediatype:movies AND (subject:"Indian comedy" OR subject:"Hindi comedy" OR subject:"Bhojpuri comedy" OR subject:"Punjabi comedy" OR subject:"Tamil comedy" OR subject:"Telugu comedy" OR subject:"Malayalam comedy" OR subject:"Kannada comedy" OR subject:"Bengali comedy" OR title:"Indian comedy")',
        'fl[]': 'identifier,title',
        'rows': '30',
        'page': '1',
        'output': 'json',
      });
      final response = await http.get(searchUri).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) throw Exception('Open video catalogue is temporarily unavailable.');
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final docs = ((data['response'] as Map?)?['docs'] as List?) ?? [];
      final candidates = docs.whereType<Map>().take(20).toList();
      final found = <_Reel>[];
      for (final doc in candidates) {
        final id = doc['identifier']?.toString() ?? '';
        if (id.isEmpty) continue;
        try {
          final metaResponse = await http.get(Uri.https('archive.org', '/metadata/$id'))
              .timeout(const Duration(seconds: 12));
          if (metaResponse.statusCode != 200) continue;
          final meta = jsonDecode(metaResponse.body) as Map<String, dynamic>;
          final details = Map<String, dynamic>.from(meta['metadata'] as Map? ?? {});
          final license = (details['licenseurl'] ?? details['license'] ?? '').toString();
          final allowed = license.toLowerCase().contains('creativecommons.org/licenses/by') ||
              license.toLowerCase().contains('creativecommons.org/publicdomain') ||
              license.toLowerCase().contains('creativecommons.org/zero') ||
              license.toLowerCase().contains('publicdomain');
          if (!allowed) continue;
          final files = (meta['files'] as List?) ?? [];
          Map? videoFile;
          double duration = 0;
          for (final file in files.whereType<Map>()) {
            final name = file['name']?.toString() ?? '';
            final format = file['format']?.toString().toLowerCase() ?? '';
            final seconds = double.tryParse(file['length']?.toString() ?? '') ?? 0;
            if (name.toLowerCase().endsWith('.mp4') &&
                (format.contains('mpeg4') || format.contains('mpeg-4') || format.contains('mp4')) &&
                seconds >= 5 && seconds <= 180) {
              videoFile = file;
              duration = seconds;
              break;
            }
          }
          if (videoFile == null) continue;
          final fileName = videoFile['name'].toString();
          final title = (doc['title'] ?? details['title'] ?? 'Indian comedy clip').toString();
          found.add(_Reel(
            title: title,
            identifier: id,
            videoUrl: 'https://archive.org/download/$id/${Uri.encodeComponent(fileName)}',
            sourceUrl: 'https://archive.org/details/$id',
            license: license,
            duration: duration,
          ));
        } catch (_) {
          // Ignore a single broken archive item and continue loading the feed.
        }
      }
      if (mounted) setState(() { reels = found; loading = false; });
    } catch (e) {
      if (mounted) setState(() {
        loading = false;
        error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  WebViewController _playerFor(int index) {
    return players.putIfAbsent(index, () {
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(const Color(0xFF080B14))
        ..loadRequest(Uri.parse(reels[index].videoUrl));
      return controller;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF080B14),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080B14),
        foregroundColor: Colors.white,
        title: const Text('India Funny Reels', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(onPressed: _loadReels, icon: const Icon(Icons.refresh), tooltip: 'Refresh'),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator(color: Colors.white))
          : error.isNotEmpty
              ? _message(error, retry: true)
              : reels.isEmpty
                  ? _message('Abhi is open catalogue mein suitable Indian comedy clips nahi mile. Baad mein refresh karein.', retry: true)
                  : PageView.builder(
                      scrollDirection: Axis.vertical,
                      itemCount: reels.length,
                      onPageChanged: (_) => setState(() {}),
                      itemBuilder: (context, index) {
                        final reel = reels[index];
                        return Stack(fit: StackFit.expand, children: [
                          WebViewWidget(controller: _playerFor(index)),
                          Positioned(
                            left: 16, right: 16, bottom: 24,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(reel.title, maxLines: 3, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800,
                                  shadows: [Shadow(color: Colors.black, blurRadius: 8)])),
                              const SizedBox(height: 6),
                              Text('India comedy • ${(reel.duration).round()} sec • Openly licensed',
                                style: const TextStyle(color: Colors.white70, fontSize: 12)),
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
                                  side: const BorderSide(color: Colors.white70)),
                                onPressed: () => launchUrl(Uri.parse(reel.sourceUrl), mode: LaunchMode.externalApplication),
                                icon: const Icon(Icons.open_in_new),
                                label: const Text('Source & licence'),
                              ),
                            ]),
                          ),
                        ]);
                      },
                    ),
      bottomNavigationBar: Container(
        color: const Color(0xFF080B14),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: const Text('Only public-domain / Creative Commons videos are eligible. Video rights remain with their creators.',
          textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 11)),
      ),
    );
  }

  Widget _message(String text, {required bool retry}) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.video_library_outlined, color: Colors.white70, size: 54),
        const SizedBox(height: 14),
        Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, height: 1.4)),
        if (retry) ...[
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: _loadReels, icon: const Icon(Icons.refresh), label: const Text('Try again')),
        ],
      ]),
    ),
  );
}
