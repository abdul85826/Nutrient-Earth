// ==============================================================================
// Progressive profile completion — surfaces optional/essential fields the
// user skipped during (simplified) onboarding, deep-linking back to the
// existing onboarding steps with returnTo. No new schema: completion state
// is derived from the existing UserProfileContext fields.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/design_system/tokens/ne_tokens.dart';
import '../../../../core/domain/personalization/user_profile_context.dart';

class ProfileCompletionItem {
  final String label;
  final String route;
  const ProfileCompletionItem(this.label, this.route);
}

List<ProfileCompletionItem> missingProfileItems(UserProfileContext? profile) {
  if (profile == null) return const [];
  final items = <ProfileCompletionItem>[];
  if (profile.dietaryPreference.isEmpty ||
      profile.dietaryPreference == 'unspecified') {
    items.add(const ProfileCompletionItem(
        'Dietary pattern', '/onboarding/food-choices'));
  }
  if (profile.activityLevel.isEmpty) {
    items.add(const ProfileCompletionItem(
        'Daily activity', '/onboarding/daily-activity'));
  }
  if (profile.eatingRoutine.isEmpty) {
    items.add(const ProfileCompletionItem(
        'Eating routine', '/onboarding/eating-routine'));
  }
  if (profile.sleepQuality.isEmpty) {
    items.add(const ProfileCompletionItem(
        'Sleep patterns', '/onboarding/sleep-patterns'));
  }
  if (profile.knowledgeLevel.isEmpty) {
    items.add(const ProfileCompletionItem(
        'Evidence depth preference', '/onboarding/knowledge-level'));
  }
  if (profile.heightCm == null) {
    items.add(const ProfileCompletionItem(
        'Height', '/onboarding/body-measurements'));
  }
  return items;
}

class ProfileCompletionChecklist extends StatelessWidget {
  final UserProfileContext? profile;
  final ValueChanged<String> onNavigate;

  const ProfileCompletionChecklist({
    super.key,
    required this.profile,
    required this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final items = missingProfileItems(profile);
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('profile_completion_checklist'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(NETokens.radiusMd),
        border: Border.all(color: NETokens.borderDefault),
        boxShadow: NETokens.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Complete your health profile',
            style: GoogleFonts.manrope(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: NETokens.primary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Optional details you skipped — add any time to make guidance more personal. Everything here is saved only to your account.',
            style: GoogleFonts.manrope(
              fontSize: 12,
              color: NETokens.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          for (final item in items)
            Semantics(
              button: true,
              label: 'Add ${item.label}',
              child: InkWell(
                key: Key('completion_item_${item.route}'),
                onTap: () => onNavigate(item.route),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      const Icon(Icons.add_circle_outline_rounded,
                          size: 18, color: NETokens.emerald),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          item.label,
                          style: GoogleFonts.manrope(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: NETokens.primary,
                          ),
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded,
                          size: 18, color: NETokens.textMuted),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
