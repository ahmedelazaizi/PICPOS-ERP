/// A server rejection must reach the cashier as a sentence, never as a raw
/// machine code, and it must not break the flows that read the original code
/// (manager approval, totals mismatch, trial limit, offline card payment).
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_pos/l10n/strings.dart';
import 'package:picpos_pos/l10n/user_facing_error.dart';
import 'package:picpos_pos/screens/returns_page.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_pos/screens/sale_receipt_page.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'support.dart';

const _en = Locale('en');
const _ar = Locale('ar');

/// A token that looks like a machine code (snake_case) or its prefix.
final _machineToken = RegExp(r'[a-z]+_[a-z_]+|permission_denied|lacks permission');

String _tr(Locale locale, String key) => Tr(S.table, locale)(key);

void main() {
  setUpAll(loadTestFonts);
  // Release behaviour unless a test opts into the debug detail.
  setUp(() => userFacingErrorShowsDetail = false);
  tearDown(() => userFacingErrorShowsDetail = true);

  group('userFacingError', () {
    Future<BuildContext> contextFor(WidgetTester tester, Locale locale) async {
      late BuildContext captured;
      await tester.pumpWidget(PicPosMaterialApp(
        settings: PicPosAppSettings(locale: locale),
        title: (_) => 'Test',
        home: Builder(builder: (context) {
          captured = context;
          return const SizedBox();
        }),
      ));
      return captured;
    }

    final permissionCases = <String, (String, String)>{
      'pos_payment_credit': ('البيع الآجل (يلزم اعتماد مدير)', 'Credit sale (requires manager approval)'),
      'pos_payment_card': ('الدفع بالبطاقة', 'Card payment'),
      'pos_payment_transfer': ('التحويل البنكي', 'Bank transfer'),
      'pos_payment_multiple': ('الدفع المختلط', 'Mixed payment'),
      'sales_return_create': ('إنشاء مرتجع مبيعات', 'Create sales return'),
      'pos_price_edit': ('تعديل السعر', 'Price edit'),
      'void_paid_invoice': ('إلغاء فاتورة مدفوعة', 'Void paid invoice'),
    };

    for (final entry in permissionCases.entries) {
      for (final locale in [_ar, _en]) {
        testWidgets('permission_denied:${entry.key} reads naturally in ${locale.languageCode}', (tester) async {
          final context = await contextFor(tester, locale);
          final expected = locale == _ar
              ? 'ليس لديك صلاحية: ${entry.value.$1}'
              : 'You do not have permission: ${entry.value.$2}';
          expect(userFacingError(context, 'permission_denied:${entry.key}'), expected);
          // The server's English sentence carries the same permission.
          expect(userFacingError(context, 'User #5 lacks permission: ${entry.key}'), expected);
        });
      }
    }

    for (final locale in [_ar, _en]) {
      testWidgets('codes without a permission map to their own text in ${locale.languageCode}', (tester) async {
        final context = await contextFor(tester, locale);
        expect(userFacingError(context, 'totals_mismatch'), _tr(locale, 'totalsMismatch'));
        expect(userFacingError(context, 'trial_limit_reached'), _tr(locale, 'err_trial_limit_reached'));
        expect(userFacingError(context, 'shift_not_found'), _tr(locale, 'err_shift_not_found'));
        expect(userFacingError(context, 'permission_denied'), _tr(locale, 'err_permission_denied'));
        expect(userFacingError(context, 'http_500'), _tr(locale, 'err_internal_error'));
        // Same sentence the screen used before for a code with an `err_` key.
        expect(userFacingError(context, 'conflict'), S.errorText(context, 'conflict'));
      });

      testWidgets('unknown codes are generic and never leak the code (${locale.languageCode})', (tester) async {
        final context = await contextFor(tester, locale);
        for (final code in ['completely_unknown_code', 'permission_denied:not_a_known_permission']) {
          final message = userFacingError(context, code, rawDetail: 'server says $code');
          expect(message, code.startsWith('permission') ? _tr(locale, 'err_permission_denied') : _tr(locale, 'err_rejected'));
          expect(message, isNot(matches(_machineToken)));
        }
      });
    }

    testWidgets('only a debug build appends the detail of an unmapped code', (tester) async {
      final context = await contextFor(tester, _en);
      userFacingErrorShowsDetail = true;
      expect(userFacingError(context, 'weird_code', rawDetail: 'raw detail'),
          '${_tr(_en, 'err_rejected')}\nraw detail');
      // Mapped codes stay clean even in debug.
      expect(userFacingError(context, 'permission_denied:pos_payment_card', rawDetail: 'raw'),
          'You do not have permission: Card payment');
      userFacingErrorShowsDetail = false;
      expect(userFacingError(context, 'weird_code', rawDetail: 'raw detail'), _tr(_en, 'err_rejected'));
    });

    test('permissionFromErrorCode reads both server wordings and ignores others', () {
      expect(permissionFromErrorCode('permission_denied:pos_payment_credit'), 'pos_payment_credit');
      expect(permissionFromErrorCode('User #5 lacks permission: sales_return_create'), 'sales_return_create');
      expect(permissionFromErrorCode('permission_denied'), isNull);
      expect(permissionFromErrorCode('totals_mismatch'), isNull);
    });
  });

  group('SalePage', () {
    Future<_Server> openSale(WidgetTester tester, {Locale locale = _en}) async {
      setSurface(tester, kPhone);
      final server = _Server();
      await tester.pumpWidget(PicPosMaterialApp(
        settings: PicPosAppSettings(locale: locale),
        title: (_) => 'Test',
        home: Scaffold(body: SalePage(apiOverride: server.api)),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('product-11')));
      await tester.pump();
      await tester.tap(find.text(_tr(locale, 'previewAction')));
      await tester.pumpAndSettle();
      return server;
    }

    Future<void> openPayment(WidgetTester tester, Locale locale) async {
      await tester.tap(find.text(_tr(locale, 'pay')));
      await tester.pumpAndSettle();
    }

    Future<void> chooseMethod(WidgetTester tester, Locale locale, String method) async {
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(_tr(locale, 'pay_$method')).last);
      await tester.pumpAndSettle();
    }

    Future<void> pickBank(WidgetTester tester) async {
      await tester.tap(find.byType(SearchablePicker<Map<String, Object?>>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bank One').last);
      await tester.pumpAndSettle();
    }

    Future<void> confirmPayment(WidgetTester tester, Locale locale) async {
      await tester.tap(find.text(_tr(locale, 'paymentConfirm')));
      await tester.pumpAndSettle();
    }

    /// Fills the payment dialog for [method] and confirms it.
    Future<void> pay(WidgetTester tester, Locale locale, String method) async {
      await openPayment(tester, locale);
      if (method != 'cash') await chooseMethod(tester, locale, method);
      if (method == 'credit') {
        await tester.tap(find.byType(SearchablePicker<Map<String, Object?>>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ali').last);
        await tester.pumpAndSettle();
      }
      if (method == 'card' || method == 'transfer' || method == 'mixed') {
        await pickBank(tester);
        await tester.enterText(
            find.widgetWithText(TextField, _tr(locale, 'paymentReference')).first, 'REF-1');
      }
      if (method == 'mixed') {
        await tester.enterText(
            find.widgetWithText(TextField, _tr(locale, 'paymentCashAmount')), '60');
        await tester.enterText(
            find.widgetWithText(TextField, _tr(locale, 'paymentBankAmount')), '50');
      }
      await confirmPayment(tester, locale);
    }

    String bannerText(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const Key('sale.error.text'))).data!;

    /// Every plain Text on screen, to prove no machine code is visible.
    void expectNoMachineText(WidgetTester tester) {
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        final data = text.data ?? '';
        expect(data, isNot(matches(_machineToken)), reason: 'raw code on screen: "$data"');
      }
    }

    final approvals = <String, String>{
      'credit': 'pos_payment_credit',
      'card': 'pos_payment_card',
      'transfer': 'pos_payment_transfer',
      'mixed': 'pos_payment_multiple',
    };

    for (final entry in approvals.entries) {
      for (final locale in [_en, _ar]) {
        testWidgets('${entry.key} sale: approval is offered with the ORIGINAL permission, '
            'declining leaves a human message (${locale.languageCode})', (tester) async {
          final server = await openSale(tester, locale: locale);
          server.requiredPermission = entry.value;
          await pay(tester, locale, entry.key);

          // The manager-approval dialog is offered and names the permission in words.
          final dialog = find.byType(AlertDialog);
          expect(dialog, findsOneWidget);
          expect(find.descendant(of: dialog, matching: find.text(_tr(locale, 'paymentApproval'))), findsWidgets);
          final label = permissionLabelFor(locale, entry.value);
          expect(find.descendant(of: dialog, matching: find.text(label)), findsOneWidget);
          for (final text in tester.widgetList<Text>(find.descendant(of: dialog, matching: find.byType(Text)))) {
            expect(text.data ?? '', isNot(matches(_machineToken)));
          }
          expect(server.creates, hasLength(1));
          expect(server.creates.single.headers['X-Approval-Proof'], isNull);

          await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(_tr(locale, 'cancel'))));
          await tester.pumpAndSettle();
          expect(find.byType(AlertDialog), findsNothing);
          expect(bannerText(tester), locale == _ar ? 'ليس لديك صلاحية: $label' : 'You do not have permission: $label');
          expectNoMachineText(tester);
          expect(server.creates, hasLength(1), reason: 'declining must not resubmit');
        });
      }

      testWidgets('${entry.key} sale: manager approval is granted for the original permission and retried',
          (tester) async {
        final server = await openSale(tester);
        server.requiredPermission = entry.value;
        await pay(tester, _en, entry.key);

        final inputs = find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));
        await tester.enterText(inputs.first, 'manager');
        await tester.enterText(inputs.last, 'secret');
        await tester.tap(find.widgetWithText(FilledButton, _tr(_en, 'paymentApproval')));
        await tester.pumpAndSettle();

        final grant = server.requests.singleWhere((r) => r.path == '/api/approvals/grant');
        expect((grant.body as Map)['permission'], entry.value);
        expect(server.creates, hasLength(2));
        expect(server.creates.last.headers['X-Approval-Proof'], 'signed-proof');
        expect(find.byType(SaleReceiptPage), findsOneWidget);
      });
    }

    testWidgets('totals_mismatch still shows its message and restarts the sale', (tester) async {
      final server = await openSale(tester);
      server.createFailures.add(rejection(422, 'totals_mismatch'));
      await pay(tester, _en, 'cash');
      expect(bannerText(tester), _tr(_en, 'totalsMismatch'));
      expect(find.text(_tr(_en, 'previewAction')), findsOneWidget);
      expectNoMachineText(tester);
    });

    for (final locale in [_en, _ar]) {
      testWidgets('trial_limit_reached shows the trial message (${locale.languageCode})', (tester) async {
        final server = await openSale(tester, locale: locale);
        server.createFailures.add(rejection(402, 'trial_limit_reached'));
        await pay(tester, locale, 'cash');
        expect(bannerText(tester), _tr(locale, 'err_trial_limit_reached'));
        expectNoMachineText(tester);
      });
    }

    testWidgets('an unknown server code is generic; the code shows only when debug detail is on', (tester) async {
      final server = await openSale(tester);
      server.createFailures.add(rejection(422, 'brand_new_server_code'));
      await pay(tester, _en, 'cash');
      expect(bannerText(tester), _tr(_en, 'err_rejected'));
      expectNoMachineText(tester);
      // The cart survives a rejected sale.
      expect(find.text('1.0 × 100'), findsOneWidget);

      server.createFailures.add(rejection(422, 'brand_new_server_code'));
      userFacingErrorShowsDetail = true;
      // A definite rejection discards the preview: preview again, then pay.
      await tester.tap(find.text(_tr(_en, 'previewAction')));
      await tester.pumpAndSettle();
      await pay(tester, _en, 'cash');
      expect(bannerText(tester), contains('server says brand_new_server_code'));
    });

    testWidgets('a code with an err_ key keeps its existing message', (tester) async {
      final server = await openSale(tester);
      server.createFailures.add(rejection(422, 'validation_failed'));
      await pay(tester, _en, 'cash');
      expect(bannerText(tester), _tr(_en, 'err_validation_failed'));
    });

    testWidgets('a lost connection on a card payment still asks to retry online', (tester) async {
      final server = await openSale(tester);
      server.createFailures.add(ApiError.network(StateError('offline')));
      await pay(tester, _en, 'card');
      expect(bannerText(tester), _tr(_en, 'paymentOnlineRequired'));
      expectNoMachineText(tester);
    });
  });

  group('ReturnsPage', () {
    Future<void> submitReturn(WidgetTester tester, _Server server, Locale locale) async {
      setSurface(tester, kPhone);
      await tester.pumpWidget(PicPosMaterialApp(
        settings: PicPosAppSettings(locale: locale),
        title: (_) => 'Test',
        home: Scaffold(body: ReturnsPage(apiOverride: server.api)),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('B1-T7-POS-1'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '1');
      await tester.enterText(find.byType(TextField).last, 'Damaged');
      await tester.tap(find.text(_tr(locale, 'returnsSubmit')));
      // The busy indicator spins behind the approval dialog: pump, don't settle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    void expectNoMachineText(WidgetTester tester) {
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        expect(text.data ?? '', isNot(matches(_machineToken)), reason: 'raw code on screen: "${text.data}"');
      }
    }

    for (final locale in [_en, _ar]) {
      testWidgets('return: approval offered for the original permission, declining shows a sentence '
          '(${locale.languageCode})', (tester) async {
        final server = _Server()..requiredPermission = 'sales_return_create';
        await submitReturn(tester, server, locale);

        final label = permissionLabelFor(locale, 'sales_return_create');
        expect(find.descendant(of: find.byType(AlertDialog), matching: find.text(label)), findsOneWidget);
        await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(_tr(locale, 'cancel'))));
        await tester.pumpAndSettle();

        final expected = locale == _ar ? 'ليس لديك صلاحية: $label' : 'You do not have permission: $label';
        expect(find.text(expected), findsOneWidget);
        expectNoMachineText(tester);
        expect(server.returns, hasLength(1));
      });
    }

    testWidgets('return: an unknown rejection code is generic, not the raw code', (tester) async {
      final server = _Server()..returnFailure = rejection(422, 'brand_new_server_code');
      await submitReturn(tester, server, _en);
      expect(find.text(_tr(_en, 'err_rejected')), findsOneWidget);
      expectNoMachineText(tester);
    });
  });
}

