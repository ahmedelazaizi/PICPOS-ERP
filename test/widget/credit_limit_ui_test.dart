// واجهةُ الحدّ الائتمانيّ: حالاتُ المؤشّر (بلا حد/ضمن/قريب ≥80%/متجاوز) بدلالات
// `credit_limit_guard`، وبطاقةُ السياسة في الإعدادات تحفظ عبر مستودع الإعدادات.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/app_colors.dart';
import 'package:picpos_erp/data/providers/customer_picker_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/repository_providers.dart'
    show settingsRepositoryProvider;
import 'package:picpos_erp/domain/models/credit_limit_status.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/credit_limit_policy_card.dart';
import 'package:picpos_erp/presentation/shared_widgets/credit_limit_indicator.dart';
import 'package:picpos_erp/services/credit_limit_guard.dart';

Party _party({double limit = 100, double balance = 0}) => Party(
  id: 1,
  code: 'C-1',
  name: 'X',
  isCustomer: true,
  isSupplier: false,
  isDeliveryCompany: false,
  isFavorite: false,
  balance: balance,
  creditLimit: limit,
  paymentTermsDays: 0,
  earlyPaymentDiscountPct: 0,
  earlyPaymentDiscountDays: 0,
  fixedDiscount: 0,
  priceLevel: 'default',
  isActive: true,
  createdAt: DateTime(2026, 1, 1),
  isGlobal: true,
  isSystemDefault: false,
  rowVersion: 0,
);

class _FakeSettings implements ISettingsRepository {
  final Map<String, String> store;
  _FakeSettings(this.store);
  @override
  Future<String?> getSetting(String key) async => store[key];
  @override
  Future<void> saveSetting(String key, String value) async =>
      store[key] = value;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<void> _pumpParty(
  WidgetTester tester, {
  required Party party,
  double pending = 0,
  bool figures = true,
}) => tester.pumpWidget(
  ProviderScope(
    overrides: [
      customerPickerPartyProvider.overrideWith((ref, id) async => party),
      currentUserPermissionsProvider.overrideWith(
        (ref) async => figures ? const ['customers_view'] : const <String>[],
      ),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: PartyCreditLimitIndicator(partyId: 1, pendingCredit: pending),
      ),
    ),
  ),
);

