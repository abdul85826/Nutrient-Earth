// ==============================================================================
// Nutrient Earth — Personal Health Intelligence Dashboard (/profile)
// Genuine personal profile, biometrics, onboarding goals, verified health memory,
// connected OS health stores & sensors, consent governance, and feedback management.
// Never duplicates the /today hero page or fabricates user metrics.
// ==============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/supabase_config.dart';
import '../../../core/design_system/tokens/ne_tokens.dart';
import '../../../core/design_system/components/back_priority.dart';
import '../../../core/domain/memory/personal_health_memory_models.dart';
import '../../../core/domain/personal_state/user_consent.dart';
import '../../../core/domain/personalization/user_profile_context.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/communication/central_communication_engine.dart';
import '../../../core/services/feedback_repository.dart';
import '../../../core/services/lifecycle/installation_lifecycle_service.dart';
import '../../../core/services/memory/personal_health_memory_service.dart';
import '../../../core/services/personal_state/personal_state_engine.dart';
import '../../../core/services/session_cleanup_service.dart';
import '../../../core/widgets/legal_policy_dialogs.dart';
import '../../chat/domain/workspace_feature_context.dart';
import '../../chat/presentation/workspace_navigation_helper.dart';
import '../../health/presentation/widgets/profile_completion_checklist.dart';
import '../../health_sync/presentation/widgets/health_sync_card.dart';
import '../../memory/presentation/personal_health_memory_modal.dart';
import '../../notifications/presentation/widgets/communication_preferences_modal.dart';
import '../../today/state/today_state.dart';
import 'widgets/avatar_state_switcher.dart';
import 'widgets/data_export_modal.dart';
import 'widgets/feedback_review_modal.dart';
import 'widgets/profile_editor_modal.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final Map<ConsentScope, bool> _consents = {};
  bool _loadingGovernance = false;
  String? _loadedForUserId;
  int _confirmedMemoryCount = 0;
  int _pendingDraftCount = 0;
  int _feedbackCount = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadDashboardMetadata();
    });
  }

  Future<void> _loadDashboardMetadata({bool force = false}) async {
    final todayState = ref.read(todayNotifierProvider);
    final authService = ref.read(authServiceProvider);
    final uid = (todayState.userProfile?.userId.trim().isNotEmpty ?? false)
        ? todayState.userProfile!.userId.trim()
        : (authService.currentUser?.id.trim() ?? '');
    if (uid.isEmpty) return;
    if (!force && _loadedForUserId == uid && _consents.isNotEmpty) return;

    setState(() => _loadingGovernance = true);
    try {
      final foundation = ref.read(personalDataFoundationProvider);
      final memorySvc = ref.read(personalHealthMemoryServiceProvider);
      final feedbackRepo = ref.read(feedbackRepositoryProvider);

      final Map<ConsentScope, bool> resolvedConsents = {};
      for (final scope in ConsentScope.values) {
        resolvedConsents[scope] = await foundation.checkConsent(userId: uid, scope: scope);
      }

      final records = await memorySvc.getHealthRecords(userId: uid);
      final confirmed = records
          .where((r) => r.verificationStatus == MemoryVerificationStatus.userConfirmed)
          .length;
      final drafts = records
          .where((r) => r.verificationStatus == MemoryVerificationStatus.draftPendingReview)
          .length;

      var feedbackTotal = 0;
      try {
        final history = await feedbackRepo.getFeedbackHistory(userId: uid);
        feedbackTotal = history.length;
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _loadedForUserId = uid;
        _consents
          ..clear()
          ..addAll(resolvedConsents);
        _confirmedMemoryCount = confirmed;
        _pendingDraftCount = drafts;
        _feedbackCount = feedbackTotal;
        _loadingGovernance = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingGovernance = false);
    }
  }

  Future<void> _toggleConsent(String userId, ConsentScope scope, bool nextValue) async {
    final foundation = ref.read(personalDataFoundationProvider);
    setState(() => _consents[scope] = nextValue);
    try {
      if (nextValue) {
        await foundation.grantConsent(userId: userId, scope: scope);
      } else {
        await foundation.revokeConsent(userId: userId, scope: scope);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _consents[scope] = !nextValue);
    }
  }

  void _navigateBack(BuildContext context) {
    if (dismissKeyboardIfVisible()) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/workspace');
    }
  }

  String _formatPhoneSensorSummary() {
    if (kIsWeb) {
      return 'Web Browser Sandbox: Direct pedometer, accelerometer, Health Connect, and HealthKit stores are unavailable in desktop/mobile web browsers. Use Android or iOS for native hardware sensor sync.';
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'Android Hardware: Supports Android Health Connect aggregated steps, heart rate, sleep, weight, height, and runtime Microphone/Camera for multimodal capture. Raw step accelerometer streams require Health Connect.';
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return 'iOS Hardware: Supports Apple HealthKit, CoreMotion activity capabilities, and runtime Microphone/Camera for multimodal capture.';
    }
    return 'Desktop Host: Hardware wearable & mobile health stores require Android or iOS.';
  }

  String? _computeHonestBmi(UserProfileContext? profile) {
    final h = profile?.heightCm;
    final w = profile?.weightKg;
    if (h == null || w == null || h <= 0 || w <= 0) return null;
    final meters = h / 100.0;
    final bmi = w / (meters * meters);
    return bmi.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final todayState = ref.watch(todayNotifierProvider);
    final authService = ref.watch(authServiceProvider);
    final userProfile = todayState.userProfile;
    final email = authService.currentUser?.email;
    final effectiveUserId = (userProfile?.userId.trim().isNotEmpty ?? false)
        ? userProfile!.userId.trim()
        : (authService.currentUser?.id.trim() ?? '');

    if (effectiveUserId.isEmpty) {
      return Scaffold(
        backgroundColor: NETokens.background,
        appBar: AppBar(
          backgroundColor: NETokens.background,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: NETokens.deepGreen),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/auth?mode=signin');
              }
            },
          ),
          title: const Text(
            'Personal Health Dashboard',
            style: TextStyle(color: NETokens.deepGreen, fontWeight: FontWeight.w700),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline_rounded, size: 42, color: Color(0xFF38675A)),
                const SizedBox(height: 12),
                const Text(
                  'Sign in required to view your profile',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: NETokens.deepGreen,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0B2B26),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => context.go('/auth?mode=signin'),
                  child: const Text('Sign in'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_loadedForUserId != effectiveUserId && !_loadingGovernance) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadDashboardMetadata(force: true);
      });
    }

    final activeProfile = userProfile ??
        UserProfileContext(
          userId: effectiveUserId,
          displayName: authService.currentUser?.userMetadata?['first_name']?.toString() ?? 'Member',
        );
    final rawName = activeProfile.displayName.trim();
    final displayName = (rawName.isNotEmpty && rawName != 'User') ? rawName : 'Member';
    final bmiText = _computeHonestBmi(activeProfile);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _navigateBack(context);
      },
      child: Scaffold(
        backgroundColor: NETokens.background,
        appBar: AppBar(
          backgroundColor: NETokens.background,
          elevation: 0,
          scrolledUnderElevation: 0,
          titleSpacing: 16,
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back, color: NETokens.deepGreen, size: 22),
            onPressed: () => _navigateBack(context),
          ),
          title: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(color: const Color(0xFFE4E9E2)),
                ),
                child: ClipOval(
                  child: Image.asset(
                    'assets/images/logo.png',
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.eco,
                      size: 18,
                      color: NETokens.deepGreen,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              const Flexible(
                child: Text(
                  'Personal Health Dashboard',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Manrope',
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: NETokens.deepGreen,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Export Health History',
              icon: const Icon(Icons.file_download_outlined, color: NETokens.deepGreen, size: 22),
              onPressed: () => DataExportModal.show(context, userId: effectiveUserId),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Personal Profile & Verified Biometrics Card
                _DashboardCard(
                  key: const Key('dashboard_identity_card'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const AvatarStateSwitcher(size: 80.0),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  displayName,
                                  style: const TextStyle(
                                    fontFamily: 'serif',
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF051F20),
                                  ),
                                ),
                                if (email != null && email.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    email,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12.5, color: Color(0xFF4F6359)),
                                  ),
                                ],
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  key: const Key('profile_edit_btn'),
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: NETokens.deepGreen,
                                    side: const BorderSide(color: Color(0xFFD5E2D8)),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                    minimumSize: const Size(0, 34),
                                  ),
                                  icon: const Icon(Icons.edit_outlined, size: 15),
                                  label: const Text('Edit Profile & Biometrics', style: TextStyle(fontSize: 12)),
                                  onPressed: () async {
                                    final messenger = ScaffoldMessenger.of(context);
                                    final saved = await ProfileEditorModal.show(
                                      context,
                                      initialProfile: activeProfile,
                                    );
                                    if (saved == true && mounted) {
                                      messenger.showSnackBar(
                                        const SnackBar(
                                          content: Text('Personal profile updated.'),
                                          backgroundColor: NETokens.deepGreen,
                                        ),
                                      );
                                    }
                                  },
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  key: const Key('avatar_studio_open_btn'),
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: NETokens.deepGreen,
                                    side: const BorderSide(color: Color(0xFFD5E2D8)),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                    minimumSize: const Size(0, 34),
                                  ),
                                  icon: const Icon(Icons.auto_awesome_outlined, size: 15),
                                  label: const Text('AI Avatar Studio', style: TextStyle(fontSize: 12)),
                                  onPressed: () => context.push('/avatar-studio'),
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  key: const Key('profile_ask_workspace_btn'),
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: const Color(0xFFF3F6F1),
                                    foregroundColor: NETokens.deepGreen,
                                    side: const BorderSide(color: Color(0xFFD5E2D8)),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                    minimumSize: const Size(0, 34),
                                  ),
                                  icon: const Icon(Icons.psychology_alt_outlined, size: 15),
                                  label: const Text('Ask about my health profile', style: TextStyle(fontSize: 12)),
                                  onPressed: () {
                                    WorkspaceNavigationHelper.askInWorkspace(
                                      context,
                                      ref,
                                      query: 'What do my current profile goals and biometrics suggest I focus on?',
                                      featureContext: WorkspaceFeatureContext.fromProfile(
                                        profile: activeProfile,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      const Divider(color: Color(0xFFD5E2D8), height: 1),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _MetricPill(
                            label: 'Age',
                            value: activeProfile.age > 0 ? '${activeProfile.age} yrs' : 'Not set',
                          ),
                          _MetricPill(
                            label: 'Sex',
                            value: activeProfile.biologicalSex == 'unspecified' ||
                                    activeProfile.biologicalSex.isEmpty
                                ? 'Not set'
                                : activeProfile.biologicalSex,
                          ),
                          _MetricPill(
                            label: 'Height',
                            value: activeProfile.heightCm != null && activeProfile.heightCm! > 0
                                ? '${activeProfile.heightCm!.toStringAsFixed(0)} cm'
                                : 'Not set',
                          ),
                          _MetricPill(
                            label: 'Weight',
                            value: activeProfile.weightKg != null && activeProfile.weightKg! > 0
                                ? '${activeProfile.weightKg!.toStringAsFixed(1)} kg'
                                : 'Not set',
                          ),
                          _MetricPill(
                            label: 'BMI',
                            value: bmiText ?? 'Not calculated',
                          ),
                          _MetricPill(
                            label: 'Diet',
                            value: activeProfile.dietaryPreference.isNotEmpty
                                ? activeProfile.dietaryPreference
                                : 'Not set',
                          ),
                          _MetricPill(
                            label: 'Activity',
                            value: activeProfile.activityLevel.isNotEmpty
                                ? activeProfile.activityLevel
                                : 'Not set',
                          ),
                          _MetricPill(
                            label: 'Sleep',
                            value: activeProfile.sleepQuality.isNotEmpty
                                ? activeProfile.sleepQuality
                                : 'Not set',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 1b. Progressive completion (skipped optional fields)
                ProfileCompletionChecklist(
                  profile: activeProfile,
                  onNavigate: (route) =>
                      context.push('$route?returnTo=/profile'),
                ),
                if (missingProfileItems(activeProfile).isNotEmpty)
                  const SizedBox(height: 14),

                // 2. Goals, Health History, Restrictions & Onboarding Card
                _DashboardCard(
                  key: const Key('dashboard_goals_card'),
                  backgroundColor: Colors.white,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Health Goals, Conditions & Onboarding',
                        style: TextStyle(
                          fontFamily: 'serif',
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: NETokens.deepGreen,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _ChipGroupRow(
                        label: 'Primary Goals',
                        items: activeProfile.primaryGoals,
                        emptyText: 'No health goals selected yet',
                      ),
                      const SizedBox(height: 8),
                      _ChipGroupRow(
                        label: 'Allergies & Food Restrictions',
                        items: activeProfile.allergies,
                        emptyText: 'None recorded',
                      ),
                      const SizedBox(height: 8),
                      _ChipGroupRow(
                        label: 'Recorded Conditions & Focus',
                        items: activeProfile.knownConditions,
                        emptyText: 'None recorded',
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => context.push('/onboarding/health-goals?returnTo=/profile'),
                            icon: const Icon(Icons.flag_outlined, size: 15),
                            label: const Text('Update Goals', style: TextStyle(fontSize: 12)),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => context.push('/onboarding/food-restrictions?returnTo=/profile'),
                            icon: const Icon(Icons.no_food_outlined, size: 15),
                            label: const Text('Update Restrictions', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 3. Verified Health Memory & Clinical Draft Gate
                _DashboardCard(
                  key: const Key('dashboard_memory_card'),
                  backgroundColor: Colors.white,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Personal Health Memory',
                              style: TextStyle(
                                fontFamily: 'serif',
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: NETokens.deepGreen,
                              ),
                            ),
                          ),
                          if (_pendingDraftCount > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF3C7),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '$_pendingDraftCount drafts to review',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '$_confirmedMemoryCount confirmed health facts · $_pendingDraftCount pending confirmation',
                        style: const TextStyle(fontSize: 12.5, color: Color(0xFF4F6359)),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        key: const Key('profile_manage_memory_btn'),
                        onPressed: () async {
                          await PersonalHealthMemoryModal.show(context);
                          if (mounted) {
                            await _loadDashboardMetadata(force: true);
                          }
                        },
                        icon: const Icon(Icons.fact_check_outlined, size: 16),
                        label: const Text('Review & Manage Health Memory'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 4. Connected Devices (Health Connect / HealthKit) & Phone Sensors
                const HealthSyncCard(),
                const SizedBox(height: 10),
                _DashboardCard(
                  key: const Key('dashboard_sensors_card'),
                  backgroundColor: Colors.white,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.sensors_outlined, size: 18, color: NETokens.deepGreen),
                          SizedBox(width: 8),
                          Text(
                            'Device & Phone Sensor Capabilities',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: NETokens.deepGreen,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _formatPhoneSensorSummary(),
                        style: const TextStyle(fontSize: 12, color: Color(0xFF4F6359), height: 1.4),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 5. Privacy, Granular Consent & Feedback Management
                _DashboardCard(
                  key: const Key('dashboard_privacy_card'),
                  backgroundColor: Colors.white,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Privacy, Consent & Feedback Controls',
                        style: TextStyle(
                          fontFamily: 'serif',
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: NETokens.deepGreen,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Data processing scopes default to off unless explicitly granted.',
                        style: TextStyle(fontSize: 12, color: Color(0xFF4F6359)),
                      ),
                      const SizedBox(height: 8),
                      for (final scope in ConsentScope.values)
                        Material(color: Colors.transparent, child: SwitchListTile.adaptive(
                          key: Key('consent_switch_${scope.value}'),
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          activeColor: NETokens.deepGreen,
                          title: Text(
                            scope.description,
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                          value: _consents[scope] ?? false,
                          onChanged: (val) => _toggleConsent(effectiveUserId, scope, val),
                        ),
                        ),
                      const Divider(color: Color(0xFFECEFEA), height: 18),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            key: const Key('profile_feedback_history_btn'),
                            onPressed: () async {
                              await FeedbackReviewModal.show(
                                context,
                                userId: effectiveUserId,
                              );
                              if (mounted) {
                                await _loadDashboardMetadata(force: true);
                              }
                            },
                            icon: const Icon(Icons.rate_review_outlined, size: 16),
                            label: Text('My Feedback ($_feedbackCount)'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => DataExportModal.show(context, userId: effectiveUserId),
                            icon: const Icon(Icons.download_rounded, size: 16),
                            label: const Text('Export Data'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () {
                              final commEngine = DefaultCentralCommunicationEngine(
                                supabase: SupabaseConfig.client,
                                installationService: DefaultInstallationLifecycleService(
                                  supabase: SupabaseConfig.client,
                                ),
                              );
                              CommunicationPreferencesModal.show(
                                context,
                                userId: effectiveUserId,
                                communicationEngine: commEngine,
                              );
                            },
                            icon: const Icon(Icons.notifications_none_rounded, size: 16),
                            label: const Text('Notifications'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 18),

                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('profile_sign_out_btn'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF9E2A2B),
                      side: const BorderSide(color: Color(0xFFE3D5D2)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Icons.logout_rounded, size: 18, color: Color(0xFF9E2A2B)),
                    label: const Text(
                      'Sign out',
                      style: TextStyle(fontFamily: 'Manrope', fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    onPressed: () => SessionCleanupService.confirmAndSignOut(context, ref),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('profile_delete_account_btn'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: const Color(0xFFFEF2F2),
                      foregroundColor: const Color(0xFF9E2A2B),
                      side: const BorderSide(color: Color(0xFFF3C6C6)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Icons.delete_forever_outlined, size: 18, color: Color(0xFF9E2A2B)),
                    label: const Text(
                      'Delete Account Permanently',
                      style: TextStyle(fontFamily: 'Manrope', fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    onPressed: () => SessionCleanupService.confirmAndDeleteAccount(context, ref),
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    TextButton(
                      onPressed: () => LegalPolicyDialogs.showPrivacyPolicy(context),
                      child: const Text(
                        'Privacy Policy',
                        style: TextStyle(fontFamily: 'Manrope', fontSize: 12, color: Color(0xFF38675A)),
                      ),
                    ),
                    TextButton(
                      onPressed: () => LegalPolicyDialogs.showTermsAndDisclaimer(context),
                      child: const Text(
                        'Terms & Disclaimer',
                        style: TextStyle(fontFamily: 'Manrope', fontSize: 12, color: Color(0xFF38675A)),
                      ),
                    ),
                    TextButton(
                      onPressed: () => LegalPolicyDialogs.showSupportAndDeletionInfo(context),
                      child: const Text(
                        'Support',
                        style: TextStyle(fontFamily: 'Manrope', fontSize: 12, color: Color(0xFF38675A)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 28),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashboardCard extends StatelessWidget {
  final Widget child;
  final Color backgroundColor;

  const _DashboardCard({
    super.key,
    required this.child,
    this.backgroundColor = const Color(0xFFEAF0EC),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFD5E2D8)),
        boxShadow: const [
          BoxShadow(color: Color(0x080B2B26), blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
      child: child,
    );
  }
}

class _MetricPill extends StatelessWidget {
  final String label;
  final String value;

  const _MetricPill({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFD5E2D8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label.toUpperCase(),
            style: const TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF6B8E83),
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF051F20),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChipGroupRow extends StatelessWidget {
  final String label;
  final List<String> items;
  final String emptyText;

  const _ChipGroupRow({
    required this.label,
    required this.items,
    required this.emptyText,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF4F6359),
          ),
        ),
        const SizedBox(height: 4),
        if (items.isEmpty)
          Text(emptyText, style: const TextStyle(fontSize: 12, color: Color(0xFF7D8F85)))
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: items
                .map(
                  (item) => Chip(
                    label: Text(item, style: const TextStyle(fontSize: 11.5, color: Color(0xFF051F20))),
                    backgroundColor: const Color(0xFFEAF0EC),
                    side: BorderSide.none,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                )
                .toList(),
          ),
      ],
    );
  }
}
