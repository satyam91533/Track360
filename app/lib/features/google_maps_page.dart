import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:webview_flutter/webview_flutter.dart' as mobile;
import 'package:webview_windows/webview_windows.dart' as windows;

/// Documented Google Maps URLs; no private tile endpoint or Maps API key is needed.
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

/// Optional official Maps Embed API configuration for production builds.
/// This API-specific client key is visible in the compiled app; restrict it to
/// Maps Embed API and never use backend/service-account credentials here.
const googleMapsEmbedKey = String.fromEnvironment('TRACK360_GOOGLE_MAPS_EMBED_KEY');

Uri googleMapsEmbedUrl(LatLng? point, String key) => Uri.https(
  'www.google.com', '/maps/embed/v1/view', {
    'key': key,
    'center': point == null ? '20.5937,78.9629' : '${point.latitude},${point.longitude}',
    'zoom': point == null ? '5' : '16',
    'maptype': 'roadmap',
  },
);

String _embedDocument(LatLng? point) {
  final source = htmlEscape.convert(googleMapsEmbedUrl(point, googleMapsEmbedKey).toString());
  return '<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">'
      '<style>html,body,iframe{margin:0;width:100%;height:100%;border:0;display:block}</style></head>'
      '<body><iframe title="Google Maps" referrerpolicy="strict-origin-when-cross-origin" src="$source"></iframe></body></html>';
}

/// Open an explicitly requested location snapshot inside Track360.
/// No external app, browser launcher, or automatic coordinate transmission.
Future<void> openGoogleMaps(
  BuildContext context,
  LatLng? point, {
  Future<void> Function()? onShare,
}) async {
  if (point != null) {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Show on Google Maps?'),
        content: const Text('Google Maps will receive the displayed coordinates. '
            'This opens a location snapshot, not continuous tracking.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Show map')),
        ],
      ),
    );
    if (accepted != true || !context.mounted) return;
  }
  await Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => GoogleMapsPage(point: point, onShare: onShare),
  ));
}

class GoogleMapsPage extends StatefulWidget {
  const GoogleMapsPage({super.key, required this.point, this.onShare});
  final LatLng? point;
  final Future<void> Function()? onShare;

  @override
  State<GoogleMapsPage> createState() => _GoogleMapsPageState();
}

