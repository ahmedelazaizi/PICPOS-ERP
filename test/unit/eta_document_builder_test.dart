// بنّاءُ مستند ETA v1.0 — البنيةُ والمعادلاتُ بالخانات الخمس.
//
// المعادلاتُ من «document-validation-rules» الرسميّة. وكلُّ رقمٍ متوقَّعٍ هنا
// محسوبٌ **يدويّاً في التعليق** لا بدالّة البنّاء.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/e_invoicing/eta_canonical_serializer.dart';
import 'package:picpos_erp/services/e_invoicing/eta_decimal.dart';
import 'package:picpos_erp/services/e_invoicing/eta_document_builder.dart';
import 'package:picpos_erp/services/e_invoicing/eta_json.dart';

EtaDecimal d(String s) => EtaDecimal.parse(s);

const _issuerAddress = EtaAddress(
  branchId: '0',
  governate: 'Cairo',
  regionCity: 'Nasr City',
  street: '580 Clementina Key',
  buildingNumber: 'Bldg. 0',
);

const _issuer = EtaParty(
  type: 'B',
  id: '113317713',
  name: 'Issuer Company',
  address: _issuerAddress,
);

EtaLineInput line({
  String itemType = 'EGS',
  String qty = '1',
  String price = '100',
  String? discount,
  String? discountRate,
  List<EtaTaxInput>? taxes,
}) =>
    EtaLineInput(
      description: 'صنف',
      itemType: itemType,
      itemCode: 'EG-113317713-1',
      unitType: 'EA',
      quantity: d(qty),
      unitPrice: d(price),
      discountAmount: discount == null ? null : d(discount),
      discountRate: discountRate == null ? null : d(discountRate),
      taxes: taxes ??
          [EtaTaxInput(taxType: 'T1', subType: 'V009', rate: d('14'))],
    );

EtaDocumentInput input({
  EtaDocumentKind kind = EtaDocumentKind.invoice,
  List<EtaLineInput>? lines,
  List<String> references = const [],
  EtaParty? receiver,
  EtaParty issuer = _issuer,
  String? extra,
  String version = '1.0',
}) =>
    EtaDocumentInput(
      kind: kind,
      version: version,
      issuer: issuer,
      receiver: receiver,
      issuedAt: DateTime.utc(2026, 9, 1, 7, 30, 15, 250),
      activityCode: '4620',
      internalId: 'INV-1',
      lines: lines ?? [line()],
      references: references,
      extraDiscount: extra == null ? null : d(extra),
    );

EtaBuiltDocument build(EtaDocumentInput i) => const EtaDocumentBuilder().build(i);

Map<String, Object?> lineJson(EtaBuiltDocument b, [int i = 0]) =>
    ((b.document['invoiceLines'] as List)[i] as Map).cast<String, Object?>();

String lit(Object? v) => (v as EtaJsonNumber).literal;

