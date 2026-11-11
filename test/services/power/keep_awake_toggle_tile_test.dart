import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/widgets/settings/keep_awake_toggle_tile.dart';
import 'package:picpos_erp/services/power/keep_awake_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('toggle shows default ON, persists OFF and releases', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final calls = <int>[];
    final svc = KeepAwakeService(
      nativeSetter: (f) {
        calls.add(f);
        return 1;
      },
      log: (_) {},
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    svc.acquire('api-server');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: KeepAwakeToggleTile(service: svc)),
    ));
    await tester.pump();

    final tile = find.byKey(const Key('keep_awake_toggle'));
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);

    await tester.tap(tile);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();

    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('keep_awake_while_serving'), isFalse);
    expect(svc.isHeld, isFalse);
    expect(calls.last, KeepAwakeService.esContinuous);
    svc.dispose();
  });
}