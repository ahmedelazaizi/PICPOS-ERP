import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/ready_template_deployment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