void main() {
  group('البنيةُ مطابقةٌ لصفحة Invoice v1.0', () {
    test('الحقولُ العليا بالترتيب الرسميّ وdocumentType=i وversion=1.0', () {
      final b = build(input(receiver: const EtaParty(
          type: 'B', id: '313717919', name: 'Receiver',
          address: EtaAddress(street: 's'))));
      expect(b.document.keys.toList(), [
        'issuer', 'receiver', 'documentType', 'documentTypeVersion',
        'dateTimeIssued', 'taxpayerActivityCode', 'internalID', 'invoiceLines',
        'totalSalesAmount', 'totalDiscountAmount', 'netAmount', 'taxTotals',
        'totalAmount', 'extraDiscountAmount', 'totalItemsDiscountAmount',
      ]);
      expect(b.document['documentType'], 'i');
      expect(b.document['documentTypeVersion'], '1.0');
      expect(b.document['taxpayerActivityCode'], '4620');
      expect(b.document.containsKey('signatures'), isFalse,
          reason: 'التوقيعُ يُضاف بعد التسلسل لا قبله');
    });

    test('🔴 النسخةُ الافتراضيّةُ 1.0 (وليست 0.9)', () {
      expect(EtaDocumentBuilder.defaultVersion, '1.0');
      final i = EtaDocumentInput(
        kind: EtaDocumentKind.invoice,
        issuer: _issuer,
        issuedAt: DateTime.utc(2026, 9, 1),
        activityCode: '4620',
        internalId: 'x',
        lines: [line()],
      );
      expect(i.version, '1.0');
      expect(build(i).document['documentTypeVersion'], '1.0');
    });

    test('المُصدِر: النوعُ B ومعه الاسمُ والعنوانُ الكاملُ ورمزُ الفرع', () {
      final issuer = build(input()).document['issuer'] as Map;
      expect(issuer['type'], 'B');
      expect(issuer['id'], '113317713');
      expect(issuer['name'], 'Issuer Company');
      final a = issuer['address'] as Map;
      expect(a.keys.toList(), [
        'branchID', 'country', 'governate', 'regionCity', 'street',
        'buildingNumber',
      ]);
      expect(a['branchID'], '0');
      expect(a['country'], 'EG');
      expect(a['governate'], 'Cairo');
    });

    test('dateTimeIssued: UTC بلا أجزاء ثانية', () {
      expect(build(input()).document['dateTimeIssued'], '2026-09-01T07:30:15Z');
      final local = DateTime.parse('2026-09-01T10:30:00+03:00');
      final i = EtaDocumentInput(
        kind: EtaDocumentKind.invoice,
        issuer: _issuer,
        issuedAt: local,
        activityCode: '4620',
        internalId: 'x',
        lines: [line()],
      );
      expect(build(i).document['dateTimeIssued'], '2026-09-01T07:30:00Z');
    });

    test('السطر: الحقولُ الرسميّةُ وتركيبُ unitValue والخصم', () {
      final l = lineJson(build(input()));
      expect(l.keys.toList(), [
        'description', 'itemType', 'itemCode', 'unitType', 'quantity',
        'salesTotal', 'total', 'valueDifference', 'totalTaxableFees',
        'netTotal', 'itemsDiscount', 'unitValue', 'discount', 'taxableItems',
      ]);
      final unit = l['unitValue'] as Map;
      expect(unit['currencySold'], 'EGP');
      expect(lit(unit['amountEGP']), '100');
      expect(unit.containsKey('amountSold'), isFalse,
          reason: 'amountSold لا قيمةَ له بالجنيه');
      final tax = ((l['taxableItems'] as List).single as Map);
      expect(tax.keys.toList(), ['taxType', 'amount', 'subType', 'rate']);
    });

    test('عملةٌ أجنبيّة: amountSold وcurrencyExchangeRate ومنهما amountEGP', () {
      final b = build(input(lines: [
        EtaLineInput(
          description: 'x', itemType: 'GS1', itemCode: '10003752',
          unitType: 'EA', quantity: d('5'), unitPrice: d('0'),
          currencySold: 'EUR', amountSold: d('10'),
          currencyExchangeRate: d('18.94'),
          taxes: const [],
        ),
      ]));
      final unit = lineJson(b)['unitValue'] as Map;
      expect(lit(unit['amountEGP']), '189.4'); // 10 × 18.94
      expect(lit(unit['amountSold']), '10');
      expect(lit(unit['currencyExchangeRate']), '18.94');
      expect(lit(lineJson(b)['salesTotal']), '947'); // 5 × 189.4
      expect(
          () => build(input(lines: [
                EtaLineInput(
                    description: 'x', itemType: 'GS1', itemCode: '1',
                    unitType: 'EA', quantity: d('1'), unitPrice: d('1'),
                    currencySold: 'USD'),
              ])),
          throwsA(isA<EtaBuildException>().having(
              (e) => e.code, 'code', 'foreign_currency_incomplete')));
    });
  });

  group('الحساباتُ بالخانات الخمس', () {
    test('🔴 total = netTotal + الضريبة (بعد الضريبة لا قبلها)', () {
      // 3 × 10.5 = 31.5 · خصم 5 ⇒ net 26.5 · ق.م.م 14% = 3.71 · total = 30.21
      final b = build(input(lines: [
        line(qty: '3', price: '10.5', discount: '5'),
      ]));
      final l = lineJson(b);
      expect(lit(l['salesTotal']), '31.5');
      expect(lit(l['netTotal']), '26.5');
      expect(lit(((l['taxableItems'] as List).single as Map)['amount']), '3.71');
      expect(lit(l['total']), '30.21',
          reason: 'كودُ اليوم كان يكتب total = salesTotal = 31.5 (قبل الضريبة والخصم)');
      expect(lit(b.document['totalAmount']), '30.21');
    });

    test('🔴 الخصمُ مرّةً واحدة: discount.amount فقط، وitemsDiscount صفر', () {
      final b = build(input(lines: [line(qty: '1', price: '100', discount: '10')]));
      final l = lineJson(b);
      expect(lit((l['discount'] as Map)['amount']), '10');
      expect(lit(l['itemsDiscount']), '0',
          reason: 'الخصمُ التجاريُّ ليس «خصمَ أصنافٍ غيرِ خاضعة» — كان يُكتب فيهما');
      expect(lit(l['netTotal']), '90');
      expect(lit(l['total']), '102.6'); // 90 + 12.6
      expect(lit(b.document['totalDiscountAmount']), '10');
      expect(lit(b.document['totalItemsDiscountAmount']), '0');
      expect(lit(b.document['totalAmount']), '102.6',
          reason: 'خصمٌ مكرَّر كان سيجعلها 92.6 أو 90 + ...');
    });

    test('الخصمُ بالمعدّل: amount = rate% × salesTotal (معادلة البوّابة)', () {
      // 947 × 7% = 66.29
      final l = lineJson(build(input(
          lines: [line(qty: '5', price: '189.4', discountRate: '7')])));
      expect(lit((l['discount'] as Map)['rate']), '7');
      expect(lit((l['discount'] as Map)['amount']), '66.29');
      expect(lit(l['netTotal']), '880.71');
    });

    test('🔴 مجاميعُ الفاتورة = مجاميعُ السطور بالضبط بلا انجراف', () {
      // 20 سطراً بأسعارٍ تُنتج كسوراً: لو جُمعت double لانجرفت.
      final lines = [
        for (var i = 1; i <= 20; i++)
          line(qty: '3', price: '0.${(i * 7919) % 99999 + 1}'.padRight(7, '3')),
      ];
      final b = build(input(lines: lines));
      var sales = EtaDecimal.zero, net = EtaDecimal.zero,
          total = EtaDecimal.zero, tax = EtaDecimal.zero;
      for (final raw in b.document['invoiceLines'] as List) {
        final l = (raw as Map).cast<String, Object?>();
        sales += d(lit(l['salesTotal']));
        net += d(lit(l['netTotal']));
        total += d(lit(l['total']));
        tax += d(lit(((l['taxableItems'] as List).single as Map)['amount']));
        // معادلةُ السطر: total = net + tax
        expect(d(lit(l['total'])), d(lit(l['netTotal'])) + d(lit(((l['taxableItems'] as List).single as Map)['amount'])));
      }
      expect(b.document['totalSalesAmount'], sales);
      expect(b.document['netAmount'], net);
      expect(b.document['totalAmount'], total);
      final taxTotal = (b.document['taxTotals'] as List).single as Map;
      expect(taxTotal['amount'], tax);
      expect(b.totalAmount, total);
    });

    test('خصمُ المستند extraDiscountAmount يُطرح من totalAmount مرّةً واحدة', () {
      // total السطر = 114 · extra 5 ⇒ 109 (totalAmount = Σtotal − extra)
      final b = build(input(extra: '5'));
      expect(lit(b.document['extraDiscountAmount']), '5');
      expect(lit(b.document['totalAmount']), '109');
      expect(lit(lineJson(b)['total']), '114',
          reason: 'خصمُ المستند لا يدخل السطر');
    });

    test('ضرائبُ متعدّدة: T1 فوق T2 (المعادلة الرسميّة) وT4 تُطرح', () {
      // net 1000 · T2 جدول 5% = 50 · T1 14% × (1000+50) = 147 · T4 1% × 1000 = 10
      // total = 1000 + 147 + 50 − 10 = 1187
      final b = build(input(lines: [
        line(price: '1000', taxes: [
          EtaTaxInput(taxType: 'T1', subType: 'V009', rate: d('14')),
          EtaTaxInput(taxType: 'T2', subType: 'Tbl01', rate: d('5')),
          EtaTaxInput(taxType: 'T4', subType: 'W004', rate: d('1')),
        ]),
      ]));
      final amounts = {
        for (final t in lineJson(b)['taxableItems'] as List)
          (t as Map)['taxType']: lit(t['amount']),
      };
      expect(amounts, {'T1': '147', 'T2': '50', 'T4': '10'});
      expect(lit(lineJson(b)['total']), '1187');
      expect((b.document['taxTotals'] as List).length, 3);
    });

    test('مبلغٌ ثابتٌ T3 يلزمه amount ونسبةٌ صفر', () {
      expect(
          () => build(input(lines: [
                line(taxes: [EtaTaxInput(taxType: 'T3', subType: 'Tbl02', rate: d('0'))]),
              ])),
          throwsA(isA<EtaBuildException>()
              .having((e) => e.code, 'code', 'tax_fixed_amount_required')));
      final b = build(input(lines: [
        line(taxes: [
          EtaTaxInput(taxType: 'T3', subType: 'Tbl02', rate: d('0'), amount: d('30')),
        ]),
      ]));
      expect(lit(lineJson(b)['total']), '130');
    });

    test('سطرٌ معفى: V003 بنسبة صفر ⇒ total = net', () {
      final b = build(input(lines: [
        line(taxes: [EtaTaxInput(taxType: 'T1', subType: 'V003', rate: EtaDecimal.zero)]),
      ]));
      expect(lit(lineJson(b)['total']), '100');
      final t = (lineJson(b)['taxableItems'] as List).single as Map;
      expect(t['subType'], 'V003');
      expect(lit(t['amount']), '0');
      expect(lit(t['rate']), '0');
    });
  });

  group('الإشعارُ الدائنُ والمدين', () {
    test('🔴 c يحمل references بـuuid الفاتورة الأصليّة', () {
      final b = build(input(
          kind: EtaDocumentKind.creditNote, references: ['TZRKK8MFZCPSTW9XCYWBMKME11']));
      expect(b.document['documentType'], 'c');
      expect(b.document['references'], ['TZRKK8MFZCPSTW9XCYWBMKME11']);
      final keys = b.document.keys.toList();
      expect(keys.indexOf('references'), greaterThan(keys.indexOf('internalID')));
      expect(keys.indexOf('references'), lessThan(keys.indexOf('invoiceLines')));
    });

    test('d يحمل references أيضاً', () {
      final b = build(input(kind: EtaDocumentKind.debitNote, references: ['U1', 'U2']));
      expect(b.document['documentType'], 'd');
      expect(b.document['references'], ['U1', 'U2']);
    });

    test('🔴 إشعارٌ بلا مرجعٍ ⇒ فشلٌ صريح، والفاتورةُ ترفض المراجع', () {
      for (final k in [EtaDocumentKind.creditNote, EtaDocumentKind.debitNote]) {
        expect(() => build(input(kind: k)),
            throwsA(isA<EtaBuildException>().having((e) => e.code, 'code', 'references_required')));
      }
      expect(() => build(input(references: ['U1'])),
          throwsA(isA<EtaBuildException>().having((e) => e.code, 'code', 'references_not_allowed')));
    });

    test('الفاتورةُ لا تحمل مفتاحَ references أصلاً', () {
      expect(build(input()).document.containsKey('references'), isFalse);
    });
  });

  group('الرفضُ الصريح', () {
    void expectCode(EtaDocumentInput i, String code) => expect(
        () => build(i),
        throwsA(isA<EtaBuildException>().having((e) => e.code, 'code', code)));

    test('🔴 itemType GPC مرفوضٌ (GS1 وEGS فقط)', () {
      expectCode(input(lines: [line(itemType: 'GPC')]), 'unsupported_item_type');
      expectCode(input(lines: [line(itemType: 'gs1')]), 'unsupported_item_type');
      build(input(lines: [line(itemType: 'GS1'), line(itemType: 'EGS')]));
      expect(EtaDocumentBuilder.allowedItemTypes, {'GS1', 'EGS'});
    });

    test('branchId إلزاميٌّ لمُصدِرٍ نوعُه B', () {
      expectCode(
          input(issuer: const EtaParty(
              type: 'B', id: '1', name: 'n',
              address: EtaAddress(
                  governate: 'g', regionCity: 'r', street: 's', buildingNumber: 'b'))),
          'issuer_branch_required');
    });

    test('عنوانُ المُصدِر ناقصٌ ⇒ فشلٌ لا إرسالُ عنوانٍ فارغ', () {
      expectCode(
          input(issuer: const EtaParty(
              type: 'B', id: '1', name: 'n',
              address: EtaAddress(branchId: '0'))),
          'issuer_address_incomplete');
      expectCode(
          input(issuer: const EtaParty(type: 'B', id: '1', name: '')),
          'issuer_incomplete');
    });

    test('المستلمُ لا يكون المُصدِر', () {
      expectCode(
          input(receiver: const EtaParty(type: 'B', id: '113317713', name: 'x')),
          'receiver_is_issuer');
    });

    test('كميّةٌ صفر · خصمٌ فوق المبيعات · ضريبةٌ مكرَّرة · نوعٌ غريب', () {
      expectCode(input(lines: [line(qty: '0')]), 'quantity_invalid');
      expectCode(input(lines: [line(price: '10', discount: '11')]), 'discount_invalid');
      expectCode(
          input(lines: [
            line(taxes: [
              EtaTaxInput(taxType: 'T1', subType: 'V009', rate: d('14')),
              EtaTaxInput(taxType: 'T1', subType: 'V009', rate: d('14')),
            ])
          ]),
          'tax_type_duplicate');
      expectCode(
          input(lines: [
            line(taxes: [EtaTaxInput(taxType: 'T21', subType: 'x', rate: d('1'))])
          ]),
          'tax_type_invalid');
      expectCode(input(version: '2.0'), 'document_version_unsupported');
    });
  });

  group('الشجرةُ تُسلسَل وتُكتب بالنصِّ نفسِه', () {
    test('encode ثمّ parse ثمّ serialize = serialize للشجرة الأصليّة', () {
      final b = build(input(
          kind: EtaDocumentKind.creditNote,
          references: ['U1'],
          lines: [line(qty: '3', price: '10.5', discount: '5')]));
      final direct = EtaCanonicalSerializer.serialize(b.document);
      final wire = EtaJson.encode(b.document);
      expect(EtaCanonicalSerializer.serializeJsonText(wire), direct,
          reason: 'ما يُرسَل يُسلسَل إلى ما وُقِّع');
      expect(wire.contains('"total":30.21'), isTrue);
    });
  });
}
