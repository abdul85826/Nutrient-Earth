// ==============================================================================
// Health checklist + Botanical Library smoke tests.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/features/botanical/presentation/botanical_library_screen.dart';
import 'package:nutrient_earth_client/features/health/presentation/widgets/profile_completion_checklist.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ProfileCompletionChecklist', () {
    testWidgets('shows only missing progressive fields and navigates', (tester) async {
      final profile = UserProfileContext(
        userId: 'usr_checklist',
        displayName: 'Sam',
        age: 34,
        primaryGoals: const ['Energy'],
        dietaryPreference: 'vegan',
        activityLevel: 'Lightly active',
        // eatingRoutine, sleepQuality, knowledgeLevel, heightCm missing
      );
      String? tappedRoute;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProfileCompletionChecklist(
              profile: profile,
              onNavigate: (route) => tappedRoute = route,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Complete your health profile'), findsOneWidget);
      expect(find.text('Eating routine'), findsOneWidget);
      expect(find.text('Sleep patterns'), findsOneWidget);
      expect(find.text('Evidence depth preference'), findsOneWidget);
      expect(find.text('Height'), findsOneWidget);
      expect(find.text('Dietary pattern'), findsNothing);
      expect(find.text('Daily activity'), findsNothing);

      await tester.tap(find.text('Sleep patterns'));
      await tester.pump();
      expect(tappedRoute, '/onboarding/sleep-patterns');
    });

    testWidgets('renders nothing when profile is complete', (tester) async {
      final profile = UserProfileContext(
        userId: 'usr_complete',
        displayName: 'Sam',
        age: 34,
        primaryGoals: const ['Energy'],
        dietaryPreference: 'vegan',
        activityLevel: 'Lightly active',
        eatingRoutine: 'regular',
        sleepQuality: 'good_consistent',
        knowledgeLevel: 'basics',
        heightCm: 170,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProfileCompletionChecklist(
              profile: profile,
              onNavigate: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Complete your health profile'), findsNothing);
    });
  });

  group('BotanicalLibraryScreen', () {
    testWidgets('renders traditional grains section and search field', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: BotanicalLibraryScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Botanical Library'), findsOneWidget);
      expect(find.byKey(const Key('botanical_search_field')), findsOneWidget);
      expect(find.text('Traditional grains in Nutrient Earth'), findsOneWidget);
      expect(find.textContaining('Eleusine coracana'), findsWidgets);
    });
  });
}
