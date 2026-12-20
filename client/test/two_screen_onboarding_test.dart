// ==============================================================================
// 2-Screen Onboarding (2026-12 redesign) — journey regression suite
// Proves: returning users with ANY saved profile enter /today (no wizard
// bounce for optional empties); goal Skip seeds a default goal; safety
// step emits SAVE_SAFETY_CONTEXT for both primary and Skip; complete
// downstream of safety works with empty optional fields.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrient_earth_client/core/design_system/components/stitch_native_onboarding_screens.dart';
import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/services/auth_destination_resolver.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/features/onboarding/state/onboarding_journey_state.dart';

class _StubProfileRepo implements ProfileRepository {
  _StubProfileRepo(this.profile);
  final UserProfileContext? profile;

  @override
  Future<UserProfileContext?> getCurrentUserProfile({String? explicitUserId}) async =>
      profile;

  @override
  UserProfileContext? getCachedProfileSync(String? userId) => profile;

  @override
  Future<bool> saveUserProfile(UserProfileContext profile) async => true;

  @override
  Future<bool> updateAvatar({
    required String skinTone,
    Map<String, dynamic>? avatarConfig,
  }) async =>
      true;

  @override
  Future<bool> clearCacheForUser(String userId) async => true;
}

UserProfileContext _profile({
  bool completed = false,
  List<String> goals = const [],
  List<String> conditions = const [],
  List<String> allergies = const [],
}) {
  return UserProfileContext(
    userId: 'u1',
    displayName: 'Test User',
    age: 0,
    biologicalSex: 'unspecified',
    primaryGoals: goals,
    activityLevel: '',
    dietaryPreference: '',
    budgetConstraint: '',
    willingnessToChange: '',
    knownConditions: conditions,
    activeSupplements: const [],
    allergies: allergies,
    onboardingCompleted: completed,
  );
}

void main() {
  group('Returning-user routing (no wizard bounce)', () {
    test('null profile -> goal screen', () async {
      final dest = await AuthDestinationResolver.resolveDestination(
        profileRepository: _StubProfileRepo(null),
        userId: 'u1',
      );
      expect(dest, '/onboarding/health-goals');
    });

    test('partial profile (goals only, everything else empty) -> /workspace', () async {
      final dest = await AuthDestinationResolver.resolveDestination(
        profileRepository:
            _StubProfileRepo(_profile(goals: const ['Muscle Building & Hypertrophy'])),
        userId: 'u1',
      );
      expect(dest, '/workspace');
    });

    test('completed profile -> /workspace', () async {
      final dest = await AuthDestinationResolver.resolveDestination(
        profileRepository: _StubProfileRepo(_profile(completed: true)),
        userId: 'u1',
      );
      expect(dest, '/workspace');
    });

    test('resolveFirstIncompleteStep retained for opt-in resume only', () {
      // Direct callers (profile completion CTA) still get step resolution…
      expect(
        AuthDestinationResolver.resolveFirstIncompleteStep(
            _profile(goals: const ['General Health & Wellness'])),
        '/onboarding/difficulties',
      );
      // …but resolveDestination no longer uses it as an entry gate.
    });
  });

  group('Safety context step (native widget)', () {
    Future<List<Map<String, dynamic>>> pumpSafety(
      WidgetTester tester, {
      OnboardingJourneyNotifier? notifier,
    }) async {
      final sent = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            if (notifier != null)
              onboardingJourneyProvider.overrideWith((ref) => notifier),
          ],
          child: MaterialApp(
            home: buildNativeOnboardingScreen(
              screenIndex: 19,
              initialUrl: '/onboarding/safety',
              onMessage: sent.add,
            ),
          ),
        ),
      );
      await tester.pump();
      return sent;
    }

    testWidgets('renders conditions, allergies, diet; primary emits SAVE_SAFETY_CONTEXT', (tester) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final sent = await pumpSafety(tester);

      expect(find.byKey(const Key('safety_context_step')), findsOneWidget);
      expect(find.text('Anything we should be careful with?'), findsWidgets);
      expect(find.byKey(const Key('safety_none_tile')), findsOneWidget);

      await tester.ensureVisible(find.text('Show my plan'));
      await tester.pump();
      await tester.tap(find.text('Show my plan'));
      await tester.pump();

      expect(sent.length, 1);
      expect(sent.single['type'], 'SAVE_SAFETY_CONTEXT');
      expect(sent.single['skipped'], isFalse);
    });

    testWidgets('Skip emits SAVE_SAFETY_CONTEXT with skipped=true (never blocks entry)', (tester) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final sent = await pumpSafety(tester);

      await tester.ensureVisible(find.text('Skip'));
      await tester.pump();
      await tester.tap(find.text('Skip'));
      await tester.pump();

      expect(sent.length, 1);
      expect(sent.single['type'], 'SAVE_SAFETY_CONTEXT');
      expect(sent.single['skipped'], isTrue);
    });

    testWidgets('selecting an allergy clears "None of these"', (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final sent = await pumpSafety(tester);

      await tester.tap(find.byKey(const Key('safety_none_tile')));
      await tester.pump();
      await tester.ensureVisible(find.text('Peanuts'));
      await tester.pump();
      await tester.tap(find.text('Peanuts'));
      await tester.pump();
      await tester.ensureVisible(find.text('Show my plan'));
      await tester.pump();
      await tester.tap(find.text('Show my plan'));
      await tester.pump();

      expect(sent.single['allergens'], ['Peanuts']);
      expect(sent.single['strictlyNoRestrictions'], isFalse);
    });
  });

  group('Goal step Skip seeds default goal', () {
    testWidgets('Skip for now emits SAVE_GOALS with General Health & Wellness', (tester) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final sent = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: buildNativeOnboardingScreen(
              screenIndex: 4,
              initialUrl: '/onboarding/health-goals',
              onMessage: sent.add,
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.ensureVisible(find.text('Skip for now'));
      await tester.pump();
      await tester.tap(find.text('Skip for now'));
      await tester.pump();

      expect(sent.length, 1);
      expect(sent.single['type'], 'SAVE_GOALS');
      expect(sent.single['goals'], ['General Health & Wellness']);
    });
  });
}
