// checkPhoneDuplicate: فحصُ تكرار الهاتف عند الإضافة السريعة للعميل. نُقلت هذه
// الحالاتُ من اختبار منتقي العميل القديم المحذوف كي لا يفقد الفحصُ حارسَه.
// ولا قاعدةَ بيانات: المزوّدُ يُستبدَل.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/customer_picker_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/parties_picpos/dialogs/party_phone_dedupe.dart';

Party _party(int id, String name, String phone) => Party(
      id: id,
      code: 'C-$id',
      name: name,
      phone: phone,
      address: 'المعادي',
      isCustomer: true,
      isSupplier: false,
      isDeliveryCompany: false,
      isFavorite: false,
      balance: 0,
      creditLimit: 0,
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

final _existing = _party(1, 'سارة أحمد', '01011112222');

void main() {
  Future<PhoneDedupeResult?> run(
      WidgetTester tester, List<Party> matches, String tap) async {
    PhoneDedupeResult? result;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        customersByPhoneProvider.overrideWith((ref, phone) async => matches),
      ],
      child: MaterialApp(
        home: Consumer(
          builder: (ctx, ref, _) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  result = await checkPhoneDuplicate(ctx, ref, '0101 111 2222'),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    if (tap.isNotEmpty) {
      await tester.tap(find.byKey(ValueKey(tap)));
      await tester.pumpAndSettle();
    }
    return result;
  }

  testWidgets('لا تطابق ⇒ يتابع بلا حوار', (tester) async {
    final r = await run(tester, const [], '');
    expect(r?.cancelled, isFalse);
    expect(r?.existingId, isNull);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('تطابق ⇒ الاستخدام يعيد معرّف العميل الموجود', (tester) async {
    final r = await run(tester, [_existing], 'use_existing_1');
    expect(r?.existingId, 1);
  });

  testWidgets('«إنشاء على أي حال» يتابع بلا معرّف', (tester) async {
    final r = await run(tester, [_existing], 'create_anyway');
    expect(r?.cancelled, isFalse);
    expect(r?.existingId, isNull);
  });

  testWidgets('نصُّ العنوان يسمّي العميل الموجود', (tester) async {
    await run(tester, [_existing], '');
    expect(find.textContaining('هذا الرقم مسجَّل باسم سارة أحمد'),
        findsOneWidget);
  });
}
