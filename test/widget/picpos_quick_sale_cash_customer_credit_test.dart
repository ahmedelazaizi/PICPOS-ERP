// البيع السريع (PicPos): «البيع النقدي يُسدَّد كاملاً» — العميلُ النقديّ لا آجل.
//
// القاعدةُ نفسُها في فاتورة A4 (`picpos_invoice_cash_rules.dart`) وفي الخادم
// (`SaleCreditPartyGuard`). هنا مقيسٌ ما **يراه الكاشير**: الطرقُ التي يحسمها
// `resolveAllowedPaymentMethods` تُمرَّر إلى حوار الدفع، فيختفي «آجل» مع
// العميل النقديّ ويبقى مع العميل المسجَّل. منعٌ في الواجهة فقط.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_dialogs.dart';
import 'package:picpos_erp/presentation/pos_picpos/widgets/picpos_payment_methods.dart';

void main() {
  const every = <String>[
    PermissionCodes.posPaymentCash,
    PermissionCodes.posPaymentCard,
    PermissionCodes.posPaymentTransfer,
    PermissionCodes.posPaymentCredit,
    PermissionCodes.posPaymentMultiple,
  ];

  group('resolveAllowedPaymentMethods — isCashCustomer', () {
    test('العميلُ النقديّ يُسقط «آجل» ويُبقي الباقي', () {
      expect(
        resolveAllowedPaymentMethods(
          permissions: every,
          enabledBySetting: null,
          isCashCustomer: true,
        ),
        equals({'cash', 'card', 'click', 'multiple'}),
      );
    });

    test('العميلُ المسجَّل (الافتراضُ) يُبقي «آجل»', () {
      expect(
        resolveAllowedPaymentMethods(
          permissions: every,
          enabledBySetting: null,
        ),
        contains('credit'),
      );
    });

    test('يُسقط «آجل» حتى مع مدير النظام وإعدادٍ يؤشّر عليه', () {
      expect(
        resolveAllowedPaymentMethods(
          permissions: const ['system_admin'],
          enabledBySetting: {'cash', 'credit'},
          isCashCustomer: true,
        ),
        equals({'cash'}),
      );
    });

    test('لا يغيّر قيدَ عميل المنصّة (آجلٌ حصراً)', () {
      expect(
        resolveAllowedPaymentMethods(
          permissions: every,
          enabledBySetting: null,
          isPlatformCustomer: true,
          isCashCustomer: true,
        ),
        equals({'credit'}),
      );
    });
  });

  group('حوار الدفع بحسب العميل', () {
    Future<void> open(WidgetTester tester, Set<String> allowed) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => PosDialogs.showPaymentDialog(
                    context,
                    totalAmount: 100,
                    allowedMethods: allowed,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('عميلٌ نقديّ: لا شريحةَ «آجل»', (tester) async {
      await open(
        tester,
        resolveAllowedPaymentMethods(
          permissions: every,
          enabledBySetting: null,
          isCashCustomer: true,
        ),
      );
      expect(find.text('نقدي'), findsOneWidget);
      expect(find.text('آجل'), findsNothing);
    });

    testWidgets('عميلٌ مسجَّل: شريحةُ «آجل» متاحة', (tester) async {
      await open(
        tester,
        resolveAllowedPaymentMethods(
          permissions: every,
          enabledBySetting: null,
        ),
      );
      expect(find.text('نقدي'), findsOneWidget);
      expect(find.text('آجل'), findsOneWidget);
    });
  });
}
