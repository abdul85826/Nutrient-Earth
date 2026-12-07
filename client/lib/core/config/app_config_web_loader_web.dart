import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// Fetches `config.json` directly from the browser network with `cache: 'no-store'`
/// so returning browsers never get pinned to an older immutable-cached config asset.
Future<String?> fetchWebConfigJsonNoStore() async {
  try {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final urls = [
      'assets/assets/config.json?_cfg_v=$stamp',
      'assets/config.json?_cfg_v=$stamp',
    ];
    for (final url in urls) {
      try {
        final response = await web.window
            .fetch(
              url.toJS,
              web.RequestInit(cache: 'no-store'),
            )
            .toDart;
        if (response.ok) {
          final text = (await response.text().toDart).toDart;
          if (text.trim().isNotEmpty) {
            return text;
          }
        }
      } catch (_) {}
    }
  } catch (_) {}
  return null;
}
