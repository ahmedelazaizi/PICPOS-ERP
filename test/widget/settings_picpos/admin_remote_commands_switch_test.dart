// RC1: the remote-command master switch is OFF by default (default-deny; the
// real default is proven in m5_admin_kill_switch_default_off_test.dart). The
// local settings widget must render the off state — also while it is still
// loading — with a clear Arabic/English default notice.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/admin_remote_commands_switch.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_controller.dart';

class _Controller implements CloudLinkController {
  _Controller({this.enabled = false});
  bool enabled;
  @override
  Future<bool> adminRemoteCommandsEnabled() async => enabled;
  @override
  Future<void> setAdminRemoteCommandsEnabled(bool value) async => enabled = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() => I18nCatalog.setLocale(const Locale('ar', 'EG')));

  Future<_Controller> pump(WidgetTester tester, {bool enabled = false}) async {
    final c = _Controller(enabled: enabled);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AdminRemoteCommandsToggle(controller: c))));
    await tester.pumpAndSettle();
    return c;
  }

  bool switchValue(WidgetTester tester) =>
      tester.widget<SwitchListTile>(find.byKey(const Key('ld_admin_remote_commands_switch'))).value;

  testWidgets('before the state loads the switch reads OFF, never ON', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AdminRemoteCommandsToggle(controller: _Controller()))));
    expect(switchValue(tester), isFalse);
  });

  testWidgets('off state shows a clear Arabic default notice', (tester) async {
    await pump(tester);
    expect(switchValue(tester), isFalse);
    expect(find.textContaining('مطفأ افتراضياً'), findsOneWidget);
  });

  testWidgets('English text shows the off-by-default notice', (tester) async {
    final catalog = jsonDecode(File('assets/i18n/en.json').readAsStringSync()) as Map<String, dynamic>;
    I18nCatalog.setCatalog({for (final e in catalog.entries) e.key: '${e.value}'});
    I18nCatalog.setLocale(const Locale('en'));
    await pump(tester);
    expect(switchValue(tester), isFalse);
    expect(find.textContaining('Off by default'), findsOneWidget);
  });

  testWidgets('turning it on persists and the default notice goes away', (tester) async {
    final c = await pump(tester);
    await tester.tap(find.byKey(const Key('ld_admin_remote_commands_switch')));
    await tester.pumpAndSettle();
    expect(switchValue(tester), isTrue);
    expect(c.enabled, isTrue);
    expect(find.textContaining('مطفأ افتراضياً'), findsNothing);
  });
}