void main() {
  group('CreditLimitStatus (guard semantics)', () {
    test('limit 0 ⇒ unlimited, no available', () {
      final s = CreditLimitStatus.compute(limit: 0, balance: 9999);
      expect(s.level, CreditLimitLevel.unlimited);
      expect(s.available, isNull);
    });
    test('within', () {
      final s = CreditLimitStatus.compute(limit: 100, balance: 50);
      expect(s.level, CreditLimitLevel.within);
      expect(s.available, 50);
    });
    test('near limit from 80%', () {
      expect(CreditLimitStatus.compute(limit: 100, balance: 79.9).level,
          CreditLimitLevel.within);
      expect(CreditLimitStatus.compute(limit: 100, balance: 80).level,
          CreditLimitLevel.near);
      expect(CreditLimitStatus.compute(limit: 100, balance: 100).level,
          CreditLimitLevel.near,
          reason: 'exactly at the limit is NOT exceeded (guard: > limit)');
    });
    test('exceeded, and the credit portion counts toward exposure', () {
      final s = CreditLimitStatus.compute(
          limit: 100, balance: 60, pendingCredit: 50);
      expect(s.exposure, 110);
      expect(s.level, CreditLimitLevel.exceeded);
      expect(s.available, -10);
    });
    test('agrees with enforceCreditLimit: policy parsing defaults to block', () {
      expect(parseCreditLimitPolicy(null), CreditLimitPolicy.block);
      expect(parseCreditLimitPolicy('warn'), CreditLimitPolicy.warn);
      expect(parseCreditLimitPolicy('off'), CreditLimitPolicy.off);
    });
  });

  group('CreditLimitIndicator widget', () {
    Future<void> pump(WidgetTester t, CreditLimitStatus s) => t.pumpWidget(
      MaterialApp(home: Scaffold(body: CreditLimitIndicator(status: s))),
    );

    testWidgets('unlimited shows «بلا حد»', (t) async {
      await pump(t, CreditLimitStatus.compute(limit: 0, balance: 5));
      expect(find.byKey(const Key('credit_limit_unlimited')), findsOneWidget);
      expect(find.text('بلا حد'), findsOneWidget);
    });
    testWidgets('within is green with limit/balance/available', (t) async {
      await pump(t, CreditLimitStatus.compute(limit: 100, balance: 20));
      expect(find.byKey(const Key('credit_limit_within')), findsOneWidget);
      final text = t.widget<Text>(find.descendant(
          of: find.byKey(const Key('credit_limit_within')),
          matching: find.byType(Text)));
      expect(text.data, contains('100'));
      expect(text.data, contains('20'));
      expect(text.data, contains('80'));
      expect(text.style!.color, AppColors.success);
    });
    testWidgets('near is amber', (t) async {
      await pump(t, CreditLimitStatus.compute(limit: 100, balance: 85));
      expect(find.byKey(const Key('credit_limit_near')), findsOneWidget);
      expect(
          t.widget<Text>(find.descendant(
                  of: find.byKey(const Key('credit_limit_near')),
                  matching: find.byType(Text)))
              .style!
              .color,
          AppColors.warning);
    });
    testWidgets('exceeded is red', (t) async {
      await pump(t, CreditLimitStatus.compute(limit: 100, balance: 130));
      expect(find.byKey(const Key('credit_limit_exceeded')), findsOneWidget);
      expect(
          t.widget<Text>(find.descendant(
                  of: find.byKey(const Key('credit_limit_exceeded')),
                  matching: find.byType(Text)))
              .style!
              .color,
          AppColors.error);
    });
  });

  group('PartyCreditLimitIndicator', () {
    testWidgets('reads the party limit/balance and adds the pending credit',
        (t) async {
      await _pumpParty(t, party: _party(limit: 100, balance: 50), pending: 60);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('credit_limit_exceeded')), findsOneWidget);
    });
    testWidgets('limit 0 ⇒ «بلا حد»', (t) async {
      await _pumpParty(t, party: _party(limit: 0, balance: 500));
      await t.pumpAndSettle();
      expect(find.text('بلا حد'), findsOneWidget);
    });
    testWidgets('hidden without the figures permission (RPT-006)', (t) async {
      await _pumpParty(t,
          party: _party(limit: 100, balance: 500), figures: false);
      await t.pumpAndSettle();
      expect(find.byType(CreditLimitIndicator), findsNothing);
    });
  });

  group('CreditLimitPolicyCard — settings persistence', () {
    Future<void> pump(WidgetTester t, Map<String, String> store) =>
        t.pumpWidget(ProviderScope(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(_FakeSettings(store)),
          ],
          child: const MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: CreditLimitPolicyCard())),
          ),
        ));

    testWidgets('defaults to block; shows the override-permission note',
        (t) async {
      await pump(t, {});
      await t.pumpAndSettle();
      expect(find.byKey(const Key('credit_policy_override_note')),
          findsOneWidget);
      final seg = t.widget<SegmentedButton<CreditLimitPolicy>>(
          find.byKey(const Key('credit_policy_customers')));
      expect(seg.selected, {CreditLimitPolicy.block});
    });

    testWidgets('customer and supplier policies save to their own keys',
        (t) async {
      final store = <String, String>{};
      await pump(t, store);
      await t.pumpAndSettle();
      await t.tap(find.descendant(
          of: find.byKey(const Key('credit_policy_customers')),
          matching: find.text('تحذير')));
      await t.pumpAndSettle();
      expect(store['credit_limit_policy'], 'warn');
      expect(store.containsKey('supplier_credit_limit_policy'), isFalse);
      await t.tap(find.descendant(
          of: find.byKey(const Key('credit_policy_suppliers')),
          matching: find.text('إيقاف')));
      await t.pumpAndSettle();
      expect(store['supplier_credit_limit_policy'], 'off');
      expect(parseCreditLimitPolicy(store['credit_limit_policy']),
          CreditLimitPolicy.warn);
    });

    testWidgets('persisted values are shown again after a rebuild', (t) async {
      final store = {
        'credit_limit_policy': 'off',
        'supplier_credit_limit_policy': 'warn',
      };
      await pump(t, store);
      await t.pumpAndSettle();
      expect(
          t.widget<SegmentedButton<CreditLimitPolicy>>(
                  find.byKey(const Key('credit_policy_customers')))
              .selected,
          {CreditLimitPolicy.off});
      expect(
          t.widget<SegmentedButton<CreditLimitPolicy>>(
                  find.byKey(const Key('credit_policy_suppliers')))
              .selected,
          {CreditLimitPolicy.warn});
    });
  });
}
