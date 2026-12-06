// ==============================================================================
// Nutrient Earth — Shared Privacy, Terms, Medical Disclaimer & Support Dialogs
// Reused across Screen 03 (Welcome/Auth) and ProfileScreen for DRY compliance.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_config.dart';
import '../design_system/tokens/ne_tokens.dart';

class LegalPolicyDialogs {
  LegalPolicyDialogs._();

  static const String supportEmail = 'support@nutrientearth.win';

  static String get privacyPolicyUrl => '${AppConfig.defaultProdOrigin}/privacy-policy.html';
  static String get termsOfServiceUrl => '${AppConfig.defaultProdOrigin}/terms.html';
  static String get accountDeletionUrl => '${AppConfig.defaultProdOrigin}/account-deletion.html';

  static Future<void> openWebUrl(BuildContext context, String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Visit $url in your browser.')),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Visit $url in your browser.')),
        );
      }
    }
  }

  static void showPrivacyPolicy(BuildContext context) {
    _showPolicyDialog(
      context,
      title: 'Privacy & Data Sovereignty',
      body: 'Nutrient Earth stores your email identity, wellness profile, daily plan tasks, health memory, '
          'and conversations under your authenticated user ID enforced by Postgres Row-Level Security.\n\n'
          'Optional meal photos, supplement labels, voice recordings, and lab PDFs are transmitted securely over TLS '
          'only when you upload them for analysis (Groq text/Whisper audio, Google Gemini multimodal, Cloudflare Turnstile). '
          'We do not sell your personal health data or run ad trackers.\n\n'
          'Contact: $supportEmail',
      webUrl: privacyPolicyUrl,
    );
  }

  static void showTermsAndDisclaimer(BuildContext context) {
    _showPolicyDialog(
      context,
      title: 'Terms & Health Disclaimer',
      body: 'Nutrient Earth provides educational nutrition, biochemistry, and wellness research synthesis.\n\n'
          'It does NOT provide medical diagnosis, clinical treatment plans, or prescription medication adjustments. '
          'Visual meal estimates and lab summaries may carry uncertainty and should be reviewed with a qualified healthcare professional.\n\n'
          'In an emergency, call local emergency services (911 / 112) immediately.\n\n'
          'Support: $supportEmail',
      webUrl: termsOfServiceUrl,
    );
  }

  static void showSupportAndDeletionInfo(BuildContext context) {
    _showPolicyDialog(
      context,
      title: 'Support & Account Deletion',
      body: 'Need assistance or unable to access the app?\n\n'
          'Support Email: $supportEmail\n\n'
          'When signed in, tap Profile -> Delete Account and type DELETE to erase your auth login, profile, tasks, '
          'streaks, chat history, health memory, and uploaded files immediately.',
      webUrl: accountDeletionUrl,
    );
  }

  static void _showPolicyDialog(
    BuildContext context, {
    required String title,
    required String body,
    required String webUrl,
  }) {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: NETokens.background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          title,
          style: GoogleFonts.newsreader(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: NETokens.darkEvergreen,
          ),
        ),
        content: SingleChildScrollView(
          child: Text(
            body,
            style: GoogleFonts.manrope(
              fontSize: 13.5,
              color: NETokens.textSecondary,
              height: 1.5,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => openWebUrl(dialogCtx, webUrl),
            child: const Text(
              'View Web Page',
              style: TextStyle(color: NETokens.emerald, fontWeight: FontWeight.w600),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Close', style: TextStyle(color: NETokens.darkEvergreen)),
          ),
        ],
      ),
    );
  }
}
