// ═══════════════════════════════════════════════════════════════════════════
// حلُّ رمز الإيصال من القاعدة — الرايةُ وصفُّ التقديم يُقرآن من مكانهما.
// ═══════════════════════════════════════════════════════════════════════════
//
// `receipt_qr_decision_test` يقيس القرارَ دالّةً خالصة. وهذا الملفُّ يقيس
// الطبقةَ التي تُطعمها: أنّ الرايةَ تُقرأ من `Settings` بمفتاحها الصحيح،
// وأنّ صفَّ التقديم يُقرأ من `e_invoice_submissions` بـ`saleId` الصحيح —
// فلا يسقط القرارُ الصحيحُ في الطريق بمفتاحٍ مغلوطٍ أو معرِّفٍ مغلوط.
//
// ── الغيابُ = غيرُ مُفعَّل ─────────────────────────────────────────────────
// منشأةٌ لم تفتح الفاتورةَ الإلكترونيّةَ قطُّ لا تكتب الرايةَ أبداً. فلو
// كان الغيابُ «لا رمز» لفقد كلُّ من لا يستعملها الرمزَ البديلَ عن الورق.
// والنافذةُ بين تفعيلِ الخادم ووصولِ الراية بالسحب الأوّل نافذةُ تصميم
// المزامنة نفسِها لا نافذةُ هذا الملفّ.
// ═══════════════════════════════════════════════════════════════════════════

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/country_profile.dart';
import 'package:picpos_erp/core/config/einvoice_gate.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/services/receipt_qr_resolver.dart';
import 'package:picpos_erp/domain/models/receipt_qr_decision.dart';

