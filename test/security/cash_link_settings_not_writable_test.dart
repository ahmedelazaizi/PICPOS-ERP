// مفتاح ربط البيع النقدي سلطةُ المضيف: لا يُكتب عبر POST /api/settings
// (المسار الصاعد من جهاز عميل)، لكنه يهبط بالمزامنة ويُكتب محلياً
// (بطاقة الإعدادات) — نفسُ نمط `edition_config_not_writable_test`.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/cash_link_gate.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/sync/host_owned_setting_keys.dart';
import 'package:picpos_erp/services/sync/strategies/setting_sync_strategy.dart';
import 'package:shelf/shelf.dart';

void main() {
  late AppDatabase db;
  late ApiDataHandler handler;
  late int adminId;

  setUp(() async {
    db = AppDatabase.forTesting();
    handler = ApiDataHandler(db, {});
    adminId = (await (db.select(db.users)
              ..where((u) => u.username.equals('admin')))
            .getSingle())
        .id;
  });
  tearDown(() async {
    AuditLog.resetForTest();
    await db.close();
  });

  Request post(Map<String, dynamic> body) => Request(
        'POST',
        Uri.parse('http://localhost:8080/api/settings'),
        body: jsonEncode(body),
        context: {ApiUserCtx.userIdKey: adminId},
      );

  test('POST /api/settings يرفض المفتاح ويحفظ غيره', () async {
    final res = await handler.postSettings(post({
      'cash_link_walk_in_sales': '0',
      'company_name': 'Acme',
    }));
    final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
    expect(res.statusCode, 200);
    expect(body['saved'], 1);
    expect(body['blocked'], unorderedEquals(['cash_link_walk_in_sales']));
    expect(await db.getSettingValue(kCashLinkWalkInSettingKey), isNull);
    expect(await db.getSettingValue('company_name'), 'Acme');
  });

  test('الرفضُ لا يمسّ قيمةً قائمةً على المضيف', () async {
    await db.setSetting(kCashLinkWalkInSettingKey, '0');
    await handler.postSettings(post({'cash_link_walk_in_sales': '1'}));
    expect(await db.getSettingValue(kCashLinkWalkInSettingKey), '0');
  });

  test('المزامنةُ الهابطة لا تُحجَب: قيمةُ المضيف تُطبَّق', () async {
    await SettingSyncStrategy(db).syncFromJson({
      'settings': {'cash_link_walk_in_sales': '0'},
    });
    expect(await db.getSettingValue(kCashLinkWalkInSettingKey), '0');
  });

  test('الكتابةُ المحلية (db.setSetting من البطاقة) تعمل', () async {
    await db.setSetting(kCashLinkWalkInSettingKey, '0');
    expect(await db.getSettingValue(kCashLinkWalkInSettingKey), '0');
  });

  test('ليس في قائمة host-owned (التي تحجب الهبوط أيضاً)', () {
    for (final k in kCashLinkSettingKeys) {
      expect(isHostOwnedSettingKey(k), isFalse, reason: k);
      expect(kHostOwnedSettingKeys, isNot(contains(k)));
      expect(isEditionConfigSettingKey(k), isTrue, reason: k);
    }
  });

  test('قيمةُ البوابة تطابق ثابتَ التطبيق، وبلا التقاطٍ لمفاتيحَ مجاورة', () {
    expect(kCashLinkSettingKeys, equals([kCashLinkWalkInSettingKey]));
    expect(isCashLinkSettingKey('cash_link_walk_in_sales_x'), isFalse);
    expect(isCashLinkSettingKey('company_name'), isFalse);
    // المفتاحُ المحذوف (تنبيه الاسم الحر) لم يعد مفتاحَ ربط.
    expect(isCashLinkSettingKey('walk_in_name_match_prompt'), isFalse);
  });

  test('الكتابةُ المرفوضة تُدقَّق كحرجة', () async {
    AuditLog.configure(ActivityLogger(db));
    await handler.postSettings(post({'cash_link_walk_in_sales': '1'}));
    List<ActivityLog> rows = [];
    for (var i = 0; i < 20 && rows.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      rows = await (db.select(db.activityLogs)
            ..where((l) => l.action.equals('settings_edition_write_blocked')))
          .get();
    }
    expect(rows, hasLength(1));
    expect(rows.single.newValue, contains('cash_link_walk_in_sales'));
  });
}
