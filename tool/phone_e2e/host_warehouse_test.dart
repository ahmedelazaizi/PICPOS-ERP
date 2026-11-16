// Run from mobile_warehouse; the only fake is the office HTTP boundary.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_warehouse/app.dart';
import 'package:picpos_warehouse/store/wh_local_store.dart';
import '../../mobile_warehouse/integration_test/support/warehouse_smoke.dart';
import '../../mobile_warehouse/test/fakes.dart';
import '../../mobile_warehouse/test/support.dart' show loadTestFonts;
import 'dart/phone_driver.dart';

class QaWarehouse extends FakeDesktop {
  QaWarehouse() {
    warehouses = const [
      {'id': 1, 'name': 'Phone QA Warehouse'},
      {'id': 2, 'name': 'Phone QA Destination'},
      {'id': 3, 'name': 'Phone QA Van'},
    ];
  }
  @override
  ApiResponse handle(ApiRequest request) {
    if (request.path == '/api/m1/wh/items') {
      if (request.query['barcode'] != '6221234567890') {
        return const ApiResponse(200, '{"items":[],"warehouses":[]}');
      }
      return const ApiResponse(
        200,
        '{"items":[{"id":1,"code":"PHONE-000",'
        '"barcode":"6221234567890","name":"Phone QA Milk","stock":'
        '[{"warehouseId":1,"warehouse":"Phone QA Warehouse","quantity":"100","reserved":"0"}]}],"warehouses":[]}',
      );
    }
    return super.handle(request);
  }
}

void main() {
  setUpAll(loadTestFonts);
  testWidgets(
    'warehouse login creates PIN and shows scoped stock through real UI',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final desktop = QaWarehouse();
      final session = desktop.session(MemorySecretStore());
      await session.restore();
      await tester.pumpWidget(
        PicPosWarehouseApp(
          settings: PicPosAppSettings(locale: const Locale('ar')),
          session: session,
          store: WhLocalStore.memory(),
        ),
      );
      final shotPath = Platform.environment['PHONE_AUTO_HOST_OUTPUT'];
      await warehouseSmoke(
        PhoneDriver(
          tester,
          output: shotPath == null ? null : Directory(shotPath),
        ),
        {
          'url': 'https://127.0.0.1:18443',
          'code': 'QA-CODE',
          'fingerprint': kFingerprint,
        },
      );
      expect(session.localPinConfigured, isTrue);
      expect(find.text('100'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      session.dispose();
    },
  );
}
