// Edition gate B-2: the edition config (`business_profile`, `feature.*`,
// `industry_mode`) is server authority. It must NOT be writable by
// POST /api/settings (the upward path), but it MUST keep flowing DOWN to
// branches/mirrors through SettingSyncStrategy. That is why it has its own
// predicate (`isEditionConfigSettingKey`) and is not part of
// `kHostOwnedSettingKeys`, which blocks sync in both directions.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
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

  test('POST /api/settings refuses business_profile and feature.*', () async {
    await db.setSetting('business_profile', 'lite');
    final res = await handler.postSettings(post({
      'business_profile': 'unified',
      'feature.pos.tables': 'true',
      'feature.enterprise.hr': 'true',
      'feature.x.unknown': 'true',
      'company_name': 'Acme',
    }));
    final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
    expect(res.statusCode, 200);
    expect(body['saved'], 1);
    expect(
        body['blocked'],
        unorderedEquals([
          'business_profile',
          'feature.pos.tables',
          'feature.enterprise.hr',
          'feature.x.unknown',
        ]));
    expect(await db.getSettingValue('business_profile'), 'lite');
    expect(await db.getSettingValue('feature.pos.tables'), isNull);
    expect(await db.getSettingValue('feature.enterprise.hr'), isNull);
    expect(await db.getSettingValue('company_name'), 'Acme');
  });

  test('POST /api/settings refuses industry_mode (injects feature.pos.tables)',
      () async {
    final res = await handler.postSettings(post({
      'industry_mode': 'restaurant',
    }));
    final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
    expect(body['saved'], 0);
    expect(body['blocked'], ['industry_mode']);
    expect(await db.getSettingValue('industry_mode'), isNull);
  });

  test('GUARD: downward sync still carries the edition config', () async {
    await SettingSyncStrategy(db).syncFromJson({
      'settings': {
        'business_profile': 'restaurant',
        'feature.pos.tables': 'true',
        'industry_mode': 'cafe',
        'company_name': 'FromHost',
      },
    });
    expect(await db.getSettingValue('business_profile'), 'restaurant');
    expect(await db.getSettingValue('feature.pos.tables'), 'true');
    expect(await db.getSettingValue('industry_mode'), 'cafe');
    expect(await db.getSettingValue('company_name'), 'FromHost');
  });

  test('GUARD: edition keys are NOT in the host-owned (two-way) list', () {
    expect(isHostOwnedSettingKey('business_profile'), isFalse);
    expect(isHostOwnedSettingKey('feature.pos.tables'), isFalse);
    expect(isHostOwnedSettingKey('industry_mode'), isFalse);
    expect(kHostOwnedSettingKeys, isNot(contains('business_profile')));
  });

  test('local write path (db.setSetting) still works', () async {
    await db.setSetting('business_profile', 'unified');
    await db.setSetting('feature.pos.tables', 'true');
    expect(await db.getSettingValue('business_profile'), 'unified');
    expect(await db.getSettingValue('feature.pos.tables'), 'true');
  });

  test('isEditionConfigSettingKey names exactly the edition keys', () {
    expect(isEditionConfigSettingKey('business_profile'), isTrue);
    expect(isEditionConfigSettingKey('feature.pos.tables'), isTrue);
    expect(isEditionConfigSettingKey('feature.x.unknown'), isTrue);
    expect(isEditionConfigSettingKey('industry_mode'), isTrue);
    expect(isEditionConfigSettingKey('featured_x'), isFalse);
    expect(isEditionConfigSettingKey('business_profile_v2'), isFalse);
    expect(isEditionConfigSettingKey('company_name'), isFalse);
  });

  test('a blocked edition write is audited as critical', () async {
    AuditLog.configure(ActivityLogger(db));
    await handler.postSettings(post({'business_profile': 'unified'}));
    List<ActivityLog> rows = [];
    for (var i = 0; i < 20 && rows.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      rows = await (db.select(db.activityLogs)
            ..where((l) => l.action.equals('settings_edition_write_blocked')))
          .get();
    }
    expect(rows, hasLength(1));
    expect(rows.single.newValue, contains('critical'));
    expect(rows.single.newValue, contains('business_profile'));
  });
}
