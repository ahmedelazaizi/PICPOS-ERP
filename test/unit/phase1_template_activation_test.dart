import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/template_library_providers.dart'
    show effectiveTemplateBindings;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('library activation binds selected template at visible scope', () async {
    final db = AppDatabase.forTesting();
    try {
      await db.seedDefaultTemplates();
      final id = await db.importTemplateFromJson(
        await File(
          'assets/invoice_templates/thermal80_quick_sale.json',
        ).readAsString(),
      );
      await db.activateBinding(
        templateId: id,
        documentType: 'sales_receipt',
        branchId: 7,
        printerId: 4,
        locale: 'ar',
      );

      final resolution = await db.resolveTemplateFor(
        documentType: 'sales_receipt',
        category: 'receipt',
        branchId: 7,
        printerId: 4,
        locale: 'ar',
        paperType: 'thermal',
      );
      expect(resolution.templateId, id);
      final bindings = await db.getBindingsForTemplate(id);
      expect(bindings.single.branchId, 7);
      expect(bindings.single.printerId, 4);
      expect(bindings.single.locale, 'ar');
      final activeByTemplate = await effectiveTemplateBindings(
        db,
        await db.getAllBindings(),
      );
      final activeReceipt = activeByTemplate[id]!.singleWhere(
        (view) => view.documentType == 'sales_receipt',
      );
      expect(activeReceipt.scope, contains('7'));
      expect(activeReceipt.scope, contains('4'));
    } finally {
      await db.close();
    }
  });
}
