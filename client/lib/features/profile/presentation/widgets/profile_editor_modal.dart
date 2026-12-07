// ==============================================================================
// Nutrient Earth — Personal Profile & Biometrics Editor Modal
// Allows authenticated users to inspect and edit their personal profile,
// biometrics, and lifestyle preferences cleanly with real Supabase persistence.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/design_system/tokens/ne_tokens.dart';
import '../../../../core/domain/personalization/user_profile_context.dart';
import '../../../../core/services/profile_repository.dart';
import '../../../today/state/today_state.dart';

class ProfileEditorModal extends ConsumerStatefulWidget {
  final UserProfileContext initialProfile;

  const ProfileEditorModal({
    super.key,
    required this.initialProfile,
  });

  static Future<bool?> show(
    BuildContext context, {
    required UserProfileContext initialProfile,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ProfileEditorModal(initialProfile: initialProfile),
    );
  }

  @override
  ConsumerState<ProfileEditorModal> createState() => _ProfileEditorModalState();
}

class _ProfileEditorModalState extends ConsumerState<ProfileEditorModal> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _ageCtrl;
  late final TextEditingController _heightCtrl;
  late final TextEditingController _weightCtrl;

  late String _biologicalSex;
  late String _dietaryPreference;
  late String _activityLevel;
  late String _sleepQuality;
  late String _eatingRoutine;
  late String _knowledgeLevel;

  bool _isSaving = false;
  String? _saveError;

  static const _sexOptions = ['unspecified', 'female', 'male', 'other'];
  static const _dietOptions = [
    '',
    'Balanced / Whole Foods',
    'Vegetarian',
    'Vegan',
    'Pescatarian',
    'Mediterranean',
    'Low Glycemic',
  ];
  static const _activityOptions = [
    '',
    'Mostly sedentary',
    'Lightly active',
    'Moderately active',
    'Very active',
  ];
  static const _sleepOptions = [
    '',
    'Good and consistent',
    'Sometimes disturbed',
    'Poor or fragmented',
    'Irregular sleep schedule',
  ];
  static const _routineOptions = [
    '',
    'I eat at regular times',
    'Varies / irregular times',
    'Often skip meals',
    'Time-restricted eating',
  ];
  static const _knowledgeOptions = [
    '',
    'New to health tracking',
    'Some familiarity',
    'Comfortably informed',
    'Advanced / clinical',
  ];

  String _normalizeOption(String raw, List<String> options) {
    final clean = raw.trim();
    if (options.contains(clean)) return clean;
    final lower = clean.toLowerCase();
    for (final opt in options) {
      if (opt.toLowerCase() == lower) return opt;
      if (opt.toLowerCase().replaceAll(' ', '_') == lower) return opt;
    }
    return options.first;
  }

  @override
  void initState() {
    super.initState();
    final p = widget.initialProfile;
    _nameCtrl = TextEditingController(text: p.displayName == 'User' ? '' : p.displayName);
    _ageCtrl = TextEditingController(text: p.age > 0 ? p.age.toString() : '');
    _heightCtrl = TextEditingController(
      text: (p.heightCm != null && p.heightCm! > 0) ? p.heightCm!.toStringAsFixed(0) : '',
    );
    _weightCtrl = TextEditingController(
      text: (p.weightKg != null && p.weightKg! > 0) ? p.weightKg!.toStringAsFixed(1) : '',
    );
    _biologicalSex = _normalizeOption(p.biologicalSex, _sexOptions);
    _dietaryPreference = _normalizeOption(p.dietaryPreference, _dietOptions);
    _activityLevel = _normalizeOption(p.activityLevel, _activityOptions);
    _sleepQuality = _normalizeOption(p.sleepQuality, _sleepOptions);
    _eatingRoutine = _normalizeOption(p.eatingRoutine, _routineOptions);
    _knowledgeLevel = _normalizeOption(p.knowledgeLevel, _knowledgeOptions);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _ageCtrl.dispose();
    _heightCtrl.dispose();
    _weightCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _isSaving) return;
    setState(() {
      _isSaving = true;
      _saveError = null;
    });

    final ageVal = int.tryParse(_ageCtrl.text.trim()) ?? widget.initialProfile.age;
    final heightVal = double.tryParse(_heightCtrl.text.trim());
    final weightVal = double.tryParse(_weightCtrl.text.trim());

    final updated = widget.initialProfile.copyWith(
      displayName: _nameCtrl.text.trim().isEmpty
          ? widget.initialProfile.displayName
          : _nameCtrl.text.trim(),
      age: ageVal,
      biologicalSex: _biologicalSex,
      heightCm: heightVal,
      weightKg: weightVal,
      dietaryPreference: _dietaryPreference,
      activityLevel: _activityLevel,
      sleepQuality: _sleepQuality,
      eatingRoutine: _eatingRoutine,
      knowledgeLevel: _knowledgeLevel,
      onboardingCompleted: true,
    );

    try {
      final ok = await ref.read(profileRepositoryProvider).saveUserProfile(updated);
      if (!mounted) return;
      if (!ok) {
        setState(() {
          _isSaving = false;
          _saveError = 'Unable to save profile updates. Please verify your session.';
        });
        return;
      }
      ref.invalidate(currentProfileProvider);
      await ref.read(todayStateProvider.notifier).loadUserProfile();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _saveError = 'Failed to save changes: $e';
      });
    }
  }

  Widget _buildDropdown({
    required String label,
    required String value,
    required List<String> options,
    required ValueChanged<String> onChanged,
  }) {
    return DropdownButtonFormField<String>(
      value: options.contains(value) ? value : options.first,
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFD5E2D8)),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      items: options
          .map(
            (opt) => DropdownMenuItem<String>(
              value: opt,
              child: Text(opt.isEmpty ? 'Not specified' : opt, style: const TextStyle(fontSize: 13)),
            ),
          )
          .toList(),
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      decoration: const BoxDecoration(
        color: NETokens.background,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFCCD7D0),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text(
                'Edit Personal Profile & Biometrics',
                style: GoogleFonts.newsreader(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: NETokens.primary,
                ),
              ),
              const SizedBox(height: 14),
              TextFormField(
                key: const Key('profile_edit_name_field'),
                controller: _nameCtrl,
                decoration: InputDecoration(
                  labelText: 'Preferred Name',
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('profile_edit_age_field'),
                      controller: _ageCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Age (years)',
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final parsed = int.tryParse(v.trim());
                        if (parsed == null || parsed < 18 || parsed > 120) {
                          return '18–120';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildDropdown(
                      label: 'Biological Sex',
                      value: _biologicalSex,
                      options: _sexOptions,
                      onChanged: (v) => setState(() => _biologicalSex = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('profile_edit_height_field'),
                      controller: _heightCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Height (cm)',
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final parsed = double.tryParse(v.trim());
                        if (parsed == null || parsed < 80 || parsed > 260) {
                          return '80–260 cm';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      key: const Key('profile_edit_weight_field'),
                      controller: _weightCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Weight (kg)',
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return null;
                        final parsed = double.tryParse(v.trim());
                        if (parsed == null || parsed < 25 || parsed > 350) {
                          return '25–350 kg';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _buildDropdown(
                label: 'Dietary Pattern',
                value: _dietaryPreference,
                options: _dietOptions,
                onChanged: (v) => setState(() => _dietaryPreference = v),
              ),
              const SizedBox(height: 10),
              _buildDropdown(
                label: 'Activity Level',
                value: _activityLevel,
                options: _activityOptions,
                onChanged: (v) => setState(() => _activityLevel = v),
              ),
              const SizedBox(height: 10),
              _buildDropdown(
                label: 'Sleep Quality',
                value: _sleepQuality,
                options: _sleepOptions,
                onChanged: (v) => setState(() => _sleepQuality = v),
              ),
              const SizedBox(height: 10),
              _buildDropdown(
                label: 'Eating Routine',
                value: _eatingRoutine,
                options: _routineOptions,
                onChanged: (v) => setState(() => _eatingRoutine = v),
              ),
              const SizedBox(height: 10),
              _buildDropdown(
                label: 'Nutrition Knowledge Level',
                value: _knowledgeLevel,
                options: _knowledgeOptions,
                onChanged: (v) => setState(() => _knowledgeLevel = v),
              ),
              if (_saveError != null) ...[
                const SizedBox(height: 10),
                Text(
                  _saveError!,
                  style: const TextStyle(color: NETokens.error, fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('profile_edit_save_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: NETokens.deepGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _isSaving ? null : _save,
                child: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Save Profile Changes', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
