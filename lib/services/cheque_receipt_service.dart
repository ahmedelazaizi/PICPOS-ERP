// P4-ج — «سند القبض بشيك» ذرّيّ: السند + كلّ الأوراق + الخصم في معاملةٍ واحدة.
//
// ═══ العيبُ الذي يسدّه ═══
//
// حوارُ سند القبض كان يكتب سندَ الشيك (وخصمَ العميل) ثمّ ينشئ أوراقَ الشيكات
// بعده في `try/catch` **منفصل**، ثمّ يعرض «نجاح» ولو فشلت ورقة. فشلُ شيكٍ في
// منتصف الحلقة كان يترك بعضَ الشيكات دون غيرها: مبلغٌ يُخصَم من العميل بلا
// ورقةٍ تقابله، أو العكس. (.agents/qa/p4_balances_cheques_analysis.md §5 العيب 8)
//
// ═══ ما يفعله هذا الملفّ ═══
//
// • [ChequeReceiptDao.createChequeReceipt] — مسارُ DAO واحدٌ يكتب في **معاملة
//   واحدة**: صفَّ السند المستنديّ، قيدَ الخصم والرصيد، ثمّ كلَّ ورقة. أيُّ فشل
//   (شيكٌ ثانٍ مكرَّر، حسابٌ غيرُ مربوط، فترةٌ مقفلة، طرفٌ غائب…) يتراجع بكلّ
//   شيء. وإعادةُ الإرسال بنفس `globalId` تعيد السندَ نفسَه ولا تكرّر شيئاً.
// • [ChequeReceiptService] — يختار المسار: جهازٌ مضيف/مستقلّ ⇒ الدالّةُ مباشرةً،
//   وعميلُ شبكة ⇒ طلبٌ واحدٌ إلى المضيف (`POST /api/vouchers/cheque-receipt`)
//   **بلا صفٍّ في الصندوق الصادر**: الكتابةُ على المضيف فقط.
//
// ⚠️ لا يغيّر هذا الملفُّ أثرَ الاستلام: قيدُ الورقة (`pending`) وأثرُ رصيد العميل
// وحالتُها يبقون كما يكتبهم `createCommercialPaper`، وقيدُ الخصم كما يكتبه
// [ChequeReceiptJEs]. الجديدُ هو **الغلافُ الذرّيّ** وحدَه.
//
// ⚠️ ولماذا هنا لا في `daos/`: ملفّ `treasury_voucher_dao.dart` على سقف
// file_size_ratchet، ولا يجوز ملفُّ `part` جديد (database.dart محظور). والدوالُّ
// التي تُنادى هنا كلُّها عامّةٌ فلا حاجةَ للوصول إلى خاصّ المكتبة.

import 'package:drift/drift.dart';

import '../core/utils/financial_utils.dart';
import '../core/utils/uuid_v7.dart';
import '../data/database/database.dart';
import 'cheque_receipt_jes.dart';
import 'cheque_receipt_preflight.dart';
import 'voucher_allocation_reply.dart';
import '../presentation/treasury_picpos/screens/voucher_allocation_guard.dart';

/// رفضٌ **تجاريٌّ** لسند القبض بشيك — رسالتُه عربيّةٌ تُعرَض كما هي.
class ChequeReceiptException implements Exception {
  const ChequeReceiptException(this.message, {this.code = 'cheque_receipt_invalid'});

  final String message;

  /// رمزٌ ثابتٌ تقرؤه الآلة (يُرسَل في جسم 422).
  final String code;

  @override
  String toString() => message;
}

/// رسالةُ غياب الاتصال — عميلُ الشبكة لا يكتب هذا السندَ محلّيّاً ولا يصفّه.
const String kChequeReceiptNeedsServerMessage =
    'سند القبض بشيك يتطلب اتصالاً بالخادم. تحقق من الاتصال ثم أعد المحاولة — '
    'لم يُحفَظ شيء.';

/// شيكٌ واحدٌ من السند.
class ChequeReceiptLine {
  const ChequeReceiptLine({
    required this.number,
    required this.amount,
    required this.dueDate,
    required this.issueDate,
    this.bankName,
    this.partyId,
    this.notes,
    this.globalId,
  });

  final String number;
  final double amount;
  final DateTime dueDate;
  final DateTime issueDate;
  final String? bankName;

  /// العميل صاحبُ الشيك. **غيابُه يُرفَض** — كان `partyId ?? 0` (العيب 19).
  final int? partyId;
  final String? notes;

