// ==============================================================================
// Nutrient Earth — Native Mobile Auth & Welcome Screens (Screens 01, 02, 03)
// Genuine mobile UI backed by StartupCoordinator, AuthService, ProfileSyncService,
// and GoRouter/NEBridge orchestration (zero placeholder stubs).
// ==============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../services/startup_coordinator.dart';
import '../../widgets/legal_policy_dialogs.dart';
import '../tokens/ne_tokens.dart';
import 'stitch_view_interface.dart';

/// Screen 01: Brand Splash & StartupCoordinator State Resolution
class StitchNativeSplashScreen extends ConsumerStatefulWidget {
  final OnStitchMessageCallback onMessage;

  const StitchNativeSplashScreen({
    super.key,
    required this.onMessage,
  });

  @override
  ConsumerState<StitchNativeSplashScreen> createState() =>
      _StitchNativeSplashScreenState();
}

class _StitchNativeSplashScreenState
    extends ConsumerState<StitchNativeSplashScreen> {
  void _maybeNavigate(StartupStatus status) {
    if (!status.isReady) return;
    final coordinator = ref.read(startupCoordinatorProvider.notifier);
    if (!coordinator.markNavigated()) return;
    final route = status.targetRoute.isEmpty ? '/welcome' : status.targetRoute;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onMessage({'type': 'NAVIGATE', 'route': route});
    });
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(startupCoordinatorProvider);
    ref.listen<StartupStatus>(startupCoordinatorProvider, (_, next) {
      _maybeNavigate(next);
    });
    if (status.isReady) {
      _maybeNavigate(status);
    }

    final statusLabel = switch (status.state) {
      StartupState.initializing => 'Initializing workspace...',
      StartupState.restoringSession => 'Checking your session...',
      StartupState.checkingOnboarding => 'Loading your health profile...',
      StartupState.recoverableError => 'Connection issue encountered',
      _ => 'Preparing your experience...',
    };

    return Scaffold(
      backgroundColor: NETokens.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: NETokens.surfaceContainer,
                      border: Border.all(color: NETokens.borderDefault, width: 1.5),
                      boxShadow: NETokens.cardShadow,
                    ),
                    child: const Icon(
                      Icons.eco_rounded,
                      size: 40,
                      color: NETokens.deepGreen,
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    'Nutrient Earth',
                    style: GoogleFonts.newsreader(
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      color: NETokens.darkEvergreen,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'EVIDENCE-BASED HEALTH INTELLIGENCE',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: NETokens.botanicalTeal,
                      letterSpacing: 1.3,
                    ),
                  ),
                  const SizedBox(height: 36),
                  if (status.state == StartupState.recoverableError) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.cloud_off_rounded,
                            color: NETokens.error,
                            size: 28,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            status.errorMessage ??
                                'Unable to complete startup. Please retry.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.manrope(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: NETokens.error,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 14),
                          FilledButton.icon(
                            key: const Key('splash_retry_btn'),
                            style: FilledButton.styleFrom(
                              backgroundColor: NETokens.deepGreen,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(24),
                              ),
                            ),
                            onPressed: () {
                              ref
                                  .read(startupCoordinatorProvider.notifier)
                                  .retry();
                            },
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: NETokens.emerald,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      statusLabel,
                      style: GoogleFonts.manrope(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: NETokens.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Screen 02: Welcome Value Proposition Screen
class StitchNativeWelcomeScreen extends StatelessWidget {
  final OnStitchMessageCallback onMessage;

  const StitchNativeWelcomeScreen({
    super.key,
    required this.onMessage,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NETokens.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 420,
                  minHeight: (constraints.maxHeight - 44).clamp(0.0, double.infinity),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white,
                                border: Border.all(color: NETokens.borderDefault),
                              ),
                              child: const Icon(
                                Icons.eco_rounded,
                                size: 20,
                                color: NETokens.deepGreen,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Nutrient Earth',
                              style: GoogleFonts.newsreader(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: NETokens.darkEvergreen,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: NETokens.surfaceContainer,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: NETokens.borderDefault),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.verified_outlined,
                                  size: 15,
                                  color: NETokens.emerald,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    'BOTANICAL EVIDENCE COMPANION',
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: NETokens.emerald,
                                      letterSpacing: 0.9,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Know the evidence behind what you eat and how you recover.',
                          style: GoogleFonts.newsreader(
                            fontSize: 31,
                            height: 1.18,
                            fontWeight: FontWeight.w600,
                            color: NETokens.darkEvergreen,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Answer a short guided profile to build a realistic daily plan calibrated to your physiology, goals, and food preferences.',
                          style: GoogleFonts.manrope(
                            fontSize: 14.5,
                            height: 1.5,
                            color: NETokens.textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 24),
                        const _WelcomePillarRow(
                          icon: Icons.science_outlined,
                          title: 'Evidence-graded answers',
                          subtitle:
                              'Ask about foods, labs, or supplements with real source citations.',
                        ),
                        const SizedBox(height: 12),
                        const _WelcomePillarRow(
                          icon: Icons.event_available_rounded,
                          title: 'Realistic daily plan',
                          subtitle:
                              'Habits built from your actual goals, tracked honestly over time.',
                        ),
                        const SizedBox(height: 12),
                        const _WelcomePillarRow(
                          icon: Icons.shield_outlined,
                          title: 'Private by architecture',
                          subtitle:
                              'Isolated per-user data with explicit control and full export.',
                        ),
                        const SizedBox(height: 24),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 52,
                          child: FilledButton(
                            key: const Key('welcome_get_started_btn'),
                            style: FilledButton.styleFrom(
                              backgroundColor: NETokens.darkEvergreen,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () {
                              onMessage({
                                'type': 'NAVIGATE',
                                'route': '/onboarding/health-goals',
                              });
                            },
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Get started',
                                  style: GoogleFonts.manrope(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Icon(Icons.arrow_forward_rounded, size: 18),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 48,
                          child: OutlinedButton(
                            key: const Key('welcome_already_account_btn'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: NETokens.darkEvergreen,
                              side: const BorderSide(color: NETokens.borderDefault),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () {
                              onMessage({
                                'type': 'NAVIGATE',
                                'route': '/auth?mode=signin',
                              });
                            },
                            child: Text(
                              'I already have an account',
                              style: GoogleFonts.manrope(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WelcomePillarRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _WelcomePillarRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: NETokens.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: NETokens.surfaceContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: NETokens.emerald),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.manrope(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: NETokens.darkEvergreen,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: GoogleFonts.manrope(
                    fontSize: 12.5,
                    color: NETokens.textSecondary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Screen 03: Authentication & Trust Verification (Google + Email/Password + OTP)
class StitchNativeAuthScreen extends StatefulWidget {
  final String initialUrl;
  final OnStitchMessageCallback onMessage;
  final Stream<Map<String, dynamic>> hostMessages;

  const StitchNativeAuthScreen({
    super.key,
    required this.initialUrl,
    required this.onMessage,
    required this.hostMessages,
  });

  @override
  State<StitchNativeAuthScreen> createState() => _StitchNativeAuthScreenState();
}

class _StitchNativeAuthScreenState extends State<StitchNativeAuthScreen> {
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _otpCtrl = TextEditingController();

  late bool _isSignInMode;
  bool _useOtpMode = false;
  bool _awaitingOtpVerification = false;
  bool _ageConfirmed = false;
  bool _obscurePassword = true;
  bool _isBusy = false;
  String? _errorMessage;
  String? _infoMessage;
  StreamSubscription<Map<String, dynamic>>? _hostSub;

  static final RegExp _emailRegex = RegExp(
    r"^[a-zA-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+$",
  );

  @override
  void initState() {
    super.initState();
    final uri = Uri.tryParse(widget.initialUrl);
    _isSignInMode = uri?.queryParameters['mode'] == 'signin';
    _hostSub = widget.hostMessages.listen(_handleHostMessage);
  }

  @override
  void didUpdateWidget(covariant StitchNativeAuthScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialUrl != widget.initialUrl) {
      final uri = Uri.tryParse(widget.initialUrl);
      if (uri?.queryParameters.containsKey('mode') ?? false) {
        setState(() {
          _isSignInMode = uri!.queryParameters['mode'] == 'signin';
          _errorMessage = null;
          _infoMessage = null;
        });
      }
    }
  }

  @override
  void dispose() {
    _hostSub?.cancel();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  void _handleHostMessage(Map<String, dynamic> msg) {
    if (!mounted) return;
    final type = msg['type'] as String? ?? '';
    switch (type) {
      case 'EMAIL_SENT_SUCCESS':
      case 'PASSWORD_SIGNUP_CONFIRM_EMAIL':
        setState(() {
          _isBusy = false;
          _awaitingOtpVerification = true;
          _useOtpMode = true;
          _errorMessage = null;
          _infoMessage = (msg['message'] as String?) ??
              'Verification code and link sent to ${_emailCtrl.text.trim().toLowerCase()}.';
        });
        break;
      case 'GOOGLE_AUTH_LAUNCHED':
        setState(() {
          _isBusy = false;
          _errorMessage = null;
          _infoMessage =
              'Complete sign-in in your browser — you will return here automatically once it finishes.';
        });
        break;
      case 'GOOGLE_AUTH_FAILED':
        setState(() {
          _isBusy = false;
          _infoMessage = null;
          _errorMessage =
              (msg['error'] as String?) ?? 'Google sign-in failed. Please try again.';
        });
        break;
      case 'EMAIL_SEND_FAILED':
      case 'OTP_VERIFICATION_FAILED':
      case 'PASSWORD_AUTH_FAILED':
      case 'RESEND_FAILED':
      case 'PASSWORD_RESET_FAILED':
        setState(() {
          _isBusy = false;
          _infoMessage = null;
          _errorMessage =
              (msg['error'] as String?) ?? 'Authentication failed. Please retry.';
        });
        break;
      case 'RESEND_SUCCESS':
        setState(() {
          _isBusy = false;
          _errorMessage = null;
          _infoMessage = 'A fresh verification code was sent to your inbox.';
        });
        break;
      case 'PASSWORD_RESET_SENT':
        setState(() {
          _isBusy = false;
          _errorMessage = null;
          _infoMessage =
              'Password reset email sent. Check your inbox and spam folder.';
        });
        break;
    }
  }

  String? _validateEmailAndConsent() {
    if (!_ageConfirmed) {
      return 'Please confirm you are 18 or older to continue.';
    }
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !_emailRegex.hasMatch(email)) {
      return 'Please enter a valid email address.';
    }
    return null;
  }

  void _submitPrimaryEmailAction() {
    final err = _validateEmailAndConsent();
    if (err != null) {
      setState(() {
        _errorMessage = err;
        _infoMessage = null;
      });
      return;
    }

    final email = _emailCtrl.text.trim().toLowerCase();

    if (_useOtpMode) {
      if (_awaitingOtpVerification) {
        final code = _otpCtrl.text.trim();
        if (code.length < 6) {
          setState(() {
            _errorMessage = 'Please enter the 6-digit verification code.';
          });
          return;
        }
        setState(() {
          _isBusy = true;
          _errorMessage = null;
        });
        widget.onMessage({
          'type': 'VERIFY_OTP',
          'email': email,
          'token': code,
        });
      } else {
        setState(() {
          _isBusy = true;
          _errorMessage = null;
          _infoMessage = null;
        });
        widget.onMessage({
          'type': 'EMAIL_SIGN_IN',
          'email': email,
        });
      }
      return;
    }

    final password = _passwordCtrl.text;
    if (password.length < 8) {
      setState(() {
        _errorMessage = 'Password must be at least 8 characters.';
        _infoMessage = null;
      });
      return;
    }

    setState(() {
      _isBusy = true;
      _errorMessage = null;
      _infoMessage = null;
    });
    widget.onMessage({
      'type':
          _isSignInMode ? 'EMAIL_PASSWORD_SIGN_IN' : 'EMAIL_PASSWORD_SIGN_UP',
      'email': email,
      'password': password,
    });
  }

  void _sendForgotPassword() {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !_emailRegex.hasMatch(email)) {
      setState(() {
        _errorMessage = 'Enter your email address first to reset your password.';
      });
      return;
    }
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    widget.onMessage({
      'type': 'RESET_PASSWORD',
      'email': email.toLowerCase(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NETokens.background,
      appBar: AppBar(
        backgroundColor: NETokens.background,
        elevation: 0,
        leading: IconButton(
          key: const Key('auth_back_btn'),
          icon: const Icon(Icons.arrow_back_rounded, color: NETokens.darkEvergreen),
          onPressed: () => widget.onMessage({'type': 'GO_BACK'}),
        ),
        title: Text(
          'Nutrient Earth',
          style: GoogleFonts.newsreader(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: NETokens.darkEvergreen,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _isSignInMode
                        ? 'Welcome back'
                        : 'Save your health profile',
                    style: GoogleFonts.newsreader(
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      color: NETokens.darkEvergreen,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _isSignInMode
                        ? 'Sign in to restore your personalized daily plan, health history, and streak.'
                        : 'Create your secure account to save onboarding answers and personalize daily guidance.',
                    style: GoogleFonts.manrope(
                      fontSize: 13.5,
                      height: 1.45,
                      color: NETokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Sign In / Create Account Mode Switch
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: NETokens.surfaceContainer,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: NETokens.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _ModeTabButton(
                            key: const Key('auth_mode_signup_tab'),
                            label: 'Create account',
                            selected: !_isSignInMode,
                            onTap: () {
                              if (_isBusy) return;
                              setState(() {
                                _isSignInMode = false;
                                _awaitingOtpVerification = false;
                                _otpCtrl.clear();
                                _errorMessage = null;
                                _infoMessage = null;
                              });
                            },
                          ),
                        ),
                        Expanded(
                          child: _ModeTabButton(
                            key: const Key('auth_mode_signin_tab'),
                            label: 'Sign in',
                            selected: _isSignInMode,
                            onTap: () {
                              if (_isBusy) return;
                              setState(() {
                                _isSignInMode = true;
                                _awaitingOtpVerification = false;
                                _otpCtrl.clear();
                                _errorMessage = null;
                                _infoMessage = null;
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 18+ Age Confirmation Checkbox
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: NETokens.borderSubtle),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: CheckboxListTile(
                      key: const Key('auth_age_checkbox'),
                      value: _ageConfirmed,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      activeColor: NETokens.darkEvergreen,
                      onChanged: (v) {
                        setState(() {
                          _ageConfirmed = v ?? false;
                          _errorMessage = null;
                        });
                      },
                      title: Text(
                        'I confirm I am 18 years or older and accept the Privacy & AI Terms.',
                        style: GoogleFonts.manrope(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: NETokens.darkEvergreen,
                        ),
                      ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Google OAuth Button
                  SizedBox(
                    height: 50,
                    child: OutlinedButton.icon(
                      key: const Key('auth_google_btn'),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: NETokens.darkEvergreen,
                        side: const BorderSide(color: NETokens.borderDefault),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _isBusy
                          ? null
                          : () {
                              if (!_ageConfirmed) {
                                setState(() {
                                  _errorMessage =
                                      'Please confirm you are 18 or older to continue.';
                                });
                                return;
                              }
                              // Parity with email flows: engage busy state
                              // immediately (prevents duplicate taps). The
                              // host clears it via GOOGLE_AUTH_FAILED /
                              // GOOGLE_AUTH_LAUNCHED, or navigation away
                              // on success.
                              setState(() {
                                _isBusy = true;
                                _errorMessage = null;
                                _infoMessage = null;
                              });
                              widget.onMessage({'type': 'GOOGLE_SIGN_IN'});
                            },
                      icon: const Icon(Icons.account_circle_outlined, size: 20),
                      label: Text(
                        'Continue with Google',
                        style: GoogleFonts.manrope(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  Row(
                    children: [
                      const Expanded(child: Divider(color: NETokens.borderSubtle)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'OR USE EMAIL',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: NETokens.textMuted,
                          ),
                        ),
                      ),
                      const Expanded(child: Divider(color: NETokens.borderSubtle)),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Email Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: NETokens.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          key: const Key('auth_email_field'),
                          controller: _emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          autocorrect: false,
                          textInputAction: _useOtpMode
                              ? TextInputAction.done
                              : TextInputAction.next,
                          enabled: !_awaitingOtpVerification && !_isBusy,
                          decoration: InputDecoration(
                            labelText: 'Email address',
                            hintText: 'you@example.com',
                            filled: true,
                            fillColor: NETokens.background,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        if (!_useOtpMode) ...[
                          const SizedBox(height: 12),
                          TextField(
                            key: const Key('auth_password_field'),
                            controller: _passwordCtrl,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _submitPrimaryEmailAction(),
                            decoration: InputDecoration(
                              labelText: 'Password (min 8 characters)',
                              filled: true,
                              fillColor: NETokens.background,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                                onPressed: () {
                                  setState(() {
                                    _obscurePassword = !_obscurePassword;
                                  });
                                },
                              ),
                            ),
                          ),
                          if (_isSignInMode)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: _isBusy ? null : _sendForgotPassword,
                                child: const Text('Forgot password?'),
                              ),
                            ),
                        ] else if (_awaitingOtpVerification) ...[
                          const SizedBox(height: 12),
                          TextField(
                            key: const Key('auth_otp_field'),
                            controller: _otpCtrl,
                            keyboardType: TextInputType.number,
                            maxLength: 6,
                            textAlign: TextAlign.center,
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 6,
                            ),
                            decoration: InputDecoration(
                              labelText: '6-digit code',
                              counterText: '',
                              filled: true,
                              fillColor: NETokens.background,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              TextButton(
                                onPressed: _isBusy
                                    ? null
                                    : () {
                                        setState(() {
                                          _awaitingOtpVerification = false;
                                          _otpCtrl.clear();
                                        });
                                      },
                                child: const Text('Change email'),
                              ),
                              TextButton(
                                onPressed: _isBusy
                                    ? null
                                    : () {
                                        setState(() => _isBusy = true);
                                        widget.onMessage({
                                          'type': 'RESEND_OTP',
                                          'email': _emailCtrl.text.trim().toLowerCase(),
                                        });
                                      },
                                child: const Text('Resend code'),
                              ),
                            ],
                          ),
                        ],

                        if (_errorMessage != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            key: const Key('auth_error_banner'),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFFFECACA)),
                            ),
                            child: Text(
                              _errorMessage!,
                              style: GoogleFonts.manrope(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: NETokens.error,
                              ),
                            ),
                          ),
                        ],

                        if (_infoMessage != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: NETokens.surfaceContainer,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: NETokens.borderDefault),
                            ),
                            child: Text(
                              _infoMessage!,
                              style: GoogleFonts.manrope(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: NETokens.emerald,
                              ),
                            ),
                          ),
                        ],

                        const SizedBox(height: 14),
                        SizedBox(
                          height: 48,
                          child: FilledButton(
                            key: const Key('auth_submit_btn'),
                            style: FilledButton.styleFrom(
                              backgroundColor: NETokens.darkEvergreen,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _isBusy ? null : _submitPrimaryEmailAction,
                            child: _isBusy
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text(
                                    _useOtpMode
                                        ? (_awaitingOtpVerification
                                            ? 'Verify & Continue'
                                            : 'Send 6-digit code')
                                        : (_isSignInMode
                                            ? 'Sign in with email'
                                            : 'Create account'),
                                    style: GoogleFonts.manrope(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          key: const Key('auth_toggle_otp_btn'),
                          onPressed: _isBusy
                              ? null
                              : () {
                                  setState(() {
                                    _useOtpMode = !_useOtpMode;
                                    _awaitingOtpVerification = false;
                                    _errorMessage = null;
                                    _infoMessage = null;
                                  });
                                },
                          child: Text(
                            _useOtpMode
                                ? 'Use password instead'
                                : 'Prefer passwordless email code (OTP)?',
                            style: GoogleFonts.manrope(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: NETokens.emerald,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    children: [
                      TextButton(
                        onPressed: () => LegalPolicyDialogs.showPrivacyPolicy(context),
                        child: const Text('Privacy Policy',
                            style: TextStyle(fontSize: 12)),
                      ),
                      TextButton(
                        onPressed: () => LegalPolicyDialogs.showTermsAndDisclaimer(context),
                        child: const Text('Terms & Health Disclaimer',
                            style: TextStyle(fontSize: 12)),
                      ),
                      TextButton(
                        onPressed: () => LegalPolicyDialogs.showSupportAndDeletionInfo(context),
                        child: const Text('Account Deletion & Support',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ModeTabButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: selected ? NETokens.cardShadow : null,
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: GoogleFonts.manrope(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? NETokens.darkEvergreen : NETokens.textSecondary,
          ),
        ),
      ),
    );
  }
}
