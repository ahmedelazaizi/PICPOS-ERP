import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_draft.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_controller.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_issue_fields.dart';

import 'first_run_test_kit.dart';

void main() {
  for (final scenario in [
    (FirstRunPath.hq, 2, 'pgHost', '', 'first_run_pg_host', 'أدخل عنوان خادم PostgreSQL.'),
    (FirstRunPath.hq, 2, 'pgPort', '0', 'first_run_pg_port', 'أدخل منفذ PostgreSQL صحيحًا بين 1 و65535.'),
    (FirstRunPath.hq, 2, 'pgDatabase', '', 'first_run_pg_database', 'أدخل اسم قاعدة البيانات.'),
    (FirstRunPath.hq, 2, 'pgUser', '', 'first_run_pg_user', 'أدخل اسم مستخدم PostgreSQL.'),
    (FirstRunPath.branch, 1, 'endpoint', '', 'first_run_link_endpoint', 'أدخل عنوان الاتصال بالسيرفر الرئيسي.'),
    (FirstRunPath.branch, 1, 'port', '0', 'first_run_link_port', 'أدخل منفذًا صحيحًا بين 1 و65535.'),
    (FirstRunPath.branch, 1, 'deviceName', '', 'first_run_link_device', 'أدخل اسم هذا الجهاز.'),
  ]) {
    testWidgets('خطأ ${scenario.$5} يظهر عند الحقل المسؤول', (tester) async {
      final path = scenario.$1;
      var draft = const FirstRunDraft(draftId: 'inline-error').copyWith(
        path: path,
        step: scenario.$2,
        maxStep: 5,
        endpoint: '192.168.1.10',
        deviceName: 'POS-01',
        pgHost: 'localhost',
        pgPort: '5432',
        pgDatabase: 'picpos',
        pgUser: 'postgres',
      );
      switch (scenario.$3) {
        case 'pgHost':
          draft = draft.copyWith(pgHost: scenario.$4);
        case 'pgPort':
          draft = draft.copyWith(pgPort: scenario.$4);
        case 'pgDatabase':
          draft = draft.copyWith(pgDatabase: scenario.$4);
        case 'pgUser':
          draft = draft.copyWith(pgUser: scenario.$4);
        case 'endpoint':
          draft = draft.copyWith(endpoint: scenario.$4);
        case 'port':
          draft = draft.copyWith(port: scenario.$4);
        case 'deviceName':
          draft = draft.copyWith(deviceName: scenario.$4);
      }
      final settings = MemorySettings()
        ..values['setup_draft_v2'] = jsonEncode(draft.toJson());
      final h = FirstRunHarness(settings: settings);
      await h.pump(tester);
      final inputKey = switch (scenario.$3) {
        'pgHost' => 'first_run_pg_host',
        'pgPort' => 'first_run_pg_port',
        'pgDatabase' => 'first_run_pg_database',
        'pgUser' => 'first_run_pg_user',
        'endpoint' => 'first_run_link_endpoint',
        'port' => 'first_run_link_port',
        'deviceName' => 'first_run_link_device',
        _ => throw StateError('unexpected field'),
      };
      await enterKey(tester, inputKey, scenario.$4);
      await tapKey(tester, 'first_run_next');

      final issue = h.container.read(firstRunControllerProvider).error;
      expect(issue, isNotNull);
      final state = h.container.read(firstRunControllerProvider);
      expect(firstRunIssueFieldKey(issue!.issue, state.draft, state.secrets), scenario.$5);
      final field = find.byKey(Key(scenario.$5));
      expect(
        find.descendant(of: field, matching: find.text(scenario.$6)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await h.teardown(tester);
    });
  }
}
