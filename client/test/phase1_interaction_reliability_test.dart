import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nutrient_earth_client/core/domain/communication/communication_models.dart';
import 'package:nutrient_earth_client/core/services/communication/central_communication_engine.dart';
import 'package:nutrient_earth_client/core/services/lifecycle/installation_lifecycle_service.dart';
import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/services/memory/personal_health_memory_service.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/core/services/research_persistence_service.dart';
import 'package:nutrient_earth_client/core/services/summary/doctor_summary_service.dart';
import 'package:nutrient_earth_client/core/services/task_repository.dart';
import 'package:nutrient_earth_client/features/chat/domain/chat_message.dart';
import 'package:nutrient_earth_client/features/chat/presentation/widgets/chat_message_tile.dart';
import 'package:nutrient_earth_client/features/chat/presentation/widgets/unified_chat_composer.dart';
import 'package:nutrient_earth_client/features/chat/state/chat_stream_notifier.dart';
import 'package:nutrient_earth_client/features/notifications/presentation/widgets/communication_preferences_modal.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/daily_plan_section.dart';
import 'package:nutrient_earth_client/features/today/state/today_state.dart';
import 'package:nutrient_earth_client/core/services/orchestration/central_intelligence_orchestrator.dart';

class _DelayedOrchestrator implements CentralIntelligenceOrchestrator {
  final List<Completer<OrchestratedResponse>> pending = [];
  int calls = 0;

  @override
  OrchestrationPlan planQuery(String query) => throw UnimplementedError();

  @override
  Future<OrchestratedResponse> executeQuery({
    required String query,
    String? userId,
    UserProfileContext? userProfile,
    String? conversationId,
    String? memoryContext,
    List<Map<String, String>> conversationHistory = const [],
  }) async {
    calls++;
    final c = Completer<OrchestratedResponse>();
    pending.add(c);
    return c.future;
  }

  void completeNext(String text) {
    pending.removeAt(0).complete(
          OrchestratedResponse(
            directAnswer: text,
            practicalExplanation: text,
            evidenceConfidence: 'moderate',
            uncertaintyDisclosure: '',
            invokedSpecialists: const [SpecialistCapability.conversational],
          ),
        );
  }
}

class _FakeCommEngine extends DefaultCentralCommunicationEngine {
  _FakeCommEngine() : super(installationService: DefaultInstallationLifecycleService());

  final loadGate = Completer<void>();
  bool updateResult = true;
  int updateCalls = 0;

  @override
  Future<CommunicationPreferencesEntity> getPreferences(String userId) async {
    await loadGate.future;
    return CommunicationPreferencesEntity(
      userId: userId,
      channelPushEnabled: false,
      updatedAt: DateTime.utc(2026, 1, 1),
    );
  }