void main() {
  late AppDatabase db;

  const sale = ReceiptSaleSummary(
    invoiceNumber: 'INV-7',
    issuedAt: '2026-09-02 10:00',
    total: '99.00',
    companyName: 'شركة',
  );

  setUp(() {
    db = AppDatabase.forTesting();
  });

  tearDown(() => db.close());

  // تعديل (الدفعة أ ETA): `kEgyptProfile.providerServiceConformant` صار false،
  // فالحكمُ الحقيقيُّ لا يُجيز الإرسالَ لأيّ دولة. هذا الملفُّ يقيس طبقةَ القراءة
  // (الراية وصفُّ التقديم) لا علامةَ الإنتاج، فيحقن **حكماً اختبارياً صريحاً**:
  // `einvoiceEffective` الحقيقيّ بملفِّ مصر «مطابَقاً» وبقيّةُ شروطه من القاعدة
  // كما هي (المفتاحُ الرئيسيّ · تاريخُ البدء · مرآةُ المنصّة).
  const egConformant = CountryProfile(
    code: 'EG',
    provider: EInvoiceProvider.eta,
    providerServiceConformant: true,
  );
  Future<bool> testVerdict() async => einvoiceEffective(
        profile: egConformant,
        master: await db.getSettingValue(kEInvoiceMasterSettingKey),
        startAt: await db.getSettingValue(kEInvoiceStartAtSettingKey),
        providerConfigEnabled:
            await db.getSettingValue(kEInvoiceEnabledSettingKey) == 'true',
      ).canTransmit;

  Future<ReceiptQr> resolve({int saleId = 42}) => resolveReceiptQrForSale(db,
      saleId: saleId, sale: sale, verdictOverride: testVerdict);

  Future<ReceiptQr> resolveProforma() =>
      resolveReceiptQrForProforma(db, sale: sale, verdictOverride: testVerdict);

  /// «مُفعَّل» = ما يحكم به المفتاحُ الرئيسيّ فعلاً (مصر + مفتاحٌ مفعَّل +
  /// تاريخُ بدء + مرآةُ منصّةٍ مفعَّلة) لا المرآةُ وحدَها.
  Future<void> enableEInvoice() async {
    await db.setSetting(kCountryCodeSettingKey, 'EG');
    await db.setSetting(kEInvoiceMasterSettingKey, 'on');
    await db.setSetting(kEInvoiceStartAtSettingKey, '2026-01-01T00:00:00');
    await db.setSetting(kEInvoiceEnabledSettingKey, 'true');
  }

  /// يزرع فاتورةَ بيعٍ حقيقيّةً — `e_invoice_submissions.sale_id` مفتاحٌ
  /// أجنبيٌّ مُنفَّذٌ على SQLite الاختبار، فلا يُقبل معرِّفٌ عائم.
  Future<int> seedSale(String number) async {
    final branchId = await db.into(db.branches).insert(
        BranchesCompanion.insert(name: 'فرع', globalId: Value('br-$number')));
    final whId = await db.into(db.warehouses).insert(WarehousesCompanion.insert(
        name: 'مخزن', branchId: Value(branchId), globalId: Value('wh-$number')));
    return db.into(db.salesInvoices).insert(SalesInvoicesCompanion.insert(
      invoiceNumber: number,
      warehouseId: whId,
      userId: 1,
      invoiceDate: DateTime(2026, 9, 2),
      total: const Value(99),
    ));
  }

  /// يزرع تقديماً بلغ حالةً معيّنة، ويعيد معرِّفه.
  Future<int> seedSubmission({
    required int saleId,
    required String status,
    String? qr,
  }) async {
    final id = await db.createSubmission(saleId: saleId, platform: 'eta');
    await db.markSubmissionSuccess(
      submissionId: id,
      submissionUuid: 'SUB-$saleId',
      qrCode: qr,
    );
    await db.updateSubmissionStatus(id, status);
    return id;
  }

  test('لا رايةَ مكتوبةً ⇒ غيرُ مُفعَّل ⇒ رمزٌ غيرُ ضريبيّ', () async {
    final qr = await resolve();

    expect(qr.kind, ReceiptQrKind.nonFiscal);
  });

  test("الرايةُ 'false' ⇒ رمزٌ غيرُ ضريبيّ", () async {
    await db.setSetting(kEInvoiceEnabledSettingKey, 'false');

    expect((await resolve()).kind, ReceiptQrKind.nonFiscal);
  });

  // 🔴 العيبُ (أ): المرآةُ `einvoice_enabled=true` (صفُّ منصّةٍ مفعَّل) بلا مفتاحٍ
  //    رئيسيٍّ مفعَّل كانت تُعلن «فوترةٌ سارية» فيُطبع الإيصالُ **بلا أيّ رمز**.
  //    الحكمُ الآن من المفتاح الرئيسيّ: يبقى الرمزُ البديلُ الموسوم.
  test('🔴 المرآةُ true والمفتاحُ الرئيسيّ مطفأ ⇒ رمزٌ غيرُ ضريبيٍّ لا لا-رمز',
      () async {
    await db.setSetting(kEInvoiceEnabledSettingKey, 'true');
    await db.setSetting(kCountryCodeSettingKey, 'EG');

    expect((await resolve()).kind, ReceiptQrKind.nonFiscal);
    expect((await resolveProforma()).kind,
        ReceiptQrKind.nonFiscal);
  });

  test('🔴 والمفتاحُ مفعَّلٌ لكنْ بلا تاريخ بدءٍ ⇒ ما زال غيرَ سارٍ', () async {
    await db.setSetting(kEInvoiceEnabledSettingKey, 'true');
    await db.setSetting(kCountryCodeSettingKey, 'EG');
    await db.setSetting(kEInvoiceMasterSettingKey, 'on');

    expect((await resolve()).kind, ReceiptQrKind.nonFiscal);
  });

  test("الرايةُ 'true' ولا تقديمَ ⇒ لا رمز", () async {
    await enableEInvoice();

    expect((await resolve()).kind, ReceiptQrKind.none);
  });

  test("الرايةُ 'true' وتقديمٌ معتمَدٌ بحمولة ⇒ الرمزُ الضريبيُّ كما ورد",
      () async {
    await enableEInvoice();
    final saleId = await seedSale('INV-7');
    await seedSubmission(saleId: saleId, status: 'valid', qr: 'AQ1RUUE=');

    final qr = await resolve(saleId: saleId);

    expect(qr.kind, ReceiptQrKind.fiscal);
    expect(qr.payload, 'AQ1RUUE=');
  });

  // 🔴 مرساةُ المعرِّف: التقديمُ لبيعةٍ **أخرى** لا يُقرأ لهذه. وإلّا طُبع
  //    رمزُ فاتورةٍ على إيصال غيرها — وهو أسوأُ من غياب الرمز.
  test('تقديمُ بيعةٍ أخرى لا يُحسَب لهذه البيعة', () async {
    await enableEInvoice();
    final mine = await seedSale('INV-7');
    final other = await seedSale('INV-8');
    await seedSubmission(saleId: other, status: 'valid', qr: 'OTHER=');

    final qr = await resolve(saleId: mine);

    expect(qr.kind, ReceiptQrKind.none,
        reason: 'بيعتي لا تقديمَ لها — فلا رمزَ، لا رمزُ البيعة الأخرى');
  });

  // ═══════════════════════════════════════════════════════════════════════
  // الفاتورةُ المبدئيّة — مستندٌ ليس بيعةً أصلاً
  // ═══════════════════════════════════════════════════════════════════════
  //
  // فاتورةُ الطاولة المبدئيّةُ تُطبع قبل السداد ولا صفَّ بيعٍ لها، فلا معرّفَ
  // تُسأل به عن تقديم. وكانت تمرّر `null` فتطبع **رقمَ الفاتورة بلا وسم** —
  // وهو أسوأُ الاحتمالين: رمزٌ يبدو إيصالاً على ورقةٍ ليست إيصالاً.
  group('الفاتورةُ المبدئيّة', () {
    test('🔴 على جهازٍ غيرِ مُفعَّلٍ ⇒ رمزٌ غيرُ ضريبيٍّ موسوم', () async {
      final qr = await resolveProforma();

      expect(qr.kind, ReceiptQrKind.nonFiscal);
      expect(qr.disclaimer, isNotEmpty);
    });

    // 🔴 الثابتُ الأمنيُّ نفسُه: جهازٌ مسجَّلٌ لا يُنتج غيرَ الضريبيّ أبداً —
    //    ومبدئيّةٌ لا تقديمَ لها، فلا رمزَ إطلاقاً.
    test('🔴 وعلى جهازٍ مُفعَّلٍ ⇒ لا رمزَ إطلاقاً', () async {
      await enableEInvoice();

      final qr = await resolveProforma();

      expect(qr.kind, ReceiptQrKind.none,
          reason: 'مبدئيّةٌ لا مستندَ ضريبيَّ لها — ورمزٌ غيرُ ضريبيٍّ من '
              'ماكينةِ منشأةٍ مسجَّلةٍ هو عينُ ما مُنع');
    });

    test('ولا تسأل عن تقديمٍ أصلاً — لا معرّفَ بيعةٍ لها', () async {
      // لو سألت لاحتاجت `saleId`؛ والتوقيعُ نفسُه يمنع ذلك.
      final qr = await resolveProforma();

      expect(qr.payload, contains(sale.invoiceNumber));
    });
  });

  test("تقديمٌ مُرسَلٌ لم يُعتمَد بعد ⇒ لا رمزَ رغم وجود الحمولة", () async {
    await enableEInvoice();
    final saleId = await seedSale('INV-7');
    await seedSubmission(saleId: saleId, status: 'submitted', qr: 'AQ1RUUE=');

    expect((await resolve(saleId: saleId)).kind, ReceiptQrKind.none);
  });

  // 🔴 مرساة التعديل: بلا الحكم المحقون يكون حكمُ الإنتاج لمصر «لا إرسال» حتى مع
  // كلّ الإعدادات مفعّلة — فالإيصالُ يطبع الرمزَ البديلَ الموسوم لا رمزاً ضريبياً.
  test('🔴 حكمُ الإنتاج لمصر: كلُّ شيءٍ مفعَّلٌ ولا رمزَ ضريبيّ (الخدمةُ غيرُ مطابقة)',
      () async {
    await enableEInvoice();
    final saleId = await seedSale('INV-7');
    await seedSubmission(saleId: saleId, status: 'valid', qr: 'AQ1RUUE=');

    final qr = await resolveReceiptQrForSale(db, saleId: saleId, sale: sale);

    expect(qr.kind, ReceiptQrKind.nonFiscal);
    expect(qr.payload, isNot('AQ1RUUE='));
    expect(await testVerdict(), isTrue,
        reason: 'مرساة: الحكمُ المحقون يجيز — فالفرقُ كلُّه من علامة الإنتاج');
  });
}