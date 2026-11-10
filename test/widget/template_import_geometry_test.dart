// A legacy template that went through export → import (or «حفظ باسم») opens in
// the editor exactly like the original: same element rects, same alignment,
// and no data field lands on top of another.
//
// Real database rows feed the real open path (migrate-on-open + document
// build); the screen itself is mounted with a rows-backed repository because a
// live drift connection never settles under the widget tester's fake clock.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/repository_providers.dart';
import 'package:picpos_erp/data/providers/template_editor_providers.dart';
import 'package:picpos_erp/data/repositories/invoice_templates_repository_impl.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/domain/repositories/invoice_templates_repository.dart';
import 'package:picpos_erp/presentation/template_editor_picpos/screens/template_editor_picpos_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/template_snapshot.dart';

/// Serves one stored template to the editor screen.
class _RowsRepo implements IInvoiceTemplatesRepository {
  _RowsRepo(this.data);

  final InvoiceTemplateWithData data;

  @override
  Future<bool> migrateTemplateLayout(int id) async => false;

  @override
  Future<InvoiceTemplateWithData?> getTemplateWithData(int id) async => data;

  @override
  Future<List<InvoiceTemplate>> getAllTemplates() async => [data.template];

  @override
  Future<List<TemplateBinding>> getAllBindings() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

bool _overlap(TemplateElement a, TemplateElement b) =>
    a.xMm < b.xMm + b.wMm - 0.01 &&
    b.xMm < a.xMm + a.wMm - 0.01 &&
    a.yMm < b.yMm + b.hMm - 0.01 &&
    b.yMm < a.yMm + a.hMm - 0.01;

/// Pairs of visible data fields of one band that cover each other.
List<String> _overlaps(TemplateDocument doc) => [
  for (final band in doc.bands)
    for (var i = 0; i < band.elements.length; i++)
      for (var j = i + 1; j < band.elements.length; j++)
        if (!band.elements[i].structural &&
            !band.elements[j].structural &&
            band.elements[i].visible &&
            band.elements[j].visible &&
            _overlap(band.elements[i], band.elements[j]))
          '${band.id.name}: ${band.elements[i].contentKey} × '
              '${band.elements[j].contentKey}',
];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final asset in const [
    'a4_commercial.json',
    'a4_professional.json',
    'thermal_classic.json',
  ]) {
    testWidgets('$asset: imported and saved-as copies open like the original', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // Real DB work happens outside the fake clock.
      late List<InvoiceTemplateWithData> stored;
      await tester.runAsync(() async {
        final db = AppDatabase.forTesting();
        final repo = InvoiceTemplatesRepositoryImpl(db);
        final original = await db.importTemplateFromJson(
          await File('assets/invoice_templates/$asset').readAsString(),
        );
        final imported = await db.importTemplateFromJson(
          await db.exportTemplateToJson(original),
        );
        // «حفظ باسم»: the editor's document written into a new copy.
        final doc = await openedDocument(db, original);
        final savedAs = await db.importTemplateFromJson(
          await db.exportTemplateToJson(original),
        );
        await repo.saveTemplateLayout(templateId: savedAs, document: doc);
        for (final id in [original, imported, savedAs]) {
          await repo.migrateTemplateLayout(id);
        }
        stored = [
          for (final id in [original, imported, savedAs])
            (await db.getTemplateWithData(id))!,
        ];
        await db.close();
      });

      final docs = <TemplateDocument>[];
      for (final data in stored) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              invoiceTemplatesRepositoryProvider.overrideWithValue(
                _RowsRepo(data),
              ),
            ],
            child: MaterialApp(
              locale: const Locale('ar'),
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: TemplateEditorPicposScreen(templateId: data.template.id),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(TemplateEditorPicposScreen)),
        );
        docs.add(container.read(templateEditorProvider)!.document);
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpWidget(const SizedBox.shrink());
      }

      final original = documentDump(docs[0]);
      expect(docs[0].bands.expand((b) => b.elements), isNotEmpty);
      expect(diffTrees(original, documentDump(docs[1])), isEmpty);
      expect(diffTrees(original, documentDump(docs[2])), isEmpty);
      expect(_overlaps(docs[0]), isEmpty, reason: 'original');
      expect(_overlaps(docs[1]), isEmpty);
      expect(_overlaps(docs[2]), isEmpty);
    });
  }
}
