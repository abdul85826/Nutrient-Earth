import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:nutrient_earth_client/core/design_system/components/back_priority.dart';
import 'package:nutrient_earth_client/core/services/summary/doctor_summary_service.dart';
import 'package:nutrient_earth_client/features/summary/presentation/doctor_summary_modal.dart';

DoctorConsultationSummary summary() => DoctorConsultationSummary(
      id: 'sum-1',
      patientDisplayName: 'Test Patient',
      age: 40,
      generatedAt: DateTime(2026, 1, 1),
      chiefConcernsAndGoals: [
        for (var i = 0; i < 20; i++) 'Concern $i',
        'ENDMARKER concern entry',
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  void usePhoneSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpDoctorHome(WidgetTester tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => Navigator.of(ctx).maybePop(),
                  ),
                  ElevatedButton(
                    onPressed: () => DoctorSummaryModal.show(ctx, summary()),
                    child: const Text('open doctor'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open doctor'));
    await tester.pumpAndSettle();
  }

  testWidgets('REPRO doctor sheet: drag down dismisses', (tester) async {
    await pumpDoctorHome(tester);
    expect(find.byType(DoctorSummaryModal), findsOneWidget);
    await tester.fling(find.byType(DoctorSummaryModal), const Offset(0, 300), 1200);
    await tester.pumpAndSettle();
    expect(find.byType(DoctorSummaryModal), findsNothing);
  });

  testWidgets('REPRO doctor sheet: tap outside dismisses', (tester) async {
    await pumpDoctorHome(tester);
    expect(find.byType(DoctorSummaryModal), findsOneWidget);
    await tester.tapAt(const Offset(200, 8));
    await tester.pumpAndSettle();
    expect(find.byType(DoctorSummaryModal), findsNothing);
  });

  testWidgets('REPRO doctor sheet: system back dismisses sheet only', (tester) async {
    await pumpDoctorHome(tester);
    expect(find.byType(DoctorSummaryModal), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DoctorSummaryModal), findsNothing);
    expect(find.text('open doctor'), findsOneWidget);
  });

  testWidgets('REPRO doctor sheet: content scrolls cleanly', (tester) async {
    await pumpDoctorHome(tester);
    expect(find.text('Doctor Consultation Briefing'), findsOneWidget);
    await tester.drag(find.byType(DoctorSummaryModal), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.textContaining('ENDMARKER concern entry'), findsOneWidget);
  });

  testWidgets('keyboard-first back: first back hides keyboard, second pops sheet',
      (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => Navigator.of(ctx).maybePop(),
                  ),
                  ElevatedButton(
                    onPressed: () => showModalBottomSheet<void>(
                      context: ctx,
                      isScrollControlled: true,
                      builder: (_) => const KeyboardFirstPopScope(
                        child: SizedBox(
                          height: 300,
                          child: TextField(
                            key: Key('sheet-field'),
                            autofocus: true,
                          ),
                        ),
                      ),
                    ),
                    child: const Text('open sheet'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open sheet'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sheet-field')), findsOneWidget);
    await tester.tap(find.byKey(const Key('sheet-field')));
    await tester.pumpAndSettle();
    final fieldFocus = FocusManager.instance.primaryFocus;
    expect(fieldFocus, isNotNull, reason: 'text field focused (keyboard up) before first back');
    expect(fieldFocus!.hasFocus, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sheet-field')), findsOneWidget,
        reason: 'first back must only dismiss the keyboard');
    expect(fieldFocus.hasFocus, isFalse, reason: 'keyboard focus released by first back');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sheet-field')), findsNothing,
        reason: 'second back pops the sheet');
    expect(find.text('open sheet'), findsOneWidget);
  });

  testWidgets('non-dismissible dialog stays on outside tap', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () => showDialog<void>(
                  context: ctx,
                  barrierDismissible: false,
                  builder: (_) => const AlertDialog(
                    title: Text('Security check'),
                    content: Text('Complete the challenge to continue.'),
                  ),
                ),
                child: const Text('open locked'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open locked'));
    await tester.pumpAndSettle();
    expect(find.text('Security check'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Security check'), findsOneWidget,
        reason: 'intentionally non-dismissible flows remain protected');
  });
}
