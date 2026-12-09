// ==============================================================================
// Nutrient Earth — Account-Scoped Resilient Profile Repository
// Retrieves and persists authorized user profile data from public.profiles in Supabase,
// with strict account-isolated local storage caching (zero cross-account data leakage).
// ==============================================================================

import 'dart:convert';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/supabase_config.dart';
import '../domain/personalization/user_profile_context.dart';
import 'auth_service.dart';

abstract class ProfileRepository {
  Future<UserProfileContext?> getCurrentUserProfile({String? explicitUserId});
  UserProfileContext? getCachedProfileSync(String? userId);
  Future<bool> saveUserProfile(UserProfileContext profile);
  Future<bool> updateAvatar({required String skinTone, Map<String, dynamic>? avatarConfig});
  Future<bool> clearCacheForUser(String userId);
}

class SupabaseProfileRepository implements ProfileRepository {
  static const String _localCacheKeyPrefix = 'ne_cached_profile_';
  static const String _legacyLatestKey = 'ne_cached_profile_latest';
  static const String _profileSelectColumns =
      'user_id, display_name, age, biological_sex, primary_goals, '
      'activity_level, dietary_preference, budget_constraint, '
      'willingness_to_change, known_conditions, active_supplements, '
      'allergies, height_cm, weight_kg, eating_routine, sleep_quality, '
      'knowledge_level, difficulties, difficulties_note, daily_impacts, '
      'onboarding_completed, has_avatar, skin_tone, avatar_config';
  static final Map<String, UserProfileContext> _memoryCache = {};

  /// Hydrates the synchronous in-memory profile cache at app startup for the
  /// currently restored Supabase session so GoRouter guards have immediate access.
  static Future<void> initializeCurrentUserCache() async {
    final user = SupabaseConfig.client?.auth.currentUser;
    if (user == null || user.id.trim().isEmpty) return;
    await const SupabaseProfileRepository()._readFromLocalCache(user.id.trim());
  }

  /// Removes a single user's entry from the process-wide memory cache.
  static void clearMemoryCacheForUser(String userId) {
    if (userId.trim().isEmpty) return;
    _memoryCache.remove(userId.trim());
  }

  final SharedPreferences? _prefsOverride;
  final SupabaseClient? _clientOverride;
  final Future<void> Function(Map<String, dynamic> payload)? _remoteUpsertOverride;
  final Future<Map<String, dynamic>?> Function(String userId)? _remoteFetchOverride;

  const SupabaseProfileRepository({
    SharedPreferences? prefs,
    SupabaseClient? client,
    @visibleForTesting
    Future<void> Function(Map<String, dynamic> payload)? remoteUpsertOverride,
    @visibleForTesting
    Future<Map<String, dynamic>?> Function(String userId)? remoteFetchOverride,
  })  : _prefsOverride = prefs,
        _clientOverride = client,
        _remoteUpsertOverride = remoteUpsertOverride,
        _remoteFetchOverride = remoteFetchOverride;

  @override
  UserProfileContext? getCachedProfileSync(String? userId) {
    if (userId == null || userId.trim().isEmpty) return null;
    return _memoryCache[userId.trim()];
  }

  Future<SharedPreferences> _getPrefs() async {
    if (_prefsOverride != null) return _prefsOverride;
    return SharedPreferences.getInstance();
  }

  SupabaseClient? _getClient() {
    return _clientOverride ?? SupabaseConfig.client;
  }

  @override
  Future<UserProfileContext?> getCurrentUserProfile({String? explicitUserId}) async {
    final result = await fetchAuthoritativeProfileStatus(explicitUserId);
    return result.profile;
  }

