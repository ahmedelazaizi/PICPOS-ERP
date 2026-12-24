// «ابدأ مع النظام»: «أنشئ أول فاتورة» لا تكتمل إلا بوجود فاتورةٍ فعلاً.
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart' as db;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/widgets/getting_started_checklist.dart';

void main() {
  late db.AppDatabase testDb;
  setUp(() async {
    testDb = db.AppDatabase.forTesting();
    await testDb.customSelect('select 1').get();
  });
  tearDown(() => testDb.close());

  Future<bool> invoiceTaskDone(WidgetTester tester) async {
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [databaseProvider.overrideWithValue(testDb)],
      child: const MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(child: GettingStartedChecklist())),
      ),
    ));
    // drift غيرُ متزامنٍ حقيقيّاً — خارج الساعة الوهميّة.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    final title = tester.widget<Text>(find.text('أنشئ أول فاتورة'));
    final done = title.style?.decoration == TextDecoration.lineThrough;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    return done;
  }

  testWidgets('على قاعدةٍ فارغة غيرُ مكتملة، وبعد فاتورةٍ مكتملة',
      (tester) async {
    expect(await invoiceTaskDone(tester), isFalse);

    await tester.runAsync(() async {
      final warehouse = await testDb.into(testDb.warehouses).insert(
          db.WarehousesCompanion.insert(name: 'مخزن'));
      await testDb.into(testDb.salesInvoices).insert(
          db.SalesInvoicesCompanion.insert(
            invoiceNumber: 'INV-1',
            warehouseId: warehouse,
            userId: 1,
            total: const Value(5),
            invoiceDate: DateTime(2026, 12, 24),
          ));
    });

    expect(await invoiceTaskDone(tester), isTrue);
  });
}
