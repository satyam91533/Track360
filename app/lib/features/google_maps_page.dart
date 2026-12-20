import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_windows/webview_windows.dart';

/// Documented Maps URLs; no private tile endpoint or Maps API key is needed.
Uri googleMapsUrl(LatLng? point) {
  if (point == null) {
    return Uri.https('www.google.com', '/maps/@', {
      'api': '1', 'map_action': 'map', 'center': '20.5937,78.9629', 'zoom': '5',
    });
  }
  return Uri.https('www.google.com', '/maps/search/', {
    'api': '1', 'query': '${point.latitude},${point.longitude}',
  });
}

Future<void> launchMapsInBrowser(BuildContext context, Uri url) async {
  try {
    if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
  } catch (_) {
    // Allow manual access if no default browser can be opened.
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Cannot open Google Maps'),
      content: SelectableText(url.toString()),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
        FilledButton(onPressed: () async {
          await Clipboard.setData(ClipboardData(text: url.toString()));
          if (dialogContext.mounted) Navigator.pop(dialogContext);
        }, child: const Text('Copy link')),
      ],
    ),
  );
}

/// Opens a user-requested map snapshot, never sends continuous GPS updates.
Future<void> openGoogleMaps(BuildContext context, LatLng? point) async {
  if (point != null) {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Open Google Maps?'),
        content: const Text('Google Maps will receive the displayed coordinates. '
            'This opens a location snapshot, not continuous tracking.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Open map')),
        ],
      ),
    );
    if (accepted != true || !context.mounted) return;
  }
  final url = googleMapsUrl(point);
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => GoogleMapsPage(url: url, hasLocation: point != null),
    ));
  } else {
    await launchMapsInBrowser(context, url);
  }
}

class GoogleMapsPage extends StatefulWidget {
  const GoogleMapsPage({super.key, required this.url, required this.hasLocation});
  final Uri url;
  final bool hasLocation;

  @override
  State<GoogleMapsPage> createState() => _GoogleMapsPageState();
}

class _GoogleMapsPageState extends State<GoogleMapsPage> {
  WebviewController? controller;
  StreamSubscription<WebErrorStatus>? errors;
  StreamSubscription<LoadingState>? loadingSubscription;
  bool ready = false;
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    WebviewController? candidate;
    try {
      if (await WebviewController.getWebViewVersion() == null) {
        throw StateError('Microsoft Edge WebView2 Runtime is not installed.');
      }
      if (!mounted) return;
      candidate = WebviewController();
      await candidate.initialize();
      if (!mounted) {
        await candidate.dispose();
        return;
      }
      controller = candidate;
      errors = candidate.onLoadError.listen((_) {
        if (mounted) setState(() {
          error = 'Google Maps could not load in the app.';
          loading = false;
        });
      });
      loadingSubscription = candidate.loadingState.listen((state) {
        if (mounted) setState(() => loading = error == null && state == LoadingState.loading);
      });
      await candidate.loadUrl(widget.url.toString());
      if (mounted) setState(() => ready = true);
    } catch (_) {
      if (candidate != null && controller != candidate) {
        try { await candidate.dispose(); } catch (_) {}
      }
      if (mounted) setState(() {
        error = 'Google Maps is unavailable in this window. Open it in your browser, '
            'or install the Microsoft Edge WebView2 Runtime.';
        loading = false;
      });
    }
  }

  @override
  void dispose() {
    errors?.cancel();
    loadingSubscription?.cancel();
    controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Google Maps'),
      actions: [
        IconButton(
          tooltip: 'Open Google Maps in browser',
          icon: const Icon(Icons.open_in_browser),
          onPressed: () => launchMapsInBrowser(context, widget.url),
        ),
      ],
    ),
    body: Column(children: [
      if (loading) const LinearProgressIndicator(),
      Expanded(
        child: ready && error == null && controller != null
            ? Webview(controller!, permissionRequested: (_, __, ___) async => WebviewPermissionDecision.deny)
            : Center(child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (error == null) const CircularProgressIndicator()
                  else ...[
                    const Icon(Icons.map_outlined, size: 48),
                    const SizedBox(height: 12),
                    Text(error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () => launchMapsInBrowser(context, widget.url),
                      icon: const Icon(Icons.open_in_browser),
                      label: const Text('Open Google Maps in browser'),
                    ),
                  ],
                ]),
              )),
      ),
      SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(widget.hasLocation
            ? 'Location snapshot • Go back to Track360 for live updates.'
            : 'Browse Google Maps • Go back to Track360 to locate or share your own position.',
            textAlign: TextAlign.center),
      )),
    ]),
  );
}
