// ==============================================================================
// Nutrient Earth — Exact Stitch Screen Host Widget
// Directly embeds the authentic, pixel-exact Stitch HTML/CSS/JS screens
// with bidirectional JavaScript bridge connecting to Riverpod & Supabase.
// ==============================================================================

import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../config/app_config.dart';
import '../../../features/onboarding/data/onboarding_storage_service.dart';
import '../../../features/onboarding/state/onboarding_journey_state.dart';
import '../../../features/today/state/today_state.dart';
import '../../services/auth_destination_resolver.dart';
import '../../services/onboarding_analytics.dart';
import '../../services/auth_service.dart';
import '../../services/profile_repository.dart';
import '../../domain/personalization/user_profile_context.dart';
import '../../services/profile_sync_service.dart';
import '../../services/session_cleanup_service.dart';
import '../../services/task_repository.dart';
import '../../services/learn_repository.dart';
import '../tokens/ne_tokens.dart';
import 'back_priority.dart';
import '../../../features/chat/domain/workspace_feature_context.dart';
import '../../../features/chat/presentation/workspace_navigation_helper.dart';
import '../../../features/chat/presentation/widgets/intelligence_workspace_sidebar.dart';
import '../../../features/chat/presentation/widgets/multimodal_intake_sheet.dart';
import '../../../features/today/presentation/widgets/learn_detail_modal.dart';
import '../../../features/auth/presentation/widgets/turnstile_challenge_dialog.dart';
import '../../../features/today/domain/daily_plan_scheduler.dart';
import '../../../features/profile/presentation/widgets/feedback_review_modal.dart';
import '../../../features/workspace/presentation/unified_app_shell.dart';
import 'stitch_view_interface.dart';
import 'stitch_view_selector.dart';

class StitchScreenHostWidget extends ConsumerStatefulWidget {
  final int screenIndex;
  final String? returnTo;
  final String? authMode;
  final void Function(String type, Map<String, dynamic> payload)? onAction;

  const StitchScreenHostWidget({
    super.key,
    required this.screenIndex,
    this.returnTo,
    this.authMode,
    this.onAction,
  });

  /// Test surface mirroring the state watchdog bound (see
  /// [_StitchScreenHostWidgetState.authWatchdogDuration]).
  @visibleForTesting
  static Duration get authWatchdogDurationForTest =>
      _StitchScreenHostWidgetState.authWatchdogDuration;

  @visibleForTesting
  static String previousRouteForScreen(int screenIndex, {String? returnTo}) {
    final safeReturnTo = AuthDestinationResolver.sanitizeReturnTo(returnTo);
    if (safeReturnTo != null) {
      return safeReturnTo;
    }
    switch (screenIndex) {
      case 2:
        return '/';
      case 3:
        return '/';
      case 4:
        // No welcome step anymore: back from goals goes to splash, which
        // re-resolves to sign-in (returning) or authenticated destination.
        return '/splash';
      case 5:
        return '/onboarding/health-goals';
      case 6:
        return '/onboarding/difficulties';
      case 7:
        return '/onboarding/daily-impact';
      case 8:
        return '/onboarding/food-choices';
      case 9:
        return '/onboarding/review-phase1';
      case 10:
        return '/onboarding/personal-details';
      case 11:
        return '/onboarding/body-measurements';
      case 12:
        return '/onboarding/health-concerns';
      case 13:
        return '/onboarding/food-restrictions';
      case 14:
        return '/onboarding/eating-routine';
      case 15:
        return '/onboarding/daily-activity';
      case 16:
        return '/onboarding/sleep-patterns';
      case 17:
        return '/onboarding/knowledge-level';
      case 18:
        return '/today';
      case 19:
        return '/onboarding/health-goals';
      default:
        return '/';
    }
  }

  @override
  ConsumerState<StitchScreenHostWidget> createState() =>
      _StitchScreenHostWidgetState();
}

