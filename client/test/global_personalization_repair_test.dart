import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nutrient_earth_client/core/domain/ai_gateway/model_router.dart';
import 'package:nutrient_earth_client/core/domain/input_gateway/universal_input_descriptor.dart';
import 'package:nutrient_earth_client/core/domain/orchestration/universal_question_service.dart';
import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/services/memory/personal_health_memory_service.dart';
import 'package:nutrient_earth_client/core/services/orchestration/central_intelligence_orchestrator.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/core/services/research_persistence_service.dart';
import 'package:nutrient_earth_client/core/services/search/universal_intelligence_search_engine.dart';
import 'package:nutrient_earth_client/core/services/summary/doctor_summary_service.dart';
import 'package:nutrient_earth_client/core/services/task_repository.dart';
import 'package:nutrient_earth_client/features/chat/state/chat_stream_notifier.dart';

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
}

class _FakeProfileRepository implements ProfileRepository {
  UserProfileContext? profile;
  int fetchCalls = 0;

  _FakeProfileRepository(this.profile);

  @override
  Future<UserProfileContext?> getCurrentUserProfile({String? explicitUserId}) async {
    fetchCalls++;
    return profile;
  }

  @override
  UserProfileContext? getCachedProfileSync(String? userId) => profile;

  @override
  Future<bool> saveUserProfile(UserProfileContext p) async {
    profile = p;
    return true;
  }

  @override
  Future<bool> updateAvatar({required String skinTone, Map<String, dynamic>? avatarConfig}) async =>
      true;

