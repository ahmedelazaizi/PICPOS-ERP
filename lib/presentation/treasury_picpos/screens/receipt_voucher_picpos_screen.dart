import 'dart:async';
import 'package:picpos_erp/core/i18n/tr.dart';
// شاشةُ «سند قبض» — تصميمُ المالك `(12)` و`(13)`.
//
// ═══ ⚠️ مسارُ المال **منقولٌ** من الحوار لا مُعادُ كتابته ═══
//
// `receipt_voucher_dialog_picpos.dart` يحمل إصلاحاتٍ لا تُستعاد بالتخمين:
// مواصفةُ ١٣٣ (‏فحصُ دليل الحسابات قبل أيّ كتابة، وإسقاطُ قيدِ النقديّة
// وحركةِ الخزنة للشيك لئلّا يُقيَّد العميلُ مرّتين)، والكتابةُ المزدوجةُ
// عبر `ClientWriteInterceptor` بمعرّفٍ عامٍّ **مشترَك** (‏Issue 12) لئلّا
// يرى الكاشيرُ السندَ مرّتين بعد المزامنة، ونسبةُ الفرع إلى فرع المشغِّل لا
// فرع الخزنة (‏مواصفة ١٣٥ BUG-C).
//
// فنُقلت الكتلةُ كما هي، وتغيّر ما يقرأ حالةَ الشاشة وحدَه.
//
// ═══ 🔴 وما أُصلح أثناء النقل: مبلغُ كلِّ شيكٍ يُكتَب ولا يُقسَّم ═══
//
// الحوارُ يجمع **أرقامَ** الشيكات وحدَها ثمّ:
//
//     final perCheck = netAmount / count;
//
// فثلاثةُ شيكاتٍ بـ١٠٠٠ و٢٠٠٠ و٣٠٠٠ تُكتَب ٢٠٠٠ و٢٠٠٠ و٢٠٠٠. والمجموعُ
// صحيحٌ فلا شيءَ يبدو معطوباً — حتى يحين تحصيلُ أوّلِ شيكٍ فيُقيَّد بمبلغٍ
// لم يُكتَب على الورقة، أو يرتدّ بمبلغٍ مخترَع.
//
// ═══ 🔴 و«توزيع المبلغ على الفواتير» يكتب فعلاً ═══
//
// `recordVoucherAllocations` — **سجلٌّ لا حركةُ مالٍ ثانية**: السندُ قيَّد
// Dr Safe / Cr Customer سلفاً. راجع رأسَ `payment_allocations_dao.dart`.
//
// ⚠️ **ولا يُنادى في وضع العميل**: المعرّفاتُ المحلّيّةُ تتصادم مع معرّفات الخادم
// عند السحب. فالتوزيعُ يسافر مع السند (أو مع كلّ شيك) ويكتبه المضيفُ بعد أن
// يفحصه هو (`ClientVoucherAllocations`)، ويعود صفُّه بالمزامنة.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/providers.dart';
import '../../../services/cash_drawer_voucher_trigger.dart';
import '../../../services/cheque_receipt_preflight.dart';
import '../../../services/client_write_interceptor.dart';
import '../../widgets/permission_guard.dart';
import '../voucher_sources.dart';
import '../widgets/receipt_dialog_allocations.dart' show showVoucherSaved;
import '../widgets/voucher_attempt.dart';
import '../../../services/voucher_allocation_reply.dart';
import '../../../services/voucher_allocation_save.dart';
import 'voucher_form_picpos.dart';
import 'voucher_allocation_guard.dart';

/// مراكزُ التكلفة النشطة — إلزاميّةٌ حين تكون معرَّفة.
final _costCentersProvider = FutureProvider.autoDispose<List<CostCenter>>(
    (ref) => ref.watch(accountingRepositoryProvider).getActiveCostCenters());

/// فواتيرُ الطرف المفتوحة — تُقرأ عند اختياره.
/// ⚠️ **عامٌّ ليقرأه سندُ الصرف أيضاً**: نسختان كانتا تفترقان عند أوّل
/// تعديلٍ في شرط «مفتوحة».
final voucherOpenInvoicesProvider = FutureProvider.autoDispose
    .family<List<VoucherInvoiceOption>, ({int partyId, bool supplier})>(
        (ref, key) async {
  final rows = await ref.watch(treasuryRepositoryProvider).getOpenInvoicesForParty(
    partyId: key.partyId,
    forSupplier: key.supplier,
  );
  return [
    for (final r in rows)
      (
        invoiceType: r.invoiceType,
        id: r.id,
        number: r.number,
        date: r.date,
        total: r.total,
        paid: r.paid,
      ),
  ];
});

