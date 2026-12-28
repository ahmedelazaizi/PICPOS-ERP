// «سند مالي للعميل» من البيع السريع: صرفٌ أو قبضٌ مستقلٌّ عن السلة.
//
// النافذةُ تعرض وتُرسل فقط. الصلاحيةُ والورديةُ والدرجُ والرصيدُ تُفحص حيث يُكتب
// السند (`PosCustomerPaymentRules` · `PosCustomerReceiptRules`)، والأرقامُ هنا لقطة.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/i18n/tr.dart';
import '../../../../core/permissions/permission_codes.dart';
import '../../../../core/utils/financial_utils.dart';
import '../../../../core/utils/number_utils.dart';
import '../../../../core/utils/uuid_v7.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../../../data/providers/providers.dart';
import '../../../../domain/models/party_balance_breakdown.dart';
import '../../../../services/cash_drawer_voucher_trigger.dart';
import '../../../../services/customer_refund_service.dart';
import '../../../../services/pos_customer_payment_rules.dart';
import '../../../../services/pos_customer_receipt_rules.dart';
import '../../../../services/pos_payment_mode.dart';
import '../../../../services/pos_receipt_mode.dart';
import '../../../../services/voucher_allocation_reply.dart';
import '../../../../services/voucher_allocation_save.dart';
import '../../../pos/providers/cart_controller.dart';
import '../../../treasury_picpos/voucher_safe_choices.dart';
import '../../../treasury_picpos/widgets/receipt_dialog_allocations.dart';
import '../../../treasury_picpos/widgets/receipt_dialog_print.dart';
import '../../../widgets/permission_guard.dart';
import '../customer/pos_customer_search.dart';
import 'qs_voucher_view.dart';

class QsCustomerVoucherDialog extends ConsumerStatefulWidget {
  const QsCustomerVoucherDialog({
    super.key,
    required this.till,
    required this.canPay,
    required this.canReceive,
    this.receiptApproved = false,
    this.party,
  }) : assert(canPay || canReceive);

  final ReceiptPosMode till;

  /// تبويبُ من لا يملك صلاحيتَه لا يظهر.
  final bool canPay;
  final bool canReceive;

  /// وافق المديرُ على القبض عند فتح النافذة، فلا يُسأل ثانيةً عند الاعتماد.
  final bool receiptApproved;

  /// عميلُ السلة المسجَّل، إن وُجد.
  final Party? party;

  @override
  ConsumerState<QsCustomerVoucherDialog> createState() =>
      _QsCustomerVoucherDialogState();
}

