// Run from mobile; fake only CloudApi, the external network boundary.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_van/app.dart';
import 'package:picpos_van/data/local_store.dart';
import 'package:picpos_van/state/app_controller.dart';
import '../../mobile/integration_test/support/van_smoke.dart';
import '../../mobile/test/support/fakes.dart';
import 'dart/phone_driver.dart';

void main() {
  setUpAll(() async {
    final fonts = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fonts.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  testWidgets(
    'van pairing and PIN expose scoped stock and searchable sale cart',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = AppController(
        store: MemoryLocalStore(),
        api: FakeCloudApi(),
      );
      await controller.init();
      await tester.pumpWidget(PicposVanApp(controller: controller));
      final shotPath = Platform.environment['PHONE_AUTO_HOST_OUTPUT'];
      await vanSmoke(
        PhoneDriver(
          tester,
          output: shotPath == null ? null : Directory(shotPath),
        ),
        {'url': 'http://127.0.0.1:18080', 'code': 'ABCDEFGH'},
      );
      expect(controller.loggedIn, isTrue);
      expect(await controller.pendingDocs(), isEmpty);
      expect(find.text('مياه ٦ لتر'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      controller.dispose();
    },
  );
}
