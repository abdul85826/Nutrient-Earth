import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrient_earth_client/core/domain/health/health_data_types.dart';
import 'package:nutrient_earth_client/core/domain/health/health_platform_adapter.dart';
import 'package:nutrient_earth_client/core/domain/workspace/workspace_models.dart';
import 'package:nutrient_earth_client/core/services/auth_service.dart';
import 'package:nutrient_earth_client/core/services/health/health_integration_service.dart';
import 'package:nutrient_earth_client/core/services/health/unsupported_platform_adapter.dart';
import 'package:nutrient_earth_client/core/services/workspace/conversation_intelligence_service.dart';
import 'package:nutrient_earth_client/core/services/workspace/workspace_repository.dart';
import 'package:nutrient_earth_client/features/chat/domain/chat_message.dart';
import 'package:nutrient_earth_client/features/chat/presentation/intelligence_workspace_screen.dart';
import 'package:nutrient_earth_client/features/chat/presentation/widgets/intelligence_workspace_sidebar.dart';
import 'package:nutrient_earth_client/features/chat/state/chat_stream_notifier.dart';
import 'package:nutrient_earth_client/features/health_sync/presentation/widgets/health_sync_card.dart';
import 'package:nutrient_earth_client/features/health_sync/state/health_sync_state.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/today_drawer.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeAuthService implements AuthService {
  final User? _user;
  _FakeAuthService({User? user}) : _user = user;

  @override
  User? get currentUser => _user;

  @override
  Session? get currentSession => null;

  @override
  bool get isAuthenticated => _user != null;

  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DelayedSearchWorkspaceRepo extends SupabaseWorkspaceRepository {
  Duration delayFor(String q) => Duration.zero;
  final Map<String, Duration> queryDelays = {};

  @override
  Future<List<UniversalSearchResult>> searchEverything({
    required String userId,
    required String query,
    bool includeArchived = false,
    String? category,
    int limit = 20,
    int offset = 0,
  }) async {
    final delay = queryDelays[query.trim().toLowerCase()];
    if (delay != null) {
      await Future.delayed(delay);
    }
    return super.searchEverything(
      userId: userId,
      query: query,
      includeArchived: includeArchived,
      category: category,
      limit: limit,
      offset: offset,
    );
  }
}

class _FakeAdvancedAndroidAdapter
    implements HealthPlatformAdapter, AdvancedHealthPlatformCapabilities {
  @override
  String get platformName => 'android_health_connect';

  bool supported = true;
  bool storeAvailable = true;
  bool updateRequired = false;
  bool allPermissionsGranted = false;
  List<HealthDataType> grantedSubset = const [];
  bool historyAuthorizedValue = false;
  bool backgroundAuthorizedValue = false;
  int readCallCount = 0;
  int incrementalCallCount = 0;
  bool revokeCalled = false;
  HealthIncrementalReadResult nextIncremental = const HealthIncrementalReadResult();
  Duration readDelay = Duration.zero;

  @override
  Future<bool> isPlatformSupported() async => supported;

  @override
  Future<bool> isHealthStoreAvailable() async => storeAvailable;

  @override
  Future<bool> isHealthStoreUpdateRequired() async => updateRequired;

  @override
  Future<void> installHealthStore() async {}

  @override
  Future<bool> checkPermissions(List<HealthDataType> types) async =>
      allPermissionsGranted;

  @override
  Future<bool> requestPermissions(List<HealthDataType> types) async =>
      allPermissionsGranted || grantedSubset.isNotEmpty;

  @override
  Future<List<HealthDataType>> checkGrantedTypes(List<HealthDataType> types) async =>
      allPermissionsGranted ? types : grantedSubset;

  @override
  Future<bool> isAuthorizationUndetermined(List<HealthDataType> types) async =>
      false;

  @override
  Future<bool?> isHistoryAuthorized() async => historyAuthorizedValue;

  @override
  Future<bool> requestHistoryAuthorization() async {
    historyAuthorizedValue = true;
    return true;
  }

  @override
  Future<bool?> isBackgroundAuthorized() async => backgroundAuthorizedValue;

  @override
  Future<bool> requestBackgroundAuthorization() async {
    backgroundAuthorizedValue = true;
    return true;
  }

  @override
  Future<List<HealthRecord>> readRecords({
    required List<HealthDataType> types,
    required DateTime startTime,
    required DateTime endTime,
    String? syncCursor,
  }) async {
    readCallCount++;
    if (readDelay > Duration.zero) {
      await Future.delayed(readDelay);
    }
    return nextIncremental.records;
  }

  @override
  Future<HealthIncrementalReadResult> readIncrementalChanges({
    required List<HealthDataType> types,
    required DateTime fallbackStartTime,
    required DateTime endTime,
    String? syncCursor,
  }) async {
    incrementalCallCount++;
    if (readDelay > Duration.zero) {
      await Future.delayed(readDelay);
    }
    return nextIncremental;
  }

  @override
  Future<void> revokePermissions() async {
    revokeCalled = true;
  }
}

