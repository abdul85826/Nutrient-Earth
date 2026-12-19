import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;
import 'stitch_native_onboarding_screens.dart';
import 'stitch_view_interface.dart';

StitchViewPlatform getStitchViewPlatform() => _StitchViewWeb();

/// Validates that a cross-frame `postMessage` event came from our own exact origin
/// and matches the mounted iframe window when present.
@visibleForTesting
bool isTrustedWebBridgeMessage({
  required String eventOrigin,
  required String hostOrigin,
  required bool sourceMatchesIframe,
}) {
  if (hostOrigin.isEmpty || hostOrigin == 'null') {
    return false;
  }
  if (eventOrigin != hostOrigin) {
    return false;
  }
  return sourceMatchesIframe;
}

class _StitchViewWeb implements StitchViewPlatform {
  web.HTMLIFrameElement? _currentIframe;

  @override
  Widget buildView({
    required int screenIndex,
    required String initialUrl,
    required OnStitchMessageCallback onMessage,
  }) {
    // Virtual stage 19 (safety context) has no Stitch artboard; render the
    // native widget on web too (same pattern as native Today).
    if (screenIndex == 19) {
      return buildNativeOnboardingScreen(
        screenIndex: screenIndex,
        initialUrl: initialUrl,
        onMessage: onMessage,
      );
    }
    return _StitchWebWidget(
      screenIndex: screenIndex,
      initialUrl: initialUrl,
      onMessage: onMessage,
      onIframeCreated: (iframe) => _currentIframe = iframe,
    );
  }

  @override
  void sendMessage(Map<String, dynamic> message) {
    if (_currentIframe != null && _currentIframe!.contentWindow != null) {
      try {
        final origin = web.window.location.origin;
        if (origin.isEmpty || origin == 'null') return;
        final jsonStr = jsonEncode(message);
        _currentIframe!.contentWindow!.postMessage(jsonStr.toJS, origin.toJS);
      } catch (e) {
        debugPrint('[StitchViewWeb] Error posting message to iframe: $e');
      }
    }
  }
}

class _StitchWebWidget extends StatefulWidget {
  final int screenIndex;
  final String initialUrl;
  final OnStitchMessageCallback onMessage;
  final void Function(web.HTMLIFrameElement? iframe)? onIframeCreated;

  const _StitchWebWidget({
    required this.screenIndex,
    required this.initialUrl,
    required this.onMessage,
    this.onIframeCreated,
  });

  @override
  State<_StitchWebWidget> createState() => _StitchWebWidgetState();
}

class _StitchWebWidgetState extends State<_StitchWebWidget> {
  late final String _viewType;
  web.HTMLIFrameElement? _iframe;
  JSFunction? _messageListener;
  String? _pendingInitialUrl;
  bool _initialUrlAssigned = false;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    // Unique viewType per mount ensures fresh platform view factory registration
    // with current query parameters on back-and-forward navigation
    final uniqueId = DateTime.now().microsecondsSinceEpoch;
    _viewType = 'stitch-screen-${widget.screenIndex}-$uniqueId';

    final cacheBustedUrl = widget.initialUrl.contains('?')
        ? '${widget.initialUrl}&_v=$uniqueId'
        : '${widget.initialUrl}?_v=$uniqueId';
    _pendingInitialUrl = cacheBustedUrl;

    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) {
        _iframe = web.HTMLIFrameElement()
          ..style.border = 'none'
          ..style.width = '100%'
          ..style.height = '100%'
          ..style.maxWidth = '430px'
          ..style.margin = '0 auto'
          ..style.display = 'block'
          ..style.overflow = 'auto';
        widget.onIframeCreated?.call(_iframe);
        unawaited(_attachAndLoadIframe(_iframe!));
        return _iframe!;
      },
    );

    _setupListener();
  }

  Future<void> _attachAndLoadIframe(web.HTMLIFrameElement iframe) async {
    // Wait until Flutter slots <flt-platform-view> into <flt-glass-pane> with
    // non-zero layout dimensions (up to ~320ms), preventing nested cross-origin
    // widgets such as Cloudflare Turnstile from initializing inside a 0x0 frame.
    for (var attempt = 0; attempt < 20; attempt++) {
      if (_disposed || !mounted || _iframe != iframe) return;
      if (iframe.isConnected &&
          iframe.clientWidth > 0 &&
          iframe.clientHeight > 0) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    if (_disposed || !mounted || _iframe != iframe) return;
    final targetUrl = _pendingInitialUrl;
    if (targetUrl != null && !_initialUrlAssigned) {
      _initialUrlAssigned = true;
      iframe.src = targetUrl;
    }
  }

  @override
  void didUpdateWidget(covariant _StitchWebWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialUrl != widget.initialUrl && _iframe != null) {
      final updateId = DateTime.now().microsecondsSinceEpoch;
      final cacheBustedUrl = widget.initialUrl.contains('?')
          ? '${widget.initialUrl}&_v=$updateId'
          : '${widget.initialUrl}?_v=$updateId';
      _pendingInitialUrl = cacheBustedUrl;
      if (_initialUrlAssigned) {
        _iframe!.src = cacheBustedUrl;
      }
    }
  }

  void _setupListener() {
    _messageListener = ((web.MessageEvent event) {
      try {
        final hostOrigin = web.window.location.origin;
        final iframeWin = _iframe?.contentWindow;
        final sourceMatches = iframeWin != null && event.source == iframeWin;
        if (!isTrustedWebBridgeMessage(
          eventOrigin: event.origin,
          hostOrigin: hostOrigin,
          sourceMatchesIframe: sourceMatches,
        )) {
          return;
        }
        final data = event.data;
        if (data != null) {
          final dartified = data.dartify();
          if (dartified is Map) {
            widget.onMessage(Map<String, dynamic>.from(dartified));
          } else if (dartified is String) {
            try {
              final decoded = jsonDecode(dartified);
              if (decoded is Map<String, dynamic>) {
                widget.onMessage(decoded);
              }
            } catch (_) {}
          }
        }
      } catch (e) {
        // Ignored non-json messages
      }
    }).toJS;

    web.window.addEventListener('message', _messageListener!);
  }

  @override
  void dispose() {
    _disposed = true;
    widget.onIframeCreated?.call(null);
    if (_messageListener != null) {
      web.window.removeEventListener('message', _messageListener!);
      _messageListener = null;
    }
    _iframe = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView(viewType: _viewType);
  }
}
