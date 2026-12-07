import 'web_storage_cleanup_stub.dart'
    if (dart.library.js_interop) 'web_storage_cleanup_web.dart';

/// Explicit allowlist of raw onboarding localStorage/sessionStorage keys written by Stitch HTML screens.
const List<String> stitchOnboardingWebStorageKeys = [
  'nutrient_earth_selected_goals',
  'nutrient_earth_selected_difficulties',
  'nutrient_earth_selected_difficulties_note',
  'nutrient_earth_daily_impacts',
  'nutrient_earth_diet_pattern',
  'nutrient_earth_custom_diet',
  'nutrient_earth_allergens',
  'nutrient_earth_custom_allergens',
  'nutrient_earth_allergy_state',
  'nutrient_earth_intolerances',
  'nutrient_earth_custom_intolerances',
  'nutrient_earth_avoid_foods',
  'nutrient_earth_custom_avoid',
  'nutrient_earth_user_selected_diet',
  'nutrient_earth_user_name',
  'nutrient_earth_user_age',
  'nutrient_earth_user_gender',
];

/// Explicit allowlist of session-scoped task and unscoped avatar keys written by Stitch Screen 18.
const List<String> stitchSessionWebStorageKeys = [
  ...stitchOnboardingWebStorageKeys,
  'ne_daily_plan_tasks',
  'ne_avatar_created',
  'ne_avatar_skin_tone',
];

/// Computes the exact set of browser storage keys to clear when [userId] signs out or deletes their account.
List<String> buildSessionWebStorageCleanupKeys({String? userId}) {
  final cleanId = userId?.trim() ?? '';
  return [
    ...stitchSessionWebStorageKeys,
    if (cleanId.isNotEmpty) ...[
      'ne_avatar_created_$cleanId',
      'ne_avatar_skin_tone_$cleanId',
    ],
  ];
}

/// Clears allowlisted raw Stitch onboarding keys from browser localStorage/sessionStorage.
Future<void> clearStitchOnboardingWebStorage() =>
    removeKeysFromWebStorage(stitchOnboardingWebStorageKeys);

/// Clears allowlisted session/onboarding browser storage keys scoped safely to [userId].
Future<void> clearStitchSessionWebStorage({String? userId}) =>
    removeKeysFromWebStorage(buildSessionWebStorageCleanupKeys(userId: userId));
