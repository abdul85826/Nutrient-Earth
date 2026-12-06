// ==============================================================================
// Nutrient Earth — Authenticated Health Media Storage Service
// Persists user-uploaded lab PDFs and meal/supplement images to the private
// Supabase `health-reports` storage bucket strictly under `<user_id>/...`.
// ==============================================================================

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/supabase_config.dart';

class MediaStorageService {
  MediaStorageService._();

  static const String healthReportsBucket = 'health-reports';
  static const int maxHealthReportBytes = 15 * 1024 * 1024;
  static const Set<String> _bucketAllowedMimes = {
    'application/pdf',
    'image/jpeg',
    'image/png',
  };

  /// Best-effort upload of an authenticated user's PDF or PNG/JPEG scan to the
  /// private `health-reports` bucket (`<userId>/<timestamp>_<safeName>`).
  /// Never throws or blocks clinical synthesis when offline or unauthenticated.
  static Future<String?> tryArchiveHealthReport({
    required Uint8List bytes,
    required String mimeType,
    String? fileName,
  }) async {
    final normalizedMime = mimeType.toLowerCase().split(';').first.trim();
    if (!_bucketAllowedMimes.contains(normalizedMime) ||
        bytes.isEmpty ||
        bytes.length > maxHealthReportBytes ||
        !SupabaseConfig.isInitialized) {
      return null;
    }

    final client = SupabaseConfig.client;
    final userId = client?.auth.currentUser?.id;
    if (client == null || userId == null || userId.trim().isEmpty) {
      return null;
    }

    final safeBase = (fileName ?? 'upload')
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final storagePath =
        '$userId/${DateTime.now().millisecondsSinceEpoch}_$safeBase';

    try {
      await client.storage.from(healthReportsBucket).uploadBinary(
            storagePath,
            bytes,
            fileOptions: FileOptions(
              contentType: normalizedMime,
              upsert: false,
            ),
          );
      return storagePath;
    } catch (e) {
      debugPrint('[MediaStorageService] Skipped storage archival: $e');
      return null;
    }
  }
}