  /// معرّفُ الورقة؛ يُولَّد إن غاب. (إعادةُ الإرسال لا تصل إليه: السندُ القائم
  /// يقطع المسارَ قبل كتابة أيّ ورقة.)
  final String? globalId;
}

/// طلبُ سند قبضٍ بشيك — حمولةٌ واحدةٌ للمسار المحلّيّ ولمسار المضيف.
class ChequeReceiptRequest {
  const ChequeReceiptRequest({
    required this.globalId,
    required this.safeId,
    required this.category,
    required this.partyId,
    required this.lines,
    this.description,
    this.discount = 0,
    this.costCenterId,
    this.linkedAccountId,
    this.operatingBranchId,
    this.userId,
    this.currencyId,
    this.paymentRate,
    this.foreignAmount,
    this.allocations = const [],
  });

  /// LAN-1 — ما يُسدَّد من الفواتير: يُرسَل إلى المضيف وحدَه. وعلى الجهاز الذي
  /// يكتب محلّيّاً يوزّعه الحوارُ بعد الحفظ (`recordReceiptAllocations`)، فلا
  /// يقرؤه [ChequeReceiptDao.createChequeReceipt].
  final List<VoucherAllocationGuardRow> allocations;

  /// معرّفُ السند — مفتاحُ عدم التكرار.
  final String globalId;
  final int? safeId;
  final String category;
  final int? partyId;
  final List<ChequeReceiptLine> lines;
  final String? description;

  /// الخصمُ (تسوية + عمولة المندوب) — يُقيَّد بقيدٍ مستقلّ ويُنقص رصيدَ العميل.
  final double discount;
  final int? costCenterId;
  final int? linkedAccountId;
  final int? operatingBranchId;
  final int? userId;
  final int? currencyId;
  final double? paymentRate;
  final double? foreignAmount;

  /// مجموعُ الشيكات = مبلغُ السند.
  double get amount =>
      lines.fold<double>(0, (sum, l) => sum + l.amount);
}

/// ما كُتب (أو ما كان مكتوباً سلفاً إن [duplicate]).
class ChequeReceiptResult {
  const ChequeReceiptResult({
    required this.voucherId,
    required this.voucherNumber,
    required this.paperIds,
    this.duplicate = false,
    this.allocation,
  });

  /// ما وزّعه المضيف؛ `null` على الجهاز الذي كتب محلّيّاً.
  final VoucherAllocationReply? allocation;

  final int voucherId;
  final String voucherNumber;
  final List<int> paperIds;

  /// `true` حين وُجد سندٌ بنفس `globalId` فلم يُكتَب شيء.
  final bool duplicate;
}

extension ChequeReceiptDao on AppDatabase {
  /// سند قبضٍ بشيك — **كلُّه أو لا شيء**.
  ///
  /// في معاملةٍ واحدة: ١) صفُّ السند المستنديّ (بلا أثرٍ على الخزنة)، ٢) قيدُ
  /// الخصم ورصيدُه إن وُجد، ٣) كلُّ ورقة بقيد استلامها وأثر رصيدها. أيُّ استثناء
  /// يُرمى خارجاً بعد أن تتراجع المعاملةُ بكلّ ما سبق.
  Future<ChequeReceiptResult> createChequeReceipt(
      ChequeReceiptRequest request) async {
    _validateChequeReceipt(request);

    return transaction(() async {
      // ── إعادةُ الإرسال: السندُ القائم يُعاد ولا يُكرَّر شيء ──────────────
      final existing = await (select(safeTransactions)
            ..where((t) => t.globalId
                .isIn([request.globalId, '${request.globalId}-chq']))
            ..limit(1))
          .getSingleOrNull();
      if (existing != null) {
        final papers = await (select(commercialPapers)
              ..where((p) => p.sourceVoucherId.equals(existing.id))
              ..orderBy([(p) => OrderingTerm.asc(p.id)]))
            .get();
        return ChequeReceiptResult(
          voucherId: existing.id,
          voucherNumber: existing.voucherNumber,
          paperIds: [for (final p in papers) p.id],
          duplicate: true,
        );
      }

      // ── الشروطُ المحاسبيّة قبل أيّ كتابة (FR-013) ───────────────────────
      try {
        await ChequeReceiptPreflight.validate(
            customerPartyId: request.partyId!, db: this);
      } on StateError catch (e) {
        throw ChequeReceiptException(e.message, code: 'cheque_preflight');
      }

      final amount = _roundMoney(request.amount);
      final voucherId = await createReceiptVoucher(
        amount: amount,
        category: request.category,
        discount: request.discount,
        description: request.description,
        partyId: request.partyId,
        safeId: null,
        userId: request.userId,
        costCenterId: request.costCenterId,
        linkedAccountId: request.linkedAccountId,
        globalId: request.globalId,
        skipJournalEntry: true,
        skipSafeTransaction: true,
        chequeVoucherSafeId: request.safeId,
        operatingBranchId: request.operatingBranchId,
        currencyId: request.currencyId,
        paymentRate: request.paymentRate,
        foreignAmount: request.foreignAmount,
      );
      if (voucherId <= 0) {
        // `_writeChequeVoucherRow` يعيد صفراً حين لا توجد الخزنة.
        throw const ChequeReceiptException(
            'الخزينة المحدَّدة غير موجودة — اختر خزينةً صالحة.',
            code: 'cheque_safe_missing');
      }
      final voucher = await getSafeTransactionById(voucherId);

      // الخصمُ: قيدٌ مستقلّ + خصمٌ من رصيد العميل (نفسُ ما يفعله المسارُ القديم).
      if (request.discount > 0) {
        await ChequeReceiptJEs.postDiscountAllowedJournalEntry(
          db: this,
          partyId: request.partyId!,
          discountAmount: request.discount,
          costCenterId: request.costCenterId,
        );
      }

      final paperIds = <int>[];
      for (final line in request.lines) {
        paperIds.add(await createCommercialPaper(
          paperNumber: line.number,
          type: 'cheque',
          direction: 'received',
          partyId: line.partyId!,
          amount: line.amount,
          issueDate: line.issueDate,
          dueDate: line.dueDate,
          bankName: line.bankName,
          notes: line.notes,
          globalId: line.globalId ?? UuidV7.generate(),
          sourceVoucherId: voucherId,
        ));
      }

      return ChequeReceiptResult(
        voucherId: voucherId,
        voucherNumber: voucher?.voucherNumber ?? '',
        paperIds: paperIds,
      );
    });
  }
}

