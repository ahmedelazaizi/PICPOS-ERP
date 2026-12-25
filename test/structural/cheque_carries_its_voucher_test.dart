// حارسُ العقد: **الورقةُ تحمل سندَها، والسندُ لا يُعَدّ حركةً**.
//
// ═══ ما يقيسه هذا الملفُّ وما لا يقيسه ═══
//
// الأثرُ نفسُه مقيسٌ على صفوفٍ حقيقيّةٍ في
// `test/unit/cheque_receipt_leaves_a_voucher_test.dart`. وهذا الحارسُ يثبّت
// **مواضعَ التوصيل** التي لا تبلغها قاعدةُ بياناتٍ في اختبارِ وحدة: حوارا
// القبض والصرف ودجتان، وشجرتُهما تحتاج تجهيزةً كاملة.
//
// ⚠️ **وفحصُ النصّ لا يفرّق بين شيفرةٍ تعمل وأخرى معطَّلةٍ بشرطٍ كاذب**
// (قِيس سابقاً: `if (false)` يمرّ من حارسٍ نصّيٍّ ومن `flutter analyze` معاً).
// فالمقيسُ هنا **وجودُ السلسلة** لا صحّةُ عملها: أن يُلتقَط معرّفُ السند من
// نداء الإنشاء، وأن يصل نداءَ الورقة. وهذا يُسقط الانحدارَ الواقعيّ —
// إسقاطُ المعامل في إعادة صياغة — لا كلَّ انحدارٍ متخيَّل.

import 'package:flutter_test/flutter_test.dart';
import '../helpers/dao_source.dart';

/// نصُّ الملفّ بلا أسطر التعليق وبلا `\r` — أغلبُ الملفّات هنا CRLF.
String _code(String path) => [
      for (final line in readDaoSourceMerged(path).split('\n'))
        if (!line.trimLeft().startsWith('//')) line.replaceAll('\r', ''),
    ].join('\n');

const _receiptDialog =
    'lib/presentation/treasury_picpos/widgets/receipt_voucher_dialog_picpos.dart';
const _paymentDialog =
    'lib/presentation/treasury_picpos/widgets/payment_voucher_dialog_picpos.dart';
const _chequeReceiptService = 'lib/services/cheque_receipt_service.dart';
const _papersDao = 'lib/data/database/daos/commercial_papers_dao.dart';
const _treasuryDao = 'lib/data/database/daos/treasury_dao.dart';
const _voucherDao = 'lib/data/database/daos/treasury_voucher_dao.dart';
const _partyDao = 'lib/data/database/daos/party_dao.dart';
const _treasuryRepo = 'lib/data/repositories/treasury_repository_impl.dart';

