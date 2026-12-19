// ==============================================================================
// Nutrient Earth — Onboarding Analytics (privacy-conscious)
// Funnel events for the 2-screen onboarding + progressive personalization.
// PRIVACY CONTRACT: events carry step ids and COUNTS ONLY — never emails,
// goals text, conditions, allergies, measurements, or any health answers.
// Delivery is a structured debug log today; swap the sink for the product
// analytics backend when one is wired (single seam, see _emit).
// ==============================================================================

import 'package:flutter/foundation.dart';

class OnboardingAnalytics {
  OnboardingAnalytics._();

  static void _emit(String event, [Map<String, Object?> props = const {}]) {
    final safeProps = <String, Object?>{
      for (final e in props.entries)
        e.key: (e.value is num || e.value is bool) ? e.value : e.key,
    };
    debugPrint('[OnboardingAnalytics] $event $safeProps');
  }

  static void started() => _emit('onboarding_started');

  static void goalSelected({required int goalCount}) =>
      _emit('onboarding_goal_selected', {'goal_count': goalCount});

  static void stepViewed(String stepId) =>
      _emit('onboarding_step_viewed', {'step': stepId});

  static void skipped(String screenId) =>
      _emit('onboarding_skipped', {'screen': screenId});

  static void completed({required bool safetyAnswered}) => _emit(
        'onboarding_completed',
        {'safety_answered': safetyAnswered},
      );

  static void firstHomeViewed() => _emit('first_home_viewed');

  static void firstAiInteraction() => _emit('first_ai_interaction');

  static void firstRecommendationViewed() =>
      _emit('first_recommendation_viewed');

  static void firstActionCompleted() => _emit('first_action_completed');

  static void notificationPermissionRequested() =>
      _emit('notification_permission_requested');

  static void notificationPermissionResult({required bool accepted}) => _emit(
        accepted
            ? 'notification_permission_accepted'
            : 'notification_permission_declined',
      );
}
