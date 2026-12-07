// ==============================================================================
// Nutrient Earth — Native Cloudflare Turnstile Challenge Dialog
// Renders Cloudflare's official Turnstile widget inside a native WebView hosted
// under https://www.nutrientearth.win/turnstile.html so Supabase Auth CAPTCHA
// verification receives a real, single-use Turnstile response token on mobile.
// ==============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/design_system/tokens/ne_tokens.dart';

class TurnstileChallengeDialog extends StatefulWidget {
  final String siteKey;
  final String actionLabel;

  const TurnstileChallengeDialog({
    super.key,
    required this.siteKey,
    this.actionLabel = 'Complete the security check to continue.',
  });

  /// Test-only hook for widget/unit tests running without a platform WebView.
  @visibleForTesting
  static Future<String?> Function(
    BuildContext context, {
    required String siteKey,
    String? actionLabel,
  })? challengeOverrideForTesting;

  static Future<String?> show(
    BuildContext context, {
    required String siteKey,
    String actionLabel = 'Complete the security check to continue.',
  }) async {
    if (challengeOverrideForTesting != null) {
      return challengeOverrideForTesting!(
        context,
        siteKey: siteKey,
        actionLabel: actionLabel,
      );
    }

    if (kIsWeb || siteKey.trim().isEmpty) {
      return null;
    }

    return showDialog<String?>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TurnstileChallengeDialog(
        siteKey: siteKey.trim(),
        actionLabel: actionLabel,
      ),
    );
  }

  @visibleForTesting
  static String describeTurnstileError(String rawCode) {
    final code = rawCode.trim().isEmpty ? 'unknown' : rawCode.trim();
    if (code == 'script_load_failed' || code == 'turnstile_unavailable') {
      return 'Could not load Cloudflare verification script. Check network or blockers and tap Retry.';
    }
    if (code == 'script_timeout') {
      return 'Cloudflare verification took too long to load. Check network connectivity and tap Retry.';
    }
    if (code.contains('110200')) {
      return 'Security check could not authorize domain ($code). Tap Retry or contact support@nutrientearth.win.';
    }
    if (code.contains('110100') || code.contains('110110')) {
      return 'Security verification configuration error ($code). Please contact support@nutrientearth.win.';
    }
    if (code.startsWith('600')) {
      return 'Security check could not verify this WebView session ($code). Tap Retry or continue with Google.';
    }
    return 'Security check error ($code). Please retry or verify network connectivity.';
  }

  @override
  State<TurnstileChallengeDialog> createState() =>
      _TurnstileChallengeDialogState();
}