void main() {
  test('🔴 السلسلةُ كاملةٌ في حوار الصرف', () {
    // 🔴 والحلقةُ الأضعفُ هي **الالتقاط**: `createPaymentVoucher` كانت
    //    تُنادى بلا التقاط عائدها إطلاقاً، فالمعرّفُ لا يوجد ليُمرَّر.
    final code = _code(_paymentDialog);
    expect(
        code.contains('voucherRowId = await treasuryRepo.createPaymentVoucher('),
        isTrue,
        reason: '$_paymentDialog لا يلتقط معرّفَ السند — فلا شيءَ يُمرَّر للورقة');
    // PAY-1: السندُ يُثبَّت في `sourceVoucherId` **قبل** حلقة الشيكات، لأنّ
    // `voucherRowId` يصير داخلَها معرّفَ أوّلِ ورقةٍ حين لا صفَّ للسند — فلو
    // قرأته الورقةُ الثانيةُ لحملت رقمَ ورقةٍ على أنّه سندُها. والسلسلةُ:
    // التقاطٌ ← تثبيتٌ ← حلقةٌ ← ورقة.
    var at = -1;
    for (final (link, broken) in const [
      ('voucherRowId = await treasuryRepo.createPaymentVoucher(', 'التقاطُ السند'),
      ('final sourceVoucherId = voucherRowId;', 'تثبيتُ السند قبل الحلقة'),
      ('for (int i = 0; i < count; i++) {', 'حلقةُ الشيكات'),
      ('cpRepo.createPaper(', 'كتابةُ الورقة'),
      ('sourceVoucherId: sourceVoucherId > 0 ? sourceVoucherId : null,', 'تمريرُ السند إلى الورقة'),
    ]) {
      final next = code.indexOf(link, at + 1);
      expect(next, greaterThan(at),
          reason: '$_paymentDialog: انقطعت السلسلةُ عند «$broken» — '
              'فالعمودُ يبقى بلا كاتب');
      at = next;
    }
    expect('sourceVoucherId:'.allMatches(code).length, 1,
        reason: 'ورقةٌ ثانيةٌ تُكتَب بسندٍ لا يقيسه هذا الحارس');
  });

  test('🔴 (P4-ج) والسلسلةُ في حوار القبض صارت داخل `createChequeReceipt`', () {
    // كان الحوارُ يلتقط `voucherRowId` ويمرّره لـ`cpRepo.createPaper` في
    // try/catch منفصل (سندٌ ثمّ أوراق، «نجاحٌ» ولو فشلت ورقة). صار نداءً واحداً
    // لبوّابةٍ تكتب السندَ والأوراقَ في معاملةٍ واحدة، والمعرّفُ يُلتقَط ويُمرَّر
    // **هناك**. هذا الحارسُ ينقل التثبيتَ إلى موضعه الجديد ولا يُضعفه، ويمنع
    // عودةَ المسار المنفصل.
    final dialog = _code(_receiptDialog);
    expect(dialog.contains('chequeReceiptGatewayProvider'), isTrue,
        reason: 'الحوارُ لا يمرّ بالبوّابة الذرّيّة');
    expect(dialog.contains(').submit('), isTrue,
        reason: 'الحوارُ لا يستدعي البوّابةَ');
    expect(dialog.contains('ClientWriteInterceptor.createCommercialPaper('),
        isFalse,
        reason: 'عاد إنشاءُ الورقة بطلبٍ منفصل — سندٌ ثمّ ورقةٌ بلا ذرّيّة');
    expect(dialog.contains('cpRepo.createPaper('), isFalse,
        reason: 'عاد إنشاءُ الورقة المحلّيّ المنفصل');
    expect(dialog.contains('partyId: selectedParty?.id ?? 0'), isFalse,
        reason: '`?? 0` عاد — ورقةٌ بطرفٍ وهميّ (العيب 19)');

    final service = _code(_chequeReceiptService);
    expect(service.contains('final voucherId = await createReceiptVoucher('),
        isTrue,
        reason: 'الخدمةُ لا تلتقط معرّفَ السند — فلا شيءَ يُمرَّر للورقة');
    expect(service.contains('sourceVoucherId: voucherId,'), isTrue,
        reason: 'الخدمةُ لا تمرّر السندَ إلى الورقة — فالعمودُ يبقى بلا كاتب');
    // الأوراقُ **داخل** المعاملة: نداؤها يلي فتحَ `transaction(` في الدالّة.
    final fn = service.indexOf('Future<ChequeReceiptResult> createChequeReceipt(');
    final tx = service.indexOf('return transaction(() async {', fn);
    final paper = service.indexOf('createCommercialPaper(', fn);
    expect(fn, greaterThan(0), reason: 'createChequeReceipt اختفت');
    expect(tx, greaterThan(fn), reason: 'لا معاملةَ في createChequeReceipt');
    expect(paper, greaterThan(tx),
        reason: 'الأوراقُ خارج المعاملة — فشلُ شيكٍ يترك سنداً وخصماً');
  });

  test('والـDAO يكتب العمودَ فعلاً', () {
    final code = _code(_papersDao);
    expect(code.contains('sourceVoucherId: Value(sourceVoucherId),'), isTrue,
        reason: 'المعاملُ يُستقبَل ولا يُكتَب — وهو عينُ ما كان: عمودٌ '
            'مشحونٌ بلا كاتب');
  });

  test('🔴 والاستثناءُ في كشف الحساب **موضعان** لا موضع', () {
    // 🔴 قارئان لا يرشّحان بالنوع: `getPartyLedger` و`getPartyTransactions`.
    //    واستثناءٌ في أحدهما وحدَه يترك الآخرَ يعرض سطرَ دفعةٍ ثانيةً —
    //    والعدُّ هو ما يمسك ذلك، لا `contains`.
    final code = _code(_partyDao);
    expect(
      'kChequeVoucherTxnType'.allMatches(code).length,
      2,
      reason: 'عددُ الاستثناءات ليس اثنين — قارئٌ يعدّ السندَ حركةً',
    );
  });

  test('والنوعُ ثابتٌ واحدٌ يُقرأ لا يُكتَب سلسلةً', () {
    // كتابةُ `'cheque_voucher'` بيدها في موضعَين تجعل استثناءً يفلت بصمت.
    final treasury = _code(_treasuryDao);
    final voucher = _code(_voucherDao);
    expect(treasury.contains("const String kChequeVoucherTxnType ="), isTrue,
        reason: 'الثابتُ اختفى');
    expect(voucher.contains('transactionType: kChequeVoucherTxnType,'), isTrue,
        reason: 'الصفُّ يُكتَب بنوعٍ مكتوبٍ بيده');
    expect("'cheque_voucher'".allMatches(_code(_partyDao)).length, 0,
        reason: 'كشفُ الحساب يقارن بسلسلةٍ مكتوبةٍ بيدها لا بالثابت');
  });

  test('🔴 والصفُّ المستنديُّ يُطلَب للشيك وحدَه', () {
    // 🔴 فرضُه دائماً يقلب حارسَ مواصفة ١٣٣ أحمرَ («لا صفَّ للشيك») ويكتب
    //    صفّاً ثانياً لكلّ سندٍ نقديّ.
    final repo = _code(_treasuryRepo);
    expect(
      'chequeVoucherSafeId: isCheckPayment ?'.allMatches(repo).length,
      2,
      reason: 'أحدُ السندَين لا يشترط الشيك — فيُكتَب صفٌّ مستنديٌّ للنقد',
    );
  });

  test('ومرساةٌ — الرصيدُ لقطةٌ لا وعدٌ', () {
    // `balance + amount` تَعِد برصيدٍ لم يقع، ويقرؤها كشفُ الخزنة سطراً.
    final code = _code(_voucherDao);
    final at = code.indexOf('Future<int> _writeChequeVoucherRow(');
    expect(at, greaterThan(0), reason: 'كاتبُ الصفّ المستنديّ اختفى');
    final body = code.substring(at, code.indexOf('Future<int> createReceiptVoucher(', at));
    expect(body.contains('balanceAfter: safe.balance,'), isTrue,
        reason: 'الصفُّ يَعِد برصيدٍ لم يقع');
    expect(body.contains('adjustSafeBalance'), isFalse,
        reason: 'السندُ المستنديُّ يحرّك رصيدَ الخزنة');
    expect(body.contains('adjustPartyBalance'), isFalse,
        reason: 'السندُ المستنديُّ ينقص ذمّةَ الطرف — ازدواجُ مواصفة ١٣٣');
  });
}
