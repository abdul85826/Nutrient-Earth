import 'package:web/web.dart' as web;

/// Removes only the explicit [keys] allowlist from browser localStorage and sessionStorage.
Future<void> removeKeysFromWebStorage(List<String> keys) async {
  for (final key in keys) {
    try {
      web.window.localStorage.removeItem(key);
    } catch (_) {}
    try {
      web.window.sessionStorage.removeItem(key);
    } catch (_) {}
  }
}
