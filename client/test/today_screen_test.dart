import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nutrient_earth_client/core/design_system/theme.dart';
import 'package:nutrient_earth_client/core/services/diurnal_service.dart';
import 'package:nutrient_earth_client/core/services/streak/streak_engine_service.dart';
import 'package:nutrient_earth_client/core/services/task_repository.dart';
import 'package:nutrient_earth_client/core/services/telemetry_service.dart';
import 'package:nutrient_earth_client/core/services/research_pipeline_service.dart';
import 'package:nutrient_earth_client/core/services/learn_repository.dart';
import 'package:nutrient_earth_client/features/today/state/today_state.dart';
import 'package:nutrient_earth_client/features/today/presentation/today_screen.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/dynamic_greeting_card.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/telemetry_strip.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/daily_plan_section.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/learn_today_section.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/feedback_banner.dart';

Widget createTestHost({
  required Widget child,
  List<Override> overrides = const [],
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: NETheme.lightTheme.copyWith(
        splashFactory: NoSplash.splashFactory,
      ),
      home: child,
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  group('DiurnalService & Greeting Tests', () {
    test('DiurnalService formats morning greeting correctly', () {
      final morningTime = DateTime(2026, 10, 14, 8, 30);
      final context = DiurnalService.getContext(currentTime: morningTime, preferredName: 'Sarah');

      expect(context.formattedDate, 'WEDNESDAY, 14 OCT 2026');
      expect(context.greeting, 'Good morning,\nSarah.');
      expect(context.solarCondition, 'Radiant');
      expect(context.period, DiurnalPeriod.morning);
    });

    test('DiurnalService formats afternoon greeting correctly', () {
      final afternoonTime = DateTime(2026, 10, 14, 14, 15);
      final context = DiurnalService.getContext(currentTime: afternoonTime, preferredName: 'Sarah');

      expect(context.greeting, 'Good afternoon,\nSarah.');
      expect(context.solarCondition, 'Golden hour');
      expect(context.period, DiurnalPeriod.afternoon);
    });

    test('DiurnalService formats evening greeting correctly', () {
      final eveningTime = DateTime(2026, 10, 14, 19, 0);
      final context = DiurnalService.getContext(currentTime: eveningTime, preferredName: 'Sarah');

      expect(context.greeting, 'Good evening,\nSarah.');
      expect(context.solarCondition, 'Dusk');
      expect(context.period, DiurnalPeriod.evening);
    });

    testWidgets('DynamicGreetingCard displays formatted date and greeting text', (tester) async {
      final morningTime = DateTime(2026, 10, 14, 9, 0);
      final diurnal = DiurnalService.getContext(currentTime: morningTime, preferredName: 'Sarah');

      await tester.pumpWidget(
        createTestHost(
          child: Scaffold(
            body: DynamicGreetingCard(diurnal: diurnal),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('WEDNESDAY, 14 OCT 2026'), findsOneWidget);
      expect(find.text('Good morning,\nSarah.'), findsOneWidget);
      expect(find.text("Let's find evidence-based answers for a healthier you."), findsOneWidget);
    });
  });

  group('Telemetry & Metrics Tests', () {
    testWidgets('TelemetryStrip displays time, AQI, temperature, and streak', (tester) async {
      final telemetry = TelemetryData(
        formattedTime: '1:15 PM',
        solarCondition: 'Radiant',
        aqi: 42,
        aqiLabel: 'Good AQI',
        aqiColor: Colors.green,
        temperatureCelsius: 26.0,
        weatherCondition: 'Partly cloudy',
        streakDays: 3,
        streakLabel: 'Keep going',
        observationTime: DateTime.now(),
      );

      await tester.pumpWidget(
        createTestHost(
          child: Scaffold(
            body: TelemetryStrip(telemetry: telemetry),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1:15 PM'), findsOneWidget);
      expect(find.text('Radiant'), findsOneWidget);
      expect(find.text('42'), findsOneWidget);
      expect(find.text('Good AQI'), findsOneWidget);
      expect(find.text('26°C'), findsOneWidget);
      expect(find.text('Partly cloudy'), findsOneWidget);
      expect(find.text('3 days'), findsOneWidget);
      expect(find.text('Keep going'), findsOneWidget);
    });
  });

  group('Daily Plan Interactive Checklist Tests', () {
    testWidgets('DailyPlanSection renders 5 tasks with initial 3 completed and allows toggling', (tester) async {
      int toggledIndex = -1;
      await tester.pumpWidget(
        createTestHost(
          child: Scaffold(
            body: DailyPlanSection(
              counterLabel: '3 of 5 completed',
              goalLabel: 'Endurance Recovery',
              tasks: const [
                DailyPlanTask(
                  id: 't-1',
                  title: 'Morning hydration + mineral electrolyte water',
                  note: 'Replenished fluid deficit upon waking',
                  timeString: '7:30 AM',
                  isCompleted: true,
                ),
                DailyPlanTask(
                  id: 't-2',
                  title: '30-min brisk outdoor run in morning sunlight',
                  note: 'Circadian entrainment + cardiovascular base',
                  timeString: '8:45 AM',
                  isCompleted: true,
                ),
                DailyPlanTask(
                  id: 't-3',
                  title: 'Post-run nutrient recovery meal',
                  note: 'Balanced 30g protein + complex carbohydrates',
                  timeString: '11:30 AM',
                  isCompleted: true,
                ),
                DailyPlanTask(
                  id: 't-4',
                  title: 'Afternoon hydration check (500ml water or herbal tea)',
                  note: 'Sustains cognitive alertness through mid-day dip · 2:00 PM',
                  timeString: '2:00 PM',
                  isCompleted: false,
                  isUpNext: true,
                ),
                DailyPlanTask(
                  id: 't-5',
                  title: 'Balanced fiber-rich dinner + magnesium-rich greens',
                  note: 'Supports overnight recovery and restorative sleep',
                  timeString: '7:00 PM',
                  isCompleted: false,
                ),
              ],
              onToggleTask: (idx) {
                toggledIndex = idx;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Your daily plan'), findsOneWidget);
      expect(find.text('3 of 5 completed'), findsOneWidget);
      expect(find.text('Morning hydration + mineral electrolyte water'), findsOneWidget);
      expect(find.textContaining('Why this routine fits your goals', findRichText: true), findsOneWidget);
      expect(find.text('Goal: Endurance Recovery'), findsOneWidget);

      // Tap task 4 (Afternoon hydration check)
      await tester.tap(find.text('Afternoon hydration check (500ml water or herbal tea)'));
      await tester.pumpAndSettle();

      expect(toggledIndex, 3);
    });
  });

  group('Learn Today Media Grid Tests', () {
    testWidgets('LearnTodaySection displays exactly five text-first Article cards with metadata', (tester) async {
      final items = LearnRepository.getDailyArticlesSync();
      expect(items.length, 5);
      await tester.pumpWidget(
        createTestHost(
          child: Scaffold(
            body: SingleChildScrollView(
              child: LearnTodaySection(
                items: items,
                onItemTap: (item) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Daily articles'), findsOneWidget);
      expect(find.text('See all'), findsNothing);
      expect(find.text('VIDEO'), findsNothing);
      expect(find.text('ARTICLE'), findsNWidgets(5));
      expect(find.byType(Image), findsNothing);
      for (final item in items) {
        expect(find.text(item.title), findsOneWidget);
      }
    });
  });

  group('Feedback Banner Tests', () {
    testWidgets('FeedbackBanner allows typing and submitting feedback', (tester) async {
      String submittedFeedback = '';
      await tester.pumpWidget(
        createTestHost(
          child: Scaffold(
            body: FeedbackBanner(
              onSubmit: (val) {
                submittedFeedback = val;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Share your feedback'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Great evidence companion app!');
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();

      expect(submittedFeedback, 'Great evidence companion app!');
    });
  });

  group('Research Pipeline & Inquiry Processing Tests', () {
    test('ResearchPipelineService synthesizes evidence for sleep inquiry', () async {
      final answer = await ResearchPipelineService.processInquiry(
        query: 'What is the best magnesium for sleep?',
      );

      expect(answer.evidenceBadge, contains('RCT REVIEW'));
      expect(answer.citations.isNotEmpty, isTrue);
      expect(answer.practicalSteps.isNotEmpty, isTrue);
      expect(answer.uncertaintyDisclaimer.isNotEmpty, isTrue);
    });
  });

  group('Master TodayScreen Integration Tests', () {
    testWidgets('TodayScreen renders real empty state cleanly without fabricated Sarah mock data, supports task creation, toggle, and opens drawer', (tester) async {
      final taskRepo = InMemoryTaskRepository();
      final streakService = InMemoryStreakEngineService();
      await tester.pumpWidget(
        createTestHost(
          overrides: [
            taskRepositoryProvider.overrideWithValue(taskRepo),
            streakEngineServiceProvider.overrideWithValue(streakService),
          ],
          child: const TodayScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();

      // Header components: left navigation only — profile/account lives in
      // the left sidebar (no redundant right-side profile button)
      expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
      expect(find.text('Nutrient Earth'), findsOneWidget);
      expect(find.text('EVIDENCE COMPANION'), findsOneWidget);
      expect(find.byIcon(Icons.person_outline_rounded), findsNothing);

      // Zero fabricated prototype identity or fake default streak
      expect(find.textContaining('Sarah'), findsNothing);
      expect(find.text('3 days'), findsNothing);
      expect(find.text('2 of 5 done'), findsNothing);
      expect(find.text('0 days'), findsOneWidget);
      expect(find.text('Fresh start'), findsOneWidget);

      // Section 1: Greeting
      expect(find.text("Let's find evidence-based answers for a healthier you."), findsOneWidget);

      // Section 2: Metrics Strip (no live telemetry in test env:
      // fabricated baseline values must render as unavailable, never as
      // measured AQI/weather)
      expect(find.text('—'), findsWidgets);
      expect(find.text('Unavailable'), findsWidgets);

      // Section 3: No competing global search bar in Today (unified into /workspace)
      expect(find.text('Get answers. Know the evidence. Make better choices.'), findsNothing);
      expect(find.text('How can I start eating healthier?'), findsNothing);
      expect(find.byType(TextField), findsOneWidget,
          reason: 'Only the feedback input should exist on Today (no competing search bar)');

      // Section 4: Daily Plan honest empty state -> Generate from goals -> Toggle completion
      expect(find.text('Your daily plan'), findsOneWidget);
      expect(find.text('0 of 0 done'), findsOneWidget);
      expect(find.text('No daily habits generated yet'), findsOneWidget);

      final generateBtn = find.byKey(const Key('daily_plan_generate_btn'));
      await tester.ensureVisible(generateBtn);
      await tester.pumpAndSettle();
      await tester.tap(generateBtn);
      await tester.pumpAndSettle();

      expect(find.text('0 of 3 done'), findsOneWidget);
      final firstHabit = find.text('Morning Hydration & Mineral Baseline');
      expect(firstHabit, findsOneWidget);
      await tester.ensureVisible(firstHabit);
      await tester.tap(firstHabit);
      await tester.pumpAndSettle();
      expect(find.text('1 of 3 done'), findsOneWidget);

      // Undo uncheck restores 0 of 3 done (scroll the row back into view:
      // completing a task re-layouts the section and the row can leave the
      // 800x600 test viewport, making a bare tap miss)
      await tester.ensureVisible(firstHabit);
      await tester.pumpAndSettle();
      await tester.tap(firstHabit);
      await tester.pumpAndSettle();
      expect(find.text('0 of 3 done'), findsOneWidget);

      // Add Habit validation (empty title shows error instead of silent failure), then create + delete
      final addBtn = find.byKey(const Key('daily_plan_add_btn'));
      await tester.ensureVisible(addBtn);
      await tester.pumpAndSettle();
      await tester.tap(addBtn);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('add_task_confirm_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Please enter a habit title.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('add_task_title_field')),
        'Evening herbal tea check',
      );
      await tester.tap(find.byKey(const Key('add_task_confirm_btn')));
      await tester.pumpAndSettle();

      expect(find.text('0 of 4 done'), findsOneWidget);
      expect(find.text('Evening herbal tea check'), findsOneWidget);

      final deleteBtn = find.byKey(const Key('daily_task_delete_3'));
      await tester.ensureVisible(deleteBtn);
      await tester.pumpAndSettle();
      await tester.tap(deleteBtn);
      await tester.pumpAndSettle();

      // Delete requires confirmation (Phase 1): task survives until confirmed.
      expect(find.text('Delete this task?'), findsOneWidget);
      expect(find.text('Evening herbal tea check'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('0 of 3 done'), findsOneWidget);
      expect(find.text('Evening herbal tea check'), findsNothing);

      // Section 5: Learn Section
      expect(find.text('Daily articles'), findsOneWidget);

      // Section 6: Feedback Footer
      expect(find.text('Share your feedback'), findsOneWidget);

      // Open Navigation Drawer
      final menuFinder = find.byIcon(Icons.menu_rounded);
      await tester.ensureVisible(menuFinder);
      await tester.pumpAndSettle();
      await tester.tap(menuFinder);
      await tester.pumpAndSettle();
      expect(find.text('New Conversation'), findsOneWidget);
      expect(find.text('CONVERSATIONS'), findsOneWidget);
      expect(find.textContaining('Sarah Jenkins'), findsNothing);
    });

    test('TodayNotifier.deleteTask removes task and reconciles streak cleanly', () async {
      final taskRepo = InMemoryTaskRepository({
        'user-del': [
          const DailyPlanTask(
            id: 'del-1',
            title: 'Hydrate',
            note: '250ml',
            timeString: '8:00 AM',
          ),
        ],
      });
      final streakService = InMemoryStreakEngineService();
      final container = ProviderContainer(
        overrides: [
          taskRepositoryProvider.overrideWithValue(taskRepo),
          streakEngineServiceProvider.overrideWithValue(streakService),
        ],
      );
      addTearDown(container.dispose);

      final notifier = TodayNotifier(
        userId: 'user-del',
        taskRepository: taskRepo,
        streakEngineService: streakService,
      );
      await notifier.loadDailyTasks();
      expect(notifier.state.tasks.length, 1);

      await notifier.toggleTask(0);
      expect(notifier.state.tasks.first.isCompleted, isTrue);
      expect(notifier.state.telemetry.streakDays, 1);

      final deleted = await notifier.deleteTask(0);
      expect(deleted, isTrue);
      expect(notifier.state.tasks, isEmpty);
      expect(notifier.state.telemetry.streakDays, 0);
    });
  });
}
