import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:nutrient_earth_client/core/domain/ai_gateway/model_provider.dart';
import 'package:nutrient_earth_client/core/domain/ai_gateway/model_router.dart';
import 'package:nutrient_earth_client/core/domain/input_gateway/universal_input_descriptor.dart';
import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/services/auth_service.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/core/services/search/universal_intelligence_search_engine.dart';
import 'package:nutrient_earth_client/features/onboarding/data/onboarding_storage_service.dart';
import 'package:nutrient_earth_client/features/today/presentation/widgets/research_search_bar.dart';
import 'package:nutrient_earth_client/features/today/state/recommended_questions.dart';
import 'package:nutrient_earth_client/routing/app_router.dart';

// --- Minimal fakes (mirroring supabase_auth_protected_routes_test patterns) ---

class _MockBuildContext extends Fake implements BuildContext {}

class _FakeAuthService implements AuthService {
  User? _user;
  void establishUser(String id) {
    _user = User(
      id: id,
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: DateTime.now().toIso8601String(),
      email: 'tester@nutrientearth.test',
    );
  }

  @override
  User? get currentUser => _user;
  @override
  Session? get currentSession =>
      _user == null ? null : Session(accessToken: 'tok', tokenType: 'bearer', user: _user!);
  @override
  bool get isAuthenticated => _user != null;
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
  @override
  Future<AuthSessionUrlResponse> exchangeCodeForSession(String code) =>
      throw UnimplementedError();
  @override
  Future<void> resendOtp({required String email, OtpType type = OtpType.email, String? captchaToken}) =>
      throw UnimplementedError();
  @override
  Future<void> resetPasswordForEmail({required String email, String? redirectTo, String? captchaToken}) =>
      throw UnimplementedError();
  @override
  Future<AuthResponse> signIn({required String email, required String password, String? captchaToken}) =>
      throw UnimplementedError();
  @override
  Future<bool> signInWithGoogle({String? redirectTo}) => throw UnimplementedError();
  @override
  Future<void> signInWithOtp({required String email, String? redirectTo, String? captchaToken}) =>
      throw UnimplementedError();
  @override
  Future<AuthResponse> verifyOtp({required String email, required String token, OtpType type = OtpType.email, String? captchaToken}) =>
      throw UnimplementedError();
  @override
  Future<void> signOut() async => _user = null;
  @override
  Future<AuthResponse> signUp({required String email, required String password, Map<String, dynamic>? data, String? captchaToken}) =>
      throw UnimplementedError();
  @override
  Future<UserResponse> updatePassword({required String newPassword}) =>
      throw UnimplementedError();
}

class _FakeProfileRepo implements ProfileRepository {
  final bool completed;
  _FakeProfileRepo({required this.completed});
  @override
  Future<bool> updateAvatar({required String skinTone, Map<String, dynamic>? avatarConfig}) async => true;
  @override
  Future<bool> clearCacheForUser(String userId) async => true;
  @override
  UserProfileContext? getCachedProfileSync(String? userId) {
    if (userId == null) return null;
    return UserProfileContext(
      userId: userId,
      displayName: 'Test User',
      age: 30,
      biologicalSex: 'female',
      primaryGoals: const ['longevity'],
      activityLevel: 'moderate',
      dietaryPreference: 'omnivore',
      budgetConstraint: 'moderate',
      willingnessToChange: 'high',
      onboardingCompleted: completed,
    );
  }

  @override
  Future<UserProfileContext?> getCurrentUserProfile({String? explicitUserId}) async =>
      getCachedProfileSync(explicitUserId ?? 'x');
  @override
  Future<bool> saveUserProfile(UserProfileContext profile) async => true;
  Future<bool> markOnboardingCompleted(String userId) async => true;
  Future<bool> clearProfile() async => true;
}

class _FakeStorage extends OnboardingStorageService {
  final bool completed;
  const _FakeStorage({required this.completed});
  @override
  bool get isOnboardingCompleted => completed;
}

class _ThrowingProvider implements AIModelProvider {
  int calls = 0;
  @override
  String get providerId => 'throwing';
  @override
  String get modelName => 'throwing-model';
  @override
  bool get supportsMultimodal => false;
  @override
  Future<AIModelResponse> generateResponse(AIModelRequest request) async {
    calls++;
    return AIModelResponse(
      answerText: 'provider answer for ${request.query}',
      providerId: providerId,
      modelName: modelName,
      latencyMs: 1,
      httpStatus: 200,
    );
  }
}

UserProfileContext _profile({
  String userId = 'user-a',
  List<String> goals = const [],
  List<String> conditions = const [],
}) =>
    UserProfileContext(
      userId: userId,
      displayName: 'Test User',
      age: 30,
      biologicalSex: 'female',
      primaryGoals: goals,
      activityLevel: 'moderate',
      dietaryPreference: 'omnivore',
      budgetConstraint: 'moderate',
      willingnessToChange: 'high',
      knownConditions: conditions,
    );