  /// Checks Supabase `public.profiles` first when authenticated as [userId],
  /// reporting whether the remote lookup failed (`remoteError`) while preserving
  /// local fallback reads so callers can avoid overwriting an existing profile
  /// on transient network errors.
  Future<({UserProfileContext? profile, bool remoteError})>
      fetchAuthoritativeProfileStatus([String? explicitUserId]) async {
    final client = _getClient();
    final user = client?.auth.currentUser;
    final activeUserId = explicitUserId ?? user?.id;

    // Fail closed: Never return cached data if there is no authenticated or identifiable user context
    if (activeUserId == null || activeUserId.trim().isEmpty) {
      return (profile: null, remoteError: false);
    }

    final trimmedUserId = activeUserId.trim();

    // 1. Try remote Supabase read if client is active and matches authenticated user
    if (_remoteFetchOverride != null ||
        (client != null && user != null && user.id == trimmedUserId)) {
      try {
        final data = _remoteFetchOverride != null
            ? await _remoteFetchOverride(trimmedUserId)
            : await client!
                .from('profiles')
                .select(_profileSelectColumns)
                .eq('user_id', trimmedUserId)
                .maybeSingle();

        if (data != null) {
          final profile = UserProfileContext.fromJson(Map<String, dynamic>.from(data));
          await _cacheLocally(trimmedUserId, profile);
          return (profile: profile, remoteError: false);
        }
        final cached = await _readFromLocalCache(trimmedUserId);
        return (profile: cached, remoteError: false);
      } catch (_) {
        // Fall back to account-isolated local cache, flagging remoteError when cache is absent
        final cached = await _readFromLocalCache(trimmedUserId);
        return (profile: cached, remoteError: cached == null);
      }
    }

    // 2. Fall back to local cached profile strictly for the requested account
    final cached = await _readFromLocalCache(trimmedUserId);
    return (profile: cached, remoteError: false);
  }

  /// Persists the user's profile context under the following contract:
  /// - Authenticated remote mode (`client != null && user != null && user.id == profile.userId`,
  ///   or test `remoteUpsertOverride != null`): `public.profiles.upsert` is authoritative.
  ///   On remote failure, returns `false` and does NOT overwrite the account-scoped local
  ///   cache so failed syncs never masquerade as synced (`onboardingCompleted == true`)
  ///   or trigger staged onboarding purge.
  /// - Offline / local cache mode (`client == null` or unit tests without a signed-in
  ///   Supabase session): persists strictly under `ne_cached_profile_<userId>` and
  ///   returns `localSuccess`.
  @override
  Future<bool> saveUserProfile(UserProfileContext profile) async {
    final client = _getClient();
    final user = client?.auth.currentUser;
    final activeUserId = user?.id ?? (profile.userId.trim().isNotEmpty ? profile.userId.trim() : null);

    if (activeUserId == null) {
      // Fail closed if unidentifiable user context
      return false;
    }

    final trimmedUserId = activeUserId.trim();
    final hasAuthenticatedRemote = _remoteUpsertOverride != null ||
        (client != null && user != null && user.id == trimmedUserId);

    // 1. Authenticated remote path: treat Supabase upsert as authoritative
    if (hasAuthenticatedRemote) {
      try {
        final payload = Map<String, dynamic>.from(profile.toJson());
        payload['user_id'] = trimmedUserId;

        if (_remoteUpsertOverride != null) {
          await _remoteUpsertOverride(payload);
        } else {
          await client!.from('profiles').upsert(payload);
        }
        await _cacheLocally(trimmedUserId, profile);
        return true;
      } catch (_) {
        return false;
      }
    }

    // 2. Offline / local-cache fallback mode (no active Supabase session)
    return _cacheLocally(trimmedUserId, profile);
  }

