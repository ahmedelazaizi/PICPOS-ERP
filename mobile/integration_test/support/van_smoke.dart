import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../../tool/phone_e2e/dart/phone_driver.dart';

/// Cloud demo has water/bread, not the cashier's extended Arabic seed.
Future<void> vanSmoke(PhoneDriver d, Map<String, dynamic> config) async {
  await d.text(d.key('pair.url'), config['url'] as String);
  await d.text(d.key('pairingCode'), config['code'] as String);
  await d.tap(find.widgetWithText(FilledButton, 'ربط'));
  await d.text(d.key('pin'), '1234');
  await d.tap(find.widgetWithText(FilledButton, 'دخول'));
  await d.wait(find.text('خط اليوم'));
  await d.shot('van_route');
  await d.tap(find.text('مخزون السيارة').last);
  await d.wait(find.text('مياه ٦ لتر'));
  expect(find.text('خبز'), findsOneWidget);
  await d.shot('van_stock');
  await d.tap(find.text('خط اليوم').last);
  // Both PG cloud demo and host fixture contain this route customer.
  await d.tap(find.text('بقالة الأمل'));
  await d.tap(find.text('فاتورة بيع'));
  await d.text(d.field('امسح الباركود أو ابحث عن صنف'), 'مياه');
  final suggestion = find.descendant(
    of: d.key('search.suggestions'),
    matching: find.text('مياه ٦ لتر'),
  );
  await d.tap(suggestion);
  await d.until(
    () =>
        d.key('saveSale').evaluate().isNotEmpty &&
        d.tester.widget<FilledButton>(d.key('saveSale')).onPressed != null,
    'Water is added to the sale cart',
  );
  expect(d.key('search.suggestions'), findsNothing);
  expect(d.key('search.noResults'), findsNothing);
  await d.shot('van_sale_cart');
  // Smoke stops before posting a document; real printing/GPS stay manual.
}
