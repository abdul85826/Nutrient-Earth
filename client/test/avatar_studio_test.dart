// ==============================================================================
// AI Super Avatar Studio — widget/service contract tests with a fake service
// (no network, no credentials). Verifies honest failure states: errors are
// shown, never replaced with placeholder imagery.
// ==============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrient_earth_client/features/avatar_studio/application/avatar_studio_service.dart';
import 'package:nutrient_earth_client/features/avatar_studio/presentation/avatar_studio_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAvatarStudioService implements AvatarStudioService {
  AvatarStudioException? failure;
  int calls = 0;

  @override
  Future<AvatarStudioResult> generate({
    required String prompt,
    required String skinTone,
  }) async {
    calls++;
    final f = failure;
    if (f != null) throw f;
    return AvatarStudioResult(
      storagePath: 'usr_1/avatar_test.png',
      publicUrl: null,
      skinTone: skinTone,
    );
  }
}

Future<_FakeAvatarStudioService> _pumpStudio(WidgetTester tester) async {
  final fake = _FakeAvatarStudioService();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [avatarStudioServiceProvider.overrideWithValue(fake)],
      child: const MaterialApp(home: AvatarStudioScreen()),
    ),
  );
  await tester.pump();
  return fake;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('empty prompt shows guidance without calling the service', (tester) async {
    final fake = await _pumpStudio(tester);
    await tester.tap(find.byKey(const Key('avatar_studio_generate_btn')));
    await tester.pump();
    expect(find.byKey(const Key('avatar_studio_error')), findsOneWidget);
    expect(fake.calls, 0);
  });

  testWidgets('consent failure surfaces the server guidance honestly', (tester) async {
    final fake = await _pumpStudio(tester);
    fake.failure = const AvatarStudioException(
      'CONSENT_REQUIRED',
      'Enable personalized AI consent in Profile → Privacy, Consent & Feedback Controls, then try again.',
    );
    await tester.enterText(
      find.byKey(const Key('avatar_studio_prompt_field')),
      'Calm botanist companion',
    );
    await tester.tap(find.byKey(const Key('avatar_studio_generate_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('avatar_studio_error')), findsOneWidget);
    expect(find.textContaining('consent'), findsWidgets);
    expect(fake.calls, 1);
  });

  testWidgets('successful generation reports saved state', (tester) async {
    final fake = await _pumpStudio(tester);
    await tester.enterText(
      find.byKey(const Key('avatar_studio_prompt_field')),
      'Cheerful morning guide',
    );
    await tester.tap(find.byKey(const Key('avatar_studio_generate_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(fake.calls, 1);
    expect(find.text('Generate another'), findsOneWidget);
  });

  testWidgets('idea chips fill the prompt', (tester) async {
    await _pumpStudio(tester);
    await tester.tap(find.textContaining('Calm botanist companion'));
    await tester.pump();
    final field = tester.widget<TextField>(
      find.byKey(const Key('avatar_studio_prompt_field')),
    );
    expect(field.controller!.text, contains('Calm botanist companion'));
  });
}
