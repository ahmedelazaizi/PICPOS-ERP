// م1 — جداولُ الإضافات SQL خامّ بلا صنف drift، ومسارُ إضافة أيّ صنف يقرؤها.
// قاعدةٌ قائمةٌ خلت منها (تنصيبةٌ جديدةٌ قبل الإصلاح) يجب أن تُشفى عند الفتح.
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/services/pos_item_entry.dart';

const _tables = ['modifier_groups', 'modifier_items', 'product_modifier_groups'];

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    for (final ch in const [
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers',
      'plugins.flutter.io/path_provider',
    ]) {
      binding.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(ch), (call) async => null);
    }
  });

  test('قاعدةٌ قائمةٌ بلا جداول الإضافات: الفتحُ ينشئها ويُضاف الصنفُ البسيط',
      () async {
    final dir = await Directory.systemTemp.createTemp('m1_modifier_tables');
    addTearDown(() async {
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // ويندوز قد يبقي الملفَّ مقفلاً لحظةً؛ مجلدٌ مؤقتٌ لا يغيّر النتيجة.
      }
    });
    final file = File('${dir.path}/pos.db');

    final first = AppDatabase.withExecutor(NativeDatabase(file));
    final productId = await first.into(first.products).insert(
          ProductsCompanion.insert(
            code: 'P1',
            name: 'P1',
            salePrice: const Value(2),
            currentStock: const Value(10),
            taxRate: const Value(0),
          ),
        );
    for (final t in _tables.reversed) {
      await first.customStatement('DROP TABLE $t');
    }
    await first.close();

    final db = AppDatabase.withExecutor(NativeDatabase(file));
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      posDefaultTaxRateProvider.overrideWith((ref) async => 0.0),
      enableNegativeSalesProvider.overrideWith((ref) async => false),
      preventItemStackingProvider.overrideWith((ref) async => false),
    ]);
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    final product = (await container
        .read(productRepositoryProvider)
        .getProductById(productId))!;

    final result = await PosItemEntry(container.read).add(product);

    expect(result.outcome, PosEntryOutcome.added);
    expect(container.read(cartControllerProvider).total, 2);
    for (final t in _tables) {
      final columns = await db.customSelect('PRAGMA table_info($t)').get();
      expect(columns.map((c) => c.data['name']), contains('global_id'),
          reason: t);
    }
  });
}