class _TurnstileChallengeDialogState extends State<TurnstileChallengeDialog> {
  WebViewController? _controller;
  Timer? _timeoutTimer;
  bool _resolved = false;
  bool _isLoading = true;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _initController();
  }

  @override
  void dispose() {
    _timeoutTimer?.cancel();
    super.dispose();
  }

  void _startTimeoutGuard() {
    _timeoutTimer?.cancel();
    _timeoutTimer = Timer(const Duration(seconds: 35), () {
      if (!mounted || _resolved) return;
      setState(() {
        _isLoading = false;
        _errorText =
            'Security verification timed out. Check your connection and retry.';
      });
    });
  }

  void _initController() {
    _startTimeoutGuard();
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(NETokens.background)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!mounted || _resolved) return;
            setState(() => _isLoading = false);
          },
          onWebResourceError: (error) {
            if (!mounted || _resolved) return;
            // Ignore non-main-frame subresource glitches unless widget hasn't loaded
            if (error.isForMainFrame ?? true) {
              setState(() {
                _isLoading = false;
                _errorText =
                    'Could not load Cloudflare verification (${error.errorCode}). Retry below.';
              });
            }
          },
        ),
      )
      ..addJavaScriptChannel(
        'TurnstileBridge',
        onMessageReceived: (JavaScriptMessage message) {
          _handleBridgePayload(message.message);
        },
      );

    _controller = controller;
    _loadChallenge(controller);
  }

  void _loadChallenge(WebViewController controller) {
    setState(() {
      _isLoading = true;
      _errorText = null;
    });
    _startTimeoutGuard();
    controller.loadHtmlString(
      _buildChallengeHtml(widget.siteKey),
      baseUrl: '${AppConfig.defaultProdOrigin}/turnstile.html',
    );
  }

  void _handleBridgePayload(String raw) {
    if (!mounted || _resolved) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final type = decoded['type'] as String? ?? '';
      switch (type) {
        case 'ready':
          setState(() {
            _isLoading = false;
            _errorText = null;
          });
          break;
        case 'success':
          final token = (decoded['token'] as String?)?.trim() ?? '';
          if (token.isNotEmpty && token.length <= 4096) {
            _resolved = true;
            _timeoutTimer?.cancel();
            Navigator.of(context).pop(token);
          }
          break;
        case 'expired':
          setState(() {
            _isLoading = false;
            _errorText = 'Security verification expired. Please retry.';
          });
          break;
        case 'timeout':
          setState(() {
            _isLoading = false;
            _errorText = 'Security check timed out. Please retry.';
          });
          break;
        case 'error':
          final code = decoded['code']?.toString() ?? 'unknown';
          setState(() {
            _isLoading = false;
            _errorText = TurnstileChallengeDialog.describeTurnstileError(code);
          });
          break;
      }
    } catch (_) {
      // Ignore malformed non-JSON messages from page scripts
    }
  }

  static String _escapeJsString(String input) {
    return input
        .replaceAll('\\', '\\\\')
        .replaceAll("'", "\\'")
        .replaceAll('"', '\\"')
        .replaceAll('\n', '')
        .replaceAll('\r', '');
  }

  static String _buildChallengeHtml(String siteKey) {
    final safeKey = _escapeJsString(siteKey);
    return '''
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <style>
    * { box-sizing: border-box; }
    html, body {
      margin: 0;
      padding: 0;
      width: 100%;
      min-height: 110px;
      background-color: #FAF8F5;
      display: flex;
      align-items: center;
      justify-content: center;
      font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
    }
    #turnstile-box {
      display: flex;
      align-items: center;
      justify-content: center;
      width: 100%;
      padding: 4px;
    }
  </style>
</head>
<body>
  <div id="turnstile-box"></div>
  <script>
    (function () {
      var rendered = false;
      function emit(payload) {
        try {
          if (window.TurnstileBridge && typeof window.TurnstileBridge.postMessage === 'function') {
            window.TurnstileBridge.postMessage(JSON.stringify(payload));
          }
        } catch (_) {}
      }
      window.neTurnstileFailed = function () {
        rendered = true;
        emit({ type: 'error', code: 'script_load_failed' });
      };
      window.neTurnstileReady = function () {
        if (!window.turnstile) {
          emit({ type: 'error', code: 'turnstile_unavailable' });
          return;
        }
        try {
          rendered = true;
          window.turnstile.render('#turnstile-box', {
            sitekey: '$safeKey',
            theme: 'light',
            callback: function (token) {
              emit({ type: 'success', token: token });
            },
            'error-callback': function (code) {
              emit({ type: 'error', code: String(code || 'widget_error') });
            },
            'expired-callback': function () {
              emit({ type: 'expired' });
            },
            'timeout-callback': function () {
              emit({ type: 'timeout' });
            }
          });
          emit({ type: 'ready' });
        } catch (e) {
          emit({ type: 'error', code: 'render_exception' });
        }
      };
      setTimeout(function () {
        if (!rendered) {
          emit({ type: 'error', code: 'script_timeout' });
        }
      }, 15000);
    })();
  </script>
  <script id="turnstile-api-script" src="https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit&onload=neTurnstileReady" onerror="window.neTurnstileFailed && window.neTurnstileFailed()" defer></script>
</body>
</html>
''';
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Dialog(
      key: const Key('turnstile_challenge_dialog'),
      backgroundColor: NETokens.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: NETokens.borderDefault),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: NETokens.surfaceContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.verified_user_outlined,
                      size: 20,
                      color: NETokens.deepGreen,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Security Verification',
                          style: GoogleFonts.newsreader(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: NETokens.darkEvergreen,
                          ),
                        ),
                        Text(
                          widget.actionLabel,
                          style: GoogleFonts.manrope(
                            fontSize: 12,
                            color: NETokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                height: 132,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: NETokens.borderSubtle),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (controller != null)
                      WebViewWidget(controller: controller),
                    if (_isLoading)
                      Container(
                        color: NETokens.background.withValues(alpha: 0.9),
                        alignment: Alignment.center,
                        child: const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: NETokens.deepGreen,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFDEDEE),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE7B6BA)),
                  ),
                  child: Text(
                    _errorText!,
                    style: GoogleFonts.manrope(
                      fontSize: 12,
                      color: const Color(0xFF8C1D18),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    key: const Key('turnstile_cancel_btn'),
                    onPressed: () => Navigator.of(context).pop(null),
                    child: Text(
                      'Cancel',
                      style: GoogleFonts.manrope(
                        color: NETokens.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_errorText != null && controller != null)
                    FilledButton.icon(
                      key: const Key('turnstile_retry_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: NETokens.deepGreen,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => _loadChallenge(controller),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Retry'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
