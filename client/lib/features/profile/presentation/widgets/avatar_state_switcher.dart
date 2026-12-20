// ==============================================================================
// Nutrient Earth — Avatar State Switcher & Full Companion Customization Modal
// State A (Not Created): 110x110px glassmorphic circular button ("Create Avatar")
// State B (Created): 110x110px Living Avatar (real-time astronomical & biometric)
// Modal ("Meet Your Companion"): Live preview + Skin, Face/Eyes/Nose/Mouth,
// Hair, Wardrobe, Outerwear, Headwear, Accessories & Left/Right Props + Reset.
// ==============================================================================

import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nutrient_earth_client/features/living_avatar/application/controllers/living_avatar_controller.dart';
import 'package:nutrient_earth_client/features/living_avatar/domain/entities/avatar_appearance.dart';
import 'package:nutrient_earth_client/features/living_avatar/domain/entities/avatar_identity.dart';
import 'package:nutrient_earth_client/features/living_avatar/domain/entities/avatar_scene_state.dart';
import 'package:nutrient_earth_client/features/living_avatar/domain/entities/world_state.dart';
import 'package:nutrient_earth_client/features/living_avatar/domain/services/avatar_state_resolver.dart';
import 'package:nutrient_earth_client/features/living_avatar/domain/services/weather_state_adapter.dart';
import 'package:nutrient_earth_client/features/living_avatar/presentation/widgets/living_avatar_view.dart';

import '../../../../core/design_system/components/back_priority.dart';
import '../../../../core/domain/personalization/user_profile_context.dart';
import '../../../today/state/today_state.dart';

final avatarSelectedSkinToneProvider = StateProvider<String>((ref) => '#E0AC69');

class AvatarStateSwitcher extends ConsumerWidget {
  final double size;
  final VoidCallback? onAvatarTap;
  final bool enableAnimation;

  const AvatarStateSwitcher({
    super.key,
    this.size = 110.0,
    this.onAvatarTap,
    this.enableAnimation = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final todayState = ref.watch(todayNotifierProvider);
    final userProfile = todayState.userProfile;
    final hasAvatar = userProfile?.hasAvatar ?? false;

    return SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: hasAvatar
            ? _buildStateBAvatar(context, ref, userProfile, todayState)
            : _buildStateACreateButton(context, ref),
      ),
    );
  }

  /// State A: Glassmorphic circular button with #0A2E1F dark green border
  Widget _buildStateACreateButton(BuildContext context, WidgetRef ref) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => showCompanionCreationModal(context, ref),
        borderRadius: BorderRadius.circular(size / 2),
        splashColor: const Color(0x220A2E1F),
        highlightColor: const Color(0x110A2E1F),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xCCFBF9F4),
            border: Border.all(
              color: const Color(0xFF0A2E1F),
              width: 2.0,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x120A2E1F),
                blurRadius: 10,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.person_outline_rounded,
                  size: 28,
                  color: Color(0xFF0A2E1F),
                ),
                SizedBox(height: 3),
                Text(
                  'Create\nAvatar',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Manrope',
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0A2E1F),
                    height: 1.15,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// State B: Living Avatar synced cleanly with profile & multi-device config
  Widget _buildStateBAvatar(
    BuildContext context,
    WidgetRef ref,
    UserProfileContext? profile,
    TodayState todayState,
  ) {
    final avatarScene = ref.watch(livingAvatarControllerProvider);
    final hexTone = profile?.skinTone ?? avatarScene.identity.skinToneHex;
    final effectiveScene = hexTone != avatarScene.identity.skinToneHex
        ? avatarScene.copyWith(
            identity: avatarScene.identity.copyWith(skinToneHex: hexTone),
          )
        : avatarScene;

    return LivingAvatarView(
      scene: effectiveScene,
      size: size,
      onTap: onAvatarTap ?? () => showCompanionCreationModal(context, ref),
      enableAnimation: enableAnimation,
    );
  }
}

/// Opens the in-modal Companion Creation & Customization sheet (zero extra screens)
void showCompanionCreationModal(BuildContext context, WidgetRef ref) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFFFAF8F5),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => const KeyboardFirstPopScope(child: _CompanionCreationSheet()),
  );
}

