import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/ready_template_deployment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'library revision upgrades untouched A4 in place with margins and bands',
    () async {
      final db = AppDatabase.forTesting();
      try {
        await db.seedDefaultTemplates();
        final id = await db.importTemplateFromJson(
          await File(
            'test/fixtures/invoice_library_a4_5258cc89.json',
          ).readAsString(),
        );
        await db
            .into(db.templateBindings)
            .insert(
              TemplateBindingsCompanion.insert(
                documentType: 'sales_invoice',
                templateId: id,
              ),
            );
        final revision = kReadyTemplateUpgrades.singleWhere(
          (u) => u.assetFile == 'a4_sales_tax_invoice.json',
        );
        final original = (await db.getTemplateWithData(id))!;
        expect(
          revision.legacyFingerprints,
          contains(
            readyTemplateFingerprint(
              original.template,
              original.elements,
              original.tableSettings,
            ),
          ),
        );
        final report = await db.deployReadyTemplates(
          loadAsset: (file) =>
              File('assets/invoice_templates/$file').readAsString(),
        );
        expect(report.failed, isEmpty);
        expect(report.upgraded, contains('$id:${original.template.name}'));
        final upgraded = (await db.getTemplateWithData(id))!;
        final seed =
            jsonDecode(
                  await File(
                    'assets/invoice_templates/a4_sales_tax_invoice.json',
                  ).readAsString(),
                )
                as Map;
        expect(upgraded.template.bandHeights, seed['bandHeights']);
        expect(upgraded.template.margins, seed['margins']);
        expect(upgraded.elements.every((e) => e.bandId != null), isTrue);
        expect(
          (await db.select(db.templateBindings).get()).where(
            (b) => b.templateId == id,
          ),
          hasLength(1),
        );
        final repeated = await db.deployReadyTemplates(
          loadAsset: (file) =>
              File('assets/invoice_templates/$file').readAsString(),
        );
        expect(repeated.upgraded, isEmpty);
        expect(
          repeated.copied.where((name) => name.endsWith('المكتبة المحدثة')),
          isEmpty,
        );
      } finally {
        await db.close();
      }
    },
  );

  test(
    'unpositioned v2 thermal seed upgrades in place and keeps its binding',
    () async {
      final db = AppDatabase.forTesting();
      try {
        await db.seedDefaultTemplates();
        final id = await db.importTemplateFromJson(
          await File(
            'test/fixtures/invoice_library_thermal80_5258cc89.json',
          ).readAsString(),
        );
        await db
            .into(db.templateBindings)
            .insert(
              TemplateBindingsCompanion.insert(
                documentType: 'sales_invoice',
                templateId: id,
              ),
            );
        final before = (await db.getTemplateWithData(id))!;
        expect(before.template.layoutVersion, 2);
        expect(before.elements.every((e) => e.bandId == null), isTrue);
        expect(
          readyTemplatePositionsAreDerived(
            before.template,
            before.elements,
            before.tableSettings,
          ),
          isTrue,
        );
        final report = await db.deployReadyTemplates(
          loadAsset: (file) =>
              File('assets/invoice_templates/$file').readAsString(),
        );
        expect(report.failed, isEmpty);
        expect(report.upgraded, contains('$id:${before.template.name}'));
        final upgraded = (await db.getTemplateWithData(id))!;
        expect(upgraded.elements.map((e) => e.content), contains('change'));
        expect(
          (jsonDecode(upgraded.tableSettings!.columnsJson!)
              as Map)['style']['outerBorder'],
          isTrue,
        );
        expect(
          (await db.select(db.templateBindings).get()).where(
            (b) => b.templateId == id,
          ),
          hasLength(1),
        );
      } finally {
        await db.close();
      }
    },
  );

  for (final customization in [
    'text',
    'position',
    'bands',
    'margins',
    'height',
    'box',
  ]) {
    test('library revision preserves customized $customization', () async {
      final db = AppDatabase.forTesting();
      try {
        await db.seedDefaultTemplates();
        final raw =
            jsonDecode(
                  await File(
                    'test/fixtures/invoice_library_a4_5258cc89.json',
                  ).readAsString(),
                )
                as Map<String, dynamic>;
        final first = (raw['elements'] as List).first as Map<String, dynamic>;
        switch (customization) {
          case 'text':
            first['labelAr'] = 'تصميم المستخدم';
          case 'position':
            first.addAll({
              'bandId': 'header',
              'xMm': 7,
              'yMm': 8,
              'wMm': 90,
              'hMm': 10,
            });
          case 'bands':
            raw['bandHeights'] = '{"header":80}';
          case 'margins':
            raw['margins'] = '{"top":18,"right":9,"bottom":8,"left":7}';
          case 'height':
            raw['paperHeight'] = 333;
          case 'box':
            first['extraStyles'] = '{"radiusMm":4}';
        }
        final id = await db.importTemplateFromJson(jsonEncode(raw));
        final before = await db.exportTemplateToJson(id);
        await db.deployReadyTemplates(
          loadAsset: (file) =>
              File('assets/invoice_templates/$file').readAsString(),
        );
        expect(await db.exportTemplateToJson(id), before);
        expect(
          (await db.getAllTemplates()).where(
            (t) => t.name == '${raw['name']} — المكتبة المحدثة',
          ),
          hasLength(1),
        );
      } finally {
        await db.close();
      }
    });
  }

  test(
    'payment-token seed upgrade preserves edited system template and is idempotent',
    () async {
      final db = AppDatabase.forTesting();
      try {
        await db.seedDefaultTemplates();
        final seeded =
            jsonDecode(
                  await File(
                    'assets/invoice_templates/thermal80_quick_sale.json',
                  ).readAsString(),
                )
                as Map<String, dynamic>;
        final elements = (seeded['elements'] as List)
            .where(
              (raw) => !{
                'cash_paid',
                'bank_paid',
                'click_paid',
                'payment_breakdown',
              }.contains((raw as Map<String, dynamic>)['content']),
            )
            .toList();
        seeded['elements'] = elements;
        final originalId = await db.importTemplateFromJson(jsonEncode(seeded));
        await db.importTemplateFromJson(
          await File(
            'assets/invoice_templates/a4_commercial.json',
          ).readAsString(),
        );
        await db.importTemplateFromJson(
          await File(
            'assets/invoice_templates/a4_professional.json',
          ).readAsString(),
        );
        final original = (await db.getTemplateWithData(originalId))!;
        final originalElementCount = original.elements.length;
        await db.updateTemplateElement(
          original.elements.first.id,
          const InvoiceTemplateElementsCompanion(
            labelAr: Value('تعديل محفوظ للمستخدم'),
          ),
        );

        Future<String> asset(String filename) =>
            File('assets/invoice_templates/$filename').readAsString();
        const upgradedNames = [
          'بيع سريع حراري — بيانات الدفع',
          'فاتورة A4 تجارية — بيانات الدفع',
          'فاتورة A4 احترافية — بيانات الدفع',
        ];
        await db.setSetting(kReadyTemplatesDeliveredKey, '[]');
        await db.deployReadyTemplates(loadAsset: asset);
        final preserved = (await db.getTemplateWithData(originalId))!;
        expect(preserved.elements.length, originalElementCount);
        expect(preserved.elements.first.labelAr, 'تعديل محفوظ للمستخدم');
        final deployedBeforeRepeat = await db.getAllTemplates();
        for (final name in upgradedNames) {
          expect(
            deployedBeforeRepeat.where((template) => template.name == name),
            hasLength(1),
          );
        }

        await db.deployReadyTemplates(loadAsset: asset);
        final deployedAfterRepeat = await db.getAllTemplates();
        for (final name in upgradedNames) {
          expect(
            deployedAfterRepeat.where((template) => template.name == name),
            hasLength(1),
          );
        }
      } finally {
        await db.close();
      }
    },
  );
}
