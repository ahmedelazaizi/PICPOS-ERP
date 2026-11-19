import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/printing/cash_tender_tag.dart';
import 'package:picpos_erp/domain/printing/print_values.dart';

void main() {
  test('الصيغةُ مطابقةٌ لوسم مسار الهاتف حرفاً', () {
    final tag = CashTenderTag.forDue(tendered: 250, due: 200)!;
    expect(tag.encode(), '[[picpos_cash_tender:v1:250.000:50.000]]');
  });

  test('المستلَمُ أقلُّ من المستحَقّ ⇒ لا وسم', () {
    expect(CashTenderTag.forDue(tendered: 199.9, due: 200), isNull);
    expect(CashTenderTag.forDue(tendered: -1, due: 0), isNull);
    expect(CashTenderTag.forDue(tendered: double.nan, due: 1), isNull);
  });

  test('مبلغٌ مطابقٌ ⇒ باقٍ صفر وتقريبٌ لثلاث منازل', () {
    final t = CashTenderTag.forDue(tendered: 10.0004, due: 10.0004)!;
    expect(t.change, 0);
    expect(CashTenderTag.forDue(tendered: 20, due: 12.3456)!.change, 7.654);
  });

  test('ب-١: لا باقي سالباً (-0.001) ولا وسمٌ لا يطابق النمط', () {
    // 10.0004 مستلَماً مقابل 10.0006 مستحَقاً: بالمليم 10000 < 10001 ⇒ ناقص.
    expect(CashTenderTag.forDue(tendered: 10.0004, due: 10.0006), isNull);
    // 10.0005 مقابل 10.0005 يتقرّب لنفس المليم ⇒ باقٍ صفر لا سالب.
    final t = CashTenderTag.forDue(tendered: 10.0005, due: 10.0005)!;
    expect(t.change, greaterThanOrEqualTo(0));
    final enc = CashTenderTag.forDue(tendered: 12.3456, due: 10)!.encode();
    expect(CashTenderTag.parse(enc), isNotNull,
        reason: 'كلُّ وسمٍ مولَّدٍ يجب أن يُقرأ');
    expect(enc, isNot(contains('-')));
  });

  test('ب-٢: الأرقام الضخمة/الأسّية لا تُنتج وسماً غير مقروء', () {
    expect(CashTenderTag.forDue(tendered: 1e21, due: 1), isNull);
    expect(CashTenderTag.forDue(tendered: 1e12, due: 200), isNull);
    final ok = CashTenderTag.forDue(tendered: 1000, due: 200)!;
    expect(CashTenderTag.parse(ok.encode()), isNotNull);
    // سقفٌ معقول: 10×المستحَق + 100.
    expect(CashTenderTag.forDue(tendered: 2100, due: 200), isNotNull);
    expect(CashTenderTag.forDue(tendered: 2101, due: 200), isNull);
    expect(CashTenderTag.parse('[[picpos_cash_tender:v1:1e21:5]]'), isNull);
  });

  test('append/parse/strip ذهاباً وإياباً مع ملاحظاتٍ قائمة', () {
    final tag = CashTenderTag.forDue(tendered: 20, due: 12.5)!;
    final notes = CashTenderTag.appendTo('بلا بصل', tag);
    expect(notes, 'بلا بصل | [[picpos_cash_tender:v1:20.000:7.500]]');
    final parsed = CashTenderTag.parse(notes)!;
    expect(parsed.tendered, 20);
    expect(parsed.change, 7.5);
    expect(CashTenderTag.strip(notes), 'بلا بصل');
    expect(CashTenderTag.strip(tag.encode()), isNull);
    expect(CashTenderTag.appendTo(null, tag), tag.encode());
  });

  test('ملاحظاتُ الإيصال: المستلَم والباقي من الوسم لا من paid−total', () {
    final notes = CashTenderTag.appendTo(
        'ملاحظة', CashTenderTag.forDue(tendered: 250, due: 200)!);
    final shown = CashTenderTag.forReceipt(notes)!;
    expect(shown, contains('المستلَم: 250.000'));
    expect(shown, contains('الباقي: 50.000'));
    expect(shown, startsWith('ملاحظة'));
    expect(shown, isNot(contains('picpos_cash_tender')));
    expect(CashTenderTag.forReceipt(notes, locale: 'en'),
        contains('Received: 250.000'));
  });

  test('بلا وسمٍ تبقى الملاحظاتُ كما هي', () {
    expect(CashTenderTag.forReceipt('x'), 'x');
    expect(CashTenderTag.forReceipt(null), isNull);
  });

  group('ح-١ تزوير الوسم', () {
    const forged = '[[picpos_cash_tender:v1:500.000:300.000]]';
    final real = CashTenderTag.forDue(tendered: 250, due: 200)!;

    test('scrub يحذف الوسم بكل صوره', () {
      for (final s in [
        forged,
        'a $forged b',
        '[[PICPOS_Cash_Tender:v1:5:3]]',
        '[[ picpos_cash_tender:v1:5:3 ]]',
        '[[picpos_cash_tender:v1:5:3',
        // تجميعٌ يتكوّن بعد حذف الداخل
        '[[picpos_[[picpos_cash_tender]]cash_tender:v1:500.000:300.000]]',
        'picpos_cash_picpos_cash_tendertender',
      ]) {
        expect(CashTenderTag.scrub(s)!.toLowerCase(),
            isNot(contains('picpos_cash_tender')),
            reason: s);
      }
      expect(CashTenderTag.scrub(null), isNull);
      expect(CashTenderTag.scrub('ملاحظة عادية'), 'ملاحظة عادية');
    });

    test('appendTo يعقّم الأصل فيبقى وسمٌ واحدٌ حقيقي', () {
      final notes = CashTenderTag.appendTo('x $forged', real);
      expect(notes, 'x | ${real.encode()}');
      final t = CashTenderTag.parse(notes)!;
      expect(t.tendered, 250);
      expect(t.change, 50);
    });

    test('parse: وسمان أو وسمٌ في الوسط ⇒ null ولا يُعرض شيء', () {
      expect(CashTenderTag.parse('$forged | ${real.encode()}'), isNull);
      expect(CashTenderTag.parse('${real.encode()} | ملاحظة'), isNull);
      final canceled = '${real.encode()}\n[ملغي] سبب';
      final exchanged = '${real.encode()}|exch:key|exsale:14';
      for (final notes in [
        canceled,
        exchanged,
        '${real.encode()}|exch:key|exret:9',
      ]) {
        expect(CashTenderTag.parse(notes), isNotNull);
        expect(CashTenderTag.forReceipt(notes), contains('المستلَم: 250.000'));
        expect(CashTenderTag.forReceipt(notes), contains('الباقي: 50.000'));
      }
      expect(CashTenderTag.parse('ملاحظة | $forged'), isNotNull);
      final shown = CashTenderTag.forReceipt('$forged | ${real.encode()}');
      expect(shown, isNull, reason: 'مزوَّرٌ ومكرَّر ⇒ لا سطرَ مستلَم');
      expect(CashTenderTag.forReceipt('${real.encode()} | x'), 'x');
    });

    test('وسمٌ مزوَّر بلا وسمٍ حقيقي لا يطبع «مستلَم»', () {
      expect(CashTenderTag.forReceipt('x | picpos_cash_tender'), 'x');
      expect(CashTenderTag.parse('x | picpos_cash_tender'), isNull);
    });
  });

  test('keepAfterEdit: يُعاد الوسمُ دون تغيير مالي ويسقط عند التغيير', () {
    final tag = CashTenderTag.forDue(tendered: 250, due: 200)!;
    expect(
        CashTenderTag.keepAfterEdit('ملاحظة', tag, financialUnchanged: true),
        'ملاحظة | ${tag.encode()}');
    expect(
        CashTenderTag.keepAfterEdit('ملاحظة', tag, financialUnchanged: false),
        'ملاحظة');
    expect(CashTenderTag.keepAfterEdit('', tag, financialUnchanged: false),
        isNull);
    expect(
        CashTenderTag.keepAfterEdit('x ${tag.encode()}', null,
            financialUnchanged: true),
        'x');
  });

  group('م-٢ قالبٌ مخصّص: رقمٌ واحدٌ للباقي', () {
    PrintPayload payload(String? notes) => PrintPayload(
          invoiceNumber: 'R-1',
          date: DateTime(2026, 1, 1),
          companyName: 'c',
          companyAddress: 'a',
          companyPhone: 'p',
          subtotal: 200,
          discount: 0,
          tax: 0,
          deliveryFee: 0,
          total: 200,
          paid: 200,
          remaining: 0,
          notes: notes,
        );
    final tag = CashTenderTag.forDue(tendered: 250, due: 200)!;

    test('عنصرُ change يطبع باقيَ الوسم وnotes يطبع السطرَ نفسَه', () {
      final p = payload(CashTenderTag.appendTo('م', tag));
      final change = resolveContentValue('change', p);
      expect(change, contains('50'));
      expect(change, isNot(equals(resolveContentValue('remaining', p))));
      expect(resolveContentValue('tendered', p), contains('250'));
      final notes = resolveContentValue('notes', p);
      expect(notes, contains('الباقي: 50.000'));
      expect(notes, isNot(contains('picpos_cash_tender')));
      expect(resolveContentValue('kitchen_notes', p), 'م');
    });

    test('بلا وسمٍ يبقى change = paid−total و tendered فارغاً', () {
      final p = payload('م');
      expect(resolveContentValue('tendered', p), '');
      expect(resolveContentValue('notes', p), 'م');
    });
  });
}
