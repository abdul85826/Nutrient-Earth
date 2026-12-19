// ==============================================================================
// Nutrient Earth — Native Mobile Onboarding Screens (Screens 04..17)
// All 14 canonical onboarding steps hydrated directly from OnboardingJourneyState,
// using HealthConcernDomain and UniversalDailyImpactCatalog, emitting exact
// NEBridge actions into StitchScreenHostWidget.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/services/onboarding_analytics.dart';
import '../../../features/onboarding/domain/canonical_onboarding_step.dart';
import '../../../features/onboarding/domain/daily_impact_domain.dart';
import '../../../features/onboarding/domain/health_concern_domain.dart';
import '../../../features/onboarding/state/onboarding_journey_state.dart';
import '../tokens/ne_tokens.dart';
import 'stitch_view_interface.dart';

Widget buildNativeOnboardingScreen({
  required int screenIndex,
  required String initialUrl,
  required OnStitchMessageCallback onMessage,
}) {
  final returnTo = Uri.tryParse(initialUrl)?.queryParameters['returnTo'];
  switch (screenIndex) {
    case 4:
      return _HealthGoalsStep(onMessage: onMessage, returnTo: returnTo);
    case 5:
      return _DifficultiesStep(onMessage: onMessage, returnTo: returnTo);
    case 6:
      return _DailyImpactStep(onMessage: onMessage, returnTo: returnTo);
    case 7:
      return _FoodChoicesStep(onMessage: onMessage, returnTo: returnTo);
    case 8:
      return _ReviewPhase1Step(onMessage: onMessage, returnTo: returnTo);
    case 9:
      return _PersonalDetailsStep(onMessage: onMessage, returnTo: returnTo);
    case 10:
      return _BodyMeasurementsStep(onMessage: onMessage, returnTo: returnTo);
    case 11:
      return _HealthConcernsStep(onMessage: onMessage, returnTo: returnTo);
    case 12:
      return _FoodRestrictionsStep(onMessage: onMessage, returnTo: returnTo);
    case 13:
      return _EatingRoutineStep(onMessage: onMessage, returnTo: returnTo);
    case 14:
      return _DailyActivityStep(onMessage: onMessage, returnTo: returnTo);
    case 15:
      return _SleepPatternsStep(onMessage: onMessage, returnTo: returnTo);
    case 16:
      return _KnowledgeLevelStep(onMessage: onMessage, returnTo: returnTo);
    case 17:
      return _CompletionStep(onMessage: onMessage, returnTo: returnTo);
    case 19:
      return _SafetyContextStep(onMessage: onMessage, returnTo: returnTo);
    default:
      return _HealthGoalsStep(onMessage: onMessage, returnTo: returnTo);
  }
}

class _OnboardingStepScaffold extends StatelessWidget {
  final int screenIndex;
  final String headline;
  final String subtitle;
  final Widget child;
  final String primaryLabel;
  final VoidCallback? onPrimaryPressed;
  final String? secondaryLabel;
  final VoidCallback? onSecondaryPressed;
  final OnStitchMessageCallback onMessage;

  const _OnboardingStepScaffold({
    required this.screenIndex,
    required this.headline,
    required this.subtitle,
    required this.child,
    required this.primaryLabel,
    required this.onPrimaryPressed,
    required this.onMessage,
    this.secondaryLabel,
    this.onSecondaryPressed,
  });