  @override
  Future<bool> updateAvatar({
    required String skinTone,
    Map<String, dynamic>? avatarConfig,
  }) async {
    final client = _getClient();
    final user = client?.auth.currentUser;
    final trimmedUserId = user?.id.trim();

    if (trimmedUserId == null || trimmedUserId.isEmpty) {
      return false;
    }

    final existing = _memoryCache[trimmedUserId] ?? await _readFromLocalCache(trimmedUserId);
    final effectiveAvatarConfig = (avatarConfig != null && avatarConfig.isNotEmpty)
        ? avatarConfig
        : (existing?.avatarConfig ?? const <String, dynamic>{});

    bool remoteSuccess = false;
    if (client != null) {
      try {
        // Attempt atomic Supabase RPC first
        final res = await client.rpc('update_avatar', params: {
          'p_skin_tone': skinTone,
          'p_avatar_config': effectiveAvatarConfig,
        });
        if (res != null) {
          remoteSuccess = true;
        }
      } catch (_) {
        remoteSuccess = false;
      }

      // If RPC affected 0 rows (e.g. missing profiles row) or isn't applied, update or upsert row safely
      if (!remoteSuccess) {
        try {
          final existingRow = await client
              .from('profiles')
              .select('user_id')
              .eq('user_id', trimmedUserId)
              .maybeSingle();

          if (existingRow != null) {
            await client.from('profiles').update({
              'has_avatar': true,
              'skin_tone': skinTone,
              'avatar_config': effectiveAvatarConfig,
              'updated_at': DateTime.now().toIso8601String(),
            }).eq('user_id', trimmedUserId);
            remoteSuccess = true;
          } else {
            final metaName = user?.userMetadata?['full_name']?.toString().trim();
            final emailPrefix = user?.email?.split('@').first.trim();
            final fallbackName = (metaName != null && metaName.isNotEmpty)
                ? metaName
                : (emailPrefix != null && emailPrefix.isNotEmpty ? emailPrefix : 'Member');

            final bootstrapProfile = (existing ??
                    UserProfileContext(
                      userId: trimmedUserId,
                      displayName: fallbackName,
                      primaryGoals: const ['Metabolic Health'],
                      activityLevel: 'Moderate',
                      dietaryPreference: 'Balanced',
                      budgetConstraint: 'Flexible',
                      willingnessToChange: 'High',
                      knownConditions: const [],
                      activeSupplements: const [],
                    ))
                .copyWith(
              hasAvatar: true,
              skinTone: skinTone,
              avatarConfig: effectiveAvatarConfig,
            );
            remoteSuccess = await saveUserProfile(bootstrapProfile);
          }
        } catch (_) {
          remoteSuccess = false;
        }
      }
    }

    // Update memory & local cache immediately
    if (existing != null) {
      final updated = existing.copyWith(
        hasAvatar: true,
        skinTone: skinTone,
        avatarConfig: effectiveAvatarConfig,
      );
      await _cacheLocally(trimmedUserId, updated);
    } else if (remoteSuccess && client != null) {
      await getCurrentUserProfile(explicitUserId: trimmedUserId);
    }

    return _clientOverride != null || client != null
        ? remoteSuccess
        : existing != null;
  }

  @override
  Future<bool> clearCacheForUser(String userId) async {
    if (userId.trim().isEmpty) return false;
    _memoryCache.remove(userId.trim());
    try {
      final prefs = await _getPrefs();
      final key = '$_localCacheKeyPrefix${userId.trim()}';
      final removed = await prefs.remove(key);
      // Clean up legacy shared key if still lingering
      if (prefs.containsKey(_legacyLatestKey)) {
        await prefs.remove(_legacyLatestKey);
      }
      return removed;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _cacheLocally(String userId, UserProfileContext profile) async {
    if (userId.trim().isEmpty) return false;
    _memoryCache[userId] = profile;
    try {
      final prefs = await _getPrefs();
      // Purge legacy shared key to eliminate cross-account leakage
      if (prefs.containsKey(_legacyLatestKey)) {
        await prefs.remove(_legacyLatestKey);
      }

      // Enforce that profile JSON carries the verified owner user_id
      final profileMap = Map<String, dynamic>.from(profile.toJson());
      profileMap['user_id'] = userId;

      final jsonStr = jsonEncode(profileMap);
      await prefs.setString('$_localCacheKeyPrefix$userId', jsonStr);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<UserProfileContext?> _readFromLocalCache(String userId) async {
    if (userId.trim().isEmpty) return null;
    try {
      final prefs = await _getPrefs();
      // Purge legacy shared key if discovered
      if (prefs.containsKey(_legacyLatestKey)) {
        await prefs.remove(_legacyLatestKey);
      }

      final key = '$_localCacheKeyPrefix$userId';
      final jsonStr = prefs.getString(key);

      // If no cache entry exists for this user, fail closed (never fallback to other accounts)
      if (jsonStr == null || jsonStr.trim().isEmpty) {
        return null;
      }

      final decoded = jsonDecode(jsonStr);
      if (decoded is! Map<String, dynamic>) {
        // Corrupted entry: fail closed
        return null;
      }

      // Cryptographic/Identity verification: Ensure cached payload belongs to requested user
      final cachedUserId = decoded['user_id']?.toString();
      if (cachedUserId != userId) {
        // Account mismatch: fail closed and invalidate corrupt entry
        await prefs.remove(key);
        return null;
      }

      final profile = UserProfileContext.fromJson(decoded);
      _memoryCache[userId] = profile;
      return profile;
    } catch (_) {
      // JSON corruption or parsing defect: fail closed safely
      return null;
    }
  }
}

final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  return const SupabaseProfileRepository();
});

/// Asynchronous state provider reflecting the authentic user's profile context.
/// Emits null when signed-out or when the profile is not yet created.
final currentProfileProvider = FutureProvider<UserProfileContext?>((ref) async {
  ref.watch(currentUserProvider);
  final repository = ref.watch(profileRepositoryProvider);
  return repository.getCurrentUserProfile();
});