class _QsCustomerVoucherDialogState
    extends ConsumerState<QsCustomerVoucherDialog> {
  /// سندٌ واحدٌ لكلّ نافذة: كلُّ إعادةٍ منها تحمل المعرّفَ نفسه.
  final _globalId = UuidV7.generate();
  final _allocations = ReceiptDialogAllocations();
  final _search = TextEditingController();
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  final _reference = TextEditingController();
  late final _payments = PosPaymentMode(widget.till);

  late bool _paying;
  String _method = 'cash';
  SafeData? _safe;
  Party? _party;
  PartyBalanceBreakdown? _balance;
  List<Party> _parties = const [];
  bool _saving = false;

  /// أُرسل السندُ ولم يُعرف مصيرُه: تُقفل الحقول، فالإعادةُ للسند نفسه.
  bool _unconfirmed = false;

  /// قُيّد المال: ما يفشل بعده (سجلّ، طباعة) لا يُعرض «لم يُحفظ».
  bool _saved = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final party = widget.party;
    _paying = widget.canPay &&
        (!widget.canReceive || party == null || party.balance <= 0);
    _safe = widget.till.drawer;
    // يبقي القائمةَ حيّةً طوال عمر النافذة (المزوّد `autoDispose`).
    ref.listenManual<AsyncValue<List<Party>>>(
      allPartiesProvider,
      (_, next) {
        if (mounted) setState(() => _parties = next.value ?? _parties);
      },
      fireImmediately: true,
    );
    if (party != null && _accepts(party)) _pick(party);
  }

  @override
  void dispose() {
    _allocations.dispose();
    _search.dispose();
    _amount.dispose();
    _reason.dispose();
    _reference.dispose();
    super.dispose();
  }

  bool _accepts(Party p) =>
      _paying ? _payments.acceptsParty(p) : widget.till.acceptsParty(p);

  double get _value => FinancialUtils.writerRound(
      NumberUtils.tryParseLocale(_amount.text) ?? 0);

  Future<void> _pick(Party? party) async {
    _party = party;
    _balance = null;
    _error = null;
    _search.clear();
    if (mounted) setState(() {});
    if (party == null) return;
    try {
      final balance =
          await ref.read(databaseProvider).customerRefundBreakdown(party.id);
      if (mounted && _party?.id == party.id) {
        setState(() => _balance = balance);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _switch(bool paying) {
    if (paying == _paying) return;
    setState(() {
      _paying = paying;
      _error = null;
      if (_party != null && !_accepts(_party!)) {
        _party = null;
        _balance = null;
      }
    });
  }

  List<SafeData> _safes(List<SafeData> all) => voucherSafesForMethod(
      _method, widget.till.safesFor(_method, all), (s) => s.safeType);

  /// ما يمنع الصرف بأرقام هذا الجهاز. على جهاز العميل قد تكون الأرقامُ قديمة،
  /// فتُعرض تنبيهاً والمضيفُ يحكم.
  String? get _shortage {
    if (!_paying) return null;
    final need = FinancialUtils.toMinorUnits(_value);
    final available = _balance?.availableForRefund;
    if (available != null && need > FinancialUtils.toMinorUnits(available)) {
      return tr('الرصيد الدائن المتاح للصرف {p0} فقط.',
          {'p0': qsMoney(available)});
    }
    final safe = _safe;
    if (safe != null &&
        safe.safeType == 'cash' &&
        need > FinancialUtils.toMinorUnits(safe.balance)) {
      return tr('رصيد الصندوق لا يكفي: المتاح {p0}.',
          {'p0': qsMoney(safe.balance)});
    }
    return null;
  }

  String? _missing() {
    if (_party == null) return tr('اختر عميلاً مسجَّلاً');
    if (_value <= 0) return tr('أدخل مبلغاً أكبر من صفر');
    if (_safe == null) return tr('الرجاء اختيار الخزينة');
    if (_paying && _reason.text.trim().isEmpty) {
      return tr('اكتب سبب الصرف');
    }
    return null;
  }

  String _describe(String fallback) {
    final text = _reason.text.trim();
    final reference = _reference.text.trim();
    return [
      text.isEmpty ? fallback : text,
      if (reference.isNotEmpty) tr('مرجع: {p0}', {'p0': reference}),
    ].join(' | ');
  }

  Future<void> _confirm({bool print = false}) async {
    if (_saving) return;
    final missing = _missing();
    if (missing != null) {
      setState(() => _error = missing);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (!await _permitted() || !mounted) return;
      if (_paying) {
        await _pay(print);
      } else {
        await _receive(print);
      }
    } catch (e) {
      if (!mounted) return;
      final why = '$e'.replaceFirst(RegExp(r'^(Exception|Bad state):\s*'), '');
      if (_saved) {
        Navigator.pop(context);
        AppToast.show(context,
            tr('حُفظ السند وتعذّر إكمال ما بعده: {e}', {'e': why}),
            type: ToastType.warning);
        return;
      }
      setState(() {
        if (e is PosReceiptUnconfirmed || e is PosPaymentUnconfirmed) {
          _unconfirmed = true;
          _error = const PosPaymentUnconfirmed().toString();
          return;
        }
        // المضيفُ بحث عن السند ورفض: لم يُقيَّد. ورفضُ البوّابة يسبق البحث.
        if (e is PosPaymentRejected && e.code != kPosPaymentDenied) {
          _unconfirmed = false;
        }
        _error = _unconfirmed
            ? tr('لم يتأكد حفظ السند بعد: {e}', {'e': why})
            : tr('لم يُحفظ السند: {e}', {'e': why});
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// المنحُ المشروط يطلب موافقةَ المدير عند الاعتماد لا عند الفتح.
  Future<bool> _permitted() async => _paying
      ? ensurePermission(ref, context, PermissionCodes.customerRefund,
          actionName: tr('سند صرف للعميل'))
      : widget.receiptApproved ||
          await ensurePermission(
              ref, context, PermissionCodes.posCustomerReceipt,
              actionName: tr('سند قبض من البيع السريع'));

  Future<void> _openFiscalPeriod() async {
    if (ref.read(isClientModeProvider)) return;
    await ref
        .read(accountingServiceProvider)
        .ensureOpenFiscalPeriod(DateTime.now());
  }

  Future<void> _pay(bool print) async {
    final party = _party!;
    final description = _describe('');
    await _openFiscalPeriod();
    final paid = await _payments.save(
      ref.read(databaseProvider),
      amount: _value,
      partyId: party.id,
      safeId: _safe!.id,
      reason: _reason.text.trim(),
      description: description,
      globalId: _globalId,
    );
    _saved = true;
    await _log(paid.voucherNumber);
    await _finish(
      number: paid.voucherNumber,
      description: description,
      print: print,
      saved: () => AppToast.show(
          context,
          paid.voucherNumber.isEmpty
              ? tr('تم حفظ سند الصرف بنجاح')
              : tr('تم حفظ سند الصرف رقم {p0}', {'p0': paid.voucherNumber})),
    );
  }

  Future<void> _receive(bool print) async {
    final db = ref.read(databaseProvider);
    final party = _party!;
    final safeId = _safe!.id;
    final amount = _value;
    final description =
        _describe(tr('تحصيل من عميل: {p0}', {'p0': party.name}));
    final scope = await widget.till.verify(
      db,
      partyId: party.id,
      safeId: safeId,
      category: 'customer_payment',
      amount: amount,
      discount: 0,
    );
    final treasury = ref.read(treasuryRepositoryProvider);
    final allocation = _allocations.prepare(
      partyId: party.id,
      safeId: safeId,
      userId: widget.till.userId,
      amount: amount,
      method: _method,
      voucherNumber: '',
      voucherRowId: 0,
    );
    await preflightReceiptAllocations(treasury, allocation.preflight);
    VoucherAllocationReply? hostReply;
    final rowId = await widget.till.save(
      db,
      treasury,
      scope: scope,
      amount: amount,
      partyId: party.id,
      safeId: safeId,
      description: description,
      globalId: _globalId,
      allocations: allocation.allocations,
      method: _method,
      onAllocation: (reply) => hostReply = reply,
    );
    _saved = true;
    final client = ref.read(isClientModeProvider);
    final number = await savedVoucherNumber(db, _globalId,
        wait: client && print ? const Duration(seconds: 6) : Duration.zero);
    await _log(number ?? '');
    if (rowId > 0 && allocation.allocations.isNotEmpty) {
      // عند فشل التوزيع تُغلق النافذةُ برسالةٍ تقول إن السند محفوظ.
      if (!await finishReceiptDialogAllocations(
          mounted ? context : null,
          db,
          allocation.withVoucherRowId(rowId,
              voucherNumber: number ?? 'RV-$rowId'))) {
        return;
      }
    }
    await _finish(
      number: number ?? '',
      description: description,
      print: print,
      saved: () => showVoucherSaved(context, tr('تم حفظ سند القبض بنجاح'),
          allocation: hostReply),
    );
  }

  Future<void> _log(String number) async {
    final user = ref.read(authProvider).user;
    final logged = {'p0': number, 'p1': qsMoney(_value)};
    try {
      await ref.read(activityLogRepositoryProvider).logActivity(
            userId: user?.id,
            userName: user?.displayName ?? tr('مجهول'),
            action: _paying ? 'payment' : 'receipt',
            entityType: 'payment',
            description: _paying
                ? tr('سند صرف لعميل من البيع السريع رقم {p0} بمبلغ {p1}', logged)
                : tr('سند قبض من البيع السريع رقم {p0} بمبلغ {p1}', logged),
            amount: _value,
          );
    } catch (e) {
      debugPrint('[QsVoucher] activity log failed: $e');
    }
  }

  /// بعد الحفظ: الدرجُ والطباعةُ ثم إغلاقُ النافذة. فشلُهما لا يُلغي السند.
  Future<void> _finish({
    required String number,
    required String description,
    required bool print,
    required VoidCallback saved,
  }) async {
    String? notice;
    if (mounted && _method == 'cash') {
      unawaited(openDrawerAfterCashVoucher(ref, context));
    }
    if (print && number.isEmpty) {
      notice = tr(
          'حُفظ السند ولم يصل رقمه بعد، فلم يُطبع. اطبعه من سجل السندات.');
    } else if (print && mounted) {
      try {
        await printSavedVoucher(
          ref,
          voucherType: _paying ? 'payment' : 'receipt',
          printMode: 'thermal',
          voucherNumber: number,
          amount: _value,
          discount: 0,
          party: _party,
          description: description,
          safeName: _safe?.name,
          employeeName: ref.read(authProvider).user?.displayName,
        );
      } catch (e) {
        notice = tr('حُفظ السند وتعذّرت طباعته: {e}', {'e': e});
      }
    }
    if (!mounted) return;
    Navigator.pop(context);
    if (notice == null) {
      saved();
    } else {
      AppToast.show(context, notice, type: ToastType.warning);
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = [
      ...?ref.watch(scopedSafesProvider).value?.whereType<SafeData>(),
    ];
    final safes = _safes(all);
    _safe = voucherSelectedSafe(safes, _safe);
    final party = _party;
    final value = _value;
    final balance = _balance?.balance;
    final expected =
        balance == null ? null : balance + (_paying ? value : -value);
    final shortage = _shortage;
    final blocked = shortage != null && !ref.watch(isClientModeProvider);
    final locked = _saving || _unconfirmed;
    final cartTotal =
        ref.watch(cartControllerProvider.select((c) => c.total));

    return PopScope(
      canPop: !locked,
      child: QsVoucherFrame(
        busy: _saving,
        onCancel: _saving ? null : () => Navigator.pop(context),
        onConfirm: _saving || blocked ? null : _confirm,
        onConfirmAndPrint:
            _saving || blocked ? null : () => _confirm(print: true),
        children: [
          ExcludeFocus(
            excluding: locked,
            child: AbsorbPointer(
              absorbing: locked,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  QsVoucherTabs(
                    paying: _paying,
                    canPay: widget.canPay,
                    canReceive: widget.canReceive,
                    onChanged: _switch,
                  ),
                  const SizedBox(height: 14),
                  QsVoucherLabel(tr('عميل مسجل *')),
                  if (party != null)
                    QsVoucherCustomer(party: party, onClear: () => _pick(null))
                  else
                    QsVoucherCustomerSearch(
                      controller: _search,
                      results: _found(),
                      onChanged: () => setState(() {}),
                      onPicked: _pick,
                    ),
                  if (party != null) ...[
                    const SizedBox(height: 10),
                    QsVoucherBalance(balance: balance),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            QsVoucherLabel(tr('المبلغ {p0} *',
                                {'p0': AppConstants.currencySymbolEn})),
                            TextField(
                              key: const Key('qs_voucher_amount'),
                              controller: _amount,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: InputDecoration(
                                hintText: tr('المبلغ'),
                                border: const OutlineInputBorder(),
                              ),
                              onChanged: (_) => setState(() => _error = null),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            QsVoucherLabel(tr('وسيلة الدفع')),
                            DropdownButtonFormField<String>(
                              key: const Key('qs_voucher_method'),
                              initialValue: _method,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                  border: OutlineInputBorder()),
                              items: [
                                DropdownMenuItem(
                                    value: 'cash', child: Text(tr('نقدي'))),
                                DropdownMenuItem(
                                    value: 'bank',
                                    child: Text(tr('تحويل بنكي'))),
                              ],
                              onChanged: (v) => setState(() {
                                _method = v ?? _method;
                                _safe = widget.till.defaultSafe(_method, all);
                              }),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  QsVoucherLabel(tr('الحساب / الصندوق')),
                  DropdownButtonFormField<int>(
                    key: ValueKey('qs_voucher_safe:$_method:${_safe?.id}'),
                    initialValue: _safe?.id,
                    isExpanded: true,
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      helperText: safes.isEmpty
                          ? tr('لا توجد خزينة مناسبة لطريقة الدفع')
                          : null,
                    ),
                    items: [
                      for (final s in safes)
                        DropdownMenuItem(
                          value: s.id,
                          child: Text(trData(s.name),
                              overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (id) => setState(() =>
                        _safe = safes.where((s) => s.id == id).firstOrNull),
                  ),
                  const SizedBox(height: 14),
                  QsVoucherLabel(
                      _paying ? tr('السبب / البيان *') : tr('البيان')),
                  TextField(
                    key: const Key('qs_voucher_reason'),
                    controller: _reason,
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      hintText: _paying ? tr('مثال: تسوية رصيد العميل') : null,
                    ),
                    onChanged: (_) => setState(() => _error = null),
                  ),
                  const SizedBox(height: 14),
                  QsVoucherLabel(tr('مرجع العملية (عند الحاجة)')),
                  TextField(
                    key: const Key('qs_voucher_reference'),
                    controller: _reference,
                    decoration:
                        const InputDecoration(border: OutlineInputBorder()),
                  ),
                  if (!_paying && party != null)
                    ReceiptDialogAllocationSection(
                      partyId: party.id,
                      amount: value,
                      allocations: _allocations,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          QsVoucherNote.warning(tr(
              'الاعتماد يتطلب صلاحية ووردية مفتوحة ورصيداً كافياً للصرف. الفاتورة المفتوحة ({p0}) تبقى مستقلة.',
              {'p0': qsMoney(cartTotal)})),
          if (party != null && value > 0) ...[
            const SizedBox(height: 14),
            QsVoucherNote.info([
              _paying
                  ? tr('صرف إلى {p0}', {'p0': party.name})
                  : tr('قبض من {p0}', {'p0': party.name}),
              tr('المبلغ: {p0}', {'p0': qsMoney(value)}),
              if (expected != null)
                tr('الرصيد المتوقع: {p0}', {'p0': qsBalance(expected)}),
              tr('لم يُسجَّل السند بعد، ولن تتغيّر السلة.'),
            ].join('\n')),
          ],
          if (_error != null || shortage != null) ...[
            const SizedBox(height: 14),
            QsVoucherNote.error(_error ?? shortage!),
          ],
        ],
      ),
    );
  }

  List<Party> _found() {
    if (_search.text.trim().isEmpty) return const [];
    return _parties
        .where(_accepts)
        .where(posCustomerMatcher(ref, _search.text))
        .take(6)
        .toList();
  }
}
