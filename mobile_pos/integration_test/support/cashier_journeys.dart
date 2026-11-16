import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/screens/sale_cart_line.dart';
import 'package:picpos_pos/screens/sale_receipt_page.dart';
import '../../../tool/phone_e2e/dart/phone_driver.dart';

const paymentLabels = {
  'cash': 'نقداً',
  'card': 'بطاقة',
  'click': 'Click',
  'transfer': 'تحويل بنكي',
  'mixed': 'مختلط',
};
const cashierJourneys = [
  'cash',
  'card',
  'click',
  'transfer',
  'mixed',
  'return',
  'arabic',
];

class CashierJourneys {
  CashierJourneys(this.d);
  final PhoneDriver d;
  String? lastCashReceipt;
  final _receipts = <String>{};

  Future<void> pairAndLogin(Map<String, dynamic> config) async {
    await d.text(d.key('onboarding.address'), config['url'] as String);
    await d.text(d.key('onboarding.code'), config['code'] as String);
    await d.text(
      d.key('onboarding.fingerprint'),
      config['fingerprint'] as String,
    );
    await d.tap(d.key('onboarding.pair'));
    await d.text(d.key('login.user'), 'cashier');
    await d.text(d.key('login.password'), 'PhoneCash#2026');
    await d.tap(d.key('login.submit'));
    await d.wait(find.text('البيع'));
  }

  Future<void> openShift() async {
    await d.tap(find.text('الوردية').first);
    await d.text(d.field('النقد الافتتاحي'), '0');
    await d.tap(find.text('فتح الوردية'));
    await d.wait(find.text('إغلاق الوردية'));
    await d.tap(find.text('البيع').first);
  }

  Finder get search => d.field('امسح الباركود أو ابحث عن صنف');

  Future<void> addMilk() async {
    await d.text(search, 'Phone QA Milk');
    final suggestion = find.descendant(
      of: d.key('search.suggestions'),
      matching: find.text('Phone QA Milk'),
    );
    await d.tap(suggestion);
    await d.wait(find.byType(SaleCartLine));
    expect(
      d.tester.widget<SaleCartLine>(find.byType(SaleCartLine)).name,
      'Phone QA Milk',
    );
    await d.tap(find.text('معاينة السعر'));
    await d.wait(find.text('الدفع'));
  }

  Future<void> _chooseSafe(String label, String name) async {
    await d.tap(find.text(label));
    await d.tap(find.text(name).last);
    // The picker route animates away before another field can be used.
    await d.until(
      () => find.text('ابحث بالاسم أو الكود').evaluate().isEmpty,
      'Safe picker dismissed',
    );
  }

  Future<void> _requireReference() async {
    await d.tap(find.text('تأكيد الدفع'));
    await d.wait(find.text('رقم مرجع العملية إلزامي لـ Click والتحويل.'));
    expect(find.byType(SaleReceiptPage), findsNothing);
  }

  Future<void> pay(String method) async {
    await addMilk();
    await d.tap(find.text('الدفع'));
    await d.tap(find.byType(DropdownButtonFormField<String>).first);
    await d.tap(find.text(paymentLabels[method]!).last);
    if (method == 'card' || method == 'transfer') {
      await _chooseSafe('الحساب البنكي المستقبِل', 'Phone QA BANK');
      if (method == 'transfer') await _requireReference();
      await d.text(d.field('رقم مرجع العملية'), 'AUTO-$method');
    }
    if (method == 'click' || method == 'mixed') {
      if (method == 'mixed') {
        await d.text(d.field('الجزء النقدي'), '4');
        // Mixed defaults to transfer; zero bank portion leaves cash + Click.
        await d.text(d.field('جزء البطاقة / التحويل'), '0');
        await d.text(d.field('جزء Click'), '6');
      }
      await _chooseSafe('حساب Click المستقبِل', 'Phone QA CLICK');
      await _requireReference();
      await d.text(d.field('رقم مرجع العملية').last, 'AUTO-$method');
    }
    await d.shot('payment_$method');
    await d.tap(find.text('تأكيد الدفع'));
    await d.wait(find.byType(SaleReceiptPage));
    final data = d.tester
        .widget<SaleReceiptPage>(find.byType(SaleReceiptPage))
        .data;
    expect(
      data.pendingOnPhone,
      isFalse,
      reason: 'Must be accepted by the PG host, not queued',
    );
    expect(
      data.invoiceNumber,
      matches(RegExp(r'^B1-T[1-9][0-9]*-POS-[1-9][0-9]*$')),
    );
    expect(
      _receipts.add(data.invoiceNumber),
      isTrue,
      reason: 'Receipt numbers must not be reused',
    );
    expect(find.text(data.invoiceNumber), findsOneWidget);
    expect(data.lines, hasLength(1));
    expect(data.lines.single.name, 'Phone QA Milk');
    expect(double.parse(data.total), 10);
    expect(
      data.paymentMethod,
      contains(method == 'mixed' ? 'نقداً' : paymentLabels[method]!),
    );
    if (method == 'cash') lastCashReceipt = data.invoiceNumber;
    await d.shot('receipt_$method');
    await d.tap(d.key('receipt.newSale'));
    await d.until(
      () => find.byType(SaleReceiptPage).evaluate().isEmpty,
      'Receipt closed',
    );
  }

  Future<void> returnCash() async {
    if (lastCashReceipt == null) {
      throw StateError('return requires cash in this run');
    }
    // Basic cashier cannot return; change identity through the real login UI.
    await d.tap(find.text('الإعدادات').first);
    await d.tap(d.key('settings.openPairing'));
    await d.text(d.key('login.user'), 'manager');
    await d.text(d.key('login.password'), 'PhoneMgr#2026');
    await d.tap(d.key('login.submit'));
    await d.tap(find.text('المرتجعات').first);
    await d.text(d.field('رقم الفاتورة / التاريخ / العميل'), lastCashReceipt!);
    await d.tap(find.text(lastCashReceipt!));
    final quantity = find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          (w.decoration?.labelText ?? '').contains('كمية المرتجع'),
    );
    await d.text(quantity, '1');
    await d.text(d.field('سبب المرتجع'), 'PHONE_AUTO return');
    await d.shot('return_form');
    await d.tap(find.text('تأكيد المرتجع'));
    await d.wait(find.text('تم تسجيل المرتجع على الخادم'));
    await d.tap(find.text('البيع').first);
  }

  Future<void> arabicSearch() async {
    // Real seeded products; variants exercise normalization, not a mock normalizer.
    const variants = <String, List<String>>{
      'ارز': ['أرز مصري', 'ارز مصرى'],
      'اسعاف': ['إسعاف أولي'],
      'معكرونة': ['مَعكرونة'],
      'قهوه عربيه': ['قهوة عربية', 'قهوه عربيه'],
      'حلوى': ['حلوى', 'حلوي'],
      'عبوة 123': ['عبوة ١٢٣'],
    };
    var index = 0;
    for (final entry in variants.entries) {
      await d.text(search, entry.key);
      await d.until(
        () => entry.value.every(
          (name) => find
              .descendant(
                of: d.key('search.suggestions'),
                matching: find.text(name),
              )
              .evaluate()
              .isNotEmpty,
        ),
        'Arabic search ${entry.key} => ${entry.value}',
      );
      // Reject stale/unfiltered results as well as checking positive matches.
      expect(
        find.descendant(
          of: d.key('search.suggestions'),
          matching: find.text('Phone QA Milk'),
        ),
        findsNothing,
      );
      await d.shot('arabic_${++index}');
    }
    await d.text(search, '');
  }
}
