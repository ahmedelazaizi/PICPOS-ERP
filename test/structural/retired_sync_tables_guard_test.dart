// مخطط 201 §7-ب «إصدار المزامنة N»: الجداول الخمسة المتقاعدة.
//  * خارج كل قوائم المزامنة (عميلاً وخادماً)، فلا `no such table` على مضيف
//    201 جديد؛
//  * `kRetiredSyncTables` تُفحص في `_getSyncPull` **قبل** `_syncPullTables`؛
//  * وأسماؤها في `rawSqlManagedTables` (مطابقة PG) حتى الإسقاط.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/id_namespace_service.dart';
import 'package:picpos_erp/services/sync/retired_sync_tables.dart';

String _read(String p) => File(p).readAsStringSync();

/// جسم ثابت `static const <name> = <...>{ ... };` من ملف الخادم.
String _block(String src, String name) {
  final start = src.indexOf(name);
  expect(start, greaterThan(0), reason: '$name غير موجود');
  final end = src.indexOf('\n  };', start);
  return src.substring(start, end);
}

void main() {
  const retired = {
    'booking_resources',
    'booking_services',
    'bookings',
    'booking_reminders',
    'table_reservations',
  };

  test('المجموعة هي الخمسة بالضبط', () {
    expect(kRetiredSyncTables, retired);
  });

  test('خارج كل قوائم المزامنة على العميل', () {
    expect(DeltaPullService.pullTables.toSet().intersection(retired), isEmpty);
    expect(DeltaPullService.branchScopedPullTables.intersection(retired),
        isEmpty);
    expect(DeltaPullService.deltaOnlyTables.intersection(retired), isEmpty);
    expect(IdNamespaceService.namespacedTables.toSet().intersection(retired),
        isEmpty);
  });

  test('وخارج قوائم الخادم (نصاً: المسموحة والتعاملية)', () {
    final src = _read('lib/services/api/routes/api_sync_pull_tables.dart');
    for (final name in ['_syncPullTables', '_transactionalPullTables']) {
      final block = _block(src, name);
      for (final t in retired) {
        expect(block.contains("'$t'"), isFalse, reason: '$name يحوي $t');
      }
    }
  });

  test('الفحص قبل `_syncPullTables.contains` في `_getSyncPull`', () {
    final src = _read('lib/services/api/routes/api_get_sync_pull.dart');
    final retiredAt = src.indexOf('kRetiredSyncTables.contains(table)');
    final allowAt = src.indexOf('_syncPullTables.contains(table)');
    expect(retiredAt, greaterThan(0));
    expect(allowAt, greaterThan(0));
    expect(retiredAt, lessThan(allowAt));
  });

  test('أسماؤها في rawSqlManagedTables حتى الإسقاط (§7-أ)', () {
    final src = _read('lib/data/database/database_pg_parity.dart');
    final start = src.indexOf('const rawSqlManagedTables');
    final block = src.substring(start, src.indexOf('};', start));
    for (final t in retired) {
      expect(block.contains("'$t'"), isTrue, reason: t);
    }
  });

  test('ومفاتيح settings السبعة حالة جهاز لا تُزامَن', () {
    final src =
        _read('lib/services/sync/strategies/setting_sync_strategy.dart');
    final start = src.indexOf('const kDeviceLocalSettingKeys');
    final block = src.substring(start, src.indexOf('];', start));
    for (final k in const [
      'v201_retired_tables_pending_drop',
      'v201_legacy_deposits_baseline',
      'v201_legacy_deposits_transfer',
      'v201_retired_tables_dropped_at',
      'v201_known_permission_codes',
      'v201_finance_manager_branch_link_done',
      'so_reservation_zeroed_done',
    ]) {
      expect(block.contains("'$k'"), isTrue, reason: k);
    }
  });
}
