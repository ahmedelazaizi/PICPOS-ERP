// LITE-2b ف-6: تذكرةُ المطبخ من البيع السريع لمطعم/كافيه.
//
//  • مطعم/كافيه ⇒ تُطبع (افتراضاً) **مرّةً واحدة** لكلّ بيعة؛ `0`/`false` يُطفئها.
//  • أيُّ وضعٍ آخر (تجزئة · سوبرماركت · غائب · تالف) ⇒ لا تُطبع **مهما كان المفتاح**.
//  • وهي بالخدمة القائمة `KitchenService.printKitchenOrders` لا بخدمةٍ جديدة.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/quick_sale_kitchen_print_policy.dart';

String _src(String rel) => File(rel).readAsStringSync();

void main() {
  group('القاعدة', () {
    test('مطعم وكافيه: مشغَّلة افتراضياً (المفتاحُ غائب)', () {
      for (final m in const ['restaurant', 'cafe']) {
        expect(
          quickSaleKitchenPrintEnabled(industryModeName: m, settingValue: null),
          isTrue,
          reason: m,
        );
      }
    });

    test('مطعم: `0` و`false` وحدَهما يُطفئان', () {
      for (final v in const ['0', 'false', ' FALSE ']) {
        expect(
          quickSaleKitchenPrintEnabled(
              industryModeName: 'restaurant', settingValue: v),
          isFalse,
          reason: v,
        );
      }
      for (final v in const ['1', 'true', '', 'xyz']) {
        expect(
          quickSaleKitchenPrintEnabled(
              industryModeName: 'restaurant', settingValue: v),
          isTrue,
          reason: v,
        );
      }
    });

    test('التجزئة/السوبرماركت/الغائب/التالف: مطفأةٌ حتى لو المفتاحُ `1`', () {
      for (final m in const ['retail', 'supermarket', '', 'garbage', null]) {
        for (final v in const [null, '1', 'true', '0']) {
          expect(
            quickSaleKitchenPrintEnabled(industryModeName: m, settingValue: v),
            isFalse,
            reason: '$m/$v',
          );
        }
      }
    });
  });

  group('الطباعةُ مرّةً واحدة', () {
    test('مطعم: خدمةُ المطبخ تُنادى مرّةً واحدةً بمعرّف الفاتورة', () async {
      final calls = <int>[];
      final n = await printQuickSaleKitchenTicket(
        invoiceId: 42,
        industryModeName: 'restaurant',
        settingValue: null,
        print: (id) async {
          calls.add(id);
          return 1;
        },
      );
      expect(calls, [42]);
      expect(n, 1);
    });

    test('تجزئة: لا نداءَ إطلاقاً', () async {
      var calls = 0;
      final n = await printQuickSaleKitchenTicket(
        invoiceId: 42,
        industryModeName: 'supermarket',
        settingValue: '1',
        print: (_) async => ++calls,
      );
      expect(calls, 0);
      expect(n, 0);
    });

    test('بلا فاتورةٍ أو مطفأةٌ بالإعداد: لا نداء', () async {
      var calls = 0;
      await printQuickSaleKitchenTicket(
          invoiceId: null,
          industryModeName: 'cafe',
          settingValue: null,
          print: (_) async => ++calls);
      await printQuickSaleKitchenTicket(
          invoiceId: 1,
          industryModeName: 'cafe',
          settingValue: '0',
          print: (_) async => ++calls);
      expect(calls, 0);
    });

    test('إخفاقُ الطابعة لا يُسقط البيعة', () async {
      final n = await printQuickSaleKitchenTicket(
        invoiceId: 1,
        industryModeName: 'restaurant',
        settingValue: null,
        print: (_) async => throw StateError('printer down'),
      );
      expect(n, 0);
    });
  });

  group('التوصيلُ في الشاشة (بنيويّ)', () {
    final checkout =
        _src('lib/presentation/pos_picpos/screens/picpos_pos_checkout.dart');
    final support = _src(
        'lib/presentation/pos_picpos/screens/picpos_pos_checkout_support.dart');

    test('نداءٌ واحدٌ في مسار الحفظ، خارجَ حلقة نسخ الإيصال', () {
      final calls =
          RegExp(r'await _printQuickSaleKitchenTicket\(\)').allMatches(checkout);
      expect(calls.length, 1, reason: 'مرّةً واحدةً لا اثنتين');

      final at = checkout.indexOf('await _printQuickSaleKitchenTicket()');
      final loopAt = checkout.indexOf('for (var i = 0; i < copies; i++)');
      expect(loopAt, greaterThan(at),
          reason: 'قبل حلقة النسخ — خارجَها، فلا يتكرّر بتكرار الإيصال');
      // وبعد نجاح الحفظ وقبل أيّ طباعةِ إيصال.
      expect(at, greaterThan(checkout.indexOf('if (!success)')));
    });

    test('بالخدمة القائمة نفسِها لا بخدمةٍ جديدة', () {
      expect(support, contains('ref.read(kitchenServiceProvider).printKitchenOrders'));
      for (final f in [checkout, support]) {
        expect(f, isNot(contains('printWorkOrderReceipt')));
        expect(f, isNot(contains('KitchenService(')));
      }
    });

    test('لا يُنادى من مسارات المرتجع/الاستبدال', () {
      for (final rel in const [
        'picpos_pos_return.dart',
        'picpos_pos_exchange.dart',
        'picpos_pos_no_invoice_return.dart',
      ]) {
        expect(
            _src('lib/presentation/pos_picpos/screens/$rel'),
            isNot(contains('_printQuickSaleKitchenTicket')),
            reason: rel);
      }
    });
  });
}
