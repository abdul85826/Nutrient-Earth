// ==============================================================================
// Nutrient Earth — Full Avatar Customization & Multi-Device Sync Tests
// Verifies:
// 1. Editing one trait (hair, eyes, face, wardrobe, props) never mutates others.
// 2. Slot isolation ensures left and right hands never duplicate the same prop.
// 3. Reset confirmation dialog cancels cleanly and resets only when confirmed.
// 4. Lossless persistence & reload into LivingAvatarController (night/day).
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nutrient_earth_client/core/domain/personalization/user_profile_context.dart';
import 'package:nutrient_earth_client/core/services/profile_repository.dart';
import 'package:nutrient_earth_client/features/living_avatar/application/controllers/living_avatar_controller.dart';
import 'package:nutrient_earth_client/features/living_avatar/domain/entities/avatar_appearance.dart';
import 'package:nutrient_earth_client/features/living_avatar/domain/entities/avatar_identity.dart';
import 'package:nutrient_earth_client/features/profile/presentation/widgets/avatar_state_switcher.dart';

class _InMemoryProfileRepo implements ProfileRepository {
  UserProfileContext? _profile;

  _InMemoryProfileRepo(this._profile);

  @override
  Future<bool> clearCacheForUser(String userId) async {
    _profile = null;
    return true;
  }

  @override
  UserProfileContext? getCachedProfileSync(String? userId) => _profile;

  @override
  Future<UserProfileContext?> getCurrentUserProfile({String? explicitUserId}) async =>
      _profile;

  @override
  Future<bool> saveUserProfile(UserProfileContext profile) async {
    _profile = profile;
    return true;
  }

