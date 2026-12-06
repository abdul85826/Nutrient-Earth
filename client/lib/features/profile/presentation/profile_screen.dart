// ==============================================================================
// Nutrient Earth — Profile & Home Dashboard Screen (/profile)
// Exact pixel perfection: #FAF8F5 background, #EAF0EC cards, serif headers
// Features Living Avatar Engine with AvatarStateSwitcher (110x110px)
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/services/auth_service.dart';
import '../../../core/services/session_cleanup_service.dart';
import '../../../core/widgets/legal_policy_dialogs.dart';
import '../../today/presentation/widgets/daily_research_feed_widget.dart';
import '../../today/presentation/widgets/live_telemetry_strip_widget.dart';
import '../../today/presentation/widgets/proactive_guidance_card_widget.dart';
import '../../today/presentation/widgets/universal_food_intelligence_card.dart';
import '../../today/state/today_state.dart';
import 'widgets/avatar_state_switcher.dart';
import 'widgets/data_export_modal.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final todayState = ref.watch(todayNotifierProvider);
    final userProfile = todayState.userProfile;
    final displayName = userProfile?.displayName.trim();
    final effectiveName = (displayName != null &&
            displayName.isNotEmpty &&
            displayName != 'User' &&
            displayName != 'Explorer')
        ? displayName
        : null;

    final now = DateTime.now();
    final formattedDate = DateFormat('EEEE, d MMM yyyy').format(now).toUpperCase();

    final hour = now.hour;
    String greetingTime = 'Good morning';
    if (hour >= 12 && hour < 17) {
      greetingTime = 'Good afternoon';
    } else if (hour >= 17 || hour < 5) {
      greetingTime = 'Good evening';
    }

    final greetingText = effectiveName != null
        ? '$greetingTime, $effectiveName.'
        : '$greetingTime.';

    final authService = ref.watch(authServiceProvider);
    final effectiveUserId = userProfile?.userId ?? authService.currentUser?.id ?? '';
    if (effectiveUserId.trim().isEmpty) {
      return Scaffold(
        backgroundColor: const Color(0xFFFAF8F5),
        appBar: AppBar(
          backgroundColor: const Color(0xFFFAF8F5),
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Color(0xFF00251D)),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/welcome');
              }
            },
          ),
          title: const Text(
            'Nutrient Earth',
            style: TextStyle(color: Color(0xFF00251D), fontWeight: FontWeight.w700),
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
                    color: Color(0xFF00251D),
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

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/today');
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFFAF8F5), // Exact #FAF8F5 cream canvas
      appBar: AppBar(
        backgroundColor: const Color(0xFFFAF8F5),
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 16,
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back, color: Color(0xFF00251D), size: 22),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/today');
            }
          },
        ),
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
                border: Border.all(color: const Color(0xFFE4E9E2)),
              ),
              child: ClipOval(
                child: Image.asset(
                  'assets/icons/Icon-192.png',
                  errorBuilder: (_, __, ___) => const Icon(
                    Icons.eco,
                    size: 18,
                    color: Color(0xFF00251D),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'Nutrient Earth',
              style: TextStyle(
                fontFamily: 'Manrope',
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF00251D),
                letterSpacing: -0.3,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Export Health History',
            icon: const Icon(Icons.file_download_outlined, color: Color(0xFF00251D), size: 22),
            onPressed: () => DataExportModal.show(context, userId: effectiveUserId),
          ),
          IconButton(
            tooltip: 'Intelligence Workspace',
            icon: const Icon(Icons.chat_bubble_outline_rounded, color: Color(0xFF00251D), size: 21),
            onPressed: () => context.push('/workspace'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Hero Greeting Card with Living Avatar Engine
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF0EC), // #EAF0EC sage green card
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFFD5E2D8)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0A0B2B26),
                      blurRadius: 10,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Text Column
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            formattedDate,
                            style: const TextStyle(
                              fontFamily: 'JetBrains Mono',
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF4F6359),
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            greetingText,
                            style: const TextStyle(
                              fontFamily: 'serif',
                              fontSize: 26,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF051F20),
                              letterSpacing: -0.4,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            "Let's find evidence-based answers for a healthier you.",
                            style: TextStyle(
                              fontFamily: 'Manrope',
                              fontSize: 13.5,
                              color: Color(0xFF4F6359),
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),

                    // AvatarStateSwitcher (110x110px Circle)
                    const AvatarStateSwitcher(size: 110.0),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // 4-Pillar Live Telemetry Strip (Circadian, Solar, AQI, Weather)
              const LiveTelemetryStripWidget(),

              const SizedBox(height: 16),

              // Search & Intelligence Prompt Field
              GestureDetector(
                onTap: () => context.push('/workspace'),
                child: Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(color: const Color(0xFFD5E2D8)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x0A051F20),
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    children: const [
                      Icon(Icons.search, size: 22, color: Color(0xFF4F6359)),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Ask about food, nutrients, cooking or health...',
                          style: TextStyle(
                            fontFamily: 'Manrope',
                            fontSize: 14,
                            color: Color(0xFF717975),
                          ),
                        ),
                      ),
                      Icon(Icons.arrow_forward_rounded, size: 18, color: Color(0xFF4F6359)),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 14),

              // Quick Action Bar
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF00251D),
                        side: const BorderSide(color: Color(0xFFD5E2D8)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      icon: const Icon(Icons.chat_bubble_outline, size: 16, color: Color(0xFF4A6B5D)),
                      label: const Text(
                        'Workspace',
                        style: TextStyle(
                          fontFamily: 'Manrope',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: () => context.push('/workspace'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF00251D),
                        side: const BorderSide(color: Color(0xFFD5E2D8)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      icon: const Icon(Icons.download_rounded, size: 16, color: Color(0xFF4A6B5D)),
                      label: const Text(
                        'Export Data',
                        style: TextStyle(
                          fontFamily: 'Manrope',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: () => DataExportModal.show(context, userId: effectiveUserId),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // Proactive Midday Guidance Card (Zero-Spam Enforced)
              ProactiveGuidanceCardWidget(userId: effectiveUserId),

              const SizedBox(height: 16),

              // Daily Scientific Intelligence Feed (5-Article Goal-Matched, 60s Read Dwell Gate, Bilingual)
              DailyResearchFeedWidget(userId: effectiveUserId),

              const SizedBox(height: 16),

              // Living Food, Nutrition & Utensil Scientific Intelligence Card
              UniversalFoodIntelligenceCard(userId: effectiveUserId),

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
                    style: TextStyle(
                      fontFamily: 'Manrope',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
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
                    style: TextStyle(
                      fontFamily: 'Manrope',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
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