/// بخانات العملة (الدينار ثلاث): خانتان كانتا تجعلان السندَ أقلَّ من شيكاته،
/// فيترك توزيعُه فلوساً مفتوحةً على الفاتورة (LAN-2).
double _roundMoney(double v) => FinancialUtils.writerRound(v);

/// فحصُ الحمولة قبل فتح المعاملة — رفضٌ عربيٌّ واضح بلا أثر.
void _validateChequeReceipt(ChequeReceiptRequest r) {
  if (r.globalId.trim().isEmpty) {
    throw const ChequeReceiptException('معرّف السند مطلوب.',
        code: 'global_id_required');
  }
  if (r.lines.isEmpty) {
    throw const ChequeReceiptException('أدخل شيكاً واحداً على الأقل.',
        code: 'cheque_lines_required');
  }
  if (r.safeId == null) {
    throw const ChequeReceiptException('الرجاء اختيار الخزينة.',
        code: 'cheque_safe_required');
  }
  if (r.discount < 0) {
    throw const ChequeReceiptException('الخصم لا يمكن أن يكون سالباً.');
  }
  final partyId = r.partyId;
  if (partyId == null || partyId <= 0) {
    throw const ChequeReceiptException(
        'يجب تحديد العميل صاحب الشيك قبل الحفظ — لا يُقبل شيكٌ بلا طرف.',
        code: 'cheque_party_required');
  }
  final seen = <String>{};
  for (final l in r.lines) {
    final number = l.number.trim();
    if (number.isEmpty) {
      throw const ChequeReceiptException('رقم الشيك مطلوب.');
    }
    if (!seen.add(number)) {
      throw ChequeReceiptException('رقم الشيك $number مكرَّر في السند نفسه.',
          code: 'cheque_duplicate_number');
    }
    final linePartyId = l.partyId;
    if (linePartyId == null || linePartyId <= 0) {
      throw ChequeReceiptException(
          'الشيك رقم $number: يجب تحديد العميل صاحب الشيك قبل الحفظ.',
          code: 'cheque_party_required');
    }
    // الشيكُ ينقص رصيدَ صاحبه، والتوزيعُ يسدّد فواتيرَ صاحب السند.
    if (linePartyId != partyId) {
      throw ChequeReceiptException(
          'الشيك رقم $number باسم طرفٍ غير صاحب السند.',
          code: 'cheque_party_mismatch');
    }
    if (!(l.amount > 0)) {
      throw ChequeReceiptException(
          'الشيك رقم $number: المبلغ يجب أن يكون أكبر من صفر.',
          code: 'cheque_amount_invalid');
    }
  }
  if (!(_roundMoney(r.amount) > 0)) {
    throw const ChequeReceiptException('مبلغ السند يجب أن يكون أكبر من صفر.');
  }
}