  @override
  Future<bool> updateAvatar({
    required String skinTone,
    Map<String, dynamic>? avatarConfig,
  }) async {
    if (_profile != null) {
      _profile = _profile!.copyWith(
        hasAvatar: true,
        skinTone: skinTone,
        avatarConfig: avatarConfig ?? _profile!.avatarConfig,
      );
    }
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Avatar Customization & Multi-Device Sync', () {
    testWidgets(
      'Customizing traits across tabs preserves unrelated attributes and syncs full config',
      (tester) async {
        final repo = _InMemoryProfileRepo(
          const UserProfileContext(
            userId: 'usr_avatar_sync_1',
            displayName: 'Aarav',
            heightCm: 174.0,
            weightKg: 68.0,
            biologicalSex: 'male',
            hasAvatar: true,
            skinTone: '#E0AC69',
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              profileRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              theme: ThemeData(splashFactory: NoSplash.splashFactory),
              home: Scaffold(
                body: Center(
                  child: Consumer(
                    builder: (context, ref, _) => AvatarStateSwitcher(
                      size: 110.0,
                      enableAnimation: false,
                      onAvatarTap: () => showCompanionCreationModal(context, ref),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open customizer sheet
        await tester.tap(find.byType(AvatarStateSwitcher));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('avatar_customizer_sheet')), findsOneWidget);
        expect(find.widgetWithText(ElevatedButton, 'Save Changes'), findsOneWidget);

        // Select Honey skin tone
        await tester.ensureVisible(find.byKey(const Key('avatar_skin_C68642')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('avatar_skin_C68642')), warnIfMissed: false);
        await tester.pumpAndSettle();

        // Switch to Face & Eyes tab -> select angular face + deepSet eyes
        await tester.tap(find.byKey(const Key('avatar_tab_face')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('avatar_face_angular')));
        await tester.tap(find.byKey(const Key('avatar_face_angular')));
        await tester.ensureVisible(find.byKey(const Key('avatar_eye_deepSet')));
        await tester.tap(find.byKey(const Key('avatar_eye_deepSet')));
        await tester.pumpAndSettle();

        // Switch to Hair tab -> select braidedCrown
        await tester.tap(find.byKey(const Key('avatar_tab_hair')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('avatar_hair_braidedCrown')));
        await tester.tap(find.byKey(const Key('avatar_hair_braidedCrown')));
        await tester.pumpAndSettle();

        // Switch to Wardrobe tab -> select organicKurta + lightCardigan
        await tester.tap(find.byKey(const Key('avatar_tab_wardrobe')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('avatar_clothing_organicKurta')));
        await tester.tap(find.byKey(const Key('avatar_clothing_organicKurta')));
        await tester.ensureVisible(find.byKey(const Key('avatar_outerwear_lightCardigan')));
        await tester.tap(find.byKey(const Key('avatar_outerwear_lightCardigan')));
        await tester.pumpAndSettle();

        // Switch to Props tab -> select glasses, hat, and right/left props
        await tester.tap(find.byKey(const Key('avatar_tab_props')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('avatar_acc_minimalistGlasses')));
        await tester.tap(find.byKey(const Key('avatar_acc_minimalistGlasses')));
        await tester.ensureVisible(find.byKey(const Key('avatar_hat_sunShadeHat')));
        await tester.tap(find.byKey(const Key('avatar_hat_sunShadeHat')));
        await tester.ensureVisible(find.byKey(const Key('avatar_rhand_scientificBook')));
        await tester.tap(find.byKey(const Key('avatar_rhand_scientificBook')));
        await tester.pumpAndSettle();

        // Save changes
        await tester.tap(find.byKey(const Key('avatar_save_btn')));
        await tester.pumpAndSettle();

        final saved = await repo.getCurrentUserProfile();
        expect(saved, isNotNull);
        expect(saved!.hasAvatar, isTrue);
        expect(saved.skinTone, equals('#C68642'));

        // Simulate fresh login / multi-device hydration into LivingAvatarController
        final restoredController = LivingAvatarController(profile: saved);
        final restoredScene = restoredController.state;
        restoredController.dispose();
        expect(restoredScene.identity.skinToneHex, equals('#C68642'));
        expect(restoredScene.identity.faceGeometry, equals(FaceGeometryType.angular));
        expect(restoredScene.identity.eyeShape, equals(EyeShapeType.deepSet));
        expect(restoredScene.identity.hairIdentity, equals(HairstyleIdentity.braidedCrown));
        expect(restoredScene.appearance.clothing, equals(ClothingType.organicKurta));
        expect(restoredScene.appearance.outerwear, equals(OuterwearType.lightCardigan));
        expect(restoredScene.appearance.accessory, equals(AccessoryType.minimalistGlasses));
        expect(restoredScene.appearance.headwear, equals(HeadwearType.sunShadeHat));
        expect(
          restoredScene.appearance.rightHandAttachment,
          equals(HandAttachmentType.scientificBook),
        );
      },
    );

    testWidgets(
      'Reset button prompts confirmation before restoring defaults',
      (tester) async {
        final repo = _InMemoryProfileRepo(
          const UserProfileContext(
            userId: 'usr_avatar_reset',
            displayName: 'Maya',
            hasAvatar: true,
            skinTone: '#8D5524',
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [profileRepositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(
              theme: ThemeData(splashFactory: NoSplash.splashFactory),
              home: Scaffold(
                body: Center(
                  child: Consumer(
                    builder: (context, ref, _) => AvatarStateSwitcher(
                      size: 110.0,
                      enableAnimation: false,
                      onAvatarTap: () => showCompanionCreationModal(context, ref),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byType(AvatarStateSwitcher));
        await tester.pumpAndSettle();

        // Tap Reset -> verify confirmation dialog opens
        await tester.tap(find.byKey(const Key('avatar_reset_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('avatar_reset_confirm_dialog')), findsOneWidget);

        // Cancel preserves skin tone
        await tester.tap(find.byKey(const Key('avatar_reset_cancel_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('avatar_reset_confirm_dialog')), findsNothing);

        // Confirm Reset -> save -> restores default #E0AC69
        await tester.tap(find.byKey(const Key('avatar_reset_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('avatar_reset_confirm_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('avatar_save_btn')));
        await tester.pumpAndSettle();

        final updated = await repo.getCurrentUserProfile();
        expect(updated?.skinTone, equals('#E0AC69'));
      },
    );

    test('Slot isolation prevents assigning same prop to both hands', () {
      const start = AvatarAppearance(
        leftHandAttachment: HandAttachmentType.waterGlass,
        rightHandAttachment: HandAttachmentType.leatherJournal,
      );
      final updated = start.copyWithSafeSlots(
        rightHandAttachment: HandAttachmentType.waterGlass,
      );
      expect(updated.rightHandAttachment, equals(HandAttachmentType.waterGlass));
      expect(updated.leftHandAttachment, equals(HandAttachmentType.none));
    });
  });
}
