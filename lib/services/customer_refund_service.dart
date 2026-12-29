// ═══════════════════════════════════════════════════════════════════════════
// استرداد عميل — سندُ صرفٍ بفئة `customer_refund` (موجة الاسترداد د؛ م7/م11/م12)
// ═══════════════════════════════════════════════════════════════════════════
//
// القيدُ: **مدين حساب العميل الفرعي / دائن الخزنة أو البنك** (الخزنةُ المختارة)،
// ويزيدُ `parties.balance` بالمبلغ **مرّةً واحدة** (يُسقط الجانبَ الدائن) — وهذا
// ما يفعله `createPaymentVoucher` أصلاً لعميلٍ خالص؛ هذا الملفُّ يضيف **الضوابطَ**
// فقط ولا يكتب قيداً ولا رصيداً ولا خزنة.
//
// ═══ الضوابطُ (م12، بنصّ المحاسب) ═══
//  ١) صلاحيةٌ مستقلّة `customer_refund` **بفرع المستند**؛ والمشروطةُ بموافقةٍ
//     تُسجَّل (`customer_refund_approval.dart`).
//  ٢) السببُ إلزاميٌّ ويُسجَّل في `field_audit_logs`.
//  ٣) السقفُ = `availableForRefund` (م11) على مستوى الشركة (كلّ الفروع) لحظةَ
//     التنفيذ: المبلغُ الأكبرُ مرفوضٌ **بلا استثناء — حتى مدير النظام وحتى
//     بموافقة المدير**. مبلغٌ ≤ 0 مرفوض.
//  ٤) العملةُ الأساسيّةُ فقط.
//  ٥) لا صرفَ نقديّ مقابل شيكٍ غير محصَّل: السقفُ يطرح غيرَ المحصَّل (بما فيه
//     المظهَّر)، ولا يُقبل سندُ شيكٍ بهذه الفئة (`skipSafeTransaction`).
//  ٦) الطرفُ عميلٌ خالص (لا مزدوج: اختيارُ الصفة للمزدوج مؤجَّلٌ لموجة «ح»).
//
// ═══ منعُ التجاوز المتزامن بين الفروع ═══
// طلبان متزامنان (فرعان) على PostgreSQL يقرآن السقفَ نفسَه ثمّ ينفّذان معاً
// فيتجاوزان مجموعاً. العلاج: `SELECT … FROM parties WHERE id = ? FOR UPDATE`
// **داخل معاملة الصرف وقبل حساب السقف**؛ فيمرّ الثاني بعد التزام الأوّل ويرى
// الرصيدَ المخفَّض. على SQLite المعاملةُ تسلسليّةٌ أصلاً (كاتبٌ واحد) فلا قفلَ.
//
// ═══ ترتيبُ الأقفال (ثابتٌ؛ منعاً للجمود) ═══
//   ١. صفُّ الطرف `parties` (هذا الملفّ — أوّلُ ما يُقفل في المعاملة)
//   ٢. عدّادُ الترقيم `document_sequences` (`generateInvoiceNumber('PV')`)
//   ٣. صفُّ الخزنة `safes` (`adjustSafeBalance` ⇒ `UPDATE safes …` يقفل الصفّ)
//   ٤. تحديثُ `parties.balance` (قفلٌ ضمنيّ على الصفّ نفسِه المقفل سلفاً = لا انتظار)
// السببُ: معاملتا استرداد على الطرف نفسه تتسلسلان عند (١) قبل أن تمسّا الخزنة،
// فلا يحمل أحدُهما قفلَ الخزنة وهو ينتظر الطرف. ⚠️ بقية مسارات السندات
// (`createReceiptVoucher`/`createPaymentVoucher` العاديّ) تأخذ الخزنةَ ثم الطرف
// (ترتيبٌ معاكس)؛ فسندُ قبضٍ متزامنٌ على الخزنة نفسها وعلى العميل نفسه مع
// استرداد قد يكوّن دورةً — تكشفها PG (`40P01`) وتُجهض أحدَهما ولا تعلّقهما.
// موثَّق في التقرير؛ لم يُغيَّر ترتيبُ المسارات القائمة (خارج نطاق الموجة).

import 'package:drift/drift.dart';

import '../core/i18n/tr.dart';
import '../core/permissions/permission_codes.dart';
import '../core/utils/uuid_v7.dart';
import '../data/database/database.dart';
import '../domain/models/party_balance_breakdown.dart';
import 'customer_refund_approval.dart';
import 'manager_approval_ledger.dart';

