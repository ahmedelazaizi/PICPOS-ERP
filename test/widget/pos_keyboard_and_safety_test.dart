/// Day-22 Widget Tests — Invoice Safety Guards
///
/// CreditLimitWarningBanner — safety banner that appears when a customer's
/// credit limit is at risk during checkout.
///
/// ع-3/B2: حُذفت مجموعة `PosShortcutBar` (5 اختبارات عرض ألوان/تسميات) مع ملف
/// الودجت الميت `pos/widgets/pos_shortcut_bar.dart` (شريط اختصارات شاشة البيع
/// القديمة). اختصارات PicPos تقيسها `pos_buttons_visibility_widget_test.dart`
/// (مجموعة «الاختصار المرتبط بزرٍّ مخفيٍّ معطَّل») وهي سلوك لا ألوان.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/widgets/invoice_safety_guards.dart';
import 'package:picpos_erp/domain/entities/party_entity.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Helpers
// ─────────────────────────────────────────────────────────────────────────────

PartyEntity _customer({
  double balance = 0,
  double creditLimit = 0,
}) =>
    PartyEntity(
      id: 1,
      name: 'عميل تجريبي',
      isCustomer: true,
      balance: balance,
      creditLimit: creditLimit,
    );

// ─────────────────────────────────────────────────────────────────────────────
// CreditLimitWarningBanner — credit-limit safety indicator
// ─────────────────────────────────────────────────────────────────────────────

void main() {
  group('CreditLimitWarningBanner — credit-limit safety display', () {
    testWidgets('hidden when customer is null', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CreditLimitWarningBanner(customer: null),
          ),
        ),
      );
      // Widget collapses to SizedBox.shrink() — no visible text
      expect(find.text('⛔ الحد الائتماني متجاوز!'), findsNothing);
      expect(find.text('⚠️ هذه الفاتورة ستتجاوز الحد الائتماني'), findsNothing);
    });

    testWidgets('hidden when customer has no credit limit (creditLimit = 0)',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CreditLimitWarningBanner(
              customer: _customer(balance: 5000, creditLimit: 0),
            ),
          ),
        ),
      );
      expect(find.text('⛔ الحد الائتماني متجاوز!'), findsNothing);
    });

    testWidgets('hidden when balance + invoice total is within the credit limit',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CreditLimitWarningBanner(
              // balance=200, total=100, limit=500 → afterSale=300 < 500
              customer: _customer(balance: 200, creditLimit: 500),
              invoiceTotal: 100,
            ),
          ),
        ),
      );
      expect(find.text('⚠️ هذه الفاتورة ستتجاوز الحد الائتماني'), findsNothing);
      expect(find.text('⛔ الحد الائتماني متجاوز!'), findsNothing);
    });

    testWidgets(
        'shows "will exceed" warning when invoice pushes customer over limit',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CreditLimitWarningBanner(
              // balance=400, total=200, limit=500 → afterSale=600 > 500
              customer: _customer(balance: 400, creditLimit: 500),
              invoiceTotal: 200,
            ),
          ),
        ),
      );
      expect(
        find.text('⚠️ هذه الفاتورة ستتجاوز الحد الائتماني'),
        findsOneWidget,
      );
      expect(find.text('⛔ الحد الائتماني متجاوز!'), findsNothing);
    });

    testWidgets(
        'shows "already exceeded" error when customer balance is over limit',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CreditLimitWarningBanner(
              // balance=600 > limit=500 → creditExceeded = true
              customer: _customer(balance: 600, creditLimit: 500),
            ),
          ),
        ),
      );
      expect(find.text('⛔ الحد الائتماني متجاوز!'), findsOneWidget);
    });
  });
}