  @override
  Future<bool> clearCacheForUser(String userId) async {
    profile = null;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  ChatStreamNotifier makeNotifier(_FakeProfileRepository repo, _DelayedOrchestrator orch) {
    final summaryProfileRepo = SupabaseProfileRepository(prefs: prefs);
    final memoryService = SupabasePersonalHealthMemoryService(prefs: prefs);
    return ChatStreamNotifier(
      profileRepo: repo,
      persistenceService: ResearchPersistenceService.instance,
      memoryService: memoryService,
      summaryService:
          DoctorSummaryService(profileRepo: summaryProfileRepo, memoryService: memoryService),
      taskRepo: const SupabaseTaskRepository(),
      orchestrator: orch,
    );
  }

  UserProfileContext profile({
    String name = 'Amina Rahman',
    int age = 34,
    DateTime? dob,
  }) =>
      UserProfileContext(
        userId: 'user-1',
        displayName: name,
        age: age,
        dateOfBirth: dob,
      );

  group('Own-profile identity questions (notifier, production path)', () {
    test('stored name and age are returned without calling the model', () async {
      final repo = _FakeProfileRepository(profile());
      final orch = _DelayedOrchestrator();
      final notifier = makeNotifier(repo, orch);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final accepted = await notifier.sendMessage('What is my name and age?');

      expect(accepted, isTrue);
      final text = notifier.state.messages.last.text;
      expect(text, contains('Amina Rahman'));
      expect(text, contains('34'));
      expect(orch.calls, 0, reason: 'identity answers are deterministic/local, never retrieved or modeled');
      notifier.dispose();
    });

    test('age is calculated deterministically from date of birth', () async {
      final dob = DateTime(1990, 6, 15);
      final repo = _FakeProfileRepository(profile(age: 99, dob: dob));
      final orch = _DelayedOrchestrator();
      final notifier = makeNotifier(repo, orch);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await notifier.sendMessage('How old am i?');

      final now = DateTime.now();
      var expected = now.year - dob.year;
      if (now.month < dob.month || (now.month == dob.month && now.day < dob.day)) {
        expected--;
      }
      final text = notifier.state.messages.last.text;
      expect(text, contains('makes you $expected years old'));
      expect(text, isNot(contains('lists your age as 99')));
      expect(orch.calls, 0);
      notifier.dispose();
    });

    test('missing age is reported honestly without fabrication', () async {
      final repo = _FakeProfileRepository(profile(age: 0));
      final orch = _DelayedOrchestrator();
      final notifier = makeNotifier(repo, orch);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await notifier.sendMessage('What is my age?');

      final text = notifier.state.messages.last.text;
      expect(text, contains("couldn't find your age"));
      expect(text, contains('Amina Rahman'));
      notifier.dispose();
    });

    test('placeholder name is treated as missing, not answered', () async {
      final repo = _FakeProfileRepository(profile(name: 'User', age: 30));
      final orch = _DelayedOrchestrator();
      final notifier = makeNotifier(repo, orch);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await notifier.sendMessage('What is my name?');

      final text = notifier.state.messages.last.text;
      expect(text, contains("couldn't find a name stored"));
      expect(text, isNot(contains('Your name in your saved profile is User')));
      notifier.dispose();
    });

    test('updated profile is reflected in the next answer (fresh fetch)', () async {
      final repo = _FakeProfileRepository(profile(name: 'First Name', age: 30));
      final orch = _DelayedOrchestrator();
      final notifier = makeNotifier(repo, orch);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await notifier.sendMessage('What is my name and age?');
      expect(notifier.state.messages.last.text, contains('First Name'));

      repo.profile = profile(name: 'Changed Name', age: 31);
      await notifier.sendMessage('What is my name and age?');

      final text = notifier.state.messages.last.text;
      expect(text, contains('Changed Name'));
      expect(text, contains('31'));
      expect(text, isNot(contains('First Name')));
      notifier.dispose();
    });

    test('no authorized profile yields an honest unavailable answer', () async {
      final repo = _FakeProfileRepository(null);
      final orch = _DelayedOrchestrator();
      final notifier = makeNotifier(repo, orch);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await notifier.sendMessage('What is my name and age?');

      final text = notifier.state.messages.last.text;
      expect(text, contains("don't have your profile available"));
      expect(orch.calls, 0);
      notifier.dispose();
    });
  });

  group('Identity question detection', () {
    test('matches self-identity questions only', () {
      expect(UniversalQuestionService.isOwnProfileIdentityQuestion('What is my name?'), isTrue);
      expect(
          UniversalQuestionService.isOwnProfileIdentityQuestion('What is my name and age?'), isTrue);
      expect(UniversalQuestionService.isOwnProfileIdentityQuestion('How old am i?'), isTrue);
      expect(UniversalQuestionService.isOwnProfileIdentityQuestion('What is your name?'), isFalse);
      expect(
          UniversalQuestionService.isOwnProfileIdentityQuestion('How much protein should i eat?'),
          isFalse);
      expect(
          UniversalQuestionService.isOwnProfileIdentityQuestion('What is my protein goal?'),
          isFalse);
    });
  });

  group('Engine own-profile branch', () {
    test('executeSearch answers name and age from the stored profile', () async {
      final engine = DefaultUniversalIntelligenceSearchEngine(modelRouter: AIModelRouter());
      final answer = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText('What is my name and age?'),
        userProfile: profile(),
      );
      expect(answer.detailedExplanation, contains('Amina Rahman'));
      expect(answer.detailedExplanation, contains('34'));
      expect(answer.evidence.citations, isEmpty);
    });
  });

  group('Profile repository account isolation', () {
    test('cached profile for one account is never served to another', () async {
      final repo = SupabaseProfileRepository(prefs: prefs);
      final a = UserProfileContext(userId: 'iso-user-a', displayName: 'User A', age: 41);
      expect(await repo.saveUserProfile(a), isTrue);

      final forB = await repo.getCurrentUserProfile(explicitUserId: 'iso-user-b');
      expect(forB, isNull);
      expect(repo.getCachedProfileSync('iso-user-b'), isNull);

      final forA = await repo.getCurrentUserProfile(explicitUserId: 'iso-user-a');
      expect(forA?.displayName, 'User A');

      // No authenticated user context at all: fail closed.
      expect(await repo.getCurrentUserProfile(), isNull);
    });
  });
}
