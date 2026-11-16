// Run from mobile_pos: flutter test ../tool/phone_e2e/host_cashier_test.dart --no-pub
// Only the external LAN HTTP boundary is replaced. The same UI driver runs on Android.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/app.dart';
import 'package:picpos_pos/session/pos_session.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../../mobile_pos/integration_test/support/cashier_journeys.dart';
import '../../mobile_pos/test/fake_desktop.dart';
import '../../mobile_pos/test/support.dart' show loadTestFonts;
import 'dart/phone_driver.dart';

class QaDesktop extends FakeDesktop {
  QaDesktop() {
    hasOpenShift = false;
    const names = [
      'Phone QA Milk',
      'أرز مصري',
      'ارز مصرى',
      'إسعاف أولي',
      'مَعكرونة',
      'قهوة عربية',
      'قهوه عربيه',
      'حلوى',
      'حلوي',
      'عبوة ١٢٣',
    ];
    catalog = [
      for (var i = 0; i < names.length; i++)
        {
          ...FakeDesktop.product(i + 1, names[i], '622$i', 10),
          'code': 'PHONE-$i',
        },
    ];
  }
  final sales = <Map<String, Object?>>[];
  final refunds = <Map<String, Object?>>[];
  ApiResponse json(Object value, [int code = 200]) =>
      ApiResponse(code, jsonEncode(value));

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    if (request.path == '/api/pair') {
      return json({
        'token': 'QA',
        'deviceId': 'phone-qa',
        'branchId': 1,
        'terminalCode': 'T1',
      });
    }
    if (request.path == M1Routes.shiftOpen) {
      hasOpenShift = true;
      return json({
        'shiftGlobalId': 'shift-qa',
        'status': 'open',
        'openingBalance': 0,
        'shiftNumber': 1,
      }, 201);
    }
    if (request.path == M1Routes.posBootstrap) {
      return json({
        'branch': {'id': 1, 'code': 'B1', 'name': 'Phone QA Branch'},
        'warehouse': {'id': 1},
        'user': {'id': 5, 'name': 'QA Cashier'},
        'paymentMethods': paymentLabels.keys.toList(),
        'policy': {'pricesIncludeTax': false, 'decimals': 2, 'terminalId': 1},
        'safes': [
          {'id': 1, 'name': 'Phone QA CASH', 'safeType': 'cash'},
          {'id': 2, 'name': 'Phone QA BANK', 'safeType': 'bank'},
          {'id': 3, 'name': 'Phone QA CLICK', 'safeType': 'click'},
        ],
        'catalog': catalog,
      });
    }
    if (request.path == '/api/m1/pos/returns/invoices') {
      return json({
        'sales': [
          for (var i = 0; i < sales.length; i++)
            {
              'id': i + 1,
              'invoiceNumber': 'B1-T1-POS-${i + 1}',
              'invoiceDate': '2026-11-16',
              'items': [
                {
                  'id': i + 1,
                  'productId': 1,
                  'name': 'Phone QA Milk',
                  'quantity': 1,
                  'unitPrice': 10,
                  'total': 10,
                },
              ],
            },
        ],
      });
    }
    if (request.path == M1Routes.returns) {
      refunds.add((request.body as Map).cast<String, Object?>());
      return json({'success': true, 'serverId': 100}, 201);
    }
    if (request.method == 'POST' &&
        request.path == M1Routes.sales &&
        (request.body as Map)['dryRun'] != true) {
      final body = (request.body as Map).cast<String, Object?>();
      sales.add(body);
      return json({
        'invoiceNumber': body['invoiceNumber'],
        'receipt': {
          ...body,
          'invoiceNumber': body['invoiceNumber'],
          'paid': body['total'],
        },
      }, 201);
    }
    return super.send(request);
  }
}

void main() {
  setUpAll(loadTestFonts);
  testWidgets(
    'seeded cashier round submits all payments and a return through real UI',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final desktop = QaDesktop();
      final local = PosHoldsStore.memory();
      final session = PosSession(
        MemorySecretStore(),
        holdsStoreFactory: (_) async => local,
        clientFactory: (uri, fp, credentials) => DeviceLanClient(
          kind: 'pos',
          transport: desktop,
          headers: const ApiHeaderBuilder(appVersion: 'qa'),
          credentials: credentials,
        ),
      );
      await tester.pumpWidget(
        PicPosPosApp(
          settings: PicPosAppSettings(locale: const Locale('ar')),
          session: session,
        ),
      );
      final shotPath = Platform.environment['PHONE_AUTO_HOST_OUTPUT'];
      final flow = CashierJourneys(
        PhoneDriver(
          tester,
          output: shotPath == null ? null : Directory(shotPath),
        ),
      );
      await flow.pairAndLogin({
        'url': 'https://127.0.0.1:18443',
        'code': 'QA-CODE',
        'fingerprint': List.filled(64, 'a').join(),
      });
      await flow.openShift();
      for (final method in paymentLabels.keys) {
        await flow.pay(method);
      }
      await flow.arabicSearch();
      await flow.returnCash();
      // Assert observable requests at the HTTP boundary, not private call counts.
      expect(
        desktop.sales.map((s) => s['paymentMethod']),
        paymentLabels.keys.toList(),
      );
      for (final sale in desktop.sales) {
        expect(sale['total'], 10);
        expect((sale['items'] as List).single, containsPair('quantity', 1.0));
      }
      for (final method in ['click', 'transfer']) {
        final sale = desktop.sales.singleWhere(
          (s) => s['paymentMethod'] == method,
        );
        final parts = (sale['paymentParts'] as List).cast<Map>();
        expect(parts.single['reference'], 'AUTO-$method');
      }
      final mixed = desktop.sales.singleWhere(
        (s) => s['paymentMethod'] == 'mixed',
      );
      expect((mixed['paymentParts'] as List).map((p) => (p as Map)['amount']), [
        4.0,
        6.0,
      ]);
      expect(
        desktop.refunds.single,
        containsPair('reason', 'PHONE_AUTO return'),
      );
      expect(desktop.refunds.single, containsPair('originalInvoiceId', 1));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      session.dispose();
    },
  );
}
