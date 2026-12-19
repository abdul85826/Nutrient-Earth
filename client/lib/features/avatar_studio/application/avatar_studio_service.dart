// ==============================================================================
// AI Super Avatar Studio — client service.
//
// Calls the avatar-studio Edge Function with the signed-in user's JWT.
// The image-provider credential lives only server-side (GEMINI_API_KEY);
// this client sends just a prompt + skin-tone choice and receives back a
// Storage path/URL under the caller's own folder. Errors are surfaced by
// stable code (CONSENT_REQUIRED, NOT_CONFIGURED, RATE_LIMITED, ...) so the
// UI can guide the user honestly instead of fabricating an avatar.
// ==============================================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';

class AvatarStudioResult {
  final String storagePath;
  final String? publicUrl;
  final String skinTone;

  const AvatarStudioResult({
    required this.storagePath,
    required this.publicUrl,
    required this.skinTone,
  });
}

class AvatarStudioException implements Exception {
  final String code;
  final String message;

  const AvatarStudioException(this.code, this.message);

  @override
  String toString() => 'AvatarStudioException($code): $message';
}

abstract class AvatarStudioService {
  Future<AvatarStudioResult> generate({
    required String prompt,
    required String skinTone,
  });
}

class SupabaseAvatarStudioService implements AvatarStudioService {
  final SupabaseClient? _client;

  SupabaseAvatarStudioService({SupabaseClient? client}) : _client = client;

  SupabaseClient? get _effectiveClient => _client ?? SupabaseConfig.client;

  @override
  Future<AvatarStudioResult> generate({
    required String prompt,
    required String skinTone,
  }) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) {
      throw const AvatarStudioException(
        'BAD_REQUEST',
        'Describe your avatar first.',
      );
    }
    final client = _effectiveClient;
    if (client == null) {
      throw const AvatarStudioException(
        'UNAVAILABLE',
        'Avatar Studio is unavailable right now.',
      );
    }
    if (client.auth.currentUser == null) {
      throw const AvatarStudioException(
        'AUTH_REQUIRED',
        'Sign in to use Avatar Studio.',
      );
    }

    final FunctionResponse response;
    try {
      response = await client.functions.invoke(
        'avatar-studio',
        body: {'prompt': trimmed, 'skinTone': skinTone},
      );
    } on FunctionException catch (e) {
      // supabase_flutter exposes status/details (no `code` getter).
      String? code;
      String? serverMessage;
      final details = e.details;
      if (details is Map) {
        code = details['code']?.toString();
        serverMessage = details['error']?.toString();
      }
      code ??= e.status == 401
          ? 'AUTH_REQUIRED'
          : e.status == 429
              ? 'RATE_LIMITED'
              : 'PROVIDER_UNAVAILABLE';
      throw AvatarStudioException(
        code,
        _friendlyMessage(code, serverMessage),
      );
    }

    final data = response.data;
    if (data is! Map) {
      throw const AvatarStudioException(
        'PROVIDER_UNAVAILABLE',
        'Avatar Studio returned an unexpected response.',
      );
    }
    final path = data['generatedAvatarPath']?.toString() ?? '';
    if (path.isEmpty) {
      throw AvatarStudioException(
        data['code']?.toString() ?? 'NO_IMAGE',
        _friendlyMessage(data['code']?.toString(), data['error']?.toString()),
      );
    }
    return AvatarStudioResult(
      storagePath: path,
      publicUrl: data['generatedAvatarUrl']?.toString(),
      skinTone: data['skinTone']?.toString() ?? skinTone,
    );
  }

  String _friendlyMessage(String? code, String? serverMessage) {
    switch (code) {
      case 'CONSENT_REQUIRED':
        return 'Enable personalized AI consent in Profile → Privacy, Consent & Feedback Controls, then try again.';
      case 'NOT_CONFIGURED':
        return 'Avatar generation is not configured on the server yet.';
      case 'RATE_LIMITED':
        return 'Too many requests — wait a moment and try again.';
      case 'AUTH_REQUIRED':
      case 'AUTH_SESSION_INVALID':
        return 'Your session has expired. Sign in again.';
      default:
        return (serverMessage != null && serverMessage.isNotEmpty)
            ? serverMessage
            : 'Avatar generation failed. Please try again.';
    }
  }
}

final avatarStudioServiceProvider = Provider<AvatarStudioService>(
  (ref) => SupabaseAvatarStudioService(),
);