GoRouterState _state(GoRouter router, String location) {
  final uri = Uri.parse(location);
  return GoRouterState(
    router.configuration,
    uri: uri,
    matchedLocation: uri.path,
    fullPath: uri.path,
    pathParameters: const {},
    pageKey: const ValueKey('test_key'),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('Back navigation never restarts onboarding for completed users', () {
    test('stale cached flag=false + preserved completion signal allows /today', () {
      final auth = _FakeAuthService()..establishUser('user-1');
      final router = createAppRouter(authService: auth);
      final redirect = appRouterRedirect(
        _MockBuildContext(),
        _state(router, '/today'),
        authService: auth,
        profileRepository: _FakeProfileRepo(completed: false),
        storageService: const _FakeStorage(completed: true),
      );
      expect(redirect, isNull, reason: 'completed user must not bounce to onboarding');
    });

    test('genuinely incomplete user (no signal) still routes to onboarding step', () {
      final auth = _FakeAuthService()..establishUser('user-2');
      final router = createAppRouter(authService: auth);
      final redirect = appRouterRedirect(
        _MockBuildContext(),
        _state(router, '/today'),
        authService: auth,
        profileRepository: _FakeProfileRepo(completed: false),
        storageService: const _FakeStorage(completed: false),
      );
      expect(redirect, isNotNull);
      expect(redirect, contains('/onboarding/'));
    });
  });

  group('Personalized recommended questions', () {
    test('muscle goal yields protein/recovery questions', () {
      final qs = recommendedQuestionsForProfile(
        _profile(goals: const ['Build muscle']),
        now: DateTime(2026, 12, 12),
      );
      expect(qs.length, 3);
      expect(qs.join(' ').toLowerCase(), contains('protein'));
    });

    test('sleep goal yields sleep questions', () {
      final qs = recommendedQuestionsForProfile(
        _profile(goals: const ['Improve sleep']),
        now: DateTime(2026, 12, 12),
      );
      expect(qs.join(' ').toLowerCase(), contains('sleep'));
    });

    test('weight goal yields satiety question', () {
      final qs = recommendedQuestionsForProfile(
        _profile(goals: const ['Weight management']),
        now: DateTime(2026, 12, 12),
      );
      expect(qs.join(' ').toLowerCase(), contains('satiety'));
    });

    test('no profile falls back to generic questions', () {
      final qs = recommendedQuestionsForProfile(null, now: DateTime(2026, 12, 12));
      expect(qs.length, 3);
    });

    test('no duplicates and rotation varies by day', () {
      final p = _profile(goals: const ['Build muscle', 'Improve sleep']);
      final a = recommendedQuestionsForProfile(p, now: DateTime(2026, 12, 12));
      final b = recommendedQuestionsForProfile(p, now: DateTime(2026, 12, 13));
      expect(a.toSet().length, a.length);
      expect(a, isNot(b), reason: 'rotation should move the window across days');
    });
  });

  group('Product & own-profile deterministic answers', () {
    late _ThrowingProvider provider;
    late DefaultUniversalIntelligenceSearchEngine engine;

    setUp(() {
      provider = _ThrowingProvider();
      engine = DefaultUniversalIntelligenceSearchEngine(
        modelRouter: AIModelRouter(
          groqProvider: provider,
          geminiProvider: provider,
          openRouterProvider: provider,
          deepSeekProvider: provider,
        ),
      );
    });

    test('personalization question answered without model call', () async {
      final answer = await engine.executeSearch(
        inputDescriptor:
            UniversalInputDescriptor.fromText('How does personalization work in Nutrient Earth?'),
      );
      expect(answer.isConversational, isTrue);
      expect(answer.detailedExplanation.toLowerCase(), contains('consent'));
      expect(provider.calls, 0);
    });

    test('own goal question uses stored profile, not model', () async {
      final answer = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText('What is my main goal?'),
        userProfile: _profile(goals: const ['Build muscle']),
      );
      expect(answer.detailedExplanation, contains('Build muscle'));
      expect(provider.calls, 0);
    });

    test('own goal question without profile does not fabricate', () async {
      final answer = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText('What is my main goal?'),
      );
      expect(answer.detailedExplanation.toLowerCase(), contains('stored'));
      expect(answer.detailedExplanation, isNot(contains('Build muscle')));
      expect(provider.calls, 0);
    });

    test('ordinary science question still reaches the model', () async {
      final answer = await engine.executeSearch(
        inputDescriptor: UniversalInputDescriptor.fromText('What is protein?'),
      );
      expect(provider.calls, greaterThan(0));
      expect(answer.detailedExplanation, contains('provider answer'));
    });
  });

  group('Search bar loading guards', () {
    testWidgets('submit and chips are inert while loading', (tester) async {
      var submits = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ResearchSearchBar(
              isLoading: true,
              onSubmit: (_) => submits++,
              suggestions: const ['Suggested question one'],
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'hello?');
      // While loading the submit affordance is a spinner, not the arrow.
      expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.tap(find.text('Suggested question one'));
      await tester.pump();
      expect(submits, 0);
    });

    testWidgets('submit works when not loading', (tester) async {
      var submits = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ResearchSearchBar(
              isLoading: false,
              onSubmit: (_) => submits++,
              suggestions: const ['Suggested question one'],
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'hello?');
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pump();
      expect(submits, 1);
    });
  });
}
