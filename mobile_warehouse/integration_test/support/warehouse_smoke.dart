import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../../tool/phone_e2e/dart/phone_driver.dart';

Future<void> warehouseSmoke(PhoneDriver d, Map<String, dynamic> config) async {
  await d.text(d.key('onboarding.address'), config['url'] as String);
  await d.text(d.key('onboarding.code'), config['code'] as String);
  await d.text(
    d.key('onboarding.fingerprint'),
    config['fingerprint'] as String,
  );
  await d.tap(d.key('onboarding.pair'));
  await d.text(d.key('login.user'), 'warehouse');
  await d.text(d.key('login.password'), 'PhoneWh#2026xx');
  await d.tap(d.key('login.submit'));
  await d.text(d.key('wh.appPinSetup'), '314159');
  await d.text(d.key('wh.appPinConfirm'), '314159');
  await d.tap(d.key('wh.appPinSave'));
  await d.wait(find.text('Phone QA Warehouse'));
  expect(find.text('Phone QA Destination'), findsOneWidget);
  expect(find.text('Phone QA Van'), findsOneWidget);
  await d.shot('warehouse_home');
  await d.tap(find.text('بحث صنف').first);
  await d.text(d.key('lookup.field'), '6221234567890');
  await d.tester.showKeyboard(d.key('lookup.field'));
  await d.tester.testTextInput.receiveAction(TextInputAction.search);
  FocusManager.instance.primaryFocus?.unfocus();
  await d.wait(find.text('Phone QA Milk'));
  expect(d.key('lookup.error'), findsNothing);
  await d.shot('warehouse_lookup');
}
