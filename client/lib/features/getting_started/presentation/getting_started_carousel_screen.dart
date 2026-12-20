// ==============================================================================
// Nutrient Earth — Getting Started (Stitch Milestone 1)
// Native Flutter recreation of the approved six-slide Stitch design:
// fixed brand header (logo + Skip), six progress indicators + slide counter,
// horizontal carousel (paired image + product demo card + headline + description),
// and bottom controls (Back/Next; final slide: Back/Get Started + Sign In).
// Automatic sliding every 4s pauses during user interaction and resumes cleanly
// after release; timers are cancelled across lifecycle pauses and disposal.
// ==============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/design_system/tokens/ne_tokens.dart';

// Stitch Milestone 1 DESIGN.md & code.html surface/ink tokens
const Color _kStitchPrimary = Color(0xFF000A06);
const Color _kStitchSecondary = Color(0xFF38675A);
const Color _kStitchSecondaryContainer = Color(0xFFB8EADA);
const Color _kStitchOnSecondaryFixed = Color(0xFF002019);
const Color _kStitchOnSurface = Color(0xFF1B1C19);
const Color _kStitchOnSurfaceVariant = Color(0xFF414845);

class GettingStartedSlide {
  final String imageAsset;
  final String imageSemantics;
  final String headline;
  final String description;
  final Widget demo;

  const GettingStartedSlide({
    required this.imageAsset,
    required this.imageSemantics,
    required this.headline,
    required this.description,
    required this.demo,
  });
}

const List<String> milestone1SlideImages = [
  'assets/images/milestone1/slide1_ask.jpg',
  'assets/images/milestone1/slide2_body.jpg',
  'assets/images/milestone1/slide3_daily.jpg',
  'assets/images/milestone1/slide4_botanical.jpg',
  'assets/images/milestone1/slide5_evidence.jpg',
  'assets/images/milestone1/slide6_progress.jpg',
];

const String milestone1LogoAsset = 'assets/images/milestone1/logo.png';

class GettingStartedCarouselScreen extends StatefulWidget {
  final VoidCallback onGetStarted;
  final VoidCallback onSignIn;
  final void Function(int slideIndex)? onSlideChanged;

  /// Autoplay interval (Stitch design: 4s). Exposed for tests.
  final Duration autoplayInterval;

  /// Resume delay after user interaction ends (Stitch design: 4s).
  final Duration resumeDelay;

  const GettingStartedCarouselScreen({
    super.key,
    required this.onGetStarted,
    required this.onSignIn,
    this.onSlideChanged,
    this.autoplayInterval = const Duration(seconds: 4),
    this.resumeDelay = const Duration(seconds: 4),
  });

  @override
  State<GettingStartedCarouselScreen> createState() =>
      _GettingStartedCarouselScreenState();
}