  @override
  Future<bool> updatePreferences(CommunicationPreferencesEntity preferences) async {
    updateCalls++;
    return updateResult;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  ChatStreamNotifier makeNotifier({
    TaskRepository? taskRepo,
    CentralIntelligenceOrchestrator? orchestrator,
  }) {
    final profileRepo = SupabaseProfileRepository(prefs: prefs);
    final memoryService = SupabasePersonalHealthMemoryService(prefs: prefs);
    final summaryService =
        DoctorSummaryService(profileRepo: profileRepo, memoryService: memoryService);
    return ChatStreamNotifier(
      profileRepo: profileRepo,
      persistenceService: ResearchPersistenceService.instance,
      memoryService: memoryService,
      summaryService: summaryService,
      taskRepo: taskRepo ?? const SupabaseTaskRepository(),
      orchestrator: orchestrator,
    );
  }

  Future<void> until(bool Function() cond) async {
    for (var i = 0; i < 400; i++) {
      if (cond()) return;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    fail('condition not met in time');
  }

  group('Generation lifecycle ownership', () {
    test('duplicate submission during generation is rejected (no second provider call)', () async {
      final engine = _DelayedOrchestrator();
      final notifier = makeNotifier(orchestrator: engine);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final first = notifier.sendMessage('Explain how creatine supports cognitive performance in adults');
      await until(() => engine.calls >= 1);
      expect(notifier.state.isGenerating, isTrue);

      final second = await notifier.sendMessage('Explain how creatine supports cognitive performance in adults');
      expect(second, isFalse);
      expect(engine.calls, 1);

      engine.completeNext('protein answer');
      expect(await first, isTrue);
      expect(notifier.state.isGenerating, isFalse);
      notifier.dispose();
    });

    test('Stop prevents late completion from overwriting stopped placeholder', () async {
      final engine = _DelayedOrchestrator();
      final notifier = makeNotifier(orchestrator: engine);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final send = notifier.sendMessage('Explain how creatine supports cognitive performance in adults');
      await until(() => engine.calls >= 1);
      notifier.stopGeneration();
      engine.completeNext('late provider answer');
      await send;

      expect(notifier.state.isGenerating, isFalse);
      expect(notifier.state.messages.last.text, contains('Generation stopped'));
      expect(notifier.state.messages.last.text, isNot(contains('late provider answer')));
      notifier.dispose();
    });

    test('stale finally does not clear newer generation loading state', () async {
      final engine = _DelayedOrchestrator();
      final notifier = makeNotifier(orchestrator: engine);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final first = notifier.sendMessage('Explain how creatine supports cognitive performance in adults');
      await until(() => engine.calls >= 1);
      notifier.stopGeneration();

      final second = notifier.sendMessage('Explain how creatine supports cognitive performance in adults');
      await until(() => engine.calls >= 2);
      expect(notifier.state.isGenerating, isTrue);

      engine.completeNext('stale first answer');
      await first;
      expect(notifier.state.isGenerating, isTrue,
          reason: 'stale finally must not clear the newer generation');

      engine.completeNext('second answer');
      await second;
      expect(notifier.state.isGenerating, isFalse);
      expect(notifier.state.messages.last.text, contains('second answer'));
      notifier.dispose();
    });

    test('New Conversation during generation discards late completion', () async {
      final engine = _DelayedOrchestrator();
      final notifier = makeNotifier(orchestrator: engine);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final send = notifier.sendMessage('Explain how creatine supports cognitive performance in adults');
      await until(() => engine.calls >= 1);
      notifier.startNewConversation();
      engine.completeNext('late answer from old conversation');
      await send;

      expect(notifier.state.messages, isEmpty,
          reason: 'New Conversation clears visible messages to empty state');
      expect(notifier.state.isFreshEmptyConversation, isTrue);
      expect(notifier.state.isGenerating, isFalse);
      notifier.dispose();
    });

    test('loading another conversation invalidates pending generation', () async {
      final engine = _DelayedOrchestrator();
      final notifier = makeNotifier(orchestrator: engine);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final send = notifier.sendMessage(
          'Explain how creatine supports cognitive performance in adults');
      await until(() => engine.calls >= 1);
      final convA = notifier.state.activeConversationId;

      await notifier.loadExistingConversation('conv-b');
      expect(notifier.state.activeConversationId, 'conv-b');
      final bTexts = notifier.state.messages.map((m) => m.text).toList();

      engine.completeNext('late answer from A');
      await send;

      expect(notifier.state.activeConversationId, 'conv-b');
      expect(notifier.state.messages.map((m) => m.text).toList(), bTexts);
      expect(notifier.state.messages.any((m) => m.text.contains('late answer')), isFalse);
      expect(convA, isNot('conv-b'));

      // A fresh send in B still works (stale finally broke nothing).
      final second = notifier.sendMessage(
          'Explain how creatine supports cognitive performance in adults');
      await until(() => engine.calls >= 2);
      engine.completeNext('B answer');
      await second;
      expect(notifier.state.messages.last.text, contains('B answer'));
      notifier.dispose();
    });
  });

  group('Add to Daily Plan dedup', () {
    test('concurrent double-accept creates tasks once; repeat accept adds none', () async {
      final taskRepo = InMemoryTaskRepository();
      final notifier = makeNotifier(taskRepo: taskRepo);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await notifier.sendMessage('Give me a sleep routine plan');
      final assistant = notifier.state.messages.last;
      expect(assistant.actionItems.length, greaterThanOrEqualTo(3));

      final f1 = notifier.acceptAllActionsToDailyPlan(assistant.id);
      final f2 = notifier.acceptAllActionsToDailyPlan(assistant.id);
      final results = await Future.wait([f1, f2]);
      expect(results, containsAll(<bool?>[true, null]));

      final afterFirst = await taskRepo.getDailyTasks(userId: 'default_user');
      expect(afterFirst.length, assistant.actionItems.length);

      final again = await notifier.acceptAllActionsToDailyPlan(assistant.id);
      expect(again, isTrue);
      final afterSecond = await taskRepo.getDailyTasks(userId: 'default_user');
      expect(afterSecond.length, afterFirst.length, reason: 'title dedup prevents duplicates');
      notifier.dispose();
    });

    test('same title at a different scheduled time is not merged away', () async {
      final taskRepo = InMemoryTaskRepository();
      final notifier = makeNotifier(taskRepo: taskRepo);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await notifier.sendMessage('Give me a sleep routine plan');
      final assistant = notifier.state.messages.last;
      final first = assistant.actionItems.first;

      // Pre-existing distinct task: same title, different scheduled time.
      await taskRepo.createTask(DailyPlanTask(
        id: 'pre-existing-distinct-time',
        title: first.title,
        note: 'distinct scheduled instance',
        timeString: '06:00 AM',
      ));

      final result = await notifier.acceptAllActionsToDailyPlan(assistant.id);
      expect(result, isTrue);
      final tasks = await taskRepo.getDailyTasks(userId: 'default_user');
      expect(tasks.length, assistant.actionItems.length + 1);
      expect(tasks.where((t) => t.title == first.title).length, 2);
      notifier.dispose();
    });
  });

  group('Composer acceptance contract', () {
    testWidgets('text is preserved when submission is not accepted', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: UnifiedChatComposer(
              onSubmitted: (_) async => false,
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'do not lose me');
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'do not lose me');
    });

    testWidgets('text clears only after acceptance', (tester) async {
      var submits = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: UnifiedChatComposer(
              onSubmitted: (_) async {
                submits++;
                return true;
              },
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'send me');
      await tester.ensureVisible(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();
      expect(submits, 1);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    });

    testWidgets('draft typed during pending generation survives acceptance', (tester) async {
      final gate = Completer<bool>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: UnifiedChatComposer(
              onSubmitted: (_) => gate.future,
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'first question');
      await tester.ensureVisible(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pump();

      // User types the next draft while acceptance/generation is pending.
      await tester.enterText(find.byType(TextField), 'second draft');
      gate.complete(true);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'second draft',
        reason: 'acceptance must never clear text typed after submission',
      );
    });

    testWidgets('attach/voice actions disabled while generating', (tester) async {
      var cameraTaps = 0;
      var voiceTaps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: UnifiedChatComposer(
              isGenerating: true,
              onSubmitted: (_) async => true,
              onCameraTap: () => cameraTaps++,
              onVoiceTap: () => voiceTaps++,
            ),
          ),
        ),
      );
      final camera = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.add_circle_outline_rounded),
          matching: find.byType(IconButton),
        ),
      );
      expect(camera.onPressed, isNull);
      final mic = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.mic_none_rounded),
          matching: find.byType(IconButton),
        ),
      );
      expect(mic.onPressed, isNull);
      await tester.tap(find.byIcon(Icons.add_circle_outline_rounded));
      await tester.pump();
      expect(cameraTaps, 0);
      expect(voiceTaps, 0);
    });
  });

  group('Clipboard safety', () {
    ChatMessage assistant({bool streaming = false}) => ChatMessage(
          id: 'm1',
          conversationId: 'c1',
          role: ChatRole.assistant,
          text: 'A complete answer.',
          timestamp: DateTime(2026, 1, 1),
          isStreaming: streaming,
        );

    testWidgets('copy is disabled on streaming placeholders', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ChatMessageTile(message: assistant(streaming: true)))),
      );
      final inkWell = tester.widget<InkWell>(
        find.ancestor(of: find.text('Copy'), matching: find.byType(InkWell)),
      );
      expect(inkWell.onTap, isNull);
    });

    testWidgets('copy failure is reported, success only after completion', (tester) async {
      var shouldFail = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData' && shouldFail) {
          throw PlatformException(code: 'unavailable', message: 'no clipboard');
        }
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ChatMessageTile(message: assistant()))),
      );

      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(find.text('Copy failed. Please try again.'), findsOneWidget);
      expect(find.text('Copied response to clipboard'), findsNothing);

      shouldFail = false;
      await tester.pump(const Duration(seconds: 3));
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(find.text('Copied response to clipboard'), findsOneWidget);
    });
  });

  group('Daily plan delete confirmation', () {
    testWidgets('cancel preserves, confirm deletes exactly once', (tester) async {
      var deletes = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DailyPlanSection(
              tasks: const [
                DailyPlanTask(id: 't1', title: 'Morning walk', note: '', timeString: '9:00 AM'),
              ],
              counterLabel: '0 of 1 done',
              onToggleTask: (_) {},
              onDeleteTask: (_) => deletes++,
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text('Delete'));
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete this task?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(deletes, 0);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(deletes, 1);
    });
  });

  group('Communication preferences save integrity', () {
    testWidgets('save disabled while loading; failure preserves selections and stays open',
        (tester) async {
      final engine = _FakeCommEngine();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => CommunicationPreferencesModal.show(
                  ctx,
                  userId: 'u1',
                  communicationEngine: engine,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();

      final saveBtn = find.widgetWithText(ElevatedButton, 'Save Preferences');
      expect(tester.widget<ElevatedButton>(saveBtn).onPressed, isNull,
          reason: 'Save must stay disabled until initial load completes');

      engine.loadGate.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<ElevatedButton>(saveBtn).onPressed, isNotNull);

      // Toggle push on (initial default false in fake), then fail the save.
      await tester.tap(find.byType(SwitchListTile).first);
      await tester.pump();
      expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value, isTrue);

      engine.updateResult = false;
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(find.text('Communication Settings'), findsOneWidget, reason: 'modal stays open');
      expect(find.textContaining('Could not save preferences'), findsOneWidget);
      expect(find.text('Communication preferences saved.'), findsNothing);
      expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value, isTrue,
          reason: 'user selection preserved after failed save');

      engine.updateResult = true;
      await tester.tap(saveBtn);
      await tester.pump();
      for (var i = 0; i < 40; i++) {
        if (find.text('Communication preferences saved.').evaluate().isNotEmpty) break;
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.text('Communication preferences saved.'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Communication Settings'), findsNothing, reason: 'modal closes on success');
    });
  });
}