/// The label the screen must show for [permission] (independent of the code under test).
String permissionLabelFor(Locale locale, String permission) {
  const labels = {
    'pos_payment_credit': ('البيع الآجل (يلزم اعتماد مدير)', 'Credit sale (requires manager approval)'),
    'pos_payment_card': ('الدفع بالبطاقة', 'Card payment'),
    'pos_payment_transfer': ('التحويل البنكي', 'Bank transfer'),
    'pos_payment_multiple': ('الدفع المختلط', 'Mixed payment'),
    'sales_return_create': ('إنشاء مرتجع مبيعات', 'Create sales return'),
  };
  final label = labels[permission]!;
  return locale == _ar ? label.$1 : label.$2;
}

/// A desktop stand-in for the cashier routes with configurable rejections.
class _Server implements ApiTransport {
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://fake.local');

  /// When set, a create/return without a manager proof answers 403 for it.
  String? requiredPermission;

  /// Thrown by the next sale submissions, one per call, then success.
  final createFailures = <Object>[];
  Object? returnFailure;

  final requests = <ApiRequest>[];
  List<ApiRequest> get creates => [
        for (final r in requests)
          if (r.method == 'POST' && r.path == M1Routes.sales && (r.body as Map)['dryRun'] != true) r,
      ];
  List<ApiRequest> get returns => [
        for (final r in requests)
          if (r.method == 'POST' && r.path == M1Routes.returns) r,
      ];