class _GoogleMapsPageState extends State<GoogleMapsPage> {
  windows.WebviewController? windowsController;
  mobile.WebViewController? mobileController;
  StreamSubscription<windows.WebErrorStatus>? windowsErrors;
  StreamSubscription<windows.LoadingState>? windowsLoading;
  bool loading = true;
  String? error;
  bool get isWindows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  bool get isMobile => !kIsWeb && (
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  void _setError(String reason) {
    if (mounted) setState(() {
      error = reason;
      loading = false;
    });
  }

  Future<void> _initialize() async {
    if (isWindows) {
      await _initializeWindows();
    } else if (isMobile) {
      await _initializeMobile();
    } else {
      _setError('The in-app Google Maps view is supported on Android, iOS and Windows.');
    }
  }

  Future<void> _initializeWindows() async {
    windows.WebviewController? candidate;
    try {
      if (await windows.WebviewController.getWebViewVersion() == null) {
        _setError('Microsoft Edge WebView2 Runtime is required to show Google Maps inside Track360.');
        return;
      }
      if (!mounted) return;
      candidate = windows.WebviewController();
      await candidate.initialize();
      if (!mounted) {
        await candidate.dispose();
        return;
      }
      windowsController = candidate;
      await candidate.setPopupWindowPolicy(windows.WebviewPopupWindowPolicy.deny);
      if (!mounted) return;
      windowsErrors = candidate.onLoadError.listen((_) {
        _setError('Google Maps could not load. Check your internet connection and try again.');
      });
      windowsLoading = candidate.loadingState.listen((state) {
        if (mounted) setState(() => loading = error == null && state == windows.LoadingState.loading);
      });
      if (googleMapsEmbedKey.isNotEmpty) {
        await candidate.loadStringContent(_embedDocument(widget.point));
      } else {
        await candidate.loadUrl(googleMapsUrl(widget.point).toString());
      }
      if (mounted) setState(() {});
    } catch (_) {
      if (candidate != null && windowsController != candidate) {
        try { await candidate.dispose(); } catch (_) {}
      }
      _setError('Google Maps is unavailable inside this window. Check WebView2 Runtime and your internet connection.');
    }
  }

  Future<void> _initializeMobile() async {
    try {
      final candidate = mobile.WebViewController();
      await candidate.setJavaScriptMode(mobile.JavaScriptMode.unrestricted);
      await candidate.setNavigationDelegate(mobile.NavigationDelegate(
        onPageStarted: (_) {
          if (mounted) setState(() => loading = error == null);
        },
        onPageFinished: (_) {
          if (mounted) setState(() => loading = false);
        },
        onWebResourceError: (failure) {
          if (failure.isForMainFrame == true) {
            _setError('Google Maps could not load. Check your connection and try again.');
          }
        },
        onNavigationRequest: (request) {
          // Do not launch Maps apps, intent:// links, or other non-HTTPS schemes.
          final scheme = Uri.tryParse(request.url)?.scheme;
          return scheme == 'https' || request.url == 'about:blank' ||
                  (googleMapsEmbedKey.isNotEmpty && scheme == 'data')
              ? mobile.NavigationDecision.navigate : mobile.NavigationDecision.prevent;
        },
      ));
      if (!mounted) return;
      setState(() => mobileController = candidate);
      if (googleMapsEmbedKey.isNotEmpty) {
        await candidate.loadHtmlString(_embedDocument(widget.point));
      } else {
        await candidate.loadRequest(googleMapsUrl(widget.point));
      }
    } catch (_) {
      _setError('Google Maps is unavailable inside Track360. Check your internet connection and system WebView.');
    }
  }

  Future<void> _retry() async {
    if (windowsController == null && mobileController == null) return;
    if (mounted) setState(() { error = null; loading = true; });
    try {
      if (windowsController != null) {
        if (googleMapsEmbedKey.isNotEmpty) {
          await windowsController!.loadStringContent(_embedDocument(widget.point));
        } else {
          await windowsController!.loadUrl(googleMapsUrl(widget.point).toString());
        }
      } else if (googleMapsEmbedKey.isNotEmpty) {
        await mobileController!.loadHtmlString(_embedDocument(widget.point));
      } else {
        await mobileController!.loadRequest(googleMapsUrl(widget.point));
      }
    } catch (_) {
      _setError('Google Maps could not load. Return to Track360 live tracking and try again.');
    }
  }

  @override
  void dispose() {
    windowsErrors?.cancel();
    windowsLoading?.cancel();
    windowsController?.dispose();
    super.dispose();
  }

  Widget _mapContent() {
    if (error == null) {
      if (windowsController != null) {
        return windows.Webview(windowsController!,
          permissionRequested: (_, __, ___) async => windows.WebviewPermissionDecision.deny);
      }
      if (mobileController != null) return mobile.WebViewWidget(controller: mobileController!);
      return const Center(child: CircularProgressIndicator());
    }
    return Center(child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.map_outlined, size: 48),
        const SizedBox(height: 12),
        Text(error!, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        if (windowsController != null || mobileController != null)
          FilledButton.icon(onPressed: _retry, icon: const Icon(Icons.refresh), label: const Text('Try again')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back to Track360 map')),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Google Maps'),
      actions: [
        if (windowsController != null || mobileController != null)
          IconButton(tooltip: 'Reload map', icon: const Icon(Icons.refresh), onPressed: _retry),
      ],
    ),
    body: Column(children: [
      if (loading) const LinearProgressIndicator(),
      Expanded(child: _mapContent()),
      SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(widget.point != null
              ? 'Location snapshot • Go back to Track360 for live updates.'
              : 'Google Maps • Go back to Track360 for GPS tracking.',
              textAlign: TextAlign.center),
          if (widget.onShare != null) ...[
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: widget.onShare,
              icon: const Icon(Icons.share_location),
              label: const Text('Share my location'),
            )),
          ],
        ]),
      )),
    ]),
  );
}
