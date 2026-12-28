// قاعدة النسخة المنشورة 3.9.1 (test/fixtures/published_391): قراءة ملفاتها
// وصفوفها التي يحتاجها بيع ما بعد الترقية.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:picpos_erp/data/database/database.dart';

import 'schema_v203_upgrade.dart';

const _dir = 'test/fixtures/published_391';

List<int> published391Bytes(String name) =>
    gzip.decode(File('$_dir/$name').readAsBytesSync());

/// ما قاسه كود 3.9.1 نفسه على قاعدته قبل أي ترقية، بفرق وحيد مقصود: الإقلاع
/// يعيد تصنيف 4211 «مردودات المبيعات» إلى `contra_revenue`
/// (account_purpose_repair.dart). تصنيفٌ لا مبلغ؛ كل الأرقام كما قيست.
Map<String, Object?> published391Books(String name) {
  final books = (jsonDecode(File('$_dir/$name').readAsStringSync()) as Map)
      .cast<String, Object?>();
  final rows = (books['trial balance']! as List).cast<String>();
  final returns = rows.indexWhere((r) => r.startsWith('{code: 4211,'));
  books['trial balance'] = [
    ...rows.take(returns),
    rows[returns].replaceFirst('type: revenue,', 'type: contra_revenue,'),
    ...rows.skip(returns + 1),
  ];
  return books;
}

Future<UpgradeSeed> published391Seed(AppDatabase db) async {
  final user = await (db.select(db.users)
        ..where((u) => u.username.equals('scenario_user')))
      .getSingle();
  Future<int> product(String code) async => (await (db.select(db.products)
            ..where((p) => p.code.equals(code)))
          .getSingle())
      .id;
  return (
    userId: user.id,
    warehouseId: (await db.getDefaultWarehouse())!.id,
    safeId: (await db.getDefaultSafeByType('cash'))!.id,
    productId: await product('V203-A'),
    secondProductId: await product('V203-B'),
  );
}