  @override
  Widget build(BuildContext context) {
    final step = CanonicalOnboardingStep.forStage(screenIndex);
    return Scaffold(
      backgroundColor: NETokens.background,
      appBar: AppBar(
        backgroundColor: NETokens.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          key: Key('step_${screenIndex}_back_btn'),
          icon: const Icon(Icons.arrow_back_rounded, color: NETokens.darkEvergreen),
          onPressed: () => onMessage({'type': 'GO_BACK'}),
        ),
        title: Text(
          step.stepHeader,
          style: GoogleFonts.jetBrainsMono(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: NETokens.botanicalTeal,
            letterSpacing: 1.1,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            key: Key('step_${screenIndex}_close_btn'),
            tooltip: 'Exit onboarding',
            icon: const Icon(Icons.close_rounded, color: NETokens.textSecondary),
            onPressed: () => onMessage({'type': 'NAVIGATE', 'route': '/today'}),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: LinearProgressIndicator(
            value: step.progressFraction,
            minHeight: 3,
            backgroundColor: NETokens.borderSubtle,
            valueColor: const AlwaysStoppedAnimation<Color>(NETokens.emerald),
          ),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          headline,
                          style: GoogleFonts.newsreader(
                            fontSize: 27,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: NETokens.darkEvergreen,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          subtitle,
                          style: GoogleFonts.manrope(
                            fontSize: 14,
                            height: 1.45,
                            color: NETokens.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 18),
                        child,
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  decoration: const BoxDecoration(
                    color: NETokens.background,
                    border: Border(top: BorderSide(color: NETokens.borderSubtle)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: 50,
                        child: FilledButton(
                          key: Key('step_${screenIndex}_continue_btn'),
                          style: FilledButton.styleFrom(
                            backgroundColor: NETokens.darkEvergreen,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: onPrimaryPressed,
                          child: Text(
                            primaryLabel,
                            style: GoogleFonts.manrope(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      if (secondaryLabel != null && onSecondaryPressed != null) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 42,
                          child: TextButton(
                            onPressed: onSecondaryPressed,
                            child: Text(
                              secondaryLabel!,
                              style: GoogleFonts.manrope(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: NETokens.emerald,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChoiceTileCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool selected;
  final bool multiSelect;
  final VoidCallback onTap;

  const _ChoiceTileCard({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.multiSelect = false,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFECF4EE) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? NETokens.emerald : NETokens.borderSubtle,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.manrope(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: NETokens.darkEvergreen,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      style: GoogleFonts.manrope(
                        fontSize: 12.5,
                        color: NETokens.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: selected ? NETokens.darkEvergreen : Colors.white,
                shape: multiSelect ? BoxShape.rectangle : BoxShape.circle,
                borderRadius: multiSelect ? BorderRadius.circular(6) : null,
                border: Border.all(
                  color: selected
                      ? NETokens.darkEvergreen
                      : const Color(0xFF4F5D56),
                  width: 1.75,
                ),
              ),
              child: selected
                  ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

// ==============================================================================
// SAFETY CONTEXT (virtual stage 19): the single optional step of the
// 2-screen initial onboarding. Conditions + allergies + dietary pattern in
// one skippable sheet; emits SAVE_SAFETY_CONTEXT with local selections.
// ==============================================================================

class _SafetyContextStep extends ConsumerStatefulWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _SafetyContextStep({required this.onMessage, this.returnTo});

  @override
  ConsumerState<_SafetyContextStep> createState() => _SafetyContextStepState();
}

class _SafetyContextStepState extends ConsumerState<_SafetyContextStep> {
  final Set<String> _concerns = {};
  final Set<String> _allergens = {};
  bool _noRestrictions = false;
  String _dietaryPattern = '';
  final TextEditingController _customAllergenCtrl = TextEditingController();
  final TextEditingController _customDietCtrl = TextEditingController();

  static const List<String> _commonAllergens = [
    'Peanuts', 'Tree nuts', 'Dairy / Casein', 'Eggs', 'Soy',
    'Wheat / Gluten', 'Shellfish', 'Fish', 'Sesame',
  ];

  static const List<(String, String)> _dietaryOptions = [
    ('none', 'No specific preference'),
    ('vegetarian', 'Vegetarian'),
    ('vegan', 'Vegan'),
    ('eggetarian', 'Eggetarian'),
    ('pescatarian', 'Pescatarian'),
    ('other', 'Other'),
  ];

  @override
  void initState() {
    super.initState();
    OnboardingAnalytics.stepViewed('safety_context');
    final journey = ref.read(onboardingJourneyProvider);
    _concerns.addAll(journey.prioritizedConcerns);
    _allergens.addAll(journey.allergens);
    _noRestrictions = journey.strictlyNoRestrictions;
    _dietaryPattern = journey.dietaryPattern;
    _customAllergenCtrl.text = journey.customAllergen;
    _customDietCtrl.text = journey.customDietaryPattern;
  }

  @override
  void dispose() {
    _customAllergenCtrl.dispose();
    _customDietCtrl.dispose();
    super.dispose();
  }

  void _emit({required bool skipped}) {
    if (skipped) OnboardingAnalytics.skipped('safety_context');
    widget.onMessage({
      'type': 'SAVE_SAFETY_CONTEXT',
      'skipped': skipped,
      'concerns': _noRestrictions ? _concerns.toList() : _concerns.toList(),
      'strictlyNoRestrictions': _noRestrictions,
      'allergens': _noRestrictions ? const <String>[] : _allergens.toList(),
      'customAllergen': _noRestrictions ? '' : _customAllergenCtrl.text.trim(),
      'dietaryPattern': _dietaryPattern,
      'customDietaryPattern': _dietaryPattern == 'other'
          ? _customDietCtrl.text.trim()
          : '',
      if (widget.returnTo != null) 'nextRoute': widget.returnTo,
    });
  }

  Widget _sectionHeader(String title) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Text(
          title,
          style: GoogleFonts.manrope(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: NETokens.darkEvergreen,
            letterSpacing: 0.4,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final pathologyDomains =
        HealthConcernDomain.allDomains.where((d) => d.isPathology).toList();
    return _OnboardingStepScaffold(
      screenIndex: 19,
      headline: 'Anything we should be careful with?',
      subtitle:
          'Optional — helps us keep food and supplement suggestions safe. '
          'You can add or change this anytime in your profile.',
      primaryLabel: 'Show my plan',
      onPrimaryPressed: () => _emit(skipped: false),
      secondaryLabel: 'Skip',
      onSecondaryPressed: () => _emit(skipped: true),
      onMessage: widget.onMessage,
      child: Column(
        key: const Key('safety_context_step'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeader('Health conditions you manage'),
          ...pathologyDomains.map(
            (d) => _ChoiceTileCard(
              title: d.name,
              subtitle: d.description,
              multiSelect: true,
              selected: _concerns.contains(d.name),
              onTap: () => setState(() {
                if (_concerns.contains(d.name)) {
                  _concerns.remove(d.name);
                } else {
                  _concerns.add(d.name);
                }
              }),
            ),
          ),
          _sectionHeader('Allergies & intolerances'),
          _ChoiceTileCard(
            key: const Key('safety_none_tile'),
            title: 'None of these',
            selected: _noRestrictions,
            onTap: () => setState(() {
              _noRestrictions = !_noRestrictions;
              if (_noRestrictions) _allergens.clear();
            }),
          ),
          ..._commonAllergens.map(
            (a) => _ChoiceTileCard(
              title: a,
              multiSelect: true,
              selected: !_noRestrictions && _allergens.contains(a),
              onTap: () => setState(() {
                _noRestrictions = false;
                if (_allergens.contains(a)) {
                  _allergens.remove(a);
                } else {
                  _allergens.add(a);
                }
              }),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('safety_custom_allergen_field'),
            controller: _customAllergenCtrl,
            enabled: !_noRestrictions,
            decoration: InputDecoration(
              labelText: 'Other allergies (optional)',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          _sectionHeader('Dietary pattern'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (value, label) in _dietaryOptions)
                ChoiceChip(
                  key: Key('safety_diet_$value'),
                  label: Text(label),
                  selected: _dietaryPattern == value,
                  onSelected: (_) =>
                      setState(() => _dietaryPattern = value),
                ),
            ],
          ),
          if (_dietaryPattern == 'other') ...[
            const SizedBox(height: 10),
            TextField(
              key: const Key('safety_custom_diet_field'),
              controller: _customDietCtrl,
              decoration: InputDecoration(
                labelText: 'Describe your dietary pattern',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ==============================================================================
// SCREEN 04: Health Goals & Conditions Discovery
// ==============================================================================
class _HealthGoalsStep extends ConsumerStatefulWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _HealthGoalsStep({required this.onMessage, this.returnTo});

  @override
  ConsumerState<_HealthGoalsStep> createState() => _HealthGoalsStepState();
}

class _HealthGoalsStepState extends ConsumerState<_HealthGoalsStep> {
  final Set<String> _selectedIds = {};
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _customCtrl = TextEditingController();
  String _diabetesType = '';
  String? _validationError;

  static const Map<String, List<String>> _relatedDomainsMap = {
    'diabetes_blood_glucose': [
      'weight_management',
      'cardiovascular_health',
      'nutrition_deficiencies',
    ],
    'cardiovascular_health': [
      'diabetes_blood_glucose',
      'weight_management',
      'sleep_recovery',
    ],
    'weight_management': [
      'diabetes_blood_glucose',
      'fitness_performance',
      'digestive_health',
    ],
    'hormonal_metabolic': [
      'energy_fatigue',
      'diabetes_blood_glucose',
      'sleep_recovery',
    ],
    'digestive_health': [
      'food_allergies_intolerances',
      'nutrition_deficiencies',
      'general_wellness',
    ],
    'sleep_recovery': [
      'mental_wellbeing_stress',
      'energy_fatigue',
      'fitness_performance',
    ],
  };

  @override
  void initState() {
    super.initState();
    final journey = ref.read(onboardingJourneyProvider);
    _selectedIds.addAll(journey.selectedConcernIds);
    for (final g in journey.healthGoals) {
      for (final d in HealthConcernDomain.allDomains) {
        if (d.name.toLowerCase() == g.toLowerCase() || d.id == g) {
          _selectedIds.add(d.id);
        }
      }
    }
    _customCtrl.text = journey.customPrimaryConcern;
    _diabetesType = journey.questionAnswers['diabetesType']?.toString() ?? '';
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _customCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final customText = _customCtrl.text.trim();
    if (_selectedIds.isEmpty && customText.isEmpty) {
      setState(() {
        _validationError = 'Select at least one goal or focus area to continue.';
      });
      return;
    }

    final names = <String>[];
    for (final id in _selectedIds) {
      final d = HealthConcernDomain.findById(id);
      if (d != null) names.add(d.name);
    }
    if (customText.isNotEmpty) names.add(customText);

    OnboardingAnalytics.goalSelected(goalCount: names.length);
    widget.onMessage({
      'type': 'SAVE_GOALS',
      'goals': names,
      'goalIds': _selectedIds.toList(),
      if (_selectedIds.contains('diabetes_blood_glucose') &&
          _diabetesType.isNotEmpty)
        'diabetesType': _diabetesType,
      if (customText.isNotEmpty) 'customConcern': customText,
      if (widget.returnTo != null) 'nextRoute': widget.returnTo,
    });
  }

  /// 2-screen onboarding: skipping the goal seeds a sensible default so
  /// personalization still works; the safety step remains skippable too.
  void _skip() {
    OnboardingAnalytics.skipped('goals');
    if (_selectedIds.isEmpty && _customCtrl.text.trim().isEmpty) {
      widget.onMessage({
        'type': 'SAVE_GOALS',
        'goals': const ['General Health & Wellness'],
        'goalIds': const ['general_wellness'],
        'skipped': true,
        if (widget.returnTo != null) 'nextRoute': widget.returnTo,
      });
      return;
    }
    _submit();
  }

  @override
  Widget build(BuildContext context) {
    final domains = HealthConcernDomain.search(_searchCtrl.text);
    final relatedIds = <String>{};
    for (final id in _selectedIds) {
      for (final rel in _relatedDomainsMap[id] ?? const <String>[]) {
        if (!_selectedIds.contains(rel)) relatedIds.add(rel);
      }
    }

    return _OnboardingStepScaffold(
      screenIndex: 4,
      headline: 'What brings you here today?',
      subtitle:
          'Select all goals or conditions you want Nutrient Earth to tailor around. Start with just one — sharing a relevant condition helps us keep guidance safe, for example around blood sugar.',
      primaryLabel: 'Continue',
      onPrimaryPressed: _submit,
      secondaryLabel: 'Skip for now',
      onSecondaryPressed: _skip,
      onMessage: widget.onMessage,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('goals_search_field'),
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search goals, conditions, or focus areas...',
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: NETokens.borderSubtle),
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_validationError != null) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _validationError!,
                style: GoogleFonts.manrope(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: NETokens.error,
                ),
              ),
            ),
          ],
          if (_selectedIds.contains('diabetes_blood_glucose')) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFECF4EE),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: NETokens.borderDefault),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Glycemic context (optional)',
                    style: GoogleFonts.manrope(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: NETokens.darkEvergreen,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Only if relevant — helps us avoid suggestions that may not suit your blood-sugar management.',
                    style: GoogleFonts.manrope(
                      fontSize: 12,
                      color: NETokens.textSecondary,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      'Type 2 Diabetes',
                      'Prediabetes',
                      'Type 1 Diabetes',
                      'Gestational',
                    ].map((opt) {
                      final active = _diabetesType == opt;
                      return ChoiceChip(
                        label: Text(opt),
                        selected: active,
                        backgroundColor: Colors.white,
                        selectedColor: NETokens.darkEvergreen,
                        checkmarkColor: Colors.white,
                        side: BorderSide(
                          color: active
                              ? NETokens.darkEvergreen
                              : const Color(0xFF5A6560),
                        ),
                        labelStyle: TextStyle(
                          color: active ? Colors.white : NETokens.darkEvergreen,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) =>
                            setState(() => _diabetesType = active ? '' : opt),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ],
          if (relatedIds.isNotEmpty) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: NETokens.borderDefault),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Related integrated areas',
                    style: GoogleFonts.manrope(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: NETokens.emerald,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: relatedIds.map((id) {
                      final d = HealthConcernDomain.findById(id);
                      if (d == null) return const SizedBox.shrink();
                      return ActionChip(
                        label: Text('+ ${d.name}'),
                        backgroundColor: const Color(0xFFECF4EE),
                        side: const BorderSide(color: Color(0xFF5A6560)),
                        labelStyle: const TextStyle(
                          color: NETokens.darkEvergreen,
                          fontWeight: FontWeight.w600,
                        ),
                        onPressed: () => setState(() {
                          _selectedIds.add(id);
                          _validationError = null;
                        }),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ],
          ...domains.map(
            (d) => _ChoiceTileCard(
              key: Key('goal_domain_${d.id}'),
              title: d.name,
              subtitle: d.description,
              multiSelect: true,
              selected: _selectedIds.contains(d.id),
              onTap: () {
                setState(() {
                  if (_selectedIds.contains(d.id)) {
                    _selectedIds.remove(d.id);
                  } else {
                    _selectedIds.add(d.id);
                  }
                  _validationError = null;
                });
              },
            ),
          ),
          if (_selectedIds.contains('other_concerns') || domains.isEmpty) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _customCtrl,
              decoration: InputDecoration(
                labelText: 'Describe your custom goal or focus area',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ==============================================================================
// SCREEN 05: Everyday Obstacles & Difficulties
// ==============================================================================
class _DifficultiesStep extends ConsumerStatefulWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _DifficultiesStep({required this.onMessage, this.returnTo});

  @override
  ConsumerState<_DifficultiesStep> createState() => _DifficultiesStepState();
}

class _DifficultiesStepState extends ConsumerState<_DifficultiesStep> {
  final Set<String> _selected = {};
  final TextEditingController _noteCtrl = TextEditingController();

  static const List<(String, String)> _allObstacles = [
    ('Feeling tired or weak', 'Daytime slumps or fatigue'),
    ('Difficulty completing everyday tasks', 'Focus or stamina dips'),
    ('Daytime sleepiness', 'Sleep inertia or afternoon tiredness'),
    ('Slow recovery after physical activity', 'Prolonged soreness'),
    ('Bloating or stomach discomfort', 'Post-meal digestive symptoms'),
    ('Constipation', 'Irregular or sluggish transit'),
    ('Difficulty falling or staying asleep', 'Broken sleep rhythm'),
    ('Strong cravings or appetite swings', 'Energy crashes between meals'),
    ('Difficulty walking or standing comfortably', 'Joint or mobility strain'),
    ('Excessive thirst or glucose spikes', 'Post-meal thirst or swings'),
  ];

  @override
  void initState() {
    super.initState();
    final journey = ref.read(onboardingJourneyProvider);
    _selected.addAll(journey.difficulties);
    _noteCtrl.text = journey.difficultiesNote;
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingStepScaffold(
      screenIndex: 5,
      headline: 'Any everyday obstacles?',
      subtitle:
          'Select what gets in the way most often, or skip if none apply right now.',
      primaryLabel: 'Continue',
      onPrimaryPressed: () {
        widget.onMessage({
          'type': 'SAVE_DIFFICULTIES',
          'difficulties': _selected.toList(),
          'note': _noteCtrl.text.trim(),
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      secondaryLabel: 'Skip for now',
      onSecondaryPressed: () {
        widget.onMessage({
          'type': 'SAVE_DIFFICULTIES',
          'difficulties': const <String>[],
          'note': '',
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      onMessage: widget.onMessage,
      child: Column(
        children: [
          ..._allObstacles.map(
            (item) => _ChoiceTileCard(
              title: item.$1,
              subtitle: item.$2,
              multiSelect: true,
              selected: _selected.contains(item.$1),
              onTap: () {
                setState(() {
                  if (_selected.contains(item.$1)) {
                    _selected.remove(item.$1);
                  } else {
                    _selected.add(item.$1);
                  }
                });
              },
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _noteCtrl,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: 'Anything else you want to note? (optional)',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ==============================================================================
// SCREEN 06: Life / Daily Impact Calibration
// ==============================================================================
class _DailyImpactStep extends ConsumerStatefulWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _DailyImpactStep({required this.onMessage, this.returnTo});

  @override
  ConsumerState<_DailyImpactStep> createState() => _DailyImpactStepState();
}

class _DailyImpactStepState extends ConsumerState<_DailyImpactStep> {
  final Map<String, int> _impacts = {};
  bool _fluctuates = false;
  String? _error;
  late List<DailyImpactSpecimen> _specimens;

  @override
  void initState() {
    super.initState();
    final journey = ref.read(onboardingJourneyProvider);
    _impacts.addAll(journey.dailyImpacts);
    _fluctuates = journey.impactFluctuates;
    _specimens = UniversalDailyImpactCatalog.resolveSpecimensForUser(
      selectedConcernIds: journey.selectedConcernIds,
      explicitlySelectedDifficulties: journey.difficulties,
    );
    // No pre-filled ratings: unrated specimens stay unset and are caught
    // by validation on Continue (or the explicit Skip action), so stored
    // impact data always reflects what the user actually chose.
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingStepScaffold(
      screenIndex: 6,
      headline: 'How much do these affect your day?',
      subtitle:
          'Rate typical impact from 1 (Mild) to 4 (Severe) so recommendations fit your capacity.',
      primaryLabel: 'Continue',
      onPrimaryPressed: () {
        if (_specimens.any((s) => (_impacts[s.code] ?? 0) == 0)) {
          setState(() => _error = 'Please rate each item, or tap Skip this step.');
          return;
        }
        widget.onMessage({
          'type': 'SAVE_DAILY_IMPACTS',
          'impacts': _impacts,
          'impactFluctuates': _fluctuates,
          'skipped': false,
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      secondaryLabel: 'Skip this step',
      onSecondaryPressed: () {
        widget.onMessage({
          'type': 'SAVE_DAILY_IMPACTS',
          'skipped': true,
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      onMessage: widget.onMessage,
      child: Column(
        children: [
          if (_error != null) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error!,
                style: GoogleFonts.manrope(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: NETokens.error,
                ),
              ),
            ),
          ],
          ..._specimens.map((s) {
            final current = _impacts[s.code] ?? 0;
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: NETokens.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.title,
                    style: GoogleFonts.manrope(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: NETokens.darkEvergreen,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      (1, 'Mild'),
                      (2, 'Moderate'),
                      (3, 'High'),
                      (4, 'Severe'),
                    ].map((level) {
                      final active = current == level.$1;
                      return ChoiceChip(
                        label: Text(level.$2),
                        selected: active,
                        backgroundColor: Colors.white,
                        selectedColor: NETokens.darkEvergreen,
                        checkmarkColor: Colors.white,
                        side: BorderSide(
                          color: active
                              ? NETokens.darkEvergreen
                              : const Color(0xFF5A6560),
                        ),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          color: active ? Colors.white : NETokens.darkEvergreen,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) {
                          setState(() {
                            _impacts[s.code] = level.$1;
                            _error = null;
                          });
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            );
          }),
          Material(
            color: Colors.transparent,
            child: SwitchListTile(
              value: _fluctuates,
            activeColor: NETokens.darkEvergreen,
            contentPadding: EdgeInsets.zero,
            title: Text(
              'These fluctuate significantly day to day',
              style: GoogleFonts.manrope(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            onChanged: (v) => setState(() => _fluctuates = v),
            ),
          ),
        ],
      ),
    );
  }
}

// ==============================================================================
// SCREEN 07: Dietary Baseline & Intolerances
// ==============================================================================
class _FoodChoicesStep extends ConsumerStatefulWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _FoodChoicesStep({required this.onMessage, this.returnTo});

  @override
  ConsumerState<_FoodChoicesStep> createState() => _FoodChoicesStepState();
}

class _FoodChoicesStepState extends ConsumerState<_FoodChoicesStep> {
  String _pattern = '';
  String? _error;
  final Set<String> _intolerances = {};
  final TextEditingController _customDietCtrl = TextEditingController();
  final TextEditingController _avoidCtrl = TextEditingController();

  static const List<(String, String, String)> _patterns = [
    ('none', 'Omnivorous / Balanced', 'Includes plant & animal whole foods'),
    ('vegetarian', 'Vegetarian', 'Plant-forward with dairy or eggs'),
    ('vegan', 'Vegan', '100% plant-based food sources'),
    ('eggetarian', 'Eggetarian', 'Vegetarian including whole eggs'),
    ('pescatarian', 'Pescatarian', 'Vegetarian plus fish & seafood'),
    ('other', 'Other pattern', 'Specify custom cultural or medical pattern'),
  ];

  static const List<String> _intoleranceOptions = [
    'Lactose intolerance',
    'Gluten-related concerns',
    'FODMAP / Fermentables',
    'Nightshades or Histamine',
  ];

  @override
  void initState() {
    super.initState();
    final journey = ref.read(onboardingJourneyProvider);
    if (journey.dietaryPattern.isNotEmpty) {
      _pattern = journey.dietaryPattern;
    }
    _customDietCtrl.text = journey.customDietaryPattern;
    _intolerances.addAll(journey.foodIntolerances);
    _avoidCtrl.text = journey.foodsToAvoid.join(', ');
  }

  @override
  void dispose() {
    _customDietCtrl.dispose();
    _avoidCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingStepScaffold(
      screenIndex: 7,
      headline: 'What best matches your food baseline?',
      subtitle: 'Used to personalize nutrient & recipe alternatives safely.',
      primaryLabel: 'Continue',
      onPrimaryPressed: () {
        if (_pattern.isEmpty) {
          setState(() => _error = 'Please choose the pattern closest to your usual diet.');
          return;
        }
        final avoidList = _avoidCtrl.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        widget.onMessage({
          'type': 'SAVE_FOOD_CHOICES',
          'dietaryPattern': _pattern,
          if (_pattern == 'other') 'customDietaryPattern': _customDietCtrl.text.trim(),
          'foodIntolerances': _intolerances.toList(),
          'foodsToAvoid': avoidList,
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      secondaryLabel: 'Skip for now',
      onSecondaryPressed: () {
        final avoidList = _avoidCtrl.text
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        widget.onMessage({
          'type': 'SAVE_FOOD_CHOICES',
          'dietaryPattern': '',
          'skipped': true,
          'foodIntolerances': _intolerances.toList(),
          'foodsToAvoid': avoidList,
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      onMessage: widget.onMessage,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error!,
                style: GoogleFonts.manrope(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: NETokens.error,
                ),
              ),
            ),
          ],
          ..._patterns.map(
            (p) => _ChoiceTileCard(
              title: p.$2,
              subtitle: p.$3,
              selected: _pattern == p.$1,
              onTap: () => setState(() {
                _pattern = p.$1;
                _error = null;
              }),
            ),
          ),
          if (_pattern == 'other') ...[
            TextField(
              controller: _customDietCtrl,
              decoration: InputDecoration(
                labelText: 'Describe your dietary pattern',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 8),
          Text(
            'Digestive intolerances (optional)',
            style: GoogleFonts.manrope(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: NETokens.darkEvergreen,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _intoleranceOptions.map((opt) {
              final selected = _intolerances.contains(opt);
              return FilterChip(
                label: Text(opt),
                selected: selected,
                backgroundColor: Colors.white,
                selectedColor: NETokens.darkEvergreen,
                checkmarkColor: Colors.white,
                side: BorderSide(
                  color: selected
                      ? NETokens.darkEvergreen
                      : const Color(0xFF5A6560),
                ),
                labelStyle: TextStyle(
                  fontSize: 12.5,
                  color: selected ? Colors.white : NETokens.darkEvergreen,
                  fontWeight: FontWeight.w600,
                ),
                onSelected: (v) {
                  setState(() {
                    if (v) {
                      _intolerances.add(opt);
                    } else {
                      _intolerances.remove(opt);
                    }
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _avoidCtrl,
            decoration: InputDecoration(
              labelText: 'Foods to avoid (comma separated, optional)',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ==============================================================================
// SCREEN 08: Phase 1 Review Checkpoint
// ==============================================================================
class _ReviewPhase1Step extends ConsumerWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _ReviewPhase1Step({required this.onMessage, this.returnTo});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final journey = ref.watch(onboardingJourneyProvider);
    return _OnboardingStepScaffold(
      screenIndex: 8,
      headline: 'Your Phase 1 foundation',
      subtitle:
          'Review or refine your goals and food choices before setting up your metabolic profile.',
      primaryLabel: 'Confirm & Continue to Physiology',
      onPrimaryPressed: () {
        onMessage({
          'type': 'CONFIRM_PHASE1',
          if (returnTo != null) 'nextRoute': returnTo,
        });
      },
      onMessage: onMessage,
      child: Column(
        children: [
          _ReviewItemCard(
            title: 'Health Goals',
            value: journey.healthGoals.isEmpty
                ? 'Not answered yet'
                : journey.healthGoals.join(', '),
            onEdit: () => onMessage({
              'type': 'NAVIGATE',
              'route': '/onboarding/health-goals?returnTo=/onboarding/review-phase1',
            }),
          ),
          _ReviewItemCard(
            title: 'Everyday Obstacles',
            value: journey.difficulties.isEmpty
                ? 'None selected'
                : journey.difficulties.join(', '),
            onEdit: () => onMessage({
              'type': 'NAVIGATE',
              'route': '/onboarding/difficulties?returnTo=/onboarding/review-phase1',
            }),
          ),
          _ReviewItemCard(
            title: 'Dietary Pattern & Intolerances',
            value: [
              if (journey.dietaryPattern.isNotEmpty)
                _formatDietaryPatternLabel(journey.dietaryPattern),
              ...journey.foodIntolerances,
            ].join(', ').ifEmptyFallback('Not answered yet'),
            onEdit: () => onMessage({
              'type': 'NAVIGATE',
              'route': '/onboarding/food-choices?returnTo=/onboarding/review-phase1',
            }),
          ),
          _ReviewItemCard(
            title: 'Daily Impact',
            value: journey.dailyImpacts.isEmpty
                ? (journey.dailyImpactsSkipped ? 'Skipped for now' : 'Not rated yet')
                : '${journey.dailyImpacts.length} area${journey.dailyImpacts.length == 1 ? '' : 's'} rated${journey.impactFluctuates ? ' • varies day to day' : ''}',
            onEdit: () => onMessage({
              'type': 'NAVIGATE',
              'route': '/onboarding/daily-impact?returnTo=/onboarding/review-phase1',
            }),
          ),
        ],
      ),
    );
  }
}

String _formatDietaryPatternLabel(String rawPattern) {
  switch (rawPattern.trim().toLowerCase()) {
    case '':
      return 'Not answered yet';
    case 'none':
    case 'omnivorous':
    case 'balanced':
      return 'Omnivorous / Balanced';
    case 'vegetarian':
      return 'Vegetarian';
    case 'vegan':
      return 'Vegan';
    case 'eggetarian':
      return 'Eggetarian';
    case 'pescatarian':
      return 'Pescatarian';
    case 'other':
      return 'Custom Dietary Pattern';
    default:
      return _humanizeEnumLabel(rawPattern);
  }
}

String _humanizeEnumLabel(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  if (!trimmed.contains('_') && !trimmed.contains('-')) {
    return trimmed;
  }
  final words = trimmed
      .replaceAll('-', ' ')
      .replaceAll('_', ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return trimmed;
  return words
      .asMap()
      .entries
      .map((e) {
        final w = e.value;
        return e.key == 0
            ? '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}'
            : w.toLowerCase();
      })
      .join(' ');
}

String _formatActivityLevelLabel(String rawLevel) {
  switch (rawLevel.trim().toLowerCase()) {
    case '':
      return 'Unset';
    case 'sedentary':
    case 'mostly sitting':
    case 'mostly_sitting':
      return 'Mostly sitting';
    case 'light':
    case 'lightly active':
    case 'lightly_active':
      return 'Lightly active';
    case 'moderate':
    case 'moderately active':
    case 'moderately_active':
      return 'Moderately active';
    case 'active':
    case 'very active':
    case 'very_active':
    case 'athlete':
      return 'Very active';
    default:
      return _humanizeEnumLabel(rawLevel);
  }
}

String _formatSleepQualityLabel(String rawQuality) {
  switch (rawQuality.trim().toLowerCase()) {
    case '':
      return 'Unset';
    case 'good_consistent':
    case 'good':
    case 'restorative & consistent':
      return 'Restorative & consistent';
    case 'sometimes_disturbed':
    case 'sometimes light or disturbed':
      return 'Sometimes light or disturbed';
    case 'difficulty_sleeping':
    case 'difficulty falling or staying asleep':
      return 'Difficulty falling or staying asleep';
    case 'irregular_schedule':
    case 'irregular':
    case 'irregular or shift schedule':
      return 'Irregular or shift schedule';
    default:
      return _humanizeEnumLabel(rawQuality);
  }
}

String _formatKnowledgeLevelLabel(String rawLevel) {
  switch (rawLevel.trim().toLowerCase()) {
    case '':
    case 'basics':
    case 'practical with brief science':
      return 'Practical with brief science';
    case 'beginner':
    case 'keep it simple & practical':
      return 'Keep it simple & practical';
    case 'intermediate':
    case 'research-grounded':
    case 'research_grounded':
      return 'Research-grounded';
    case 'advanced':
    case 'deep clinical & biochemistry detail':
      return 'Deep clinical & biochemistry detail';
    default:
      return _humanizeEnumLabel(rawLevel);
  }
}

extension on String {
  String ifEmptyFallback(String fallback) => trim().isEmpty ? fallback : this;
}

class _ReviewItemCard extends StatelessWidget {
  final String title;
  final String value;
  final VoidCallback onEdit;

  const _ReviewItemCard({
    required this.title,
    required this.value,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: NETokens.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: NETokens.botanicalTeal,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: GoogleFonts.manrope(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: NETokens.darkEvergreen,
                  ),
                ),
              ],
            ),
          ),
          TextButton(onPressed: onEdit, child: const Text('Edit')),
        ],
      ),
    );
  }
}

// ==============================================================================
// SCREEN 09: Personal Details (Name, Age, Biological Sex)
// ==============================================================================
class _PersonalDetailsStep extends ConsumerStatefulWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _PersonalDetailsStep({required this.onMessage, this.returnTo});

  @override
  ConsumerState<_PersonalDetailsStep> createState() =>
      _PersonalDetailsStepState();
}

class _PersonalDetailsStepState extends ConsumerState<_PersonalDetailsStep> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _ageCtrl = TextEditingController();
  String _gender = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    final journey = ref.read(onboardingJourneyProvider);
    _nameCtrl.text = journey.firstName;
    if (journey.age > 0) _ageCtrl.text = '${journey.age}';
    if (journey.biologicalSex.isNotEmpty &&
        journey.biologicalSex != 'unspecified') {
      _gender = journey.biologicalSex;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _ageCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    final age = int.tryParse(_ageCtrl.text.trim());
    if (name.isEmpty) {
      setState(() => _error = 'Please enter your preferred first name.');
      return;
    }
    if (age == null || age < 18 || age > 120) {
      setState(() => _error = 'Please enter an adult age between 18 and 120.');
      return;
    }
    if (_gender.isEmpty) {
      setState(() => _error =
          'Please choose an option so we can calibrate reference ranges correctly.');
      return;
    }

    widget.onMessage({
      'type': 'SAVE_PERSONAL_DETAILS',
      'name': name,
      'age': age,
      'gender': _gender,
      if (widget.returnTo != null) 'nextRoute': widget.returnTo,
    });
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingStepScaffold(
      screenIndex: 9,
      headline: 'Tell us about yourself',
      subtitle:
          'Used strictly for personalized greetings and reference range calibration.',
      primaryLabel: 'Continue',
      onPrimaryPressed: _submit,
      onMessage: widget.onMessage,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('personal_name_field'),
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: 'First or preferred name',
              hintText: 'e.g. Aarav',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const Key('personal_age_field'),
            controller: _ageCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Age (years)',
              hintText: 'e.g. 32',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Biological reference sex',
            style: GoogleFonts.manrope(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: NETokens.darkEvergreen,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              ('female', 'Female'),
              ('male', 'Male'),
              ('other', 'Other'),
              ('unspecified', 'Prefer not to say'),
            ].map((item) {
              final active = _gender == item.$1;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Center(
                      child: Text(
                        item.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    selected: active,
                    backgroundColor: Colors.white,
                    selectedColor: NETokens.darkEvergreen,
                    checkmarkColor: Colors.white,
                    side: BorderSide(
                      color: active
                          ? NETokens.darkEvergreen
                          : const Color(0xFF5A6560),
                    ),
                    labelStyle: TextStyle(
                      color: active ? Colors.white : NETokens.darkEvergreen,
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                    onSelected: (_) => setState(() => _gender = item.$1),
                  ),
                ),
              );
            }).toList(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: GoogleFonts.manrope(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: NETokens.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ==============================================================================
// SCREEN 10: Body Measurements (Height ft/cm & Weight lb/kg)
// ==============================================================================
class _BodyMeasurementsStep extends ConsumerStatefulWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _BodyMeasurementsStep({required this.onMessage, this.returnTo});

  @override
  ConsumerState<_BodyMeasurementsStep> createState() =>
      _BodyMeasurementsStepState();
}

class _BodyMeasurementsStepState extends ConsumerState<_BodyMeasurementsStep> {
  final TextEditingController _ftCtrl = TextEditingController();
  final TextEditingController _inCtrl = TextEditingController();
  final TextEditingController _cmCtrl = TextEditingController();
  final TextEditingController _weightCtrl = TextEditingController();

  String _heightUnit = 'ft';
  String _weightUnit = 'lb';
  bool _weightSkipped = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final journey = ref.read(onboardingJourneyProvider);
    _heightUnit = journey.heightUnit == 'cm' ? 'cm' : 'ft';
    _weightUnit = journey.weightUnit == 'kg' ? 'kg' : 'lb';
    _weightSkipped = journey.weightSkipped;

    if (journey.heightCm != null && journey.heightCm! > 0) {
      _cmCtrl.text = '${journey.heightCm!.round()}';
      final totalInches = (journey.heightCm! / 2.54).round();
      _ftCtrl.text = '${totalInches ~/ 12}';
      _inCtrl.text = '${totalInches % 12}';
    }
    // No pre-filled measurements: defaults would silently submit another
    // person's height as the user's own. Fields start empty (hints only).

    if (!_weightSkipped && journey.weightKg != null && journey.weightKg! > 0) {
      _weightCtrl.text = _weightUnit == 'kg'
          ? journey.weightKg!.toStringAsFixed(1)
          : '${(journey.weightKg! / 0.45359237).round()}';
    }
  }

  @override
  void dispose() {
    _ftCtrl.dispose();
    _inCtrl.dispose();
    _cmCtrl.dispose();
    _weightCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    double? heightCm;
    if (_heightUnit == 'cm') {
      heightCm = double.tryParse(_cmCtrl.text.trim());
    } else {
      final ft = double.tryParse(_ftCtrl.text.trim());
      final inches = double.tryParse(_inCtrl.text.trim()) ?? 0;
      if (ft != null) {
        heightCm = ((ft * 12) + inches) * 2.54;
      }
    }

    if (heightCm == null || heightCm < 90 || heightCm > 250) {
      setState(() => _error = 'Please enter a valid height between 90 and 250 cm.');
      return;
    }

    double? weightKg;
    if (!_weightSkipped) {
      final raw = double.tryParse(_weightCtrl.text.trim());
      if (raw != null) {
        weightKg = _weightUnit == 'kg' ? raw : raw * 0.45359237;
        if (weightKg < 25 || weightKg > 350) {
          setState(() => _error = 'Please enter a valid weight between 25 and 350 kg.');
          return;
        }
      }
    }

    widget.onMessage({
      'type': 'SAVE_BODY_MEASUREMENTS',
      'heightCm': double.parse(heightCm.toStringAsFixed(1)),
      'weightKg':
          weightKg != null ? double.parse(weightKg.toStringAsFixed(1)) : null,
      'heightUnit': _heightUnit,
      'weightUnit': _weightUnit,
      'weightSkipped': _weightSkipped,
      if (widget.returnTo != null) 'nextRoute': widget.returnTo,
    });
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingStepScaffold(
      screenIndex: 10,
      headline: 'Body measurements',
      subtitle:
          'Calibrates baseline metabolic energy needs (BMR) — never used to judge or compare.',
      primaryLabel: 'Continue',
      onPrimaryPressed: _submit,
      onMessage: widget.onMessage,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Height',
                  style: GoogleFonts.manrope(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: NETokens.darkEvergreen,
                  ),
                ),
              ),
              SegmentedButton<String>(
                style: SegmentedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                segments: const [
                  ButtonSegment(value: 'ft', label: Text('ft/in')),
                  ButtonSegment(value: 'cm', label: Text('cm')),
                ],
                selected: {_heightUnit},
                onSelectionChanged: (s) => setState(() => _heightUnit = s.first),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_heightUnit == 'cm')
            TextField(
              key: const Key('height_cm_field'),
              controller: _cmCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Centimeters',
              hintText: '178',
                suffixText: 'cm',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('height_ft_field'),
                    controller: _ftCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Feet',
                      hintText: '5',
                      suffixText: 'ft',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const Key('height_in_field'),
                    controller: _inCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Inches',
                      hintText: '10',
                      suffixText: 'in',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Current weight',
                  style: GoogleFonts.manrope(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: NETokens.darkEvergreen,
                  ),
                ),
              ),
              SegmentedButton<String>(
                style: SegmentedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                segments: const [
                  ButtonSegment(value: 'lb', label: Text('lb')),
                  ButtonSegment(value: 'kg', label: Text('kg')),
                ],
                selected: {_weightUnit},
                onSelectionChanged: (s) => setState(() => _weightUnit = s.first),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('weight_value_field'),
            controller: _weightCtrl,
            enabled: !_weightSkipped,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Weight',
              hintText: _weightUnit == 'kg' ? '72' : '160',
              suffixText: _weightUnit,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          Material(
            color: Colors.transparent,
            child: CheckboxListTile(
              value: _weightSkipped,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              'Prefer to skip weight for now',
              style: GoogleFonts.manrope(fontSize: 13),
            ),
            onChanged: (v) {
              setState(() {
                _weightSkipped = v ?? false;
                if (_weightSkipped) _weightCtrl.clear();
              });
            },
            ),
          ),
          if (_error != null) ...[
            Text(
              _error!,
              style: GoogleFonts.manrope(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: NETokens.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ==============================================================================
// SCREEN 11: Prioritized Health Concerns
// ==============================================================================
class _HealthConcernsStep extends ConsumerStatefulWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _HealthConcernsStep({required this.onMessage, this.returnTo});

  @override
  ConsumerState<_HealthConcernsStep> createState() =>
      _HealthConcernsStepState();
}

class _HealthConcernsStepState extends ConsumerState<_HealthConcernsStep> {
  final Set<String> _selected = {};

  static const List<String> _concernOptions = [
    'Weight management',
    'Blood Sugar & Diabetes',
    'Fatty Liver & Liver Health',
    'Heart Health & Cholesterol',
    'Gut & Digestive Problems',
    'Low Energy & Nutritional Deficiencies',
    'Stress & Sleep Problems',
    'Fitness & Recovery',
    'Other Health Concerns',
  ];

  @override
  void initState() {
    super.initState();
    final journey = ref.read(onboardingJourneyProvider);
    _selected.addAll(journey.prioritizedConcerns);
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingStepScaffold(
      screenIndex: 11,
      headline: 'Prioritize key focus areas',
      subtitle:
          'We use this only to rank your daily tasks and evidence — it is not a diagnosis.',
      primaryLabel: 'Continue',
      onPrimaryPressed: () {
        widget.onMessage({
          'type': 'SAVE_HEALTH_CONCERNS',
          'concerns': _selected.toList(),
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      secondaryLabel: 'Skip for now',
      onSecondaryPressed: () {
        widget.onMessage({
          'type': 'SAVE_HEALTH_CONCERNS',
          'concerns': const <String>[],
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      onMessage: widget.onMessage,
      child: Column(
        children: _concernOptions
            .map(
              (c) => _ChoiceTileCard(
                title: c,
                multiSelect: true,
                selected: _selected.contains(c),
                onTap: () {
                  setState(() {
                    if (_selected.contains(c)) {
                      _selected.remove(c);
                    } else {
                      _selected.add(c);
                    }
                  });
                },
              ),
            )
            .toList(),
      ),
    );
  }
}

// ==============================================================================
// SCREEN 12: Food Restrictions & Allergens
// ==============================================================================
class _FoodRestrictionsStep extends ConsumerStatefulWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _FoodRestrictionsStep({required this.onMessage, this.returnTo});

  @override
  ConsumerState<_FoodRestrictionsStep> createState() =>
      _FoodRestrictionsStepState();
}

class _FoodRestrictionsStepState extends ConsumerState<_FoodRestrictionsStep> {
  bool _noRestrictions = false;
  final Set<String> _allergens = {};
  final TextEditingController _customCtrl = TextEditingController();

  static const List<String> _commonAllergens = [
    'Peanuts',
    'Tree nuts',
    'Dairy / Casein',
    'Eggs',
    'Soy',
    'Wheat / Gluten',
    'Shellfish',
    'Fish',
    'Sesame',
  ];

  @override
  void initState() {
    super.initState();
    final journey = ref.read(onboardingJourneyProvider);
    _noRestrictions = journey.strictlyNoRestrictions;
    _allergens.addAll(journey.allergens);
    _customCtrl.text = journey.customAllergen;
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingStepScaffold(
      screenIndex: 12,
      headline: 'Allergies or food restrictions?',
      subtitle:
          'Foods flagged here are never suggested in meal guidance or daily habits.',
      primaryLabel: 'Continue',
      onPrimaryPressed: () {
        widget.onMessage({
          'type': 'SAVE_FOOD_RESTRICTIONS',
          'strictlyNoRestrictions': _noRestrictions,
          'allergens': _noRestrictions ? const <String>[] : _allergens.toList(),
          'customAllergen': _noRestrictions ? '' : _customCtrl.text.trim(),
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      onMessage: widget.onMessage,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ChoiceTileCard(
            title: 'No food allergies or strict restrictions',
            selected: _noRestrictions,
            onTap: () {
              setState(() {
                _noRestrictions = !_noRestrictions;
                if (_noRestrictions) _allergens.clear();
              });
            },
          ),
          const SizedBox(height: 6),
          ..._commonAllergens.map(
            (a) => _ChoiceTileCard(
              title: a,
              multiSelect: true,
              selected: !_noRestrictions && _allergens.contains(a),
              onTap: () {
                setState(() {
                  _noRestrictions = false;
                  if (_allergens.contains(a)) {
                    _allergens.remove(a);
                  } else {
                    _allergens.add(a);
                  }
                });
              },
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _customCtrl,
            enabled: !_noRestrictions,
            decoration: InputDecoration(
              labelText: 'Other allergies or restrictions (optional)',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ==============================================================================
// SCREEN 13..16: Single-Select Lifestyle & Knowledge Calibration Steps
// ==============================================================================
class _EatingRoutineStep extends ConsumerStatefulWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _EatingRoutineStep({required this.onMessage, this.returnTo});

  @override
  ConsumerState<_EatingRoutineStep> createState() => _EatingRoutineStepState();
}

class _EatingRoutineStepState extends ConsumerState<_EatingRoutineStep> {
  String _selected = '';
  String? _error;

  static const List<(String, String, String)> _options = [
    ('regular', 'Regular balanced meals', 'Consistent 2-3 anchored meals daily'),
    ('fluctuates', 'Varies day to day', 'Meal timing shifts with schedule'),
    ('skips', 'Often skip breakfast or meals', 'Delayed first meal or irregular eating'),
    ('outside', 'Frequent dining out or travel', 'Many restaurant or prepared meals'),
    ('grazing', 'Light grazing throughout day', 'Smaller snacks instead of set meals'),
    ('hybrid', 'Time-restricted / hybrid', 'Compressed daytime feeding window'),
  ];

  @override
  void initState() {
    super.initState();
    final cur = ref.read(onboardingJourneyProvider).eatingRoutine;
    if (cur.isNotEmpty) _selected = cur;
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingStepScaffold(
      screenIndex: 13,
      headline: 'What does your daily eating rhythm look like?',
      subtitle: 'Helps align hydration and nutrient timing windows realistically.',
      primaryLabel: 'Continue',
      onPrimaryPressed: () {
        if (_selected.isEmpty) {
          setState(() => _error = 'Please choose the closest option to continue.');
          return;
        }
        widget.onMessage({
          'type': 'SAVE_EATING_ROUTINE',
          'routine': _selected,
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      secondaryLabel: 'Skip for now',
      onSecondaryPressed: () {
        widget.onMessage({
          'type': 'SAVE_EATING_ROUTINE',
          'routine': '',
          'skipped': true,
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      onMessage: widget.onMessage,
      child: Column(
        children: [
          if (_error != null) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error!,
                style: GoogleFonts.manrope(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: NETokens.error,
                ),
              ),
            ),
          ],
          ..._options
            .map(
              (o) => _ChoiceTileCard(
                title: o.$2,
                subtitle: o.$3,
                selected: _selected == o.$1,
                onTap: () {
                  setState(() {
                    _selected = o.$1;
                    _error = null;
                  });
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _DailyActivityStep extends ConsumerStatefulWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _DailyActivityStep({required this.onMessage, this.returnTo});

  @override
  ConsumerState<_DailyActivityStep> createState() => _DailyActivityStepState();
}

class _DailyActivityStepState extends ConsumerState<_DailyActivityStep> {
  String _selected = '';
  String? _error;

  static const List<(String, String)> _options = [
    ('Mostly sitting', 'Desk work, studying, or sitting for most of the day.'),
    ('Lightly active', 'Walking and light movement throughout the day.'),
    ('Moderately active', 'Regular walking, active work, or routine exercise.'),
    ('Very active', 'Physically demanding work or frequent intense exercise.'),
  ];

  @override
  void initState() {
    super.initState();
    final cur = ref.read(onboardingJourneyProvider).activityLevel;
    if (cur.isNotEmpty) _selected = cur;
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingStepScaffold(
      screenIndex: 14,
      headline: 'Typical daily movement',
      subtitle: 'Select the pattern closest to most days of your week.',
      primaryLabel: 'Continue',
      onPrimaryPressed: () {
        if (_selected.isEmpty) {
          setState(() => _error = 'Please choose the closest option to continue.');
          return;
        }
        widget.onMessage({
          'type': 'SAVE_ACTIVITY_LEVEL',
          'level': _selected,
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      onMessage: widget.onMessage,
      child: Column(
        children: [
          if (_error != null) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error!,
                style: GoogleFonts.manrope(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: NETokens.error,
                ),
              ),
            ),
          ],
          ..._options
            .map(
              (o) => _ChoiceTileCard(
                title: o.$1,
                subtitle: o.$2,
                selected: _selected == o.$1,
                onTap: () {
                  setState(() {
                    _selected = o.$1;
                    _error = null;
                  });
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _SleepPatternsStep extends ConsumerStatefulWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _SleepPatternsStep({required this.onMessage, this.returnTo});

  @override
  ConsumerState<_SleepPatternsStep> createState() => _SleepPatternsStepState();
}

class _SleepPatternsStepState extends ConsumerState<_SleepPatternsStep> {
  String _selected = '';
  String? _error;

  static const List<(String, String, String)> _options = [
    ('good_consistent', 'Restorative & consistent', 'Steady 7-9 hours, waking refreshed'),
    ('sometimes_disturbed', 'Sometimes light or disturbed', 'Occasional wakeups or late nights'),
    ('difficulty_sleeping', 'Difficulty falling or staying asleep', 'Frequently broken sleep'),
    ('irregular_schedule', 'Irregular or shift schedule', 'Changing bed and wake times'),
  ];

  @override
  void initState() {
    super.initState();
    final cur = ref.read(onboardingJourneyProvider).sleepQuality;
    if (cur.isNotEmpty) _selected = cur;
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingStepScaffold(
      screenIndex: 15,
      headline: 'How is your sleep lately?',
      subtitle:
          'Sleep recovery directly shifts glucose tolerance, hunger cues, and hydration needs.',
      primaryLabel: 'Continue',
      onPrimaryPressed: () {
        if (_selected.isEmpty) {
          setState(() => _error = 'Please choose the closest option to continue.');
          return;
        }
        widget.onMessage({
          'type': 'SAVE_SLEEP_QUALITY',
          'quality': _selected,
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      secondaryLabel: 'Skip for now',
      onSecondaryPressed: () {
        widget.onMessage({
          'type': 'SAVE_SLEEP_QUALITY',
          'quality': '',
          'skipped': true,
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      onMessage: widget.onMessage,
      child: Column(
        children: [
          if (_error != null) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error!,
                style: GoogleFonts.manrope(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: NETokens.error,
                ),
              ),
            ),
          ],
          ..._options
            .map(
              (o) => _ChoiceTileCard(
                title: o.$2,
                subtitle: o.$3,
                selected: _selected == o.$1,
                onTap: () {
                  setState(() {
                    _selected = o.$1;
                    _error = null;
                  });
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _KnowledgeLevelStep extends ConsumerStatefulWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _KnowledgeLevelStep({required this.onMessage, this.returnTo});

  @override
  ConsumerState<_KnowledgeLevelStep> createState() =>
      _KnowledgeLevelStepState();
}

class _KnowledgeLevelStepState extends ConsumerState<_KnowledgeLevelStep> {
  String _selected = '';
  String? _error;

  static const List<(String, String, String)> _options = [
    ('beginner', 'Keep it simple & practical', 'Clear everyday takeaways first'),
    ('basics', 'Practical with brief science', 'Actionable tips plus why they work'),
    ('intermediate', 'Research-grounded', 'Mechanisms, biomarkers, & trial summaries'),
    ('advanced', 'Deep clinical & biochemistry detail', 'Full physiological & study depth'),
  ];

  @override
  void initState() {
    super.initState();
    final cur = ref.read(onboardingJourneyProvider).knowledgeLevel;
    if (cur.isNotEmpty) _selected = cur;
  }

  @override
  Widget build(BuildContext context) {
    return _OnboardingStepScaffold(
      screenIndex: 16,
      headline: 'How deep should answers go?',
      subtitle: 'Adjusts how technical our evidence synthesis feels by default.',
      primaryLabel: 'Continue',
      onPrimaryPressed: () {
        if (_selected.isEmpty) {
          setState(() => _error = 'Please choose the depth that feels right to continue.');
          return;
        }
        widget.onMessage({
          'type': 'SAVE_KNOWLEDGE_LEVEL',
          'level': _selected,
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      secondaryLabel: 'Skip for now',
      onSecondaryPressed: () {
        widget.onMessage({
          'type': 'SAVE_KNOWLEDGE_LEVEL',
          'level': '',
          'skipped': true,
          if (widget.returnTo != null) 'nextRoute': widget.returnTo,
        });
      },
      onMessage: widget.onMessage,
      child: Column(
        children: [
          if (_error != null) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error!,
                style: GoogleFonts.manrope(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: NETokens.error,
                ),
              ),
            ),
          ],
          ..._options.map(
            (o) => _ChoiceTileCard(
              title: o.$2,
              subtitle: o.$3,
              selected: _selected == o.$1,
              onTap: () => setState(() {
                _selected = o.$1;
                _error = null;
              }),
            ),
          ),
        ],
      ),
    );
  }
}

// ==============================================================================
// SCREEN 17: Profile Completion Summary -> Save & Auth / Today
// ==============================================================================
class _CompletionStep extends ConsumerWidget {
  final OnStitchMessageCallback onMessage;
  final String? returnTo;

  const _CompletionStep({required this.onMessage, this.returnTo});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final journey = ref.watch(onboardingJourneyProvider);
    final goalText = journey.healthGoals.isEmpty
        ? 'Not answered yet'
        : journey.healthGoals.join(', ');
    final allergyText = journey.strictlyNoRestrictions
        ? 'None reported'
        : ([
            ...journey.allergens,
            if (journey.customAllergen.trim().isNotEmpty)
              journey.customAllergen.trim(),
          ].join(', ').ifEmptyFallback('None specified'));

    return _OnboardingStepScaffold(
      screenIndex: 17,
      headline: journey.firstName.trim().isNotEmpty
          ? 'Your profile is ready, ${journey.firstName.trim()}.'
          : 'Your personalized profile is ready.',
      subtitle:
          'Review everything once, then save. Tap Edit on anything you would like to change.',
      primaryLabel: 'Save Profile & Continue',
      onPrimaryPressed: () {
        onMessage({'type': 'COMPLETE_ONBOARDING'});
      },
      onMessage: onMessage,
      child: Column(
        children: [
          _ReviewItemCard(
            title: 'Personal Details',
            value:
                '${journey.firstName.trim().ifEmptyFallback('Name unset')} • ${journey.age > 0 ? '${journey.age} yrs' : 'Age unset'}',
            onEdit: () => onMessage({
              'type': 'NAVIGATE',
              'route': '/onboarding/personal-details?returnTo=/onboarding/completion',
            }),
          ),
          _ReviewItemCard(
            title: 'Primary Health Goals',
            value: goalText,
            onEdit: () => onMessage({
              'type': 'NAVIGATE',
              'route': '/onboarding/health-goals?returnTo=/onboarding/completion',
            }),
          ),
          _ReviewItemCard(
            title: 'Dietary Baseline & Allergies',
            value:
                '${_formatDietaryPatternLabel(journey.dietaryPattern)} • Allergies: $allergyText',
            onEdit: () => onMessage({
              'type': 'NAVIGATE',
              'route': '/onboarding/food-restrictions?returnTo=/onboarding/completion',
            }),
          ),
          _ReviewItemCard(
            title: 'Movement, Sleep & Depth',
            value:
                '${_formatActivityLevelLabel(journey.activityLevel)} • ${_formatSleepQualityLabel(journey.sleepQuality)} • ${_formatKnowledgeLevelLabel(journey.knowledgeLevel)}',
            onEdit: () => onMessage({
              'type': 'NAVIGATE',
              'route': '/onboarding/knowledge-level?returnTo=/onboarding/completion',
            }),
          ),
          _ReviewItemCard(
            title: 'Body Measurements',
            value:
                '${journey.heightCm != null ? '${journey.heightCm!.round()} cm' : 'Height unset'} • ${journey.weightSkipped ? 'Weight skipped' : (journey.weightKg != null ? '${journey.weightKg} kg' : 'Weight unset')}',
            onEdit: () => onMessage({
              'type': 'NAVIGATE',
              'route': '/onboarding/body-measurements?returnTo=/onboarding/completion',
            }),
          ),
          _ReviewItemCard(
            title: 'Everyday Obstacles & Life Impact',
            value:
                '${journey.difficulties.isEmpty ? 'None selected' : journey.difficulties.join(', ')}${journey.dailyImpacts.isEmpty ? '' : ' • ${journey.dailyImpacts.length} impact area${journey.dailyImpacts.length == 1 ? '' : 's'} rated'}',
            onEdit: () => onMessage({
              'type': 'NAVIGATE',
              'route': '/onboarding/difficulties?returnTo=/onboarding/completion',
            }),
          ),
          _ReviewItemCard(
            title: 'Health Concerns & Eating Routine',
            value:
                '${journey.prioritizedConcerns.isEmpty ? 'None prioritized' : journey.prioritizedConcerns.join(', ')} • ${journey.eatingRoutine.isEmpty ? 'Routine unset' : _humanizeEnumLabel(journey.eatingRoutine)}',
            onEdit: () => onMessage({
              'type': 'NAVIGATE',
              'route': '/onboarding/health-concerns?returnTo=/onboarding/completion',
            }),
          ),
        ],
      ),
    );
  }
}