/// فئةُ السند (قيمةُ `safe_transactions.category`).
const String kCustomerRefundCategory = 'customer_refund';

/// رفضٌ تجاريٌّ لسند الاسترداد: [code] ثابتٌ للآلة و[message] عربيّةٌ تُعرَض كما هي.
class CustomerRefundException implements Exception {
  const CustomerRefundException(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => message;
}

/// ما حُسب لحظةَ التنفيذ (يُستعمل لتدقيق السند).
class CustomerRefundCheck {
  const CustomerRefundCheck._(this._db, this.partyId, this.amount,
      this.available, this.reason, this.userId, this.approval);
  final AppDatabase _db;
  final int partyId;
  final double amount;
  final double available;
  final String reason;
  final int userId;

  /// من وافق على سندِ صاحبِ منحةٍ مشروطة.
  final CustomerRefundApproval? approval;

  /// يكتب السببَ والمبلغَ والمتاحَ لحظةَ الصرف في `field_audit_logs` (نفسُ نمط
  /// `updateSalesInvoicePayment`) — **داخل معاملة السند**.
  Future<void> audit(int voucherId) async {
    final actor = await (_db.select(_db.users)
          ..where((u) => u.id.equals(userId))
          ..limit(1))
        .getSingleOrNull();
    String fmt(double v) => v.toStringAsFixed(3);
    await _db.logBatchFieldChanges(
      entityType: 'customer_refund',
      entityId: voucherId,
      changedBy: userId,
      changedByName: actor?.username ?? 'user#$userId',
      transactionId: UuidV7.generate(),
      changeReason: reason,
      changes: [
        FieldChange(
            fieldName: 'سبب الاسترداد',
            fieldKey: 'reason',
            oldValue: null,
            newValue: reason),
        FieldChange(
            fieldName: 'مبلغ الاسترداد',
            fieldKey: 'amount',
            oldValue: fmt(available),
            newValue: fmt(amount)),
        FieldChange(
            fieldName: 'العميل',
            fieldKey: 'party_id',
            oldValue: null,
            newValue: '$partyId'),
        if (approval case final a?)
          FieldChange(
              fieldName: 'وافق عليه',
              fieldKey: 'approved_by',
              oldValue: null,
              newValue: '${a.name} (#${a.id})'),
      ],
    );
    // الموافقةُ لسندٍ واحد: سندان متزامنان بها، يتراجع ثانيهما.
    if (approval?.fromLedger ?? false) {
      const code = PermissionCodes.customerRefund;
      final ledger = ManagerApprovalLedger.instance;
      if (ledger.approverFor(code, requesterId: userId) == null) {
        throw PermissionDeniedException(
            code, tr('سند الصرف يحتاج موافقة المدير'));
      }
      ledger.revoke(code, requesterId: userId);
    }
  }
}

int _milli(double v) => (v * 1000).round();

/// أ5 يرفض كلَّ مبلغٍ ≤ 0 برمزٍ عامّ؛ وللاسترداد رمزُه الذي تقرأه الواجهةُ والـAPI،
/// فيُفحص **قبل** الفحص العامّ. لا أثرَ على الفئات الأخرى.
void requireRefundAmount(String category, double amount) {
  if (category != kCustomerRefundCategory) return;
  if (amount.isNaN || amount.isInfinite || _milli(amount) <= 0) {
    throw const CustomerRefundException(
        'refund_amount_invalid', 'مبلغ الاسترداد يجب أن يكون أكبر من صفر.');
  }
}

extension CustomerRefundGuard on AppDatabase {
  /// المتاحُ للاسترداد لطرفٍ **على مستوى الشركة** — قراءةٌ بلا قفل (للواجهة).
  Future<PartyBalanceBreakdown> customerRefundBreakdown(int partyId) async {
    final party = await (select(parties)
          ..where((p) => p.id.equals(partyId))
          ..limit(1))
        .getSingleOrNull();
    final papers = await (select(commercialPapers)
          ..where((p) =>
              p.partyId.equals(partyId) &
              p.direction.equals('received') &
              p.deletedAt.isNull()))
        .get();
    return partyBalanceBreakdown(
      balance: party?.balance ?? 0,
      uncollectedAmounts: [
        for (final p in papers)
          if (isUncollectedChequeStatus(p.status)) p.amount,
      ],
    );
  }