class _StitchScreenHostWidgetState
    extends ConsumerState<StitchScreenHostWidget> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late final StitchViewPlatform _platformView;
  bool _isAuthenticating = false;
  String _authLoadingMessage = 'Connecting with Google...';
  late final String _initialUrl;
  Timer? _webAuthResetTimer;
  List<LearnItem>? _liveLearnItems;
  String? _liveLearnGoalKey;
  bool _isFetchingLiveLearn = false;

  @override
  void initState() {
    super.initState();
    _platformView = getPlatformStitchView();
    _initialUrl = _computeInitialUrl();
  }

  @override
  void dispose() {
    _webAuthResetTimer?.cancel();
    _cancelAuthWatchdog();
    super.dispose();
  }

  String _friendlyAuthErrorMessage(Object error) {
    final raw = error is AuthException ? error.message : error.toString();
    final lower = raw.toLowerCase();
    if (lower.contains('socketexception') ||
        lower.contains('clientexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('connection closed') ||
        lower.contains('connection refused') ||
        lower.contains('network')) {
      return 'No internet connection. Please check your network and retry.';
    }
    if (lower.contains('captcha')) {
      return 'Security verification check failed or expired. Please complete the Cloudflare challenge and try again.';
    }
    if (lower.contains('invalid login credentials')) {
      return 'Incorrect email or password. Please check your credentials and try again.';
    }
    if (error is AuthException && raw.trim().isNotEmpty) {
      return raw.trim();
    }
    return 'Authentication failed. Please check your connection and try again.';
  }

  Timer? _authWatchdogTimer;

  /// Hard upper bound for any single authentication operation. If the
  /// underlying platform/network future never completes, the watchdog
  /// resets loading and surfaces a recoverable failure instead of trapping
  /// the user on a permanent spinner. Must exceed the service-layer
  /// interactive budget (45s chooser + 30s token exchange) so it never
  /// fires mid-flow; on firing it first reconciles the live Supabase
  /// session — a timeout is never treated as proof auth failed when a
  /// valid session may already exist. Overridable in tests.
  @visibleForTesting
  static Duration authWatchdogDuration = const Duration(seconds: 90);

  /// Session-reconciliation polling after an OAuth return: the native
  /// sign-in future resolving does not guarantee `currentUser` is already
  /// settled (deep-link exchange / auth-state stream may lag), so poll
  /// briefly before declaring failure. Overridable in tests.
  @visibleForTesting
  static Duration sessionPollInterval = const Duration(milliseconds: 250);

  @visibleForTesting
  static int sessionPollAttempts = 40;

  void _armAuthWatchdog(String? failureEventType) {
    _authWatchdogTimer?.cancel();
    _authWatchdogTimer = Timer(authWatchdogDuration, () async {
      if (!mounted || !_isAuthenticating) return;
      // Reconcile before failing: a valid session may already exist even
      // though some awaited future stalled. If so, keep loading cleared
      // only to hand off to routing via the normal transition path.
      final reconciled = _readCurrentAuthUser();
      if (reconciled != null) {
        setState(() => _isAuthenticating = false);
        return;
      }
      setState(() => _isAuthenticating = false);
      const message =
          'Authentication timed out. Please check your connection and try again.';
      if (failureEventType != null) {
        _platformView.sendMessage({'type': failureEventType, 'error': message});
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(message),
          backgroundColor: Color(0xFFBA1A1A),
          duration: Duration(seconds: 4),
        ),
      );
    });
  }

  void _cancelAuthWatchdog() {
    _authWatchdogTimer?.cancel();
    _authWatchdogTimer = null;
  }

  Future<(bool, String?)> _resolveTurnstileTokenIfNeeded({
    String? providedToken,
    required String failureEventType,
    required String actionLabel,
  }) async {
    final clean = providedToken?.trim();
    if (clean != null && clean.isNotEmpty) {
      return (true, clean);
    }
    final siteKey = AppConfig.turnstileSiteKey;
    if (kIsWeb || siteKey.isEmpty || !mounted) {
      return (true, clean);
    }
    final token = await TurnstileChallengeDialog.show(
      context,
      siteKey: siteKey,
      actionLabel: actionLabel,
    );
    if (token == null || token.trim().isEmpty) {
      _platformView.sendMessage({
        'type': failureEventType,
        'error':
            'Security verification cancelled. Please complete the Cloudflare check to continue.',
      });
      if (mounted) {
        setState(() => _isAuthenticating = false);
      }
      return (false, null);
    }
    return (true, token.trim());
  }

  /// Reads the currently settled authenticated user, if any.
  User? _readCurrentAuthUser() {
    try {
      final authService = ref.read(authServiceProvider);
      final user = authService.currentUser;
      return (user != null && authService.isAuthenticated) ? user : null;
    } catch (_) {
      return null;
    }
  }

  /// Polls briefly for the Supabase session to settle after OAuth returns.
  /// Returns null only after the bounded poll budget is exhausted.
  Future<User?> _waitForAuthenticatedUser() async {
    var user = _readCurrentAuthUser();
    if (user != null) return user;
    for (var i = 0; i < sessionPollAttempts; i++) {
      await Future<void>.delayed(sessionPollInterval);
      if (!mounted) return null;
      user = _readCurrentAuthUser();
      if (user != null) return user;
    }
    return null;
  }

  Future<void> _completeAuthenticatedTransition({
    required GoRouter? router,
    required User user,
    required OnboardingJourneyNotifier notifier,
    required ProfileRepository profileRepo,
    required ProfileSyncService profileSync,
    required String loadingLabel,
  }) async {
    if (mounted) {
      setState(() {
        _authLoadingMessage = loadingLabel;
      });
    }
    // Bounded transition: a stalled sync/lookup must never trap the user
    // on the loading overlay after a session already exists. Sync timeout
    // preserves staged data (sync contract returns false without writes);
    // destination timeout falls back to cached profile state.
    try {
      await profileSync
          .synchronizeStagedOnboarding(user: user, notifier: notifier)
          .timeout(const Duration(seconds: 20), onTimeout: () => false);
    } catch (_) {
      // Staged onboarding remains intact for retry; proceed to routing.
    }
    String destination;
    try {
      destination = await AuthDestinationResolver.resolveDestination(
        profileRepository: profileRepo,
        userId: user.id,
        returnTo: widget.returnTo,
      ).timeout(const Duration(seconds: 15));
    } catch (_) {
      final cached = profileRepo.getCachedProfileSync(user.id);
      destination = (cached?.onboardingCompleted ?? false)
          ? '/workspace'
          : AuthDestinationResolver.resolveFirstIncompleteStep(cached);
    }
    router?.go(destination);
  }

  void _navigateBackInFlow() {
    if (!mounted) return;
    // Back priority: keyboard first, then drawer, then flow navigation.
    if (dismissKeyboardIfVisible()) return;
    if (widget.screenIndex == 18 && _scaffoldKey.currentState?.isDrawerOpen == true) {
      _scaffoldKey.currentState?.closeDrawer();
      return;
    }
    if (widget.screenIndex == 3) {
      final safeReturnTo = AuthDestinationResolver.sanitizeReturnTo(widget.returnTo);
      if (safeReturnTo != null) {
        context.go(safeReturnTo);
        return;
      }
      String? mode;
      try {
        mode = GoRouterState.of(context).uri.queryParameters['mode'];
      } catch (_) {}
      if (mode == 'signin') {
        // Back from sign-in: splash re-resolves (authenticated users are
        // forwarded by the router guard; guests land on the goal step).
        context.go('/splash');
      } else {
        final journey = ref.read(onboardingJourneyProvider);
        context.go(
          journey.onboardingFinished || journey.healthGoals.isNotEmpty
              ? '/onboarding/completion'
              : '/splash',
        );
      }
      return;
    }
    if ((widget.screenIndex >= 2 && widget.screenIndex <= 17) ||
        widget.screenIndex == 19) {
      if (widget.screenIndex == 4 &&
          (widget.returnTo == null || widget.returnTo!.isEmpty)) {
        final authService = ref.read(authServiceProvider);
        final user = authService.currentUser;
        final cachedProfile = user != null
            ? ref.read(profileRepositoryProvider).getCachedProfileSync(user.id)
            : null;
        if (authService.isAuthenticated &&
            (cachedProfile == null || !cachedProfile.onboardingCompleted)) {
          SessionCleanupService.confirmAndSignOut(context, ref);
          return;
        }
      }
      context.go(
        StitchScreenHostWidget.previousRouteForScreen(
          widget.screenIndex,
          returnTo: widget.returnTo,
        ),
      );
      return;
    }
    if (context.canPop()) {
      context.pop();
    } else {
      // Home/splash root with no deeper state: exit the app.
      SystemNavigator.pop();
    }
  }

  void _pushTodayStateToScreen18() {
    if (widget.screenIndex != 18 || !mounted) return;
    final todayState = ref.read(todayStateProvider);
    final journey = ref.read(onboardingJourneyProvider);
    final userId = ref.read(authServiceProvider).currentUser?.id;
    final profileName = todayState.userProfile?.displayName.trim() ?? '';
    final journeyName = journey.firstName.trim();
    final resolvedName = (profileName.isNotEmpty &&
            profileName != 'User' &&
            profileName != 'Explorer')
        ? profileName
        : (journeyName.isNotEmpty ? journeyName : '');

    final scheduleSummary = todayState.scheduleSummary;
    final tasksPayload = todayState.tasks
        .map((t) => {
              'id': t.id,
              'title': t.title,
              'time': t.timeString,
              'completed': t.isCompleted,
              'isUpNext': t.isUpNext,
              'status': t.status.name,
              'isMissed': t.isMissed,
              'isSkipped': t.isSkipped,
              'isRescheduled': t.isRescheduled,
              'note': t.note,
            })
        .toList();

    final profile = todayState.userProfile;
    final resolvedHeight = profile?.heightCm ?? journey.heightCm;
    final resolvedWeight = profile?.weightKg ?? (journey.weightSkipped ? null : journey.weightKg);
    final resolvedSex = (profile != null &&
            profile.biologicalSex.trim().isNotEmpty &&
            profile.biologicalSex != 'unspecified')
        ? profile.biologicalSex
        : journey.biologicalSex;

    final effectiveGoals = (profile != null && profile.primaryGoals.isNotEmpty)
        ? profile.primaryGoals
        : journey.healthGoals.toList();
    final effectiveConditions = profile?.knownConditions ?? const <String>[];
    final effectiveDifficulties = (profile != null && profile.difficulties.isNotEmpty)
        ? profile.difficulties
        : journey.difficulties.toList();

    final goalKey = '${effectiveGoals.join(',')}|${effectiveConditions.join(',')}'.toLowerCase();
    if (effectiveGoals.isNotEmpty &&
        _liveLearnGoalKey != goalKey &&
        !_isFetchingLiveLearn) {
      _refreshLiveLearnItems(
        goalKey: goalKey,
        userId: userId ?? 'guest_user',
        goals: effectiveGoals,
        conditions: effectiveConditions,
        difficulties: effectiveDifficulties,
      );
    }

    final currentLearnItems = (_liveLearnGoalKey == goalKey && _liveLearnItems != null)
        ? _liveLearnItems!
        : LearnRepository.getDailyArticlesSync(
            goals: effectiveGoals,
            conditions: effectiveConditions,
            difficulties: effectiveDifficulties,
          );

    _platformView.sendMessage({
      'type': 'SYNC_TODAY_STATE',
      if (userId != null) 'userId': userId,
      'name': resolvedName,
      'tasks': tasksPayload,
      'streakDays': todayState.telemetry.streakDays,
      'streakLabel': todayState.telemetry.streakLabel,
      'hasAvatar': profile?.hasAvatar ?? false,
      if (profile?.skinTone != null) 'skinTone': profile!.skinTone,
      if (resolvedHeight != null) 'heightCm': resolvedHeight,
      if (resolvedWeight != null) 'weightKg': resolvedWeight,
      if (resolvedSex.trim().isNotEmpty && resolvedSex != 'unspecified')
        'biologicalSex': resolvedSex,
      'primaryGoals': effectiveGoals,
      'missedCount': scheduleSummary.missedCount,
      'focusCount': scheduleSummary.focusViews.length,
      'tasksError': todayState.tasksError,
      'learnItems': currentLearnItems.map((i) => i.toJson()).toList(),
    });
  }

  Future<void> _refreshLiveLearnItems({
    required String goalKey,
    required String userId,
    required List<String> goals,
    required List<String> conditions,
    required List<String> difficulties,
  }) async {
    _isFetchingLiveLearn = true;
    try {
      final fetched = await LearnRepository.fetchDailyArticles(
        userId: userId,
        goals: goals,
        conditions: conditions,
        difficulties: difficulties,
      );
      if (!mounted) return;
      _liveLearnGoalKey = goalKey;
      _liveLearnItems = fetched;
      _pushTodayStateToScreen18();
    } finally {
      _isFetchingLiveLearn = false;
    }
  }

  String _computeInitialUrl() {
    final idxStr = widget.screenIndex.toString().padLeft(2, '0');
    final journey = ref.read(onboardingJourneyProvider);
    final params = <String, String>{};

    if (widget.returnTo != null && widget.returnTo!.isNotEmpty) {
      params['returnTo'] = widget.returnTo!;
    }

    if (widget.screenIndex == 3) {
      final siteKey = AppConfig.turnstileSiteKey;
      if (siteKey.isNotEmpty) params['sitekey'] = siteKey;
      if (widget.authMode != null && widget.authMode!.isNotEmpty) {
        params['mode'] = widget.authMode!;
      }
    } else if (widget.screenIndex == 4) {
      if (journey.healthGoals.isNotEmpty) {
        params['goals'] = journey.healthGoals.join(',');
      }
    } else if (widget.screenIndex == 5) {
      if (journey.healthGoals.isNotEmpty) {
        params['goals'] = journey.healthGoals.join(',');
      }
      if (journey.selectedConcernIds.isNotEmpty) {
        params['concerns'] = journey.selectedConcernIds.join(',');
      }
      if (journey.difficulties.isNotEmpty) {
        params['difficulties'] = journey.difficulties.join(',');
      }
      if (journey.difficultiesNote.isNotEmpty) {
        params['note'] = journey.difficultiesNote;
      }
    } else if (widget.screenIndex == 6) {
      if (journey.healthGoals.isNotEmpty) {
        params['goals'] = journey.healthGoals.join(',');
      }
      if (journey.selectedConcernIds.isNotEmpty) {
        params['concerns'] = journey.selectedConcernIds.join(',');
      }
      if (journey.difficulties.isNotEmpty) {
        params['difficulties'] = journey.difficulties.join(',');
      }
      if (journey.dailyImpacts.isNotEmpty) {
        params['impacts'] = jsonEncode(journey.dailyImpacts);
      }
      if (journey.impactFluctuates) {
        params['fluctuates'] = 'true';
      }
      if (journey.dailyImpactsSkipped) {
        params['skipped'] = 'true';
      }
    } else if (widget.screenIndex == 7) {
      if (journey.dietaryPattern.isNotEmpty) {
        params['pattern'] = journey.dietaryPattern;
      }
      if (journey.customDietaryPattern.isNotEmpty) {
        params['custom'] = journey.customDietaryPattern;
      }
      if (journey.foodIntolerances.isNotEmpty) {
        params['intolerances'] = journey.foodIntolerances.join(',');
      }
      if (journey.foodsToAvoid.isNotEmpty) {
        params['avoid'] = journey.foodsToAvoid.join(',');
      }
    } else if (widget.screenIndex == 8) {
      if (journey.healthGoals.isNotEmpty) {
        params['goals'] = journey.healthGoals.join(',');
      }
      if (journey.difficulties.isNotEmpty) {
        params['difficulties'] = journey.difficulties.join(',');
      }
      if (journey.dietaryPattern.isNotEmpty) {
        params['pattern'] = journey.dietaryPattern;
      }
      if (journey.customDietaryPattern.isNotEmpty) {
        params['custom'] = journey.customDietaryPattern;
      }
      if (journey.allergens.isNotEmpty) {
        params['allergens'] = journey.allergens.join(',');
      }
      if (journey.strictlyNoRestrictions) {
        params['strictlyNoRestrictions'] = 'true';
      }
      if (journey.foodIntolerances.isNotEmpty) {
        params['intolerances'] = journey.foodIntolerances.join(',');
      }
      if (journey.foodsToAvoid.isNotEmpty) {
        params['avoid'] = journey.foodsToAvoid.join(',');
      }
      if (journey.dailyImpacts.isNotEmpty) {
        params['impacts'] = jsonEncode(journey.dailyImpacts);
      }
    } else if (widget.screenIndex == 9) {
      if (journey.firstName.isNotEmpty) params['name'] = journey.firstName;
      if (journey.age > 0) params['age'] = journey.age.toString();
      if (journey.biologicalSex.isNotEmpty && journey.biologicalSex != 'unspecified') {
        params['gender'] = journey.biologicalSex;
      }
    } else if (widget.screenIndex == 10) {
      if (journey.heightCm != null) {
        params['heightCm'] = journey.heightCm.toString();
      }
      if (journey.weightKg != null) {
        params['weightKg'] = journey.weightKg.toString();
      }
      params['heightUnit'] = journey.heightUnit;
      params['weightUnit'] = journey.weightUnit;
      if (journey.weightSkipped) params['weightSkipped'] = 'true';
    } else if (widget.screenIndex == 11) {
      if (journey.prioritizedConcerns.isNotEmpty) {
        params['concerns'] = journey.prioritizedConcerns.join(',');
      }
      if (journey.healthGoals.isNotEmpty) {
        params['goals'] = journey.healthGoals.join(',');
      }
    } else if (widget.screenIndex == 12) {
      if (journey.strictlyNoRestrictions) {
        params['strictlyNoRestrictions'] = 'true';
      }
      if (journey.allergens.isNotEmpty) {
        params['allergens'] = journey.allergens.join(',');
      }
      if (journey.customAllergen.isNotEmpty) {
        params['customAllergen'] = journey.customAllergen;
      }
    } else if (widget.screenIndex == 13) {
      if (journey.eatingRoutine.isNotEmpty) {
        params['routine'] = journey.eatingRoutine;
      }
    } else if (widget.screenIndex == 14) {
      if (journey.activityLevel.isNotEmpty) {
        params['level'] = journey.activityLevel;
      }
    } else if (widget.screenIndex == 15) {
      if (journey.sleepQuality.isNotEmpty) {
        params['quality'] = journey.sleepQuality;
      }
    } else if (widget.screenIndex == 16) {
      if (journey.knowledgeLevel.isNotEmpty) {
        params['level'] = journey.knowledgeLevel;
      }
    } else if (widget.screenIndex == 17) {
      if (journey.healthGoals.isNotEmpty) {
        params['goals'] = journey.healthGoals.join(',');
      }
      if (journey.difficulties.isNotEmpty) {
        params['difficulties'] = journey.difficulties.join(',');
      }
      if (journey.dailyImpacts.isNotEmpty) {
        params['impacts'] = jsonEncode(journey.dailyImpacts);
      }
      if (journey.dietaryPattern.isNotEmpty) {
        params['pattern'] = journey.dietaryPattern;
      }
      if (journey.foodIntolerances.isNotEmpty) {
        params['intolerances'] = journey.foodIntolerances.join(',');
      }
      if (journey.foodsToAvoid.isNotEmpty) {
        params['avoid'] = journey.foodsToAvoid.join(',');
      }
      if (journey.firstName.isNotEmpty) params['name'] = journey.firstName;
      if (journey.age > 0) params['age'] = journey.age.toString();
      if (journey.heightCm != null) {
        params['heightCm'] = journey.heightCm.toString();
      }
      if (journey.weightKg != null) {
        params['weightKg'] = journey.weightKg.toString();
      }
      if (journey.prioritizedConcerns.isNotEmpty) {
        params['concerns'] = journey.prioritizedConcerns.join(',');
      }
      if (journey.strictlyNoRestrictions) {
        params['strictlyNoRestrictions'] = 'true';
      }
      if (journey.allergens.isNotEmpty) {
        params['allergens'] = journey.allergens.join(',');
      }
      if (journey.customAllergen.isNotEmpty) {
        params['customAllergen'] = journey.customAllergen;
      }
      if (journey.eatingRoutine.isNotEmpty) {
        params['routine'] = journey.eatingRoutine;
      }
      if (journey.activityLevel.isNotEmpty) {
        params['activity'] = journey.activityLevel;
      }
      if (journey.sleepQuality.isNotEmpty) {
        params['sleep'] = journey.sleepQuality;
      }
      if (journey.knowledgeLevel.isNotEmpty) {
        params['knowledge'] = journey.knowledgeLevel;
      }
    } else if (widget.screenIndex == 18) {
      final profile = ref.read(todayStateProvider).userProfile ??
          ref.read(profileRepositoryProvider).getCachedProfileSync(
                ref.read(authServiceProvider).currentUser?.id,
              );
      if (journey.firstName.trim().isNotEmpty) {
        params['name'] = journey.firstName.trim();
      } else {
        final todayName = profile?.displayName.trim() ?? '';
        if (todayName.isNotEmpty && todayName != 'User') {
          params['name'] = todayName;
        }
      }
      final h = profile?.heightCm ?? journey.heightCm;
      final w = profile?.weightKg ?? (journey.weightSkipped ? null : journey.weightKg);
      final g = (profile != null &&
              profile.biologicalSex.trim().isNotEmpty &&
              profile.biologicalSex != 'unspecified')
          ? profile.biologicalSex
          : journey.biologicalSex;
      if (h != null) params['heightCm'] = h.round().toString();
      if (w != null) params['weightKg'] = w.round().toString();
      if (g.trim().isNotEmpty && g != 'unspecified') params['biologicalSex'] = g;
    }

    final query =
        params.isNotEmpty ? '?${Uri(queryParameters: params).query}' : '';
    return '/stitch/screen_$idxStr/index.html$query';
  }

  @visibleForTesting
  Future<void> handleStitchMessageForTesting(Map<String, dynamic> msg) =>
      _handleStitchMessage(msg);

  Future<void> _handlePostSaveNavigation(String defaultNextRoute) async {
    final authService = ref.read(authServiceProvider);
    final user = authService.currentUser;
    final isEditingProfile = widget.returnTo == '/profile';

    if (isEditingProfile && authService.isAuthenticated && user != null) {
      try {
        final journey = ref.read(onboardingJourneyProvider);
        final profileRepo = ref.read(profileRepositoryProvider);
        final existing =
            await profileRepo.getCurrentUserProfile(explicitUserId: user.id);

        final primaryGoalsList = journey.healthGoals.isNotEmpty
            ? journey.healthGoals.toList()
            : (journey.prioritizedConcerns.isNotEmpty
                ? journey.prioritizedConcerns.toList()
                : (existing?.primaryGoals ?? <String>[]));

        final knownConditionsList = <String>[
          ...journey.difficulties.map((d) => 'Difficulty: $d'),
          ...journey.allergens.map((a) => 'Allergy: $a'),
        ];
        if (journey.customAllergen.trim().isNotEmpty) {
          knownConditionsList.add('Allergy: ${journey.customAllergen.trim()}');
        }

        final profile = UserProfileContext(
          userId: user.id.trim(),
          displayName: journey.firstName.trim().isNotEmpty
              ? journey.firstName.trim()
              : (existing?.displayName ?? 'Explorer'),
          age: journey.age > 0 ? journey.age : (existing?.age ?? 0),
          biologicalSex: (journey.biologicalSex.isNotEmpty &&
                  journey.biologicalSex != 'unspecified')
              ? journey.biologicalSex
              : (existing?.biologicalSex ?? 'unspecified'),
          primaryGoals: primaryGoalsList,
          activityLevel: journey.activityLevel.isNotEmpty
              ? journey.activityLevel
              : (existing?.activityLevel ?? ''),
          dietaryPreference: journey.resolvedDietaryPreference.isNotEmpty
              ? journey.resolvedDietaryPreference
              : (existing?.dietaryPreference ?? ''),
          budgetConstraint: existing?.budgetConstraint ?? '',
          willingnessToChange: existing?.willingnessToChange ?? '',
          knownConditions: knownConditionsList.isNotEmpty
              ? knownConditionsList
              : (existing?.knownConditions ?? const []),
          activeSupplements: existing?.activeSupplements ?? const [],
          allergies: journey.allergens.isNotEmpty
              ? journey.allergens.toList()
              : (existing?.allergies ?? const []),
          heightCm: journey.heightCm ?? existing?.heightCm,
          weightKg: journey.weightSkipped
              ? null
              : (journey.weightKg ?? existing?.weightKg),
          eatingRoutine: journey.eatingRoutine.isNotEmpty
              ? journey.eatingRoutine
              : (existing?.eatingRoutine ?? ''),
          sleepQuality: journey.sleepQuality.isNotEmpty
              ? journey.sleepQuality
              : (existing?.sleepQuality ?? ''),
          knowledgeLevel: journey.knowledgeLevel.isNotEmpty
              ? journey.knowledgeLevel
              : (existing?.knowledgeLevel ?? ''),
          difficulties: journey.difficulties.isNotEmpty
              ? journey.difficulties.toList()
              : (existing?.difficulties ?? const []),
          difficultiesNote: journey.difficultiesNote.isNotEmpty
              ? journey.difficultiesNote
              : (existing?.difficultiesNote ?? ''),
          dailyImpacts: journey.dailyImpacts.isNotEmpty
              ? journey.dailyImpacts
              : (existing?.dailyImpacts ?? const {}),
          onboardingCompleted: true,
          hasAvatar: existing?.hasAvatar ?? false,
          skinTone: existing?.skinTone,
          avatarConfig: existing?.avatarConfig ?? const {},
        );

        await profileRepo.saveUserProfile(profile);
        await ref.read(todayStateProvider.notifier).loadUserProfile();
        await ref.read(todayStateProvider.notifier).loadDailyTasks();
      } catch (e) {
        debugPrint('[StitchScreenHost] Error synchronizing profile update: $e');
      }
    }

    final safeReturnTo = AuthDestinationResolver.sanitizeReturnTo(widget.returnTo);
    final next = safeReturnTo ?? defaultNextRoute;
    if (mounted) context.go(next);
  }

  Map<String, dynamic> _redactLogPayload(Map<String, dynamic> msg) {
    const sensitiveKeys = {
      'password',
      'token',
      'accesstoken',
      'refreshtoken',
      'otp',
      'code',
      'secret',
    };
    return msg.map((k, v) {
      if (sensitiveKeys.contains(k.toLowerCase())) {
        return MapEntry(k, '[REDACTED]');
      }
      if (v is Map<String, dynamic>) {
        return MapEntry(k, _redactLogPayload(v));
      }
      return MapEntry(k, v);
    });
  }

  Future<void> _handleStitchMessage(Map<String, dynamic> msg) async {
    final type = msg['type'] as String? ?? '';
    debugPrint(
        '[StitchScreenHost] Screen ${widget.screenIndex} received: $type => ${_redactLogPayload(msg)}');

    if (widget.onAction != null) {
      widget.onAction!(type, msg);
    }

    final notifier = ref.read(onboardingJourneyProvider.notifier);

    switch (type) {
      case 'NAVIGATE':
        var route = msg['route'] as String?;
        if (route != null && mounted) {
          if (widget.screenIndex == 3 && route.startsWith('/auth')) {
            final targetUri = Uri.tryParse(route);
            final targetMode = targetUri?.queryParameters['mode'] ?? 'signup';
            final safeReturnTo =
                AuthDestinationResolver.sanitizeReturnTo(widget.returnTo);
            if (targetMode == 'signup') {
              final onboardingDone =
                  ref.read(onboardingJourneyProvider).onboardingFinished ||
                      ref.read(onboardingStorageServiceProvider).isOnboardingCompleted;
              if (!onboardingDone) {
                // New account creation follows the onboarding-first path rather than bouncing back to /welcome.
                route = '/onboarding/health-goals';
              } else if (safeReturnTo != null &&
                  !(targetUri?.queryParameters.containsKey('returnTo') ?? false)) {
                route = '/auth?mode=signup&returnTo=${Uri.encodeComponent(safeReturnTo)}';
              }
            } else if (targetMode == 'signin' &&
                safeReturnTo != null &&
                !(targetUri?.queryParameters.containsKey('returnTo') ?? false)) {
              route = '/auth?mode=signin&returnTo=${Uri.encodeComponent(safeReturnTo)}';
            }
          }
          if (widget.screenIndex >= 4 &&
              widget.screenIndex <= 17 &&
              (route == '/today' || route == '/workspace')) {
            final safeReturnTo =
                AuthDestinationResolver.sanitizeReturnTo(widget.returnTo);
            if (safeReturnTo != null) {
              route = safeReturnTo;
            } else {
              final authService = ref.read(authServiceProvider);
              final user = authService.currentUser;
              final cachedProfile = user != null
                  ? ref.read(profileRepositoryProvider).getCachedProfileSync(user.id)
                  : null;
              if (!authService.isAuthenticated ||
                  cachedProfile == null ||
                  !cachedProfile.onboardingCompleted) {
                await ref
                    .read(onboardingStorageServiceProvider)
                    .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
                if (authService.isAuthenticated) {
                  if (mounted) {
                    await SessionCleanupService.confirmAndSignOut(context, ref);
                  }
                  break;
                }
                route = '/onboarding/health-goals';
              }
            }
          }
          if (widget.screenIndex == 1 &&
              route == '/onboarding/health-goals') {
            final authService = ref.read(authServiceProvider);
            if (authService.isAuthenticated) {
              final user = authService.currentUser;
              if (user != null) {
                final profileRepo = ref.read(profileRepositoryProvider);
                final existingProfile = await profileRepo.getCurrentUserProfile(
                    explicitUserId: user.id);
                if (existingProfile != null) {
                  notifier.hydrateFromProfile(existingProfile);
                }
                final dest = await AuthDestinationResolver.resolveDestination(
                  profileRepository: profileRepo,
                  userId: user.id,
                );
                if (mounted) {
                  context.go(dest);
                  break;
                }
              }
            } else {
              // Unauthenticated visitor: restore any active in-flight onboarding progress
              final staged = await ref
                  .read(onboardingStorageServiceProvider)
                  .loadStagedOnboarding();
              if (staged != null && staged.healthGoals.isNotEmpty) {
                notifier.hydrate(staged);
              }
            }
          }
          if (mounted) {
            context.go(route);
          }
        }
        break;

      case 'GOOGLE_SIGN_IN':
      case 'AUTH_GOOGLE':
        if (_isAuthenticating) {
          debugPrint(
              '[StitchScreenHost] Google sign-in already in progress. Ignoring duplicate.');
          break;
        }

        setState(() {
          _isAuthenticating = true;
          _authLoadingMessage = kIsWeb
              ? 'Connecting to Google...'
              : 'Opening Google account chooser...';
        });
        _armAuthWatchdog('GOOGLE_AUTH_FAILED');

        final router = GoRouter.maybeOf(context);
        final profileSync = ref.read(profileSyncServiceProvider);
        final profileRepo = ref.read(profileRepositoryProvider);

        try {
          final authService = ref.read(authServiceProvider);

          final success = await authService.signInWithGoogle();

          if (kIsWeb) {
            if (!success) {
              _webAuthResetTimer?.cancel();
              if (mounted) {
                setState(() {
                  _isAuthenticating = false;
                });
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Google sign-in could not start. Please retry or use email code.'),
                    duration: Duration(seconds: 3),
                    backgroundColor: Color(0xFFBA1A1A),
                  ),
                );
              }
              return;
            }
            if (mounted) {
              setState(() {
                _authLoadingMessage = 'Redirecting to Google...';
              });
              _webAuthResetTimer?.cancel();
              _webAuthResetTimer = Timer(const Duration(seconds: 10), () {
                if (mounted && _isAuthenticating) {
                  setState(() {
                    _isAuthenticating = false;
                  });
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                          'Google redirect did not complete in this tab. Please retry or sign in with email.'),
                      duration: Duration(seconds: 4),
                      backgroundColor: Color(0xFF38675A),
                    ),
                  );
                }
              });
            }
          } else {
            // Native Mobile (Android & iOS)
            if (!success) {
              // User cancelled native account chooser
              if (mounted) {
                setState(() {
                  _isAuthenticating = false;
                });
                _platformView.sendMessage({
                  'type': 'GOOGLE_AUTH_FAILED',
                  'error': 'Google sign-in was cancelled.',
                });
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Google sign-in was cancelled.'),
                    duration: Duration(seconds: 2),
                    backgroundColor: Color(0xFF38675A),
                  ),
                );
              }
              return;
            }

            // Successfully authenticated on mobile. The synchronous
            // currentUser read can lag the auth-state stream / deep-link
            // exchange, so reconcile with bounded polling before deciding.
            // A null here NEVER means "authentication failed" — it means
            // the browser fallback launched and the session arrives via
            // deep link; keep waiting on the same bounded poll so the
            // return is handled in-app instead of stranding the user.
            if (mounted) {
              setState(() {
                _authLoadingMessage = 'Confirming your sign-in...';
              });
            }
            final user = await _waitForAuthenticatedUser();
            if (user != null) {
              await _completeAuthenticatedTransition(
                router: router,
                user: user,
                notifier: notifier,
                profileRepo: profileRepo,
                profileSync: profileSync,
                loadingLabel: 'Opening your personal plan...',
              );
            } else if (mounted) {
              // Session still not settled after the bounded poll: surface a
              // recoverable failure (never an indefinite spinner). The
              // watchdog remains armed as a second bound.
              setState(() {
                _isAuthenticating = false;
              });
              _platformView.sendMessage({
                'type': 'GOOGLE_AUTH_FAILED',
                'error':
                    'We could not confirm your sign-in yet. Please tap Continue with Google again — if you already signed in, reopen the app and your session will be restored.',
              });
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                      'We could not confirm your sign-in yet. Please try again.'),
                  duration: Duration(seconds: 4),
                  backgroundColor: Color(0xFFBA1A1A),
                ),
              );
            }
          }
        } on AuthException catch (ae) {
          if (mounted) {
            setState(() {
              _isAuthenticating = false;
            });
            _platformView.sendMessage({
              'type': 'GOOGLE_AUTH_FAILED',
              'error': ae.message,
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Row(
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Expanded(child: Text(ae.message)),
                  ],
                ),
                backgroundColor: const Color(0xFFBA1A1A),
                duration: const Duration(seconds: 4),
              ),
            );
          }
        } catch (e) {
          if (mounted) {
            setState(() {
              _isAuthenticating = false;
            });
            _platformView.sendMessage({
              'type': 'GOOGLE_AUTH_FAILED',
              'error': 'Google sign-in failed. Please try again.',
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Row(
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Google sign-in failed: $e')),
                  ],
                ),
                backgroundColor: const Color(0xFFBA1A1A),
                duration: const Duration(seconds: 4),
              ),
            );
          }
        } finally {
          if (mounted && !kIsWeb) {
            setState(() {
              _isAuthenticating = false;
            });
          }
        }
        break;

      case 'EMAIL_SIGN_IN':
      case 'AUTH_EMAIL':
        final email = msg['email'] as String?;
        final captchaToken = msg['captchaToken'] as String?;

        // 1. Validate email structure
        if (email == null || email.trim().isEmpty) {
          _platformView.sendMessage({
            'type': 'EMAIL_SEND_FAILED',
            'error': 'Please enter a valid email address.',
          });
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Please enter a valid email address.'),
                backgroundColor: Color(0xFFBA1A1A),
              ),
            );
          }
          break;
        }

        final cleanEmail = email.trim().toLowerCase();
        final emailRegex = RegExp(
            r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+$");
        if (!emailRegex.hasMatch(cleanEmail) || cleanEmail.length > 254) {
          _platformView.sendMessage({
            'type': 'EMAIL_SEND_FAILED',
            'error': 'Please enter a valid email format (e.g. name@example.com).',
          });
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                    'Please enter a valid email format (e.g. name@example.com).'),
                backgroundColor: Color(0xFFBA1A1A),
              ),
            );
          }
          break;
        }

        // 2. Validate CAPTCHA Token length if provided
        if (captchaToken != null && captchaToken.length > 4096) {
          _platformView.sendMessage({
            'type': 'EMAIL_SEND_FAILED',
            'error': 'Security verification token invalid. Please refresh and retry.',
          });
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                    'Security verification token invalid. Please refresh the page.'),
                backgroundColor: Color(0xFFBA1A1A),
              ),
            );
          }
          break;
        }

        // 3. Duplicate request guard
        if (_isAuthenticating) {
          debugPrint(
              '[StitchScreenHost] Authentication already in progress. Ignoring duplicate request.');
          break;
        }

        setState(() {
          _isAuthenticating = true;
          _authLoadingMessage = 'Sending secure verification code...';
        });
        _armAuthWatchdog('EMAIL_SEND_FAILED');

        try {
          final resolvedCaptcha = await _resolveTurnstileTokenIfNeeded(
            providedToken: captchaToken,
            failureEventType: 'EMAIL_SEND_FAILED',
            actionLabel: 'Verify you are human before requesting a sign-in code.',
          );
          if (!resolvedCaptcha.$1) break;

          final authService = ref.read(authServiceProvider);
          await authService.signInWithOtp(
            email: cleanEmail,
            captchaToken: resolvedCaptcha.$2,
          );
          _platformView.sendMessage({
            'type': 'EMAIL_SENT_SUCCESS',
            'email': cleanEmail,
          });
          if (mounted) {
            setState(() {
              _isAuthenticating = false;
            });
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Verification code & magic link sent! Enter code or tap the email link.'),
                backgroundColor: Color(0xFF0B2B26),
                duration: Duration(seconds: 4),
              ),
            );
          }
        } on AuthException catch (ae) {
          final displayError = _friendlyAuthErrorMessage(ae);
          _platformView.sendMessage({
            'type': 'EMAIL_SEND_FAILED',
            'error': displayError,
          });
          if (mounted) {
            setState(() {
              _isAuthenticating = false;
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Row(
                  children: [
                    const Icon(Icons.info_outline_rounded,
                        color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Expanded(child: Text(displayError)),
                  ],
                ),
                backgroundColor: const Color(0xFFBA1A1A),
                duration: const Duration(seconds: 4),
              ),
            );
          }
        } catch (e) {
          final displayError = _friendlyAuthErrorMessage(e);
          _platformView.sendMessage({
            'type': 'EMAIL_SEND_FAILED',
            'error': displayError,
          });
          if (mounted) {
            setState(() {
              _isAuthenticating = false;
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Row(
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Expanded(child: Text(displayError)),
                  ],
                ),
                backgroundColor: const Color(0xFFBA1A1A),
                duration: const Duration(seconds: 4),
              ),
            );
          }
        } finally {
          if (mounted) {
            setState(() {
              _isAuthenticating = false;
            });
          }
        }
        break;

      case 'VERIFY_OTP':
      case 'AUTH_OTP':
        final email = msg['email'] as String?;
        final token = msg['token'] as String?;
        if (email == null || email.trim().isEmpty || token == null || token.trim().isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Please enter the 6-digit verification code.'),
                backgroundColor: Color(0xFFBA1A1A),
              ),
            );
          }
          break;
        }
        if (_isAuthenticating) break;

        setState(() {
          _isAuthenticating = true;
          _authLoadingMessage = 'Verifying code...';
        });
        _armAuthWatchdog('OTP_VERIFICATION_FAILED');

        final router = GoRouter.maybeOf(context);
        final profileSync = ref.read(profileSyncServiceProvider);
        final profileRepo = ref.read(profileRepositoryProvider);

        try {
          final authService = ref.read(authServiceProvider);
          final cleanEmail = email.trim().toLowerCase();
          final cleanToken = token.trim();
          
          AuthResponse res;
          try {
            res = await authService.verifyOtp(
              email: cleanEmail,
              token: cleanToken,
              type: OtpType.email,
            );
          } on AuthException catch (e) {
            // Fallback for initial signup OTPs which may use OtpType.signup
            if (e.message.toLowerCase().contains('invalid') || e.message.toLowerCase().contains('expired')) {
              try {
                res = await authService.verifyOtp(
                  email: cleanEmail,
                  token: cleanToken,
                  type: OtpType.signup,
                );
              } catch (_) {
                rethrow; // Rethrow original or secondary
              }
            } else {
              rethrow;
            }
          }

          final user = res.user ?? authService.currentUser;
          if (user != null) {
            await _completeAuthenticatedTransition(
              router: router,
              user: user,
              notifier: notifier,
              profileRepo: profileRepo,
              profileSync: profileSync,
              loadingLabel: 'Personalizing your plan...',
            );
          } else {
            _platformView.sendMessage({
              'type': 'OTP_VERIFICATION_FAILED',
              'error': 'Verification did not complete. Please try again.',
            });
          }
        } on AuthException catch (ae) {
          final displayError = _friendlyAuthErrorMessage(ae);
          _platformView.sendMessage({
            'type': 'OTP_VERIFICATION_FAILED',
            'error': displayError,
          });
          if (mounted) {
            setState(() {
              _isAuthenticating = false;
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(displayError),
                backgroundColor: const Color(0xFFBA1A1A),
              ),
            );
          }
        } catch (e) {
          _platformView.sendMessage({
            'type': 'OTP_VERIFICATION_FAILED',
            'error': 'Verification failed: $e',
          });
          if (mounted) {
            setState(() {
              _isAuthenticating = false;
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Verification failed: $e'),
                backgroundColor: const Color(0xFFBA1A1A),
              ),
            );
          }
        } finally {
          if (mounted) {
            setState(() {
              _isAuthenticating = false;
            });
          }
        }
        break;

      case 'RESEND_OTP':
        final email = msg['email'] as String?;
        if (email == null || email.trim().isEmpty) {
          _platformView.sendMessage({
            'type': 'RESEND_FAILED',
            'error': 'Enter a valid email address to resend your code.',
          });
          break;
        }
        if (_isAuthenticating) break;
        final cleanEmail = email.trim().toLowerCase();
        setState(() {
          _isAuthenticating = true;
          _authLoadingMessage = 'Resending verification code...';
        });
        _armAuthWatchdog('RESEND_FAILED');
        try {
          final resolvedCaptcha = await _resolveTurnstileTokenIfNeeded(
            providedToken: msg['captchaToken'] as String?,
            failureEventType: 'RESEND_FAILED',
            actionLabel: 'Verify you are human before resending your code.',
          );
          if (!resolvedCaptcha.$1) break;
          final authService = ref.read(authServiceProvider);
          await authService.resendOtp(
            email: cleanEmail,
            type: OtpType.email,
            captchaToken: resolvedCaptcha.$2,
          );
          _platformView.sendMessage({'type': 'RESEND_SUCCESS'});
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('New verification code sent to your email.'),
                backgroundColor: Color(0xFF0B2B26),
              ),
            );
          }
        } on AuthException catch (ae) {
          final displayError = _friendlyAuthErrorMessage(ae);
          _platformView.sendMessage({
            'type': 'RESEND_FAILED',
            'error': displayError,
          });
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(displayError),
                backgroundColor: const Color(0xFFBA1A1A),
              ),
            );
          }
        } catch (e) {
          _platformView.sendMessage({
            'type': 'RESEND_FAILED',
            'error': 'Failed to resend code: $e',
          });
        } finally {
          if (mounted) {
            setState(() => _isAuthenticating = false);
          }
        }
        break;

      case 'EMAIL_PASSWORD_SIGN_IN':
      case 'EMAIL_PASSWORD_SIGN_UP':
        final email = (msg['email'] as String?)?.trim().toLowerCase() ?? '';
        final password = msg['password'] as String? ?? '';
        if (email.isEmpty || password.length < 8) {
          _platformView.sendMessage({
            'type': 'PASSWORD_AUTH_FAILED',
            'error': 'Enter a valid email and an 8+ character password.',
          });
          break;
        }
        if (_isAuthenticating) break;
        setState(() {
          _isAuthenticating = true;
          _authLoadingMessage = type == 'EMAIL_PASSWORD_SIGN_IN'
              ? 'Signing in to your account...'
              : 'Creating your account...';
        });
        _armAuthWatchdog('PASSWORD_AUTH_FAILED');
        final router = GoRouter.maybeOf(context);
        final profileSync = ref.read(profileSyncServiceProvider);
        final profileRepo = ref.read(profileRepositoryProvider);
        try {
          final resolvedCaptcha = await _resolveTurnstileTokenIfNeeded(
            providedToken: msg['captchaToken'] as String?,
            failureEventType: 'PASSWORD_AUTH_FAILED',
            actionLabel: type == 'EMAIL_PASSWORD_SIGN_IN'
                ? 'Verify you are human before signing in.'
                : 'Verify you are human before creating your account.',
          );
          if (!resolvedCaptcha.$1) break;
          final authService = ref.read(authServiceProvider);
          final res = type == 'EMAIL_PASSWORD_SIGN_IN'
              ? await authService.signIn(
                  email: email,
                  password: password,
                  captchaToken: resolvedCaptcha.$2,
                )
              : await authService.signUp(
                  email: email,
                  password: password,
                  captchaToken: resolvedCaptcha.$2,
                  data: {
                    if (ref.read(onboardingJourneyProvider).firstName.isNotEmpty)
                      'first_name': ref.read(onboardingJourneyProvider).firstName,
                  },
                );

          final user = res.user ?? authService.currentUser;
          if (res.session == null && type == 'EMAIL_PASSWORD_SIGN_UP') {
            _platformView.sendMessage({
              'type': 'PASSWORD_SIGNUP_CONFIRM_EMAIL',
              'email': email,
              'message':
                  'Check $email for the 6-digit verification code or confirmation link before signing in.',
            });
          } else if (user != null && res.session != null) {
            await _completeAuthenticatedTransition(
              router: router,
              user: user,
              notifier: notifier,
              profileRepo: profileRepo,
              profileSync: profileSync,
              loadingLabel: 'Personalizing your plan...',
            );
          } else {
            // No confirmed session (e.g. pending email confirmation on a
            // sign-in attempt): surface a recoverable failure instead of
            // leaving the widget's busy state stranded.
            _platformView.sendMessage({
              'type': 'PASSWORD_AUTH_FAILED',
              'error':
                  'Sign-in did not complete. Please check your details and try again.',
            });
          }
        } on AuthException catch (ae) {
          final displayError = _friendlyAuthErrorMessage(ae);
          _platformView.sendMessage({
            'type': 'PASSWORD_AUTH_FAILED',
            'error': displayError,
          });
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(displayError),
                backgroundColor: const Color(0xFFBA1A1A),
              ),
            );
          }
        } catch (e) {
          final msgErr = _friendlyAuthErrorMessage(e);
          _platformView.sendMessage({
            'type': 'PASSWORD_AUTH_FAILED',
            'error': msgErr,
          });
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(msgErr),
                backgroundColor: const Color(0xFFBA1A1A),
              ),
            );
          }
        } finally {
          if (mounted) {
            setState(() => _isAuthenticating = false);
          }
        }
        break;

      case 'RESET_PASSWORD':
        final email = (msg['email'] as String?)?.trim().toLowerCase() ?? '';
        if (email.isEmpty) {
          _platformView.sendMessage({
            'type': 'PASSWORD_RESET_FAILED',
            'error': 'Enter your email address first to reset your password.',
          });
          break;
        }
        if (_isAuthenticating) break;
        setState(() {
          _isAuthenticating = true;
          _authLoadingMessage = 'Sending password reset link...';
        });
        _armAuthWatchdog('PASSWORD_RESET_FAILED');
        try {
          final resolvedCaptcha = await _resolveTurnstileTokenIfNeeded(
            providedToken: msg['captchaToken'] as String?,
            failureEventType: 'PASSWORD_RESET_FAILED',
            actionLabel: 'Verify you are human before resetting your password.',
          );
          if (!resolvedCaptcha.$1) break;
          await ref.read(authServiceProvider).resetPasswordForEmail(
                email: email,
                captchaToken: resolvedCaptcha.$2,
              );
          _platformView.sendMessage({'type': 'PASSWORD_RESET_SENT'});
        } on AuthException catch (ae) {
          _platformView.sendMessage({
            'type': 'PASSWORD_RESET_FAILED',
            'error': _friendlyAuthErrorMessage(ae),
          });
        } catch (e) {
          _platformView.sendMessage({
            'type': 'PASSWORD_RESET_FAILED',
            'error': _friendlyAuthErrorMessage(e),
          });
        } finally {
          if (mounted) {
            setState(() => _isAuthenticating = false);
          }
        }
        break;

      case 'SAVE_GOALS':
        final rawGoals = msg['goals'];
        if (rawGoals is List) {
          final goalsSet = rawGoals.map((e) => e.toString()).toSet();
          notifier.setHealthGoals(goalsSet);
          final rawGoalIds = msg['goalIds'];
          if (rawGoalIds is List && rawGoalIds.isNotEmpty) {
            notifier.setSelectedConcernIds(
                rawGoalIds.map((e) => e.toString()).toSet());
          } else {
            notifier.setSelectedConcernIds(goalsSet);
          }
        }
        final diabetesType = msg['diabetesType'] as String?;
        if (diabetesType != null && diabetesType.trim().isNotEmpty) {
          notifier.setQuestionAnswer('diabetesType', diabetesType.trim());
        }
        final customConcern = msg['customConcern'] as String?;
        if (customConcern != null && customConcern.trim().isNotEmpty) {
          notifier.setCustomPrimaryConcern(customConcern.trim());
        }
        await ref
            .read(onboardingStorageServiceProvider)
            .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
        await _handlePostSaveNavigation(
            msg['nextRoute'] as String? ?? '/onboarding/safety');
        break;

      case 'SAVE_SAFETY_CONTEXT':
        // 2-screen onboarding finish: apply optional safety context, then
        // complete (authenticated) or stage + go to auth (unauthenticated).
        final safetyConcerns = msg['concerns'];
        if (safetyConcerns is List) {
          notifier.setPrioritizedConcerns(
              safetyConcerns.map((e) => e.toString()).toSet());
        }
        notifier.setStrictlyNoRestrictions(
            msg['strictlyNoRestrictions'] == true);
        final safetyAllergens = msg['allergens'];
        if (safetyAllergens is List) {
          notifier.setAllergens(
              safetyAllergens.map((e) => e.toString()).toSet());
        }
        final safetyCustomAllergen = msg['customAllergen'] as String?;
        if (safetyCustomAllergen != null) {
          notifier.setCustomAllergen(safetyCustomAllergen);
        }
        final safetyDiet = msg['dietaryPattern'] as String?;
        if (safetyDiet != null && safetyDiet.isNotEmpty) {
          notifier.setDietaryPattern(
            safetyDiet,
            custom: msg['customDietaryPattern'] as String?,
          );
        }
        OnboardingAnalytics.completed(
            safetyAnswered: msg['skipped'] != true);
        // Reuse the canonical completion path (persists profile when
        // authenticated; stages + routes to auth when not).
        _handleStitchMessage({
          'type': 'COMPLETE_ONBOARDING',
          if (msg['nextRoute'] != null) 'nextRoute': msg['nextRoute'],
        });
        break;

      case 'SAVE_DIFFICULTIES':
        final rawDiffs = msg['difficulties'];
        if (rawDiffs is List) {
          notifier.setDifficulties(rawDiffs.map((e) => e.toString()).toSet());
        }
        final note = msg['note'] as String?;
        if (note != null) {
          notifier.setDifficultiesNote(note);
        }
        await ref
            .read(onboardingStorageServiceProvider)
            .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
        await _handlePostSaveNavigation(
            msg['nextRoute'] as String? ?? '/onboarding/daily-impact');
        break;

      case 'SAVE_DAILY_IMPACTS':
      case 'SAVE_STEP_06':
        try {
          final isSkipped =
              msg['skipped'] == true || msg['dailyImpactsSkipped'] == true;
          if (isSkipped) {
            notifier.setDailyImpactsSkipped(true);
            notifier.setDailyImpacts({});
            notifier.setImpactFluctuates(false);
          } else {
            notifier.setDailyImpactsSkipped(false);
            final rawImpacts = msg['impacts'] ?? msg['dailyImpacts'];
            if (rawImpacts is Map) {
              final parsed = <String, int>{};
              rawImpacts.forEach((k, v) {
                if (v is num) {
                  parsed[k.toString()] = v.toInt();
                } else if (v is String) {
                  final parsedRating = int.tryParse(v.trim());
                  // Non-numeric ratings (e.g. "not_sure") stay unrated:
                  // never fabricate a mid-scale score the user did not give.
                  if (parsedRating != null) {
                    parsed[k.toString()] = parsedRating;
                  }
                }
              });
              notifier.setDailyImpacts(parsed);
            }
            if (msg.containsKey('impactFluctuates')) {
              notifier.setImpactFluctuates(msg['impactFluctuates'] == true);
            }
          }
          await ref
              .read(onboardingStorageServiceProvider)
              .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
          await _handlePostSaveNavigation(
              msg['nextRoute'] as String? ?? '/onboarding/food-choices');
        } catch (e) {
          debugPrint('[StitchScreenHost] Error saving daily impacts: $e');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Failed to save impact assessment: $e'),
                backgroundColor: const Color(0xFFBA1A1A),
                duration: const Duration(seconds: 4),
              ),
            );
          }
        }
        break;

      case 'SAVE_FOOD_CHOICES':
      case 'SAVE_STEP_07':
        final pattern =
            msg['dietaryPattern'] ?? msg['pattern'] ?? msg['dietPattern'];
        if (pattern is String && pattern.isNotEmpty) {
          final customVal = (msg['customDietaryPattern'] ??
                  msg['customDiet'] ??
                  msg['custom'])
              ?.toString()
              .trim();
          notifier.setDietaryPattern(
            pattern,
            custom: pattern.trim().toLowerCase() == 'other'
                ? (customVal ?? '')
                : '',
          );
        }
        final strictlyNoAllergies = msg['strictlyNoRestrictions'] == true;
        final rawAllergens = msg['allergens'] ?? msg['allergyList'];
        if (rawAllergens is List) {
          notifier.setAllergens(
              rawAllergens.map((e) => e.toString()).toSet());
        }
        final customAllergen =
            (msg['customAllergen'] ?? msg['customAllergens']) as String?;
        if (customAllergen != null && customAllergen.isNotEmpty) {
          notifier.setCustomAllergen(customAllergen);
        }
        if (strictlyNoAllergies) {
          notifier.setStrictlyNoRestrictions(true);
        } else if ((rawAllergens is List && rawAllergens.isNotEmpty) ||
            (customAllergen != null && customAllergen.trim().isNotEmpty)) {
          notifier.setStrictlyNoRestrictions(false);
        }
        final rawIntolerances = msg['foodIntolerances'] ?? msg['intolerances'];
        if (rawIntolerances is List) {
          notifier.setFoodIntolerances(
              rawIntolerances.map((e) => e.toString()).toSet());
        }
        final rawAvoid = msg['foodsToAvoid'] ?? msg['avoid'];
        if (rawAvoid is List) {
          notifier.setFoodsToAvoid(rawAvoid.map((e) => e.toString()).toSet());
        }
        if (msg['skipped'] == true || pattern is! String || pattern.isEmpty) {
          notifier.skipStep(7);
        }
        await ref
            .read(onboardingStorageServiceProvider)
            .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
        await _handlePostSaveNavigation(
            msg['nextRoute'] as String? ?? '/onboarding/review-phase1');
        break;

      case 'CONFIRM_PHASE1':
      case 'SAVE_STEP_08':
      case 'SAVE_AND_NAVIGATE':
        notifier.setPhase1Reviewed(true);
        await ref
            .read(onboardingStorageServiceProvider)
            .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
        await _handlePostSaveNavigation(
            msg['nextRoute'] as String? ?? '/onboarding/personal-details');
        break;

      case 'SAVE_PERSONAL_DETAILS':
      case 'SAVE_STEP_09':
        final name = msg['name'] as String? ?? '';
        // Never fabricate an age: unparsable/missing stays unset (0).
        final rawAge = msg['age'];
        final age = rawAge is num
            ? rawAge.toInt()
            : (rawAge is String ? int.tryParse(rawAge.trim()) ?? 0 : 0);
        final gender = (msg['gender'] ?? msg['biologicalSex']) as String? ?? 'unspecified';
        notifier.setPersonalDetails(name: name, age: age, biologicalSex: gender);
        await ref
            .read(onboardingStorageServiceProvider)
            .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
        await _handlePostSaveNavigation(
            msg['nextRoute'] as String? ?? '/onboarding/body-measurements');
        break;

      case 'SAVE_MEASUREMENTS':
      case 'SAVE_STEP_10':
      case 'SAVE_BODY_MEASUREMENTS':
        double? parseDouble(dynamic v) {
          if (v is num) return v.toDouble();
          if (v is String) return double.tryParse(v.trim());
          return null;
        }

        final weightSkipped = msg['weightSkipped'] == true;
        final heightUnit = (msg['heightUnit'] as String?) ??
            ((msg.containsKey('heightFt') || msg.containsKey('heightIn'))
                ? 'ft'
                : 'cm');
        final weightUnit = (msg['weightUnit'] as String?) ??
            ((msg.containsKey('weight') && !msg.containsKey('weightKg'))
                ? 'lb'
                : 'kg');
        double? heightCm = parseDouble(msg['heightCm']);
        if (heightCm == null) {
          final ft = parseDouble(msg['heightFt']);
          final inches = parseDouble(msg['heightIn']) ?? 0;
          if (ft != null && ft > 0) {
            heightCm = ((ft * 12) + inches) * 2.54;
          }
        }
        double? weightKg = weightSkipped ? null : parseDouble(msg['weightKg']);
        if (!weightSkipped && weightKg == null) {
          final rawWt = parseDouble(msg['weight']);
          if (rawWt != null && rawWt > 0) {
            weightKg = weightUnit == 'lb' ? rawWt * 0.45359237 : rawWt;
          }
        }
        notifier.setBodyMeasurements(
          heightCm: heightCm,
          weightKg: weightKg,
          heightUnit: heightUnit,
          weightUnit: weightUnit,
          weightSkipped: weightSkipped,
        );
        await ref
            .read(onboardingStorageServiceProvider)
            .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
        await _handlePostSaveNavigation(
            msg['nextRoute'] as String? ?? '/onboarding/health-concerns');
        break;

      case 'SAVE_CONCERNS':
      case 'SAVE_STEP_11':
      case 'SAVE_HEALTH_CONCERNS':
        final rawConcerns = msg['concerns'] ?? msg['prioritizedConcerns'];
        if (rawConcerns is List) {
          notifier.setPrioritizedConcerns(
              rawConcerns.map((e) => e.toString()).toSet());
        }
        await ref
            .read(onboardingStorageServiceProvider)
            .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
        await _handlePostSaveNavigation(
            msg['nextRoute'] as String? ?? '/onboarding/food-restrictions');
        break;

      case 'SAVE_RESTRICTIONS':
      case 'SAVE_STEP_12':
      case 'SAVE_FOOD_RESTRICTIONS':
        final strictlyNoRestrictions = msg['strictlyNoRestrictions'] == true;
        if (strictlyNoRestrictions) {
          notifier.setStrictlyNoRestrictions(true);
        } else {
          final rawAllergens =
              msg['allergens'] ?? msg['restrictions'] ?? msg['allergyList'];
          if (rawAllergens is List) {
            notifier
                .setAllergens(rawAllergens.map((e) => e.toString()).toSet());
          }
          final customAllergen =
              msg['customAllergen'] as String? ?? msg['custom'] as String?;
          if (customAllergen != null && customAllergen.isNotEmpty) {
            notifier.setCustomAllergen(customAllergen);
          }
        }
        await ref
            .read(onboardingStorageServiceProvider)
            .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
        await _handlePostSaveNavigation(
            msg['nextRoute'] as String? ?? '/onboarding/eating-routine');
        break;

      case 'SAVE_EATING_ROUTINE':
      case 'SAVE_STEP_13':
        final routine = (msg['routine'] ?? msg['eatingRoutine']) as String?;
        if (routine != null && routine.isNotEmpty) {
          notifier.setEatingRoutine(routine);
        } else {
          notifier.skipStep(13);
        }
        await ref
            .read(onboardingStorageServiceProvider)
            .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
        await _handlePostSaveNavigation(
            msg['nextRoute'] as String? ?? '/onboarding/daily-activity');
        break;

      case 'SAVE_ACTIVITY_LEVEL':
      case 'SAVE_STEP_14':
      case 'SAVE_DAILY_ACTIVITY':
        final level = (msg['level'] ?? msg['activityLevel']) as String?;
        if (level != null && level.isNotEmpty) {
          notifier.setActivityLevel(level);
        }
        await ref
            .read(onboardingStorageServiceProvider)
            .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
        await _handlePostSaveNavigation(
            msg['nextRoute'] as String? ?? '/onboarding/sleep-patterns');
        break;

      case 'SAVE_SLEEP_QUALITY':
      case 'SAVE_STEP_15':
      case 'SAVE_SLEEP_PATTERNS':
        final quality = (msg['quality'] ?? msg['sleepQuality']) as String?;
        if (quality != null && quality.isNotEmpty) {
          notifier.setSleepQuality(quality);
        } else {
          notifier.skipStep(15);
        }
        await ref
            .read(onboardingStorageServiceProvider)
            .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
        await _handlePostSaveNavigation(
            msg['nextRoute'] as String? ?? '/onboarding/knowledge-level');
        break;

      case 'SAVE_KNOWLEDGE_LEVEL':
      case 'SAVE_STEP_16':
        final level = (msg['level'] ?? msg['knowledgeLevel']) as String?;
        if (level != null && level.isNotEmpty) {
          notifier.setKnowledgeLevel(level);
        } else {
          notifier.skipStep(16);
        }
        await ref
            .read(onboardingStorageServiceProvider)
            .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
        await _handlePostSaveNavigation(
            msg['nextRoute'] as String? ?? '/onboarding/completion');
        break;

      case 'COMPLETE_ONBOARDING':
        final authService = ref.read(authServiceProvider);
        notifier.setOnboardingFinished(true);
        if (!authService.isAuthenticated) {
          // Unauthenticated user finished onboarding questions -> proceed to Screen 03 (Auth Trust Protocol)
          await ref
              .read(onboardingStorageServiceProvider)
              .saveStagedOnboarding(ref.read(onboardingJourneyProvider));
          if (mounted) context.go('/auth?mode=signup');
        } else {
          // Authenticated user completing onboarding
          var completedOk = true;
          try {
            completedOk = await notifier.completeOnboarding(
              auth: authService,
              profileRepo: ref.read(profileRepositoryProvider),
              taskRepo: ref.read(taskRepositoryProvider),
            );
            if (completedOk) {
              await ref.read(todayStateProvider.notifier).loadUserProfile();
              await ref.read(todayStateProvider.notifier).loadDailyTasks();
              await ref
                  .read(onboardingStorageServiceProvider)
                  .clearStagedOnboarding();
            }
          } catch (e) {
            completedOk = false;
            debugPrint('Onboarding completion persistence note: $e');
          }
          if (mounted && completedOk) {
            context.go('/workspace');
          } else if (mounted) {
            _platformView.sendMessage({'type': 'COMPLETE_ONBOARDING_FAILED'});
            final errMsg = ref.read(onboardingJourneyProvider).saveError ??
                'Unable to save your onboarding profile right now. Please try again.';
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(errMsg)),
            );
          }
        }
        break;

      case 'GO_BACK':
        _navigateBackInFlow();
        break;

      case 'SCREEN_READY':
        _pushTodayStateToScreen18();
        break;

      case 'OPEN_MENU':
        if (widget.screenIndex == 18) {
          final shellScope = UnifiedShellScope.maybeOf(context);
          if (shellScope != null) {
            shellScope.openDrawer();
          } else {
            _scaffoldKey.currentState?.openDrawer();
          }
        }
        break;

      case 'LOGO_ACTION':
        if (mounted) context.go('/workspace');
        break;

      case 'OPEN_CAMERA':
        _handleCameraAction(context);
        break;

      case 'OPEN_MIC':
        _handleMicAction(context);
        break;

      case 'VIEW_EVIDENCE':
        final taskId = msg['taskId']?.toString() ?? '';
        final title = msg['title']?.toString() ?? 'Evidence Guidance';
        _handleTaskWorkspaceAction(context, taskId: taskId, title: title, isWhy: false);
        break;

      case 'WHY_TASK_RECOMMENDED':
        final whyTaskId = msg['taskId']?.toString() ?? '';
        final whyTitle = msg['title']?.toString() ?? 'Daily Habit';
        _handleTaskWorkspaceAction(context, taskId: whyTaskId, title: whyTitle, isWhy: true);
        break;

      case 'WHY_ROUTINE':
        _handleWhyRoutineAction(context);
        break;

      case 'OPEN_LEARN_ITEM':
        final itemId = msg['itemId']?.toString() ?? 'vid-01';
        _handleOpenLearnItem(context, itemId);
        break;

      case 'SUBMIT_FEEDBACK':
        final feedback = msg['feedback']?.toString() ?? msg['text']?.toString() ?? '';
        final category = msg['category']?.toString() ?? 'today_banner';
        if (feedback.isNotEmpty) {
          final saved = await ref.read(todayStateProvider.notifier).submitFeedback(
                feedback,
                category: category,
              );
          final errMsg = ref.read(todayStateProvider).feedbackError;
          _platformView.sendMessage({
            'type': 'FEEDBACK_RESULT',
            'saved': saved,
            'message': saved
                ? 'Feedback saved to your research queue.'
                : (errMsg ?? 'Could not save feedback.'),
          });
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  saved
                      ? 'Feedback recorded for the research team.'
                      : (errMsg ?? 'Could not save feedback.'),
                ),
                backgroundColor: saved ? NETokens.emerald : NETokens.error,
                duration: const Duration(seconds: 2),
              ),
            );
          }
        }
        break;

      case 'OPEN_FEEDBACK_HISTORY':
        final uid = ref.read(authServiceProvider).currentUser?.id;
        if (uid == null || uid.trim().isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Sign in to view your submitted feedback queue.'),
              ),
            );
          }
          break;
        }
        await FeedbackReviewModal.show(context, userId: uid);
        break;

      case 'CHAT_PROMPT':
        final text = msg['text'] as String?;
        if (text != null && text.isNotEmpty) {
          _handleChatPromptAction(context, text);
        }
        break;

      case 'TOGGLE_TASK':
        final rawIndex = msg['index'] ?? msg['taskId'];
        final index = rawIndex is int
            ? rawIndex
            : int.tryParse(rawIndex?.toString() ?? '0') ?? 0;
        await ref.read(todayStateProvider.notifier).toggleTask(index);
        break;

      case 'SKIP_TASK':
        final skipIndex = _resolveDailyTaskIndex(msg);
        if (skipIndex >= 0) {
          await ref.read(todayStateProvider.notifier).skipTask(skipIndex);
        }
        break;

      case 'DELETE_TASK':
        final deleteIndex = _resolveDailyTaskIndex(msg);
        if (deleteIndex >= 0) {
          await ref.read(todayStateProvider.notifier).deleteTask(deleteIndex);
        }
        break;

      case 'RESCHEDULE_TASK':
        final reschedIndex = _resolveDailyTaskIndex(msg);
        final inlineSlot = msg['newTimeString']?.toString();
        if (reschedIndex >= 0) {
          if (inlineSlot != null && inlineSlot.trim().isNotEmpty) {
            await ref
                .read(todayStateProvider.notifier)
                .rescheduleTask(reschedIndex, newTimeString: inlineSlot.trim());
          } else {
            await _showRescheduleTaskDialog(context, reschedIndex);
          }
        }
        break;

      case 'GENERATE_DAILY_PLAN':
        await ref.read(todayStateProvider.notifier).generatePlanFromProfile();
        break;

      case 'REFRESH_DAILY_PLAN':
        await ref.read(todayStateProvider.notifier).loadDailyTasks();
        break;

      case 'OPEN_ADD_TASK':
        await _showAddTaskDialog(context);
        break;

      case 'UPDATE_AVATAR':
        final skinTone = msg['skinTone'] as String? ?? msg['tone'] as String? ?? '#E0AC69';
        final rawConfig = msg['avatarConfig'];
        final avatarConfig = (rawConfig is Map<String, dynamic> && rawConfig.isNotEmpty)
            ? rawConfig
            : null;
        await ref.read(todayStateProvider.notifier).updateAvatar(
              skinTone: skinTone,
              avatarConfig: avatarConfig,
            );
        break;

      case 'SPLASH_READY':
      case 'SPLASH_TAP':
        break;

      default:
        final next = msg['nextRoute'] as String?;
        if (next != null && mounted) {
          context.go(next);
        }
        break;
    }
  }

  Future<void> _handleCameraAction(BuildContext context) async {
    await WorkspaceNavigationHelper.launchMultimodalIntoWorkspace(
      context,
      ref,
      mode: MultimodalIntakeMode.mediaOrDocument,
    );
  }

  Future<void> _handleMicAction(BuildContext context) async {
    await WorkspaceNavigationHelper.launchMultimodalIntoWorkspace(
      context,
      ref,
      mode: MultimodalIntakeMode.audioOrVoice,
    );
  }

  void _handleTaskWorkspaceAction(
    BuildContext context, {
    required String taskId,
    required String title,
    required bool isWhy,
  }) {
    final todayState = ref.read(todayStateProvider);
    final match = todayState.tasks.cast<DailyPlanTask?>().firstWhere(
          (t) => t != null && t.id == taskId,
          orElse: () => null,
        );
    final resolvedTitle = match?.title ?? title;
    final featureCtx = WorkspaceFeatureContext.fromDailyAction(
      taskTitle: resolvedTitle,
      timeString: match?.timeString,
      note: match?.note,
      statusLabel: match?.status.name,
      goals: todayState.userProfile?.primaryGoals ?? const [],
    );
    final query = isWhy
        ? 'Why was "$resolvedTitle" recommended for my daily plan?'
        : 'What is the scientific evidence for "$resolvedTitle"?';
    WorkspaceNavigationHelper.askInWorkspace(
      context,
      ref,
      query: query,
      featureContext: featureCtx,
    );
  }

  void _handleWhyRoutineAction(BuildContext context) {
    final goals =
        ref.read(todayStateProvider).userProfile?.primaryGoals ?? const [];
    final goalDesc =
        goals.isNotEmpty ? goals.join(', ') : 'overall metabolic wellness';
    WorkspaceNavigationHelper.askInWorkspace(
      context,
      ref,
      query: 'Why does this daily routine fit my $goalDesc goals?',
      featureContext: WorkspaceFeatureContext.fromDailyAction(
        taskTitle: 'Daily Routine Plan',
        note: 'Routine personalization for $goalDesc',
        goals: goals,
      ),
    );
  }

  void _handleOpenLearnItem(BuildContext context, String itemId) {
    final profile = ref.read(todayStateProvider).userProfile;
    final journey = ref.read(onboardingJourneyProvider);
    final goals = (profile != null && profile.primaryGoals.isNotEmpty)
        ? profile.primaryGoals
        : journey.healthGoals.toList();
    final conditions = profile?.knownConditions ?? const <String>[];
    final difficulties = (profile != null && profile.difficulties.isNotEmpty)
        ? profile.difficulties
        : journey.difficulties.toList();

    final all = [
      if (_liveLearnItems != null) ..._liveLearnItems!,
      ...LearnRepository.getAllKnownItems(
        goals: goals,
        conditions: conditions,
        difficulties: difficulties,
      ),
    ];
    final match = all.firstWhere(
      (item) => item.id == itemId,
      orElse: () => all.first,
    );
    LearnDetailModal.show(
      context,
      match,
      onAskAiTap: () => WorkspaceNavigationHelper.askInWorkspace(
        context,
        ref,
        query: 'Analyze evidence and takeaways for my goals: ${match.title}',
        featureContext: WorkspaceFeatureContext.fromDailyArticle(item: match),
      ),
    );
  }


  void _handleChatPromptAction(BuildContext context, String text) {
    if (text.trim().isEmpty) return;
    WorkspaceNavigationHelper.askInWorkspace(
      context,
      ref,
      query: text,
    );
  }

  int _resolveDailyTaskIndex(Map<String, dynamic> msg) {
    final tasks = ref.read(todayStateProvider).tasks;
    final taskId = msg['taskId']?.toString().trim();
    if (taskId != null && taskId.isNotEmpty) {
      final matchedIdx = tasks.indexWhere((t) => t.id == taskId);
      if (matchedIdx != -1) return matchedIdx;
    }
    final rawIdx = msg['index'];
    if (rawIdx is int) return rawIdx;
    return int.tryParse(rawIdx?.toString() ?? '-1') ?? -1;
  }

  Future<void> _showAddTaskDialog(BuildContext context) async {
    final titleCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final timeCtrl = TextEditingController(text: '9:00 AM');

    String? titleError;
    final created = await showDialog<DailyPlanTask>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          backgroundColor: NETokens.background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(NETokens.radiusLg),
          ),
          title: const Text(
            'Add daily habit',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 18,
              color: NETokens.primary,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('stitch_add_task_title_field'),
                controller: titleCtrl,
                onChanged: (_) {
                  if (titleError != null) {
                    setDialogState(() => titleError = null);
                  }
                },
                decoration: InputDecoration(
                  labelText: 'Habit title',
                  hintText: 'e.g. Post-lunch 12-minute walk',
                  errorText: titleError,
                ),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('stitch_add_task_time_field'),
                controller: timeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Time slot',
                  hintText: 'e.g. 1:30 PM',
                ),
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('stitch_add_task_note_field'),
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Optional note',
                  hintText: 'Why or how much',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel', style: TextStyle(color: NETokens.textMuted)),
            ),
            FilledButton(
              key: const Key('stitch_add_task_confirm_btn'),
              style: FilledButton.styleFrom(
                backgroundColor: NETokens.deepGreen,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final title = titleCtrl.text.trim();
                if (title.isEmpty) {
                  setDialogState(() => titleError = 'Please enter a habit title.');
                  return;
                }
                Navigator.of(dialogCtx).pop(
                  DailyPlanTask(
                    id: 'task_${DateTime.now().millisecondsSinceEpoch}',
                    title: title,
                    note: noteCtrl.text.trim(),
                    timeString: timeCtrl.text.trim().isEmpty ? 'Daily' : timeCtrl.text.trim(),
                  ),
                );
              },
              child: const Text('Add habit'),
            ),
          ],
        ),
      ),
    );

    if (created != null && mounted) {
      await ref.read(todayStateProvider.notifier).addTask(created);
    }
  }

  Future<void> _showRescheduleTaskDialog(
    BuildContext context,
    int index,
  ) async {
    final state = ref.read(todayStateProvider);
    if (index < 0 || index >= state.tasks.length) return;
    final task = state.tasks[index];
    final suggested = DailyPlanScheduler.suggestNextSlot(
      existingTasks: state.tasks,
    );
    final timeCtrl = TextEditingController(text: suggested);

    String? timeError;
    final chosen = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          backgroundColor: NETokens.background,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(NETokens.radiusLg),
          ),
          title: const Text(
            'Reschedule daily habit',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 17,
              color: NETokens.primary,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                task.title,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                  color: NETokens.primary,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: timeCtrl,
                onChanged: (_) {
                  if (timeError != null) {
                    setDialogState(() => timeError = null);
                  }
                },
                decoration: InputDecoration(
                  labelText: 'New time window',
                  hintText: 'e.g. 4:30 PM',
                  border: const OutlineInputBorder(),
                  errorText: timeError,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel', style: TextStyle(color: NETokens.textMuted)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: NETokens.deepGreen,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final val = timeCtrl.text.trim();
                if (val.isEmpty) {
                  setDialogState(() => timeError = 'Please enter a time slot.');
                  return;
                }
                Navigator.of(dialogCtx).pop(val);
              },
              child: const Text('Save time'),
            ),
          ],
        ),
      ),
    );
    timeCtrl.dispose();
    if (!mounted || chosen == null || chosen.isEmpty) return;
    await ref.read(todayStateProvider.notifier).rescheduleTask(
          index,
          newTimeString: chosen,
        );
  }

  @override
  Widget build(BuildContext context) {
    final insideShell = UnifiedShellScope.maybeOf(context) != null;
    if (widget.screenIndex == 18) {
      ref.listen(
        todayStateProvider.select(
          (s) =>
              '${s.userProfile?.displayName ?? ''}:${s.userProfile?.hasAvatar ?? false}:${s.userProfile?.skinTone ?? ''}:${s.userProfile?.heightCm ?? ''}:${s.userProfile?.weightKg ?? ''}:${s.userProfile?.primaryGoals.join(',') ?? ''}:${s.tasks.map((t) => '${t.id}:${t.status.name}:${t.timeString}:${t.isCompleted}:${t.isUpNext}').join('|')}:${s.tasksError ?? ''}:${s.telemetry.streakDays}:${s.telemetry.streakLabel}:${s.isTasksLoading}',
        ),
        (_, __) => _pushTodayStateToScreen18(),
      );
    }
    final scaffold = Scaffold(
      key: _scaffoldKey,
      backgroundColor: const Color(0xFFFBF9F4),
      resizeToAvoidBottomInset: true,
      drawer: (widget.screenIndex == 18 && !insideShell)
          ? const Drawer(
              width: 312,
              child: IntelligenceWorkspaceSidebar(
                isDrawer: true,
                navigateToWorkspaceOnSelect: true,
              ),
            )
          : null,
      body: SafeArea(
        top: false,
        bottom: false,
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Stack(
              children: [
                Positioned.fill(
                  child: _platformView.buildView(
                    screenIndex: widget.screenIndex,
                    initialUrl: _initialUrl,
                    onMessage: _handleStitchMessage,
                  ),
                ),
                if (_isAuthenticating)
                  Positioned.fill(
                    child: Container(
                      color: const Color(0x99051F20),
                      child: Center(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 32),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 28, vertical: 24),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFBF9F4),
                            borderRadius: BorderRadius.circular(24),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x33000000),
                                blurRadius: 20,
                                offset: Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(
                                width: 32,
                                height: 32,
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                  color: Color(0xFF38675A),
                                ),
                              ),
                              const SizedBox(height: 18),
                              Text(
                                _authLoadingMessage,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontFamily: 'Manrope',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF000A06),
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Verifying clinical identity session',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'JetBrains Mono',
                                  fontSize: 11,
                                  color: Color(0xFF414845),
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (insideShell) {
      return scaffold;
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _navigateBackInFlow();
      },
      child: scaffold,
    );
  }
}