  ApiError _denied() => ApiError.fromResponse(
      403,
      jsonEncode({
        'error': {
          'code': 'permission_denied:$requiredPermission',
          'message': 'User #5 lacks permission: $requiredPermission',
        },
      }));

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    if (request.path == '/api/approvals/grant') return const ApiResponse(200, '{"proof":"signed-proof"}');
    if (request.method == 'GET' && request.path == M1Routes.shiftCurrent) {
      return ApiResponse(
          200,
          jsonEncode({
            'shift': {
              'globalId': 'shift-live',
              'status': 'open',
              'startTime': '2026-01-01T08:00:00Z',
              'openingBalance': 0,
              'branchId': 3,
            },
          }));
    }
    if (request.method == 'GET' && request.path == '/api/m1/pos/returns/invoices') {
      return ApiResponse(
          200,
          jsonEncode({
            'sales': [
              {
                'id': 1,
                'invoiceNumber': 'B1-T7-POS-1',
                'invoiceDate': '2026-11-15',
                'customerName': 'Amina',
                'customerId': 4,
                'items': [
                  {'id': 9, 'productId': 11, 'name': 'Milk', 'quantity': 2, 'unitPrice': 10, 'total': 20},
                ],
              },
            ],
          }));
    }
    if (request.method == 'GET') {
      return ApiResponse(
          200,
          jsonEncode({
            'branch': {'id': 3, 'code': 'B3'},
            'warehouse': {'id': 4},
            'user': {'id': 5},
            'paymentMethods': ['cash', 'card', 'transfer', 'mixed', 'credit'],
            'policy': {
              'pricesIncludeTax': true,
              'terminalId': 7,
              'customers': [
                {'id': 21, 'name': 'Ali'},
              ],
            },
            'decimals': 2,
            'safes': [
              {'id': 9, 'name': 'Cash', 'safeType': 'cash'},
              {'id': 10, 'name': 'Bank One', 'safeType': 'bank'},
            ],
            'catalog': [
              {
                'id': 11,
                'code': 'SKU',
                'name': 'Tea',
                'barcode': '123',
                'salePrice': 100,
                'taxRate': 10,
                'taxExempt': false,
                'units': [],
              },
            ],
          }));
    }
    final body = request.body as Map;
    if (body['dryRun'] == true) {
      return ApiResponse(
          200,
          jsonEncode({
            'subtotal': 100,
            'tax': 10,
            'total': 110,
            'pricesIncludeTax': false,
            'items': [
              {
                'productId': 11,
                'quantity': 1,
                'unitPrice': 100,
                'total': 110,
                'taxRate': 10,
                'taxAmount': 10,
                'quantityInBase': 1,
              },
            ],
          }));
    }
    final proved = request.headers['X-Approval-Proof'] == 'signed-proof';
    if (requiredPermission != null && !proved) throw _denied();
    if (request.path == M1Routes.returns) {
      if (returnFailure != null) throw returnFailure!;
      return const ApiResponse(200, '{"success":true,"serverId":2}');
    }
    if (createFailures.isNotEmpty) throw createFailures.removeAt(0);
    return ApiResponse(
        200,
        jsonEncode({
          'invoiceNumber': 'INV-1',
          'receipt': {'invoiceNumber': 'INV-1', 'total': 110},
        }));
  }

  M1PosApiClient get api => M1PosApiClient(
        transport: this,
        headers: const ApiHeaderBuilder(appVersion: 'test'),
        credentials: const ApiCredentials(deviceId: 'd', deviceToken: 't', sessionToken: 's'),
      );
}

/// A rejection shaped like the desktop's JSON error answer.
ApiError rejection(int status, String code) =>
    ApiError.fromResponse(status, jsonEncode({'error': code, 'message': 'server says $code'}));