  /// بوّابةُ الاسترداد. تُرجع `null` لأيّ فئةٍ أخرى (لا أثرَ على السندات العاديّة).
  /// **تُستدعى داخل معاملة السند** قبل أيّ كتابة، وبعد فحص الفترة.
  Future<CustomerRefundCheck?> guardCustomerRefund({
    required String category,
    required int? partyId,
    required double amount,
    required double discount,
    required String? reason,
    required int? userId,
    required int? safeId,
    required int? branchId,
    required int? currencyId,
    required double? foreignAmount,
    required bool viaCheque,
    int? approverUserId,
  }) async {
    if (category != kCustomerRefundCategory) return null;

    // ── فحوصٌ بلا قاعدة ─────────────────────────────────────────────────
    if (partyId == null || partyId <= 0) {
      throw const CustomerRefundException(
          'refund_party_required', 'استرداد العميل يتطلب اختيار العميل.');
    }
    requireRefundAmount(category, amount);
    if (viaCheque) {
      throw const CustomerRefundException('refund_no_cheque',
          'لا يجوز الاسترداد بشيك: لا صرف نقدي مقابل شيك غير محصَّل، '
              'والاسترداد يخرج من الخزنة أو البنك فقط.');
    }
    if (_milli(discount) != 0) {
      throw const CustomerRefundException(
          'refund_no_discount', 'لا يُطبَّق خصم على سند استرداد العميل.');
    }
    final why = (reason ?? '').trim();
    if (why.isEmpty) {
      throw const CustomerRefundException(
          'refund_reason_required', 'سبب الاسترداد إلزامي.');
    }

    // ── الصلاحية بفرع المستند ────────────────────────────────────────────
    final actor = userId ?? 0;
    int? docBranch = branchId;
    if (docBranch == null && safeId != null) {
      docBranch = (await (select(safes)
                ..where((s) => s.id.equals(safeId))
                ..limit(1))
              .getSingleOrNull())
          ?.branchId;
    }
    final approval = await requireCustomerRefundAuthority(
        userId: actor, branchId: docBranch, approverUserId: approverUserId);

    // ── العملةُ الأساسيّةُ فقط ───────────────────────────────────────────
    if ((foreignAmount ?? 0) != 0) {
      throw const CustomerRefundException('refund_base_currency_only',
          'الاسترداد بالعملة الأساسية فقط.');
    }
    if (currencyId != null) {
      final cur = await (select(currencies)
            ..where((c) => c.id.equals(currencyId))
            ..limit(1))
          .getSingleOrNull();
      if (cur != null && !cur.isDefault) {
        throw const CustomerRefundException('refund_base_currency_only',
            'الاسترداد بالعملة الأساسية فقط.');
      }
    }

    // ── القفل ثم السقف (الترتيب: الطرف أوّلاً — راجع رأس الملف) ──────────
    await customSelect(
      'SELECT id FROM parties WHERE id = ?${isPostgres ? ' FOR UPDATE' : ''}',
      variables: [Variable<int>(partyId)],
    ).getSingleOrNull();
    final party = await (select(parties)
          ..where((p) => p.id.equals(partyId))
          ..limit(1))
        .getSingleOrNull();
    if (party == null) {
      throw const CustomerRefundException(
          'refund_party_missing', 'العميل غير موجود.');
    }
    if (!party.isCustomer || party.isSupplier) {
      throw const CustomerRefundException('refund_customer_only',
          'الاسترداد لعميلٍ فقط (الجهة المزدوجة مؤجَّلة لموجة لاحقة).');
    }
    final b = await customerRefundBreakdown(partyId);
    if (_milli(amount) > _milli(b.availableForRefund)) {
      throw CustomerRefundException(
        'refund_exceeds_available',
        'مبلغ الاسترداد المطلوب ${amount.toStringAsFixed(3)} يتجاوز المتاح '
        'للاسترداد ${b.availableForRefund.toStringAsFixed(3)} '
        '(الرصيد الدائن ${b.credit.toStringAsFixed(3)} ناقص الشيكات غير '
        'المحصَّلة ${b.uncollected.toStringAsFixed(3)}). لا يجوز التجاوز حتى '
        'بموافقة المدير.',
      );
    }
    return CustomerRefundCheck._(
        this, partyId, amount, b.availableForRefund, why, actor, approval);
  }
}
