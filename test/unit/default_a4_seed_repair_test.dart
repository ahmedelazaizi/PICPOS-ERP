import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/default_a4_seed_repair.dart';

Future<InvoiceTemplate> _a4(AppDatabase db) async =>
    (await db.getAllTemplates()).firstWhere(
      (t) => t.name == kDefaultA4TemplateName,
    );

Future<InvoiceTemplateElement> _title(AppDatabase db, int templateId) async =>
    (await db.getTemplateElements(
      templateId,
    )).firstWhere((e) => e.content == kDefaultA4TitleContent);

/// What an install seeded before the fix holds: the title at x 61 / w 78 / 14pt.
Future<void> _restoreLegacyTitle(AppDatabase db, int id) =>
    (db.update(
      db.invoiceTemplateElements,
    )..where((e) => e.id.equals(id))).write(
      const InvoiceTemplateElementsCompanion(
        xMm: Value(61.0),
        wMm: Value(78.0),
        fontSize: Value(14.0),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an untouched pre-fix seed gets the corrected title; a second run is a '
      'no-op and the result equals a fresh seed', () async {
    final db = AppDatabase.forTesting();
    try {
      await db.seedDefaultTemplates();
      final t = await _a4(db);
      final fresh = defaultA4ElementsDigest(await db.getTemplateElements(t.id));

      final title = await _title(db, t.id);
      await _restoreLegacyTitle(db, title.id);
      expect(
        defaultA4ElementsDigest(await db.getTemplateElements(t.id)),
        kLegacyDefaultA4SeedDigest,
        reason: 'the pinned digest must describe the pre-fix seed exactly',
      );

      expect(await db.repairDefaultA4HeaderOverlap(), 1);
      final fixed = await _title(db, t.id);
      expect(
        (fixed.xMm, fixed.wMm, fixed.fontSize),
        (kDefaultA4TitleXMm, kDefaultA4TitleWMm, kDefaultA4TitleFontSize),
      );
      expect(
        defaultA4ElementsDigest(await db.getTemplateElements(t.id)),
        fresh,
      );
      expect(await db.repairDefaultA4HeaderOverlap(), 0);
    } finally {
      await db.close();
    }
  });

  test(
    'startup actually runs the repair (it is wired before the deployment)',
    () {
      final startup = File(
        'lib/data/database/database_startup.dart',
      ).readAsStringSync();
      final repair = startup.indexOf('repairDefaultA4HeaderOverlap()');
      final deploy = startup.indexOf('await deployReadyTemplates()');
      expect(repair, greaterThan(0));
      expect(deploy, greaterThan(repair));
    },
  );

  test(
    'a customized default A4 is left exactly as the owner made it',
    () async {
      final db = AppDatabase.forTesting();
      try {
        await db.seedDefaultTemplates();
        final t = await _a4(db);
        final elements = await db.getTemplateElements(t.id);
        await _restoreLegacyTitle(
          db,
          elements.firstWhere((e) => e.content == kDefaultA4TitleContent).id,
        );
        // the owner nudged the company name by 3 mm
        final name = elements.firstWhere((e) => e.content == 'company_name');
        await (db.update(db.invoiceTemplateElements)
              ..where((e) => e.id.equals(name.id)))
            .write(const InvoiceTemplateElementsCompanion(xMm: Value(4.0)));
        final before = defaultA4ElementsDigest(
          await db.getTemplateElements(t.id),
        );

        expect(await db.repairDefaultA4HeaderOverlap(), 0);

        expect(
          defaultA4ElementsDigest(await db.getTemplateElements(t.id)),
          before,
        );
        final title = await _title(db, t.id);
        expect((title.xMm, title.wMm, title.fontSize), (61.0, 78.0, 14.0));
      } finally {
        await db.close();
      }
    },
  );
}
