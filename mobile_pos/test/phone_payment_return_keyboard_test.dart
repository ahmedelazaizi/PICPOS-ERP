// DEFECT-077 follow-up: actual dialogs and returns under IME constraints.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_pos/screens/pos_payment_dialog.dart';
import 'package:picpos_pos/screens/returns_page.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

const _longArabic = 'رفض جهاز المكتب الطلب لأن الرصيد الحالي للعميل تجاوز الحد '
    'الائتماني المسموح به. يرجى مراجعة المسؤول وتعديل المبلغ ثم إعادة المحاولة. '
    'لا يمكن حفظ هذا المستند قبل تصحيح البيانات المطلوبة وتأكيد المبالغ.';

class _ReturnOffice implements ApiTransport {
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://returns.test');
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    if (request.method == 'GET') {
      return ApiResponse(200, jsonEncode({'sales': [{
        'id': 1, 'invoiceNumber': 'PHONE-077', 'invoiceDate': '2026-11-16',
        'customerName': 'أمينة', 'customerId': 4,
        'items': [{'id': 9, 'productId': 11, 'name': 'حليب', 'quantity': 5,
          'unitPrice': 10, 'total': 50}],
      }]}));
    }
    throw ApiError.fromResponse(422, jsonEncode({'error': 'credit_limit_exceeded', 'message': _longArabic}));
  }
  M1PosApiClient get api => M1PosApiClient(transport: this,
    headers: const ApiHeaderBuilder(appVersion: 'test'),
    credentials: const ApiCredentials(deviceId: 'phone', deviceToken: 'token', sessionToken: 'session'));
}

void main() {
  setUpAll(loadTestFonts);
  for (final locale in ['ar', 'en']) {
    for (final scale in [.85, 1.0, 1.3]) {
      void surface(WidgetTester tester) {
        setSurface(tester, const Size(360, 640));
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      testWidgets('payment dialog $locale $scale keyboard validation fits', (tester) async {
        surface(tester);
        final bootstrap = M1PosBootstrap.fromJson({
          'paymentMethods': ['cash', 'mixed'],
          'safes': [{'id': 1, 'name': 'Cash', 'safeType': 'cash'}],
        });
        await tester.pumpWidget(PicPosMaterialApp(
          settings: PicPosAppSettings(locale: Locale(locale)), title: (_) => 'Test',
          home: Scaffold(body: Builder(builder: (context) => TextButton(
            onPressed: () => showPosPayment(context, bootstrap: bootstrap, total: 10, online: true),
            child: const Text('Open payment'))))));
        await tester.tap(find.text('Open payment'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<String>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text(locale == 'ar' ? 'مختلط' : 'Mixed').last);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, locale == 'ar' ? 'تأكيد الدفع' : 'Confirm payment'));
        await tester.pumpAndSettle();
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final confirm = find.widgetWithText(FilledButton, locale == 'ar' ? 'تأكيد الدفع' : 'Confirm payment');
        await tester.ensureVisible(confirm);
        expect(confirm.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
      testWidgets('return $locale $scale keyboard long Arabic rejection fits', (tester) async {
        surface(tester);
        await tester.pumpWidget(PicPosMaterialApp(
          settings: PicPosAppSettings(locale: Locale(locale)), title: (_) => 'Test',
          home: Scaffold(body: ReturnsPage(apiOverride: _ReturnOffice().api))));
        await tester.pumpAndSettle();
        await tester.tap(find.text('PHONE-077'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, '1');
        await tester.enterText(find.byType(TextField).last, 'تالف');
        final confirm = find.widgetWithText(FilledButton, locale == 'ar' ? 'تأكيد المرتجع' : 'Confirm return');
        await tester.ensureVisible(confirm);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(find.textContaining(_longArabic), findsOneWidget);
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // The list is lazy: the button may be unbuilt after the keyboard opens.
        await tester.scrollUntilVisible(confirm, 120,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        expect(confirm.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