class ReceiptVoucherPicposScreen extends ConsumerStatefulWidget {
  const ReceiptVoucherPicposScreen({super.key});

  @override
  ConsumerState<ReceiptVoucherPicposScreen> createState() =>
      _ReceiptVoucherPicposScreenState();
}

class _ReceiptVoucherPicposScreenState
    extends ConsumerState<ReceiptVoucherPicposScreen> {
  bool _busy = false;
  int? _partyId;

  /// عدّادُ تجديد الاستمارة — تبديلُه يُعيد بناءَ `PicPosVoucherForm` بحالةٍ
  /// نظيفة. راجع `finishVoucherSave` في `voucher_form_picpos.dart`.
  int _formEpoch = 0;

  /// معرّفُ السند ثابتٌ في إعادة حفظه بعد ردٍّ ضاع (LAN-2).
  final _attempt = VoucherAttempt();

  @override
  Widget build(BuildContext context) {
    final parties = ref.watch(allPartiesProvider).value ?? const <Party>[];
    final safes = ref.watch(scopedSafesProvider).value ?? const [];
    final costCenters =
        ref.watch(_costCentersProvider).value ?? const <CostCenter>[];

    final invoices = _partyId == null
        ? null
        : ref.watch(voucherOpenInvoicesProvider(
            (partyId: _partyId!, supplier: false)));
    // E2/E3 — الدليلُ ودفاترُ السندات. والمفتاحُ يتبع تحميلَهما: الاستمارةُ
    // تقرأ الافتراضيَّ في `initState` فتُبنى ثانيةً حين يصلان.
    final accounts = ref.watch(voucherAccountOptionsProvider).value ??
        const <VoucherAccountOption>[];
    final books = ref.watch(voucherBookOptionsProvider('receipt')).value;

    return PermissionGuard(
      // ⚠️ **`treasury_view` لا `treasury_receipts_create`.** الكودُ
      //    الثاني موجودٌ في السجلّ و**غيرُ ممنوحٍ لأيّ دورٍ** في
      //    `RoleGrantMatrix.defaultGrants` — فربطُ الشاشة به كان يسحبها من
      //    الجميع. والحوارُ الذي تحلّ محلَّه يُبلَغ اليومَ بـ`treasury_view`
      //    وحدَه، فالتوصيلُ يُبقي **مَن يُنشئ سنداً** كما هو.
      permission: PermissionCodes.treasuryView,
      child: PicPosVoucherForm(
        key: ValueKey(
            '$_formEpoch-${accounts.isNotEmpty}-${books != null}'),
        kind: PicPosVoucherKind.receipt,
        accounts: accounts,
        voucherBooks: books?.books ?? const [],
        initialBookId: books?.defaultId,
        parties: [
          for (final p in parties)
            if (p.isCustomer)
              (
                id: p.id,
                name: p.name,
                meta: p.phone,
                isDeliveryCompany: p.isDeliveryCompany,
              ),
        ],
        safes: [
          for (final s in safes)
            (id: s.id, name: s.name, type: s.safeType),
        ],
        costCenters: [
          for (final c in costCenters) (id: c.id, name: c.name),
        ],
        openInvoices: invoices?.value ?? const [],
        invoicesReady: invoices?.hasValue ?? true,
        busy: _busy,
        onPartyPicked: (id) => setState(() => _partyId = id),
        onCancel: _finish,
        onSubmit: _save,
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════
  // الحفظ — منقولٌ من الحوار، وما تغيّر هو مصدرُ القراءة وحدَه
  // ═══════════════════════════════════════════════════════════════════════

  Future<void> _save(VoucherSubmission v) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final grossAmount = v.grossAmount;
      final commissionAmt =
          grossAmount * (v.commissionPercent / 100);
      final totalDiscount = v.discount + commissionAmt;
      final netAmount = grossAmount - totalDiscount;

      // Spec 133 (FR-013) — فحصُ دليل الحسابات **قبل أيّ كتابة**: حين تكون
      // أوراقُ القبض أو حسابُ العميل غيرَ مربوطَين يخرج نصٌّ عربيٌّ واضح،
      // بدل قيدِ صفرٍ صامتٍ يترك العميلَ مديناً بلا إشارة.
      if (v.method == 'check' && v.partyId != null) {
        try {
          await ChequeReceiptPreflight.validate(
            customerPartyId: v.partyId!,
            db: ref.read(databaseProvider),
          );
        } catch (e) {
          _toast(e is StateError ? e.message : '$e', ToastType.error);
          return;
        }
      }

      // E3 — ورقةُ الدفتر تُفحَص قبل أيّ كتابة: خارجَ المدى أو مكرّرةً أو ملغاة.
      final db = ref.read(databaseProvider);
      try {
        await preValidateVoucherBookLeaf(db, v);
      } catch (e) {
        _toast('$e', ToastType.error);
        return;
      }
      // خزنةُ المستند: المختارةُ، وإلّا أوّلُ خزنةٍ في النطاق (للشيك والتحويل).
      final docSafeId = v.safeId ??
          ref.read(scopedSafesProvider).value?.firstOrNull?.id;
      final isTransfer = v.method != 'check' &&
          v.safeId == null &&
          v.treasuryAccountId != null;
      if (docSafeId == null) {
        _toast(tr('اختر الخزينة.'), ToastType.error);
        return;
      }
      if (v.allocations.isNotEmpty) {
        try {
          await preflightReceiptAllocations(
            ref.read(treasuryRepositoryProvider),
            VoucherAllocationPreflightRequest(
              voucherAmount: netAmount,
              partyId: v.partyId,
              forSupplier: false,
              allocations: v.allocations,
            ),
          );
        } on StateError catch (error) {
          _toast(error.message, ToastType.error);
          return;
        } on ArgumentError catch (error) {
          _toast('$error', ToastType.error);
          return;
        }
      }
      final category = v.partyId == null ? 'other' : 'customer_payment';

      final treasuryRepo = ref.read(treasuryRepositoryProvider);
      final voucherNumber = 'REC${DateTime.now().year}'
          '${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';

      final allCheckNumbers = v.cheques.map((c) => c.number).join(', ');
      final description = _describe(v, grossAmount, commissionAmt,
          allCheckNumbers);

      // Issue 12 — معرّفٌ عامٌّ **مشترَكٌ** بين الكتابة المحلّيّة ونسخةِ
      // الخادم، وإلّا رأى الكاشيرُ السندَ مرّتين بعد السحب.
      if (!mounted) return;
      final sharedGlobalId = await _attempt.begin(
          context, voucherSignature(v), client: ref.read(isClientModeProvider));
      if (sharedGlobalId == null) return;
      // Spec 135 BUG-C — فرعُ المشغِّل لا فرعُ الخزنة.
      final operatingBranchId = ref.read(activeBranchIdProvider).value;

      // E-fix ١ — جهازُ العميل يرسل السندَ كاملاً إلى الخادم (التحويلَ
      // والمستفيدَ وورقةَ الدفتر) ولا يكتبه محلّيّاً؛ `null` = الكتابةُ هنا.
      final intercepted = await ClientVoucherInterceptor.submit(
        isReceipt: true,
        transfer: isTransfer,
        globalId: sharedGlobalId,
        amount: netAmount,
        discount: totalDiscount,
        category: category,
        description: description,
        partyId: v.partyId,
        safeId: docSafeId,
        treasuryAccountId: isTransfer ? v.treasuryAccountId : null,
        beneficiaryAccountId: v.beneficiaryAccountId,
        branchId: operatingBranchId,
        costCenterId: v.costCenterId,
        userId: ref.read(authProvider).user?.id,
        paperType: v.method == 'check' ? 'cheque' : null,
        bookId: v.bookId,
        bookNumber: v.bookNumber,
        allocations: v.method == 'check' ? const [] : v.allocations,
        method: v.method,
      );
      var hostAllocation = intercepted?.allocation;

      // ⚠️ يبقى صفراً في وضع العميل: الكتابةُ على الخادم والصفُّ يصل
      //    بالمزامنة. وصفرٌ يعني «لا سندَ محلّيّاً» لا خطأً.
      // كُتب على الخادم (أو صُفّ) ⇒ لا كتابةَ محلّيّة، والصفُّ يصل بالمزامنة.
      int voucherRowId = 0;
      if (intercepted == null && isTransfer) {
        voucherRowId = await treasuryRepo.createAccountTransferVoucher(
          isReceipt: true,
          amount: netAmount,
          discount: totalDiscount,
          treasuryAccountId: v.treasuryAccountId!,
          beneficiaryAccountId: v.beneficiaryAccountId,
          partyId: v.partyId,
          category: category,
          description: description,
          userId: ref.read(authProvider).user?.id,
          costCenterId: v.costCenterId,
          documentSafeId: docSafeId,
          globalId: sharedGlobalId,
          operatingBranchId: operatingBranchId,
        );
      } else if (intercepted == null) {
        voucherRowId = await treasuryRepo.createReceiptVoucher(
          amount: netAmount,
          discount: totalDiscount,
          category: category,
          linkedAccountId: v.beneficiaryAccountId,
          safeId: docSafeId,
userId: ref.read(authProvider).user?.id,
           manualEntry: true,
          partyId: v.partyId,
          description: description,
          costCenterId: v.costCenterId,
          paperNumber: v.method == 'check' ? allCheckNumbers : null,
          paperType: v.method == 'check' ? 'cheque' : null,
          paperBankName:
              v.method == 'check' ? v.cheques.first.bank : null,
          paperDueDate: v.method == 'check' ? v.cheques.first.dueDate : null,
          paperIssueDate: v.method == 'check' ? DateTime.now() : null,
          globalId: sharedGlobalId,
          operatingBranchId: operatingBranchId,
        );
      }

      // E3 — ختمُ ورقة الدفتر على صفّ السند وتقديمُ الدفتر.
      await stampVoucherBookLeaf(db, v, voucherRowId);
      if (v.bookId != null) ref.invalidate(voucherBookOptionsProvider);

      final cheques = v.method == 'check'
          ? await _createCheques(v, voucherNumber, voucherRowId,
              (reply) => hostAllocation = hostAllocation == null
                  ? reply
                  : hostAllocation! + reply)
          : const <AllocationCheque>[];

      final allocationError = await _recordAllocations(
          v, voucherNumber, netAmount, voucherRowId, docSafeId, cheques,
          interceptedByServer: intercepted != null);

      final user = ref.read(authProvider).user;
      await ref.read(activityLogRepositoryProvider).logActivity(
            userId: user?.id,
            userName: user?.displayName ?? tr('مجهول'),
            action: 'receipt',
            entityType: 'payment',
            description: tr('سند قبض {p0} رقم {voucherNumber} بمبلغ {p1}', {'p0': v.method, 'voucherNumber': voucherNumber, 'p1': grossAmount.toStringAsFixed(AppConstants.decimalPlaces)}),
            amount: grossAmount,
          );

      if (mounted && v.method == 'cash') {
        unawaited(openDrawerAfterCashVoucher(ref, context));
      }
      if (!mounted) return;
      if (allocationError == null) {
        showVoucherSaved(context, tr('تم حفظ سند القبض'),
            allocation: hostAllocation,
            queued: intercepted?.queued ?? false);
      } else {
        _toast(allocationError, ToastType.error);
      }
      _finish();
    } catch (e) {
      _attempt.failed(e);
      _toast(tr('خطأ في الحفظ: {e}', {'e': e}), ToastType.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _describe(
    VoucherSubmission v,
    double grossAmount,
    double commissionAmt,
    String allCheckNumbers,
  ) {
    var d = v.notes.isEmpty ? tr('تحصيل من عميل') : v.notes;
    if (v.commissionPercent > 0) {
      d += tr(' | المبلغ الكلي: {p0} | عمولة: {p1}% ({p2})', {'p0': grossAmount.toStringAsFixed(AppConstants.decimalPlaces), 'p1': v.commissionPercent.toStringAsFixed(1), 'p2': commissionAmt.toStringAsFixed(AppConstants.decimalPlaces)});
    }
    if (v.discount > 0) {
      d += tr(' | خصم: {p0}', {'p0': v.discount.toStringAsFixed(AppConstants.decimalPlaces)});
    }
    if (v.method == 'check') d += tr(' | شيك رقم: {allCheckNumbers}', {'allCheckNumbers': allCheckNumbers});
    return d;
  }

  /// 🔴 **بمبلغِ كلِّ شيكٍ كما كُتب** — لا قسمةً بالتساوي.
  Future<List<AllocationCheque>> _createCheques(
    VoucherSubmission v,
    String voucherNumber,
    int voucherRowId,
    void Function(VoucherAllocationReply?) onAllocation,
  ) async {
    final cpRepo = ref.read(commercialPapersRepositoryProvider);
    final written = <AllocationCheque>[];
    final split = ChequeAllocationSplit(v.allocations);
    for (final (i, c) in v.cheques.indexed) {
      final gid = _attempt.paper(i);
      final dueDate =
          c.dueDate ?? DateTime.now().add(const Duration(days: 30));
      final bank = c.bank.isEmpty ? null : c.bank;
      var notes = tr('ترحيل تلقائي من سند قبض {voucherNumber}', {'voucherNumber': voucherNumber});
      // E4 — الساحبُ لا عمودَ له في `commercial_papers`، فيُحفَظ في الملاحظة.
      if (c.drawer.isNotEmpty) {
        notes += tr(' | الساحب: {p0}', {'p0': c.drawer});
      }

      // الكتابةُ المزدوجة (R4): الخادمُ ثمّ المحلّيّ بنفس المعرّف، وإلّا
      // بقي الشيكُ محلّيّاً ولم يره جهازٌ آخر.
      await ClientWriteInterceptor.createCommercialPaper(
        paperNumber: c.number,
        type: 'cheque',
        direction: 'received',
        partyId: v.partyId ?? 0,
        amount: c.amount,
        issueDate: DateTime.now(),
        dueDate: dueDate,
        bankName: bank,
        accountNumber: null,
        notes: notes,
        globalId: gid,
        drawerAccountId: c.drawerAccountId,
        drawerName: c.drawer.isEmpty ? null : c.drawer,
        allocations: split.take(c.amount),
        onAllocation: onAllocation,
      );

      final paperId = await cpRepo.createPaper(
        sourceVoucherId: voucherRowId > 0 ? voucherRowId : null,
        paperNumber: c.number,
        type: 'cheque',
        direction: 'received',
        partyId: v.partyId ?? 0,
        amount: c.amount,
        issueDate: DateTime.now(),
        dueDate: dueDate,
        bankName: bank,
        notes: notes,
        globalId: gid,
      );
      written.add((paperGid: gid, amount: c.amount));
      // E-fix ٢ (v186) — الساحبُ في عموده لا في الملاحظة وحدَها.
      if (c.drawerAccountId != null || c.drawer.isNotEmpty) {
        await cpRepo.setPaperDrawer(paperId,
            accountId: c.drawerAccountId,
            name: c.drawer.isEmpty ? null : c.drawer);
      }

      // 🔴 **الإيداعُ انتقالٌ بقيده لا وسمٌ عند الإنشاء.** المحرّكُ يُنشئ
      //    الورقةَ عند `pending` ويقيّد أوراقَ القبض؛ والإيداعُ حالةٌ تاليةٌ
      //    لها قيدُها. وزيفُ الحالة عند الإنشاء كان يُظهر الشيكَ مودعاً
      //    ولا قيدَ يقابله.
      if (v.depositImmediately) {
        await cpRepo.updatePaperStatus(
          paperId,
          'deposited',
          changedBy: ref.read(authProvider).user?.id,
          notes: tr('إيداعٌ فوريٌّ من سند القبض {voucherNumber}', {'voucherNumber': voucherNumber}),
        );
      }
    }
    return written;
  }

  /// يعيد نصَّ الخطأ إن حُفظ السندُ وتعذّر توزيعُه: الاستمارةُ تُجدَّد في
  /// الحالين، فإعادةُ «اعتماد» على سندٍ محفوظ تكتبه مرّتين.
  Future<String?> _recordAllocations(
    VoucherSubmission v,
    String voucherNumber,
    double netAmount,
    int voucherRowId,
    int docSafeId,
    List<AllocationCheque> cheques, {
    required bool interceptedByServer,
  }) async {
    if (v.partyId == null) return null;
    if (interceptedByServer) {
      // ⚠️ راجع رأسَ الملفّ: وزّعه المضيف، والمعرّفاتُ المحلّيّةُ تتصادم مع معرّفاته.
      return null;
    }
    if (v.allocations.isEmpty) return null;
    try {
      await recordReceiptAllocations(
        ref.read(databaseProvider),
        ReceiptAllocationSave(
            voucherRowId: voucherRowId,
            voucherNumber: voucherNumber,
            date: v.date,
            amount: netAmount,
            method: v.method,
            safeId: docSafeId,
            partyId: v.partyId,
            userId: ref.read(authProvider).user?.id,
            allocations: v.allocations,
            cheques: cheques,
        ),
      );
      return null;
    } catch (e) {
      return tr('حُفظ السند لكن تعذّر توزيع الفواتير: {p0}', {'p0': e});
    }
  }

  /// يُغلق الاستمارةَ إن كانت مدفوعةً، وإلّا يُجدّدُها نظيفةً.
  void _finish() {
    if (!mounted) return;
    _partyId = null;
    _attempt.done();
    ref.invalidate(voucherOpenInvoicesProvider);
    if (finishVoucherSave(context)) setState(() => _formEpoch++);
  }

  void _toast(String message, ToastType type) {
    if (!mounted) return;
    AppToast.show(context, message, type: type);
  }
}
