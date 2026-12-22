import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_draft.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_steps.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_step_notes.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_notes_column.dart';

import 'first_run_test_kit.dart';

void main() {
  setUpAll(loadEnglishCatalog);
  tearDown(() => useLocale(english: false));

  test('كل ملاحظات الخطوات والمسارات قابلة للعرض في عمود الملاحظات', () {
    for (final path in FirstRunPath.values) {
      for (final step in FirstRunStep.values) {
        final notes = firstRunStepNotes(step, path);
        for (final note in notes) {
          expect(note.title.trim(), isNotEmpty);
          if (note.body != null) expect(note.body!.trim(), isNotEmpty);
        }
      }
    }
  });

  testWidgets('عمود الملاحظات يعرض بطاقة الملاحظة دون تحويلها إلى نص جسم',
      (tester) async {
    useLocale(english: true);
    final notes = firstRunStepNotes(FirstRunStep.storage, FirstRunPath.standalone);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: FirstRunNotesColumn(notes: notes)),
    ));
    expect(find.byKey(const Key('first_run_notes')), findsOneWidget);
    for (final note in notes) {
      expect(find.text(note.title), findsOneWidget);
      if (note.body case final body?) expect(find.text(body), findsOneWidget);
    }
  });

  for (final width in [700.0, 1440.0]) {
    testWidgets('ملاحظة التخزين تظهر مرة واحدة عند العرض $width', (tester) async {
      useLocale(english: true);
      final draft = const FirstRunDraft(draftId: 'notes').copyWith(
        step: 2,
        maxStep: 5,
      );
      final settings = MemorySettings()
        ..values['setup_draft_v2'] = jsonEncode(draft.toJson());
      final h = FirstRunHarness(settings: settings);
      await h.pump(tester, size: Size(width, 900));
      final notes = firstRunStepNotes(FirstRunStep.storage, FirstRunPath.standalone);
      expect(find.byKey(const Key('first_run_notes')), findsOneWidget);
      for (final note in notes) {
        expect(find.text(note.title), findsOneWidget);
        if (note.body case final body?) expect(find.text(body), findsOneWidget);
      }
      expect(find.byKey(const Key('first_run_db_path')), findsOneWidget);
      await h.teardown(tester);
    });
  }
}