enum _CustomizerCategory {
  skin('Skin'),
  face('Face & Eyes'),
  hair('Hair'),
  wardrobe('Wardrobe'),
  props('Props');

  final String label;
  const _CustomizerCategory(this.label);
}

class _CompanionCreationSheet extends ConsumerStatefulWidget {
  const _CompanionCreationSheet();

  @override
  ConsumerState<_CompanionCreationSheet> createState() =>
      _CompanionCreationSheetState();
}

class _CompanionCreationSheetState
    extends ConsumerState<_CompanionCreationSheet> {
  bool _isSaving = false;
  bool _initialized = false;
  _CustomizerCategory _activeCategory = _CustomizerCategory.skin;

  late AvatarIdentity _draftIdentity;
  late AvatarAppearance _draftAppearance;

  static const List<Map<String, dynamic>> skinTones = [
    {'label': 'Light', 'hex': '#FCE2C8', 'color': Color(0xFFFCE2C8)},
    {'label': 'Fair', 'hex': '#F1C27D', 'color': Color(0xFFF1C27D)},
    {'label': 'Olive', 'hex': '#E0AC69', 'color': Color(0xFFE0AC69)},
    {'label': 'Honey', 'hex': '#C68642', 'color': Color(0xFFC68642)},
    {'label': 'Espresso', 'hex': '#8D5524', 'color': Color(0xFF8D5524)},
  ];

  static const List<Map<String, String>> eyeColors = [
    {'label': 'Dark Brown', 'hex': '#2C1E14'},
    {'label': 'Warm Hazel', 'hex': '#7C5832'},
    {'label': 'Botanical Green', 'hex': '#2E5A44'},
    {'label': 'Slate Blue', 'hex': '#3B5B73'},
    {'label': 'Amber Gold', 'hex': '#9E6B24'},
  ];

  static const List<Map<String, String>> hairColors = [
    {'label': 'Obsidian', 'hex': '#1B1C19'},
    {'label': 'Espresso', 'hex': '#3D281D'},
    {'label': 'Auburn', 'hex': '#7B341E'},
    {'label': 'Warm Honey', 'hex': '#C59B5F'},
    {'label': 'Silver Mist', 'hex': '#8C969E'},
    {'label': 'Deep Indigo', 'hex': '#222B3E'},
  ];

  static const List<Map<String, String>> garmentColors = [
    {'label': 'Evergreen', 'hex': '#0B2B26'},
    {'label': 'Oat Linen', 'hex': '#E8E4D8'},
    {'label': 'Terracotta', 'hex': '#8F3E2A'},
    {'label': 'Sage Moss', 'hex': '#4A6B5D'},
    {'label': 'Evening Slate', 'hex': '#1E3246'},
    {'label': 'Warm Sand', 'hex': '#B89B72'},
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _hydrateFromCurrentProfile();
  }

  void _hydrateFromCurrentProfile() {
    final profile = ref.read(todayNotifierProvider).userProfile;
    final scene = ref.read(livingAvatarControllerProvider);
    final config = profile?.avatarConfig ?? const <String, dynamic>{};

    if (config['identity'] is Map) {
      _draftIdentity = AvatarIdentity.fromJson(
        Map<String, dynamic>.from(config['identity'] as Map),
      );
      if (profile?.skinTone != null && profile!.skinTone!.isNotEmpty) {
        _draftIdentity = _draftIdentity.copyWith(skinToneHex: profile.skinTone);
      }
    } else {
      final fallbackSkin = profile?.skinTone ?? ref.read(avatarSelectedSkinToneProvider);
      _draftIdentity = scene.identity.copyWith(skinToneHex: fallbackSkin);
    }

    if (config['appearance'] is Map) {
      _draftAppearance = AvatarAppearance.fromJson(
        Map<String, dynamic>.from(config['appearance'] as Map),
      );
    } else if (config.containsKey('clothing') ||
        config.containsKey('outerwear') ||
        config.containsKey('accessory')) {
      _draftAppearance = AvatarAppearance.fromJson(config);
    } else {
      _draftAppearance = scene.appearance;
    }
  }

  AvatarSceneState _buildLivePreviewScene() {
    final telemetry = ref.read(todayNotifierProvider).telemetry;
    final weather = WeatherStateAdapter.fromTelemetry(
      temperatureCelsius: telemetry.temperatureCelsius,
      weatherCondition: telemetry.weatherCondition,
      aqi: telemetry.aqi.toDouble(),
    );
    return AvatarStateResolver.resolve(
      identity: _draftIdentity,
      requestedAppearance: _draftAppearance,
      timeUtc: DateTime.now().toUtc(),
      latitude: 37.7749,
      longitude: -122.4194,
      timezoneId: 'America/Los_Angeles',
      weather: weather,
      culturalPreference: CulturalPresentationPreference.neutralNature,
      hasAvatar: true,
      preserveCustomSelections: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final todayState = ref.watch(todayNotifierProvider);
    final profile = todayState.userProfile;
    final hasAvatar = profile?.hasAvatar ?? false;

    final heightCm = profile?.heightCm?.round() ?? 175;
    final weightKg = profile?.weightKg?.round() ?? 70;
    final gender = (profile?.biologicalSex.isNotEmpty == true &&
            profile?.biologicalSex != 'unspecified')
        ? profile!.biologicalSex[0].toUpperCase() +
            profile.biologicalSex.substring(1)
        : 'Biological Baseline';
    final heightM = heightCm / 100.0;
    final bmi = (weightKg / (heightM * heightM)).toStringAsFixed(1);

    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final maxHeight = MediaQuery.of(context).size.height * 0.88;

    return ConstrainedBox(
      key: const Key('avatar_customizer_sheet'),
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, bottomInset + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFFD5E2D8),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Title & Close
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Meet Your Companion',
                        style: TextStyle(
                          fontFamily: 'serif',
                          fontSize: 23,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF00251D),
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hasAvatar
                            ? 'Customize features, wardrobe, and props synced to your account.'
                            : 'Biometric & circadian synchronization paired with your appearance.',
                        style: const TextStyle(
                          fontFamily: 'Manrope',
                          fontSize: 12.5,
                          color: Color(0xFF4F6359),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, color: Color(0xFF00251D)),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // Live Preview + Auto-fetched Demographics Card
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFEAF0EC),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFD5E2D8)),
              ),
              child: Row(
                children: [
                  // Repaints instantaneously on every trait selection without spawning
                  // a second idle ticker inside the scrollable customization modal.
                  LivingAvatarView(
                    scene: _buildLivePreviewScene(),
                    size: 88,
                    enableAnimation: false,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _buildStatColumn('HEIGHT', '$heightCm cm'),
                            _buildStatColumn('WEIGHT', '$weightKg kg'),
                            _buildStatColumn('BMI', bmi),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            _buildBadge(gender),
                            _buildBadge(_draftIdentity.hairIdentity.displayName),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            // Category Switcher (InkWell pills — leaves Skin ChoiceChips untouched)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _CustomizerCategory.values.map((cat) {
                  final selected = cat == _activeCategory;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Material(
                      color: selected ? const Color(0xFF0B2B26) : Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        key: Key('avatar_tab_${cat.name}'),
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => setState(() => _activeCategory = cat),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: selected
                                  ? const Color(0xFF0B2B26)
                                  : const Color(0xFF4F5D56),
                            ),
                          ),
                          child: Text(
                            cat.label,
                            style: TextStyle(
                              fontFamily: 'Manrope',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: selected ? Colors.white : const Color(0xFF00251D),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),

            const SizedBox(height: 12),

            // Scrollable Controls Area
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildCategoryControls(),
              ),
            ),

            const SizedBox(height: 12),

            // Footer: Reset + Save/Create Action
            Row(
              children: [
                OutlinedButton.icon(
                  key: const Key('avatar_reset_btn'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0B2B26),
                    side: const BorderSide(color: Color(0xFF4F5D56)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  ),
                  onPressed: _isSaving ? null : _confirmReset,
                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  label: const Text(
                    'Reset',
                    style: TextStyle(
                      fontFamily: 'Manrope',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: ElevatedButton(
                      key: const Key('avatar_save_btn'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0B2B26),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 0,
                      ),
                      onPressed: _isSaving ? null : _handleSaveAvatar,
                      child: _isSaving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              hasAvatar ? 'Save Changes' : 'Create Avatar',
                              style: const TextStyle(
                                fontFamily: 'Manrope',
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryControls() {
    switch (_activeCategory) {
      case _CustomizerCategory.skin:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle('Select Skin Tone'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: skinTones.map((tone) {
                final hex = tone['hex'] as String;
                final isSelected =
                    _draftIdentity.skinToneHex.toUpperCase() == hex.toUpperCase();
                return ChoiceChip(
                  key: Key('avatar_skin_${hex.replaceAll('#', '')}'),
                  selected: isSelected,
                  showCheckmark: false,
                  backgroundColor: Colors.white,
                  selectedColor: const Color(0xFF0B2B26),
                  side: BorderSide(
                    color: isSelected
                        ? const Color(0xFF0B2B26)
                        : const Color(0xFF4F5D56),
                    width: 1.5,
                  ),
                  labelPadding: const EdgeInsets.symmetric(horizontal: 3),
                  label: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: tone['color'] as Color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.black.withValues(alpha: 0.2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        tone['label'] as String,
                        style: TextStyle(
                          fontFamily: 'Manrope',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color:
                              isSelected ? Colors.white : const Color(0xFF00251D),
                        ),
                      ),
                    ],
                  ),
                  onSelected: (_) {
                    ref.read(avatarSelectedSkinToneProvider.notifier).state = hex;
                    setState(() {
                      _draftIdentity = _draftIdentity.copyWith(skinToneHex: hex);
                    });
                  },
                );
              }).toList(),
            ),
          ],
        );

      case _CustomizerCategory.face:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle('Face Shape'),
            const SizedBox(height: 6),
            _buildEnumOptions<FaceGeometryType>(
              values: FaceGeometryType.values,
              selected: _draftIdentity.faceGeometry,
              labelFor: (v) => v.displayName,
              keyPrefix: 'face',
              onSelect: (v) => setState(
                () => _draftIdentity = _draftIdentity.copyWith(faceGeometry: v),
              ),
            ),
            const SizedBox(height: 12),
            _sectionTitle('Eye Shape'),
            const SizedBox(height: 6),
            _buildEnumOptions<EyeShapeType>(
              values: EyeShapeType.values,
              selected: _draftIdentity.eyeShape,
              labelFor: _humanizeEnumName,
              keyPrefix: 'eye',
              onSelect: (v) => setState(
                () => _draftIdentity = _draftIdentity.copyWith(eyeShape: v),
              ),
            ),
            const SizedBox(height: 12),
            _sectionTitle('Eye Color'),
            const SizedBox(height: 6),
            _buildColorSwatches(
              swatches: eyeColors,
              selectedHex: _draftIdentity.eyeColorHex,
              keyPrefix: 'eyecolor',
              onSelect: (hex) => setState(
                () => _draftIdentity = _draftIdentity.copyWith(eyeColorHex: hex),
              ),
            ),
            const SizedBox(height: 12),
            _sectionTitle('Nose & Expression'),
            const SizedBox(height: 6),
            _buildEnumOptions<NoseShapeType>(
              values: NoseShapeType.values,
              selected: _draftIdentity.noseShape,
              labelFor: _humanizeEnumName,
              keyPrefix: 'nose',
              onSelect: (v) => setState(
                () => _draftIdentity = _draftIdentity.copyWith(noseShape: v),
              ),
            ),
            const SizedBox(height: 8),
            _buildEnumOptions<MouthShapeType>(
              values: MouthShapeType.values,
              selected: _draftIdentity.mouthShape,
              labelFor: _humanizeEnumName,
              keyPrefix: 'mouth',
              onSelect: (v) => setState(
                () => _draftIdentity = _draftIdentity.copyWith(mouthShape: v),
              ),
            ),
          ],
        );

      case _CustomizerCategory.hair:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle('Hairstyle'),
            const SizedBox(height: 6),
            _buildEnumOptions<HairstyleIdentity>(
              values: HairstyleIdentity.values,
              selected: _draftIdentity.hairIdentity,
              labelFor: (v) => v.displayName,
              keyPrefix: 'hair',
              onSelect: (v) => setState(
                () => _draftIdentity = _draftIdentity.copyWith(hairIdentity: v),
              ),
            ),
            const SizedBox(height: 12),
            _sectionTitle('Hair Color'),
            const SizedBox(height: 6),
            _buildColorSwatches(
              swatches: hairColors,
              selectedHex: _draftIdentity.hairColorHex,
              keyPrefix: 'haircolor',
              onSelect: (hex) => setState(
                () => _draftIdentity = _draftIdentity.copyWith(hairColorHex: hex),
              ),
            ),
          ],
        );

      case _CustomizerCategory.wardrobe:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle('Primary Outfit'),
            const SizedBox(height: 6),
            _buildEnumOptions<ClothingType>(
              values: ClothingType.values,
              selected: _draftAppearance.clothing,
              labelFor: (v) => v.displayName,
              keyPrefix: 'clothing',
              onSelect: (v) => setState(
                () => _draftAppearance =
                    _draftAppearance.copyWithSafeSlots(clothing: v),
              ),
            ),
            const SizedBox(height: 12),
            _sectionTitle('Garment Color'),
            const SizedBox(height: 6),
            _buildColorSwatches(
              swatches: garmentColors,
              selectedHex: _draftAppearance.clothingColorHex,
              keyPrefix: 'clothcolor',
              onSelect: (hex) => setState(
                () => _draftAppearance =
                    _draftAppearance.copyWithSafeSlots(clothingColorHex: hex),
              ),
            ),
            const SizedBox(height: 12),
            _sectionTitle('Outerwear Layer'),
            const SizedBox(height: 6),
            _buildEnumOptions<OuterwearType>(
              values: OuterwearType.values,
              selected: _draftAppearance.outerwear,
              labelFor: (v) => v.displayName,
              keyPrefix: 'outerwear',
              onSelect: (v) => setState(
                () => _draftAppearance =
                    _draftAppearance.copyWithSafeSlots(outerwear: v),
              ),
            ),
          ],
        );

      case _CustomizerCategory.props:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionTitle('Accessories'),
            const SizedBox(height: 6),
            _buildEnumOptions<AccessoryType>(
              values: AccessoryType.values,
              selected: _draftAppearance.accessory,
              labelFor: (v) => v.displayName,
              keyPrefix: 'acc',
              onSelect: (v) => setState(
                () => _draftAppearance =
                    _draftAppearance.copyWithSafeSlots(accessory: v),
              ),
            ),
            const SizedBox(height: 12),
            _sectionTitle('Headwear'),
            const SizedBox(height: 6),
            _buildEnumOptions<HeadwearType>(
              values: HeadwearType.values,
              selected: _draftAppearance.headwear,
              labelFor: (v) => v.displayName,
              keyPrefix: 'hat',
              onSelect: (v) => setState(
                () => _draftAppearance =
                    _draftAppearance.copyWithSafeSlots(headwear: v),
              ),
            ),
            const SizedBox(height: 12),
            _sectionTitle('Right Hand Prop'),
            const SizedBox(height: 6),
            _buildEnumOptions<HandAttachmentType>(
              values: HandAttachmentType.values,
              selected: _draftAppearance.rightHandAttachment,
              labelFor: (v) => v.displayName,
              keyPrefix: 'rhand',
              onSelect: (v) => setState(
                () => _draftAppearance =
                    _draftAppearance.copyWithSafeSlots(rightHandAttachment: v),
              ),
            ),
            const SizedBox(height: 12),
            _sectionTitle('Left Hand Prop'),
            const SizedBox(height: 6),
            _buildEnumOptions<HandAttachmentType>(
              values: HandAttachmentType.values,
              selected: _draftAppearance.leftHandAttachment,
              labelFor: (v) => v.displayName,
              keyPrefix: 'lhand',
              onSelect: (v) => setState(
                () => _draftAppearance =
                    _draftAppearance.copyWithSafeSlots(leftHandAttachment: v),
              ),
            ),
          ],
        );
    }
  }

  Widget _sectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontFamily: 'Manrope',
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
        color: Color(0xFF00251D),
      ),
    );
  }

  Widget _buildEnumOptions<T extends Enum>({
    required List<T> values,
    required T selected,
    required String Function(T) labelFor,
    required String keyPrefix,
    required ValueChanged<T> onSelect,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: values.map((val) {
        final isSelected = val == selected;
        return Material(
          color: isSelected ? const Color(0xFF0B2B26) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: Key('avatar_${keyPrefix}_${val.name}'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => onSelect(val),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFF0B2B26)
                      : const Color(0xFF4F5D56),
                ),
              ),
              child: Text(
                labelFor(val),
                style: TextStyle(
                  fontFamily: 'Manrope',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isSelected ? Colors.white : const Color(0xFF00251D),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildColorSwatches({
    required List<Map<String, String>> swatches,
    required String selectedHex,
    required String keyPrefix,
    required ValueChanged<String> onSelect,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: swatches.map((item) {
        final hex = item['hex']!;
        final label = item['label']!;
        final isSelected = selectedHex.toUpperCase() == hex.toUpperCase();
        final color = Color(
          int.parse('FF${hex.replaceAll('#', '')}', radix: 16),
        );
        return Material(
          color: isSelected ? const Color(0xFF0B2B26) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: Key('avatar_${keyPrefix}_${hex.replaceAll('#', '')}'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => onSelect(hex),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFF0B2B26)
                      : const Color(0xFF4F5D56),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.black.withValues(alpha: 0.25),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: 'Manrope',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isSelected ? Colors.white : const Color(0xFF00251D),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  static String _humanizeEnumName(Enum value) {
    final spaced = value.name.replaceAllMapped(
      RegExp(r'([a-z])([A-Z])'),
      (m) => '${m.group(1)} ${m.group(2)}',
    );
    if (spaced.isEmpty) return '';
    return spaced[0].toUpperCase() + spaced.substring(1);
  }

  Widget _buildStatColumn(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'JetBrains Mono',
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF4F6359),
          ),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          style: const TextStyle(
            fontFamily: 'Manrope',
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: Color(0xFF00251D),
          ),
        ),
      ],
    );
  }

  Widget _buildBadge(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFD5E2D8)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontFamily: 'Manrope',
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: Color(0xFF0B2B26),
        ),
      ),
    );
  }

  Future<void> _confirmReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        key: const Key('avatar_reset_confirm_dialog'),
        backgroundColor: const Color(0xFFFAF8F5),
        title: const Text(
          'Reset Companion?',
          style: TextStyle(
            fontFamily: 'serif',
            fontWeight: FontWeight.bold,
            color: Color(0xFF00251D),
          ),
        ),
        content: const Text(
          'This restores default skin tone, facial features, hairstyle, clothing, and hand props. Save changes afterward to sync across devices.',
          style: TextStyle(fontFamily: 'Manrope', color: Color(0xFF3E4C45)),
        ),
        actions: [
          TextButton(
            key: const Key('avatar_reset_cancel_btn'),
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('avatar_reset_confirm_btn'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0B2B26),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    final profile = ref.read(todayNotifierProvider).userProfile;
    final defaults = AvatarIdentity.defaultBaseline(
      name: (profile?.displayName.isNotEmpty == true)
          ? profile!.displayName
          : 'Companion',
    ).copyWith(identityId: 'id_${profile?.userId ?? 'usr_guest'}');

    ref.read(avatarSelectedSkinToneProvider.notifier).state =
        defaults.skinToneHex;
    setState(() {
      _draftIdentity = defaults;
      _draftAppearance = AvatarAppearance.defaultBaseline();
    });
  }

  Future<void> _handleSaveAvatar() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    try {
      final config = <String, dynamic>{
        'version': '2026.12',
        'identity': _draftIdentity.toJson(),
        'appearance': _draftAppearance.toJson(),
      };

      final success = await ref
          .read(todayNotifierProvider.notifier)
          .updateAvatar(
            skinTone: _draftIdentity.skinToneHex,
            avatarConfig: config,
          );

      if (!mounted) return;

      if (success) {
        ref
            .read(livingAvatarControllerProvider.notifier)
            .applyCustomizedAvatar(
              identity: _draftIdentity,
              appearance: _draftAppearance,
            );
        Navigator.of(context).pop();
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('Your companion appearance has been saved and synced.'),
            backgroundColor: Color(0xFF0B2B26),
          ),
        );
      } else {
        setState(() => _isSaving = false);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text(
              'Could not sync companion changes right now. Please retry.',
            ),
            backgroundColor: Color(0xFF9E2A2B),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }
}