class _GettingStartedCarouselScreenState extends State<GettingStartedCarouselScreen>
    with WidgetsBindingObserver {
  static const int _slideCount = 6;

  final PageController _pageController = PageController();
  Timer? _autoplayTimer;
  Timer? _resumeTimer;
  int _currentSlide = 0;
  bool _isAnimating = false;
  bool _interacting = false;
  bool _userDragging = false;
  bool _precachedAssets = false;
  int _transitionToken = 0;

  late final List<GettingStartedSlide> _slides = _buildSlides();

  @visibleForTesting
  int get currentSlideForTest => _currentSlide;

  @visibleForTesting
  bool get hasActiveTimersForTest => _autoplayTimer != null || _resumeTimer != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startAutoplay();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precachedAssets) {
      _precachedAssets = true;
      for (final asset in [milestone1LogoAsset, ...milestone1SlideImages]) {
        unawaited(precacheImage(AssetImage(asset), context).catchError((_) {}));
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoplayTimer?.cancel();
    _resumeTimer?.cancel();
    _autoplayTimer = null;
    _resumeTimer = null;
    _pageController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Pause autoplay while backgrounded; restart fresh on resume.
    switch (state) {
      case AppLifecycleState.resumed:
        if (!_interacting && !_userDragging) {
          _startAutoplay();
        }
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _autoplayTimer?.cancel();
        _resumeTimer?.cancel();
        _autoplayTimer = null;
        _resumeTimer = null;
    }
  }

  void _startAutoplay() {
    if (!mounted) return;
    _autoplayTimer?.cancel();
    _resumeTimer?.cancel();
    _resumeTimer = null;
    _autoplayTimer = Timer.periodic(widget.autoplayInterval, (_) {
      if (!mounted || _isAnimating || _interacting || _userDragging) return;
      _goToSlide((_currentSlide + 1) % _slideCount, isAuto: true);
    });
  }

  void _stopAutoplay() {
    _autoplayTimer?.cancel();
    _autoplayTimer = null;
  }

  void _restartAutoplayAfterInteraction() {
    _stopAutoplay();
    _resumeTimer?.cancel();
    _resumeTimer = Timer(widget.resumeDelay, () {
      _resumeTimer = null;
      if (mounted && !_interacting && !_userDragging) {
        _startAutoplay();
      }
    });
  }

  void _beginInteraction() {
    _interacting = true;
    _stopAutoplay();
    _resumeTimer?.cancel();
    _resumeTimer = null;
  }

  void _endInteraction() {
    _interacting = false;
    if (mounted && !_userDragging) {
      _restartAutoplayAfterInteraction();
    }
  }

  void _goToSlide(int index, {bool isAuto = false}) {
    if (!mounted) return;
    if (isAuto && (_isAnimating || _interacting || _userDragging)) return;
    final target = ((index % _slideCount) + _slideCount) % _slideCount;
    if (target == _currentSlide && _pageController.hasClients) {
      if (!isAuto) _startAutoplay();
      return;
    }

    final token = ++_transitionToken;
    _isAnimating = true;
    if (!_pageController.hasClients) {
      _isAnimating = false;
      return;
    }

    _pageController
        .animateToPage(
      target,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
    )
        .whenComplete(() {
      if (token == _transitionToken) {
        _isAnimating = false;
      }
    });

    if (!isAuto) {
      _startAutoplay();
    }
  }

  void _onPageChanged(int index) {
    if (index == _currentSlide) return;
    setState(() => _currentSlide = index);
    widget.onSlideChanged?.call(index);
  }

  List<GettingStartedSlide> _buildSlides() {
    return [
      GettingStartedSlide(
        imageAsset: milestone1SlideImages[0],
        imageSemantics:
            'Person speaking naturally with a nutritionist or health coach at a sunlit wooden table',
        headline: 'Ask. Understand. Discover.',
        description:
            'Ask questions about your body, nutrition, fitness, sleep and everyday health decisions.',
        demo: _AskDemoCard(),
      ),
      GettingStartedSlide(
        imageAsset: milestone1SlideImages[1],
        imageSemantics:
            'Minimalist dark-green health wearable band on travertine stone next to a eucalyptus leaf',
        headline: 'Your body tells a story.',
        description:
            'Bring together your health measurements, activity, sleep and connected-device readings to understand your changing health patterns.',
        demo: _BodyIntelligenceDemoCard(),
      ),
      GettingStartedSlide(
        imageAsset: milestone1SlideImages[2],
        imageSemantics:
            'Morning routine with herbal tea, lemon water, and linen-bound daily journal',
        headline: 'Know what matters today.',
        description:
            'Receive personalized priorities, practical tasks and timely reminders based on your goals and available health information.',
        demo: _DailyActionsDemoCard(),
      ),
      GettingStartedSlide(
        imageAsset: milestone1SlideImages[3],
        imageSemantics:
            'Fresh medicinal plants, tulsi leaves, ginger root, and dried chamomile flowers on archival paper',
        headline: 'Discover the intelligence of nature.',
        description:
            'Explore medicinal plants, traditional knowledge, botanical compounds, safety information and scientific research.',
        demo: _BotanicalDemoCard(),
      ),
      GettingStartedSlide(
        imageAsset: milestone1SlideImages[4],
        imageSemantics:
            'Glass laboratory flasks with botanical extracts, brass magnifying glass, and mortar and pestle',
        headline: 'Better decisions begin with evidence.',
        description:
            'Understand the research behind recommendations, their limitations, expected benefits and practical next steps.',
        demo: _EvidenceDemoCard(),
      ),
      GettingStartedSlide(
        imageAsset: milestone1SlideImages[5],
        imageSemantics:
            'Healthy woman walking mindfully along a sunlit coastal boardwalk in the morning',
        headline: 'See your progress clearly.',
        description:
            'See how your daily actions, readings, and goals evolve together over time.',
        demo: _ProgressDemoCard(),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final isFinalSlide = _currentSlide == _slideCount - 1;
    final viewportWidth = MediaQuery.of(context).size.width;
    final isFramedDesktop = viewportWidth > 460;

    final carouselColumn = Container(
      constraints: const BoxConstraints(maxWidth: 430),
      decoration: BoxDecoration(
        color: NETokens.background,
        boxShadow: isFramedDesktop
            ? [
                BoxShadow(
                  color: Colors.black.withOpacity(0.10),
                  blurRadius: 32,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      child: Column(
        children: [
          _buildHeader(isFinalSlide),
          _buildProgressIndicatorBar(),
          Expanded(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => _beginInteraction(),
              onPointerUp: (_) {
                if (!_userDragging) _endInteraction();
              },
              onPointerCancel: (_) {
                _userDragging = false;
                _endInteraction();
              },
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if (notification is ScrollStartNotification &&
                      notification.dragDetails != null) {
                    _userDragging = true;
                    _beginInteraction();
                  } else if (notification is ScrollEndNotification &&
                      _userDragging) {
                    _userDragging = false;
                    _endInteraction();
                  }
                  return false;
                },
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: _slideCount,
                  onPageChanged: _onPageChanged,
                  itemBuilder: (context, index) => _buildSlide(_slides[index]),
                ),
              ),
            ),
          ),
          _buildFooter(isFinalSlide),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: NETokens.background,
      body: SafeArea(
        child: Center(child: carouselColumn),
      ),
    );
  }

  Widget _buildHeader(bool isFinalSlide) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: const BoxDecoration(
              color: NETokens.primaryContainer,
              shape: BoxShape.circle,
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.asset(
              milestone1LogoAsset,
              width: 32,
              height: 32,
              fit: BoxFit.cover,
              semanticLabel: 'Nutrient Earth logo',
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Nutrient Earth',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.manrope(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: _kStitchPrimary,
              ),
            ),
          ),
          AnimatedOpacity(
            opacity: isFinalSlide ? 0 : 1,
            duration: const Duration(milliseconds: 200),
            child: IgnorePointer(
              ignoring: isFinalSlide,
              child: ExcludeSemantics(
                excluding: isFinalSlide,
                child: TextButton(
                  key: const Key('getting_started_skip'),
                  onPressed: () => _goToSlide(_slideCount - 1),
                  style: TextButton.styleFrom(
                    foregroundColor: _kStitchOnSurfaceVariant,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    'Skip',
                    style: GoogleFonts.manrope(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressIndicatorBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
      child: Row(
        children: [
          const SizedBox(width: 44),
          Expanded(
            child: Semantics(
              label: 'Slide ${_currentSlide + 1} of $_slideCount',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _slideCount; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: GestureDetector(
                        key: Key('getting_started_dot_$i'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _goToSlide(i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOut,
                            width: i == _currentSlide ? 24 : 8,
                            height: 6,
                            decoration: BoxDecoration(
                              color: i == _currentSlide
                                  ? NETokens.primaryContainer
                                  : NETokens.outlineVariant.withOpacity(0.6),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: 44,
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                '${_currentSlide + 1} / $_slideCount',
                key: const Key('getting_started_slide_counter'),
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: _kStitchOnSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSlide(GettingStartedSlide slide) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: BoxDecoration(
              color: NETokens.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
            ),
            clipBehavior: Clip.antiAlias,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Image.asset(
                slide.imageAsset,
                fit: BoxFit.cover,
                semanticLabel: slide.imageSemantics,
              ),
            ),
          ),
          const SizedBox(height: 12),
          slide.demo,
          const SizedBox(height: 12),
          Text(
            slide.headline,
            style: GoogleFonts.manrope(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              color: _kStitchPrimary,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            slide.description,
            style: GoogleFonts.manrope(
              fontSize: 14,
              color: _kStitchOnSurfaceVariant,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(bool isFinalSlide) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
      child: isFinalSlide
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    TextButton(
                      key: const Key('getting_started_final_back'),
                      onPressed: () => _goToSlide(_currentSlide - 1),
                      style: TextButton.styleFrom(
                        foregroundColor: _kStitchSecondary,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        '← Back',
                        style: GoogleFonts.manrope(
                            fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _primaryButton(
                        key: const Key('getting_started_get_started'),
                        label: 'Get Started →',
                        onPressed: widget.onGetStarted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                TextButton(
                  key: const Key('getting_started_sign_in'),
                  onPressed: widget.onSignIn,
                  child: RichText(
                    text: TextSpan(
                      style: GoogleFonts.manrope(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: _kStitchOnSurfaceVariant,
                      ),
                      children: [
                        const TextSpan(text: 'Already have an account? '),
                        TextSpan(
                          text: 'Sign In',
                          style: GoogleFonts.manrope(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _kStitchPrimary,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            )
          : Row(
              children: [
                TextButton(
                  key: const Key('getting_started_back'),
                  onPressed: _currentSlide == 0
                      ? null
                      : () => _goToSlide(_currentSlide - 1),
                  style: TextButton.styleFrom(
                    foregroundColor: _kStitchSecondary,
                    disabledForegroundColor: Colors.transparent,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    '← Back',
                    style: GoogleFonts.manrope(
                        fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _primaryButton(
                    key: const Key('getting_started_next'),
                    label: 'Next →',
                    onPressed: () => _goToSlide(_currentSlide + 1),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _primaryButton({
    required Key key,
    required String label,
    required VoidCallback onPressed,
  }) {
    return ElevatedButton(
      key: key,
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: NETokens.primaryContainer,
        foregroundColor: Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Text(
        label,
        style: GoogleFonts.manrope(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Product demonstration cards (one per slide, matching stitch_milestone1.zip)
// ---------------------------------------------------------------------------

Widget _demoCard({required List<Widget> children}) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: NETokens.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: _kStitchPrimary.withOpacity(0.1)),
      boxShadow: [
        BoxShadow(
          color: _kStitchPrimary.withOpacity(0.04),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );
}

Widget _innerCard({required Widget child, EdgeInsetsGeometry? padding}) {
  return Container(
    width: double.infinity,
    padding: padding ?? const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: NETokens.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _kStitchPrimary.withOpacity(0.05)),
    ),
    child: child,
  );
}

TextStyle _demoLabel(double size) => GoogleFonts.manrope(
      fontSize: size,
      color: _kStitchOnSurfaceVariant,
    );

TextStyle _demoValue(double size, {FontWeight weight = FontWeight.w600}) =>
    GoogleFonts.manrope(
      fontSize: size,
      fontWeight: weight,
      color: _kStitchPrimary,
    );

Widget _illustrativeBadge(String text) {
  return Flexible(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: NETokens.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _kStitchPrimary.withOpacity(0.1)),
      ),
      child: Text(
        text.toUpperCase(),
        textAlign: TextAlign.right,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.jetBrainsMono(
          fontSize: 8.5,
          letterSpacing: 0.4,
          color: _kStitchOnSurfaceVariant,
        ),
      ),
    ),
  );
}

class _AskDemoCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return _demoCard(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 300),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: const BoxDecoration(
              color: NETokens.primaryContainer,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(16),
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(4),
              ),
            ),
            child: Text(
              'How can I improve my energy throughout the day?',
              style: GoogleFonts.manrope(
                fontSize: 12,
                height: 1.5,
                color: Colors.white,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 320),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: NETokens.surfaceContainerLowest,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(16),
                bottomLeft: Radius.circular(4),
                bottomRight: Radius.circular(16),
              ),
              border: Border.all(color: _kStitchPrimary.withOpacity(0.1)),
            ),
            child: Text(
              "Let's understand your sleep, nutrition and activity patterns before recommending changes.",
              style: GoogleFonts.manrope(
                fontSize: 12,
                height: 1.5,
                color: _kStitchOnSurface,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _kStitchSecondaryContainer,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: NETokens.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Evidence-first • 3 sources',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: _kStitchOnSecondaryFixed,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: NETokens.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(999),
                border:
                    Border.all(color: _kStitchSecondary.withOpacity(0.2)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.arrow_forward,
                      size: 13, color: _kStitchSecondary),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'Review sleep & meal timing',
                      style: GoogleFonts.manrope(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: _kStitchSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _BodyIntelligenceDemoCard extends StatelessWidget {
  Widget _metric(String label, String value, {double valueSize = 13}) {
    return _innerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: _demoLabel(11)),
          const SizedBox(height: 2),
          Text(
            value,
            style: GoogleFonts.jetBrainsMono(
              fontSize: valueSize,
              fontWeight: FontWeight.w600,
              color: _kStitchPrimary,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trendColors = <Color>[
      _kStitchSecondary.withOpacity(0.4),
      _kStitchSecondary.withOpacity(0.5),
      _kStitchSecondary.withOpacity(0.5),
      _kStitchSecondary.withOpacity(0.7),
      _kStitchSecondary.withOpacity(0.8),
      _kStitchSecondary,
      NETokens.primaryContainer,
    ];
    const trendHeights = [8.0, 10.0, 8.0, 12.0, 14.0, 12.0, 16.0];

    return _demoCard(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text('Body Intelligence', style: _demoValue(12)),
            ),
            const SizedBox(width: 8),
            _illustrativeBadge('Illustrative example — not real user data'),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: _metric('Heart Rate', '62 bpm', valueSize: 13.5)),
            const SizedBox(width: 8),
            Expanded(child: _metric('Sleep', '7h 40m', valueSize: 13.5)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: _metric('Activity', '6,420 steps', valueSize: 13.5)),
            const SizedBox(width: 8),
            Expanded(
              child: _metric('Body Measurements', '172 cm • 68 kg', valueSize: 11.5),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _innerCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: Text('7-day trend', style: _demoLabel(11))),
              const SizedBox(width: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < trendHeights.length; i++)
                    Container(
                      width: 6,
                      height: trendHeights[i],
                      margin: const EdgeInsets.only(left: 4),
                      decoration: BoxDecoration(
                        color: trendColors[i],
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DailyActionsDemoCard extends StatelessWidget {
  Widget _task({
    required bool done,
    required String title,
    required String chip,
    required String note,
  }) {
    return _innerCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 20,
            height: 20,
            margin: const EdgeInsets.only(top: 2),
            decoration: BoxDecoration(
              color: done ? NETokens.primaryContainer : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
              border: done ? null : Border.all(color: NETokens.outlineVariant),
            ),
            child: done
                ? const Icon(Icons.check, size: 14, color: Colors.white)
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _demoValue(12),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      flex: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: done
                              ? _kStitchSecondaryContainer
                              : NETokens.surfaceContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          chip,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10,
                            color: done
                                ? _kStitchOnSecondaryFixed
                                : _kStitchOnSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(note, style: _demoLabel(11)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _demoCard(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text("Today's Priorities", style: _demoValue(12)),
            ),
            const SizedBox(width: 8),
            Flexible(
              flex: 0,
              child: Text(
                '2 actions',
                style: GoogleFonts.jetBrainsMono(
                    fontSize: 11, color: _kStitchSecondary),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _task(
          done: true,
          title: 'Morning hydration + electrolytes',
          chip: '8:00 AM • Done ✓',
          note: 'Supports morning alertness',
        ),
        const SizedBox(height: 8),
        _task(
          done: false,
          title: '15-min post-lunch walk',
          chip: '1:30 PM • Pending',
          note: 'Helps stabilize afternoon energy',
        ),
      ],
    );
  }
}

class _BotanicalDemoCard extends StatelessWidget {
  Widget _field(String label, String value, {bool secondary = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _demoLabel(11)),
        const SizedBox(height: 2),
        Text(
          value,
          style: secondary
              ? GoogleFonts.manrope(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: _kStitchSecondary,
                )
              : _demoValue(11, weight: FontWeight.w500),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return _demoCard(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: NETokens.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: _kStitchPrimary.withOpacity(0.1)),
          ),
          child: Row(
            children: [
              const Icon(Icons.search,
                  size: 16, color: _kStitchOnSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Ashwagandha',
                  style: GoogleFonts.manrope(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: _kStitchPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _innerCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      'Ashwagandha',
                      style: GoogleFonts.manrope(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: _kStitchPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Withania somnifera',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11,
                        fontStyle: FontStyle.italic,
                        color: _kStitchOnSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _field(
                        'Traditional Uses', 'Adaptogen, stress & sleep support'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: _field('Active Compounds', 'Withanolides')),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _field(
                      'Available Research',
                      'Moderate clinical evidence',
                      secondary: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child:
                        _field('Safety', 'Check thyroid & sedative interactions'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EvidenceDemoCard extends StatelessWidget {
  Widget _field(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _demoLabel(11)),
        const SizedBox(height: 2),
        Text(value, style: _demoValue(11, weight: FontWeight.w500)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return _demoCard(
      children: [
        _innerCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'RESEARCH QUESTION',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 10,
                  color: _kStitchOnSurfaceVariant,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Does magnesium glycinate support sleep quality?',
                style: _demoValue(12),
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                      child:
                          _field('Study Type', 'Randomized Controlled Trials')),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _field(
                          'Evidence Sources', 'Peer-reviewed literature')),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _field(
                        'Main Findings', 'Modest improvement in sleep latency'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: _field('Limitations', 'Small sample sizes')),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _kStitchSecondaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: NETokens.primaryContainer,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Moderate confidence • Individual response varies',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: _kStitchOnSecondaryFixed,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProgressDemoCard extends StatelessWidget {
  Widget _bar(double fraction, Color color, double height) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: LinearProgressIndicator(
        value: fraction,
        minHeight: height,
        backgroundColor: NETokens.surfaceContainer,
        valueColor: AlwaysStoppedAnimation<Color>(color),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _demoCard(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text('Progress Overview', style: _demoValue(12)),
            ),
            const SizedBox(width: 8),
            _illustrativeBadge('Illustrative example — not clinical improvement'),
          ],
        ),
        const SizedBox(height: 10),
        _innerCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Energy & Sleep Consistency',
                      style: GoogleFonts.manrope(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: _kStitchPrimary,
                      ),
                    ),
                  ),
                  Text(
                    '68%',
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _kStitchPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _bar(0.68, NETokens.primaryContainer, 6),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _innerCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Changes in Readings', style: _demoLabel(10)),
                    const SizedBox(height: 2),
                    Text(
                      'Sleep regularity +12% over 14 days',
                      style: GoogleFonts.manrope(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _kStitchSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _innerCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Completed Daily Actions', style: _demoLabel(10)),
                    const SizedBox(height: 2),
                    Text(
                      '18 of 24 tasks',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _kStitchPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _bar(0.75, _kStitchSecondary, 4),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: _kStitchSecondaryContainer.withOpacity(0.6),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const Icon(Icons.auto_awesome,
                  size: 15, color: _kStitchOnSecondaryFixed),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Next: Maintain consistent 10:30 PM wind-down',
                  style: GoogleFonts.manrope(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: _kStitchOnSecondaryFixed,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