class _FakeIosPrivacyAdapter
    implements HealthPlatformAdapter, AdvancedHealthPlatformCapabilities {
  @override
  String get platformName => 'apple_healthkit';

  int requestCalls = 0;
  List<HealthRecord> records = const [];

  @override
  Future<bool> isPlatformSupported() async => true;

  @override
  Future<bool> isHealthStoreAvailable() async => true;

  @override
  Future<bool> isHealthStoreUpdateRequired() async => false;

  @override
  Future<void> installHealthStore() async {}

  @override
  Future<bool> checkPermissions(List<HealthDataType> types) async => false;

  @override
  Future<bool> isAuthorizationUndetermined(List<HealthDataType> types) async =>
      true; // iOS HealthKit always hides read permission status

  @override
  Future<bool> requestPermissions(List<HealthDataType> types) async {
    requestCalls++;
    return true;
  }

  @override
  Future<List<HealthDataType>> checkGrantedTypes(List<HealthDataType> types) async =>
      types;

  @override
  Future<bool?> isHistoryAuthorized() async => true;

  @override
  Future<bool> requestHistoryAuthorization() async => true;

  @override
  Future<bool?> isBackgroundAuthorized() async => true;

  @override
  Future<bool> requestBackgroundAuthorization() async => true;

  @override
  Future<List<HealthRecord>> readRecords({
    required List<HealthDataType> types,
    required DateTime startTime,
    required DateTime endTime,
    String? syncCursor,
  }) async =>
      records;

  @override
  Future<HealthIncrementalReadResult> readIncrementalChanges({
    required List<HealthDataType> types,
    required DateTime fallbackStartTime,
    required DateTime endTime,
    String? syncCursor,
  }) async =>
      HealthIncrementalReadResult(records: records, nextSyncCursor: 'ios-ts');

  @override
  Future<void> revokePermissions() async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('1. Conversation Intelligence — Titles, Categories & Context Window', () {
    test('Detects generic greetings cleanly vs substantive topic titles & acronyms', () {
      expect(ConversationIntelligenceService.isGenericTitle('hi'), isTrue);
      expect(ConversationIntelligenceService.isGenericTitle('New Chat'), isTrue);
      expect(ConversationIntelligenceService.isGenericTitle('New Health Dialogue'), isTrue);

      expect(
        ConversationIntelligenceService.generateDeterministicTitle('Hello'),
        'New Health Dialogue',
      );
      expect(
        ConversationIntelligenceService.generateDeterministicTitle(
          'What is the difference between magnesium glycinate and oxide?',
        ),
        'Magnesium Glycinate and Oxide',
      );
      expect(
        ConversationIntelligenceService.generateDeterministicTitle(
          'Compare BMI and BMR accuracy with AQI exposure',
        ),
        contains('BMI'),
      );
    });

    test('Categorizes conversations deterministically into <=3 canonical categories', () {
      final cats = ConversationIntelligenceService.classifyCategories(
        'Does ashwagandha reduce evening cortisol and improve deep sleep quality?',
      );
      expect(cats, contains(WorkspaceCategory.herbsAndRemedies));
      expect(cats, contains(WorkspaceCategory.sleepAndBiometrics));
      expect(cats.length, lessThanOrEqualTo(3));

      final emptyFallback = ConversationIntelligenceService.classifyCategories('okay cool thanks');
      expect(emptyFallback, const [WorkspaceCategory.general]);
    });

    test('Builds bounded long-term context window without mutating full history', () {
      final history = List<ChatMessage>.generate(
        16,
        (i) => ChatMessage(
          id: 'm-$i',
          conversationId: 'conv-long',
          role: i.isEven ? ChatRole.user : ChatRole.assistant,
          text: i == 0
              ? 'Earlier note about ashwagandha root extract and salivary cortisol levels in trials.'
              : 'Turn $i detailed evidence summary ${'word ' * 180}',
          timestamp: DateTime(2026, 12, 1, 8, i),
        ),
      );
      final originalLen = history.length;
      final summary = ConversationIntelligenceService.buildRollingSummaryIfNeeded(history);
      expect(summary, isNotNull);
      expect(summary, contains('User previously explored'));

      final bounded = ConversationIntelligenceService.buildBoundedContextWindow(
        messages: history,
        currentQuery: 'How much ashwagandha affects cortisol?',
        existingSummary: summary,
        maxCharsBudget: 6000,
      );

      expect(history.length, originalLen);
      expect(bounded.first['content'], contains('Earlier conversation recap'));
      expect(bounded.any((m) => (m['content'] ?? '').contains('ashwagandha')), isTrue);
      final totalChars = bounded.fold<int>(0, (acc, m) => acc + (m['content']?.length ?? 0));
      expect(totalChars, lessThanOrEqualTo(6000));
    });
  });

  group('2. Full-Text, Content Search, Filtering, Pagination & Cross-Tenant Isolation', () {
    test('Searches conversation titles, message content bodies, categories & ranks correctly', () async {
      final repo = SupabaseWorkspaceRepository();
      final stressConv = await repo.createConversation(
        userId: 'user-a',
        title: 'Stress Management',
        categories: [WorkspaceCategory.sleepAndBiometrics],
      );
      repo.indexMessageForSearch(
        userId: 'user-a',
        conversationId: stressConv.id,
        messageId: 'msg-1',
        content: 'Ashwagandha may help lower morning serum cortisol in stressed adults.',
        isUser: false,
        timestamp: DateTime.now(),
      );

      final cortisolTitleConv = await repo.createConversation(
        userId: 'user-a',
        title: 'Cortisol',
        categories: [WorkspaceCategory.herbsAndRemedies],
      );

      // Search word appearing only inside message body
      final contentHits = await repo.searchEverything(userId: 'user-a', query: 'cortisol');
      expect(contentHits.length, 2);
      // Exact title match outranks content-only match
      expect(contentHits.first.entityId, cortisolTitleConv.id);
      final bodyHit = contentHits.firstWhere((r) => r.entityId == stressConv.id);
      expect(bodyHit.matchedSource, 'message_content');
      expect(bodyHit.snippet.toLowerCase(), contains('cortisol'));

      // Partial & case-insensitive
      final partialHits = await repo.searchEverything(userId: 'user-a', query: 'CORTI');
      expect(partialHits.length, 2);

      // Category filtering narrows search
      final filteredHits = await repo.searchEverything(
        userId: 'user-a',
        query: 'cortisol',
        category: WorkspaceCategory.sleepAndBiometrics,
      );
      expect(filteredHits.length, 1);
      expect(filteredHits.first.entityId, stressConv.id);

      // Archive filtering excludes archived unless includeArchived = true
      await repo.updateConversation(conversationId: stressConv.id, isArchived: true);
      final activeOnly = await repo.searchEverything(userId: 'user-a', query: 'cortisol');
      expect(activeOnly.map((e) => e.entityId), isNot(contains(stressConv.id)));
      final withArchived = await repo.searchEverything(
        userId: 'user-a',
        query: 'cortisol',
        includeArchived: true,
      );
      expect(withArchived.map((e) => e.entityId), contains(stressConv.id));

      // Strict tenant isolation: user-b cannot see user-a conversations or message content
      final tenantBResults = await repo.searchEverything(userId: 'user-b', query: 'cortisol');
      expect(tenantBResults, isEmpty);
      final tenantBConvs = await repo.getConversations(userId: 'user-b', includeArchived: true);
      expect(tenantBConvs, isEmpty);
    });

    test('Pagination returns deterministic slices without duplicates', () async {
      final repo = SupabaseWorkspaceRepository();
      for (var i = 0; i < 5; i++) {
        await repo.createConversation(userId: 'user-page', title: 'Topic $i');
        await Future.delayed(const Duration(milliseconds: 2));
      }

      final page1 = await repo.getConversations(userId: 'user-page', limit: 2, offset: 0);
      final page2 = await repo.getConversations(userId: 'user-page', limit: 2, offset: 2);
      expect(page1.length, 2);
      expect(page2.length, 2);
      expect(page1.map((c) => c.id).toSet().intersection(page2.map((c) => c.id).toSet()), isEmpty);
    });

    test('SQL migration enforces SECURITY INVOKER, search_path, auth.uid() & revokes PUBLIC', () async {
      final migrationFile = File(
        'D:/Documents/NE_App/Nutrient_Earth/supabase/migrations/20261203000001_drawer_search_categories_and_rls.sql',
      );
      expect(migrationFile.existsSync(), isTrue);
      final sql = await migrationFile.readAsString();
      expect(sql, contains('SECURITY INVOKER'));
      expect(sql, contains('SET search_path = public, pg_temp'));
      expect(sql, contains('(SELECT auth.uid())'));
      expect(sql, contains('REVOKE ALL ON FUNCTION public.search_user_conversations'));
      expect(sql, contains('GRANT EXECUTE ON FUNCTION public.search_user_conversations'));
      expect(sql, contains('pg_trgm'));
    });
  });

  group('3. Drawer Widget Lifecycle, Debounce/Stale Guard & History Restoration', () {
    testWidgets('Drawer loads real chats, debounces search & discards stale async responses', (tester) async {
      tester.view.physicalSize = const Size(412, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final delayedRepo = _DelayedSearchWorkspaceRepo();
      delayedRepo.queryDelays['oldquery'] = const Duration(milliseconds: 280);
      delayedRepo.queryDelays['curcumin'] = const Duration(milliseconds: 10);

      final convOld = await delayedRepo.createConversation(
        userId: 'default_user',
        title: 'OldQuery Thread',
      );
      final convNew = await delayedRepo.createConversation(
        userId: 'default_user',
        title: 'Curcumin Bioavailability',
        categories: [WorkspaceCategory.herbsAndRemedies],
      );
      delayedRepo.indexMessageForSearch(
        userId: 'default_user',
        conversationId: convNew.id,
        messageId: 'm-curc',
        content: 'Piperine increases curcumin absorption significantly.',
        isUser: false,
        timestamp: DateTime.now(),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authServiceProvider.overrideWithValue(_FakeAuthService()),
            workspaceRepositoryProvider.overrideWithValue(delayedRepo),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: IntelligenceWorkspaceSidebar(isDrawer: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify zero hardcoded fake user or inquiry fixtures
      expect(find.textContaining('Sarah Jenkins'), findsNothing);
      expect(find.text('Curcumin Bioavailability'), findsOneWidget);
      expect(find.text('OldQuery Thread'), findsOneWidget);

      // Type slow query then immediately overwrite with fast query -> fast wins & stale discards
      final searchField = find.byType(TextField);
      await tester.enterText(searchField, 'oldquery');
      await tester.pump(const Duration(milliseconds: 220)); // fires slow request
      await tester.enterText(searchField, 'piperine');
      await tester.pump(const Duration(milliseconds: 220)); // fires fast request (newer sequence)
      await tester.pump(const Duration(milliseconds: 350)); // wait for both delays to finish
      await tester.pumpAndSettle();

      expect(find.text('Curcumin Bioavailability'), findsOneWidget);
      expect(find.text('OldQuery Thread'), findsNothing);
      expect(convOld.id, isNotEmpty);
    });

    testWidgets('TodayDrawer delegates to live sidebar without Sarah Jenkins mock', (tester) async {
      final repo = SupabaseWorkspaceRepository();
      await repo.createConversation(
        userId: 'default_user',
        title: 'Vitamin D3 Morning Dose',
        categories: [WorkspaceCategory.dietAndNutrition],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authServiceProvider.overrideWithValue(_FakeAuthService()),
            workspaceRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            home: Scaffold(
              drawer: TodayDrawer(
                onNewChat: () {},
                onSelectHistory: (_) {},
                onProfileTap: () {},
              ),
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => Scaffold.of(ctx).openDrawer(),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Sarah Jenkins'), findsNothing);
      expect(find.text('Vitamin D3 Morning Dose'), findsOneWidget);
    });

    testWidgets('Conversation popup menu supports Rename, Edit Categories, Pin, Archive, Restore & Delete', (tester) async {
      final repo = SupabaseWorkspaceRepository();
      final conv = await repo.createConversation(
        userId: 'default_user',
        title: 'Original Chat Title',
        categories: [WorkspaceCategory.general],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authServiceProvider.overrideWithValue(_FakeAuthService()),
            workspaceRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: IntelligenceWorkspaceSidebar(isDrawer: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Original Chat Title'), findsOneWidget);

      // Rename via popup menu
      await tester.tap(find.byIcon(Icons.more_horiz).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Renamed Magnesium Guide');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Renamed Magnesium Guide'), findsOneWidget);

      // Edit Categories via popup menu
      await tester.tap(find.byIcon(Icons.more_horiz).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit categories'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, WorkspaceCategory.herbsAndRemedies));
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(find.text(WorkspaceCategory.herbsAndRemedies), findsWidgets);

      // Archive -> leaves Active view -> visible in Archived view -> Restore
      await tester.tap(find.byIcon(Icons.more_horiz).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Archive'));
      await tester.pumpAndSettle();
      expect(find.text('Renamed Magnesium Guide'), findsNothing);

      await tester.tap(find.text('Archived'));
      await tester.pumpAndSettle();
      expect(find.text('Renamed Magnesium Guide'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_horiz).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore to chats'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Active'));
      await tester.pumpAndSettle();
      expect(find.text('Renamed Magnesium Guide'), findsOneWidget);

      // Delete with confirmation
      await tester.tap(find.byIcon(Icons.more_horiz).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Renamed Magnesium Guide'), findsNothing);
      final remaining = await repo.getConversations(userId: 'default_user', includeArchived: true);
      expect(remaining.where((c) => c.id == conv.id), isEmpty);
    });

    testWidgets('Connected Devices & Health button opens HealthSyncModal cleanly (no dead /profile?tab links)', (tester) async {
      final repo = SupabaseWorkspaceRepository();
      final unsupportedService = HealthIntegrationService(
        adapter: const UnsupportedPlatformAdapter(reason: 'TargetPlatform.windows'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authServiceProvider.overrideWithValue(_FakeAuthService()),
            workspaceRepositoryProvider.overrideWithValue(repo),
            healthSyncStateProvider.overrideWith((ref) => HealthSyncNotifier(unsupportedService)),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: IntelligenceWorkspaceSidebar(isDrawer: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Connected Devices & Health'), findsOneWidget);
      await tester.tap(find.text('Connected Devices & Health'));
      await tester.pumpAndSettle();

      expect(find.text('Native Health Sync'), findsOneWidget);
      expect(find.textContaining('Not available on this host platform'), findsOneWidget);
    });

    test('ChatState hides empty hero when conversation has user messages', () {
      final freshState = ChatState(
        activeConversationId: 'c1',
        messages: const [],
      );
      expect(freshState.isFreshEmptyConversation, isTrue);

      final restoredState = ChatState(
        activeConversationId: 'c2',
        isLoadingHistory: false,
        messages: [
          ChatMessage(
            id: 'u1',
            conversationId: 'c2',
            role: ChatRole.user,
            text: 'What is curcumin?',
            timestamp: DateTime.now(),
          ),
        ],
      );
      expect(restoredState.isFreshEmptyConversation, isFalse);

      final loadingState = freshState.copyWith(isLoadingHistory: true);
      expect(loadingState.isFreshEmptyConversation, isFalse);
      expect(IntelligenceWorkspaceScreen, isNotNull);
    });
  });

  group('4. Health Connect, HealthKit, Wearables & Platform Safety', () {
    test('Android partial permissions, expired changesToken fallback & single-flight lock', () async {
      final androidAdapter = _FakeAdvancedAndroidAdapter()
        ..allPermissionsGranted = false
        ..grantedSubset = [HealthDataType.steps, HealthDataType.heartRate]
        ..readDelay = const Duration(milliseconds: 40)
        ..nextIncremental = HealthIncrementalReadResult(
          cursorExpiredFallbackUsed: true,
          nextSyncCursor: 'hc-token-2',
          deletedRecordIds: const ['deleted-ext-1'],
          records: [
            HealthRecord(
              id: 'r1',
              type: HealthDataType.steps,
              value: 4320,
              unit: 'count',
              recordedAt: DateTime.now(),
              source: HealthDataSourceType.wearable,
              sourcePlatform: 'android_health_connect',
              deviceModel: 'Pixel Watch 3',
              externalRecordId: 'ext-steps-1',
              metadata: const {'source_name': 'Google Fit'},
            ),
          ],
        );

      final service = HealthIntegrationService(adapter: androidAdapter);

      // Trigger two concurrent syncs -> single-flight coalesces into 1 adapter run
      final futures = await Future.wait([
        service.syncHealthData(),
        service.syncHealthData(),
      ]);

      expect(androidAdapter.incrementalCallCount, 1);
      expect(futures[0].success, isTrue);
      expect(futures[1].success, isTrue);
      expect(futures[0].partialPermissions, isTrue);
      expect(futures[0].missingTypes, contains(HealthDataType.sleep));
      expect(futures[0].cursorExpiredFallbackUsed, isTrue);
      expect(futures[0].deletedRecordIds, contains('deleted-ext-1'));
      expect(futures[0].metricSources[HealthDataType.steps], 'Google Fit');
    });

    test('iOS HealthKit undetermined read permissions never falsely fail as permissionDenied', () async {
      final iosAdapter = _FakeIosPrivacyAdapter();
      final service = HealthIntegrationService(adapter: iosAdapter);

      final res = await service.syncHealthData();
      expect(res.success, isTrue);
      expect(res.failureReason, isNot(HealthSyncFailureReason.permissionDenied));
      expect(res.isAuthorizationUndetermined, isTrue);
      expect(iosAdapter.requestCalls, 1);

      // Pause & Disconnect lifecycle
      await service.setSyncEnabled(false);
      final pausedRes = await service.syncHealthData();
      expect(pausedRes.success, isFalse);
      expect(pausedRes.failureReason, HealthSyncFailureReason.syncPaused);

      await service.disconnect();
      final disconnectedRes = await service.syncHealthData();
      expect(disconnectedRes.success, isFalse);
      expect(disconnectedRes.failureReason, HealthSyncFailureReason.disconnected);
    });

    testWidgets('HealthSyncCard handles UnsupportedPlatform (Windows/Web) & iOS privacy without overflow', (tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final unsupportedService = HealthIntegrationService(
        adapter: const UnsupportedPlatformAdapter(reason: 'TargetPlatform.windows'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            healthSyncStateProvider.overrideWith(
              (ref) => HealthSyncNotifier(unsupportedService),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: HealthSyncCard()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Not available on this host platform'), findsOneWidget);
      expect(find.text('Unavailable'), findsOneWidget);
    });
  });

  group('5. Performance Benchmarks — Long-Term Context & Large Search Cache', () {
    test('Measures bounded context compression and 500-conversation search latency', () async {
      // A. Context compression benchmark
      final longMsgs = List<ChatMessage>.generate(
        40,
        (i) => ChatMessage(
          id: 'bm-$i',
          conversationId: 'conv-bm',
          role: i.isEven ? ChatRole.user : ChatRole.assistant,
          text: 'Clinical note $i discussing magnesium bisglycinate and sleep latency. ' * 25,
          timestamp: DateTime(2026, 12, 1, 10, i),
        ),
      );
      final rawChars = longMsgs.fold<int>(0, (acc, m) => acc + m.text.length);
      final ctxWatch = Stopwatch()..start();
      final summary = ConversationIntelligenceService.buildRollingSummaryIfNeeded(longMsgs);
      final bounded = ConversationIntelligenceService.buildBoundedContextWindow(
        messages: longMsgs,
        currentQuery: 'How does magnesium affect sleep latency?',
        existingSummary: summary,
      );
      ctxWatch.stop();
      final boundedChars = bounded.fold<int>(0, (acc, m) => acc + (m['content']?.length ?? 0));

      // B. 500-conversation / 2,000-message cache search benchmark
      final repo = SupabaseWorkspaceRepository();
      for (var i = 0; i < 500; i++) {
        final conv = await repo.createConversation(
          userId: 'bench-user',
          title: 'Health Topic #$i',
          categories: [WorkspaceCategory.general],
        );
        for (var j = 0; j < 4; j++) {
          repo.indexMessageForSearch(
            userId: 'bench-user',
            conversationId: conv.id,
            messageId: 'm-$i-$j',
            content: i == 377 && j == 2
                ? 'Target biomarker homocysteine methylation pathway folate'
                : 'General nutrition entry $i turn $j baseline fiber protein',
            isUser: j.isEven,
            timestamp: DateTime.now(),
          );
        }
      }

      final searchWatch = Stopwatch()..start();
      final hits = await repo.searchEverything(userId: 'bench-user', query: 'homocysteine');
      searchWatch.stop();

      // ignore: avoid_print
      print(
        '[BENCHMARK] Context Window: rawChars=$rawChars -> boundedChars=$boundedChars '
        'in ${ctxWatch.elapsedMicroseconds}us; 500-conv/2000-msg search in ${searchWatch.elapsedMilliseconds}ms',
      );

      expect(boundedChars, lessThanOrEqualTo(6000));
      expect(boundedChars, lessThan(rawChars ~/ 4));
      expect(hits.length, 1);
      expect(hits.first.title, 'Health Topic #377');
      expect(searchWatch.elapsedMilliseconds, lessThan(500));
    });
  });
}
