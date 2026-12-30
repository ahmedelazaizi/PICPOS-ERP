// دورةُ مسوّدة مرتجع المبيعات — J2 (قرارُ المالك).
//
// • «حفظ مسودة» ← صفٌّ في `return_drafts` فقط: لا مخزونَ ولا قيدَ ولا
//   خزينةَ ولا رقمَ مستند (الرقمُ يُولَّد عند الترحيل — بلا فجوات).
// • «مراجعة واعتماد» (صلاحيةُ `sales_return_approve`) ← `processReturn`
//   القائمُ نفسُه كاملاً: التأكيدُ ← موافقةُ المدير ← [حفظُ المسوّدة] ←
//   `runWithOpenShiftPrompt` ← المزوّد ← المستودع. ثمّ يُختَم الصفُّ «معتمد».
//   واعتمادٌ مباشرٌ من استمارةٍ جديدة = حفظُ مسوّدةٍ + ترحيلُها بخطوةٍ واحدة؛
//   وإن لم يقع الترحيلُ حُذفت المسوّدةُ التي وُلدت في هذه الخطوة وحدَها.
part of 'sales_returns_picpos_screen.dart';

mixin _SalesReturnsPicposDrafts on ConsumerState<SalesReturnsPicposScreen> {
  // Provided by _SalesReturnsPicposLogic / the State at composition time.
  Future<bool> processReturn({Future<bool> Function()? beforePost});
  TextEditingController get returnReasonController;
  String get selectedReasonCategory;
  set selectedReasonCategory(String value);

  /// المسوّدةُ المفتوحة — `null` لاستمارةٍ لم تُحفَظ بعد.
  int? _draftId;
  bool _savingDraft = false;

  /// يفتح مسوّدةَ [SalesReturnsPicposScreen.draftId] (ثمّ يعتمدها متى طُلب).
  Future<void> openDraftOnStart() async {
    final id = widget.draftId;
    if (id == null) return;
    final repo = ref.read(returnDraftsRepositoryProvider);
    try {
      final draft = await repo.getDraft(id);
      if (draft == null || !draft.isDraft) {
        if (mounted) {
          AppToast.show(context, tr('المسودة غير متاحة — ربما اعتُمدت أو حُذفت'),
              type: ToastType.warning);
        }
        return;
      }
      final invoice = await repo.getSalesInvoice(draft.originalInvoiceId);
      if (invoice == null) {
        if (mounted) {
          AppToast.show(context, tr('الفاتورة الأصلية للمسودة غير موجودة'),
              type: ToastType.error);
        }
        return;
      }
      final ok = await ref.read(salesReturnProvider.notifier).loadDraft(
            invoice: invoice,
            quantities: draft.quantities,
            isFullReturn: draft.isFullReturn,
            isDamaged: draft.isDamaged,
          );
      if (!mounted || !ok) return;
      setState(() {
        _draftId = draft.id;
        final category = draft.reasonCategory ?? '';
        selectedReasonCategory =
            AppConstants.returnReasonCategories.contains(category)
                ? category
                : '';
        returnReasonController.text = draft.reason ?? '';
      });
      if (widget.approveOnOpen) await approveReturn();
    } catch (e, stack) {
      if (mounted) AppErrorHandler.handle(context, e, stack);
    }
  }

  /// هل يملك المستخدمُ «مراجعة واعتماد»؟
  bool get canApproveReturn =>
      watchReturnPermission(ref, PermissionCodes.salesReturnApprove);

  /// صورةُ المسوّدة من حالة الاستمارة — أو `null` مع تنبيهٍ يقول ما ينقص.
  ReturnDraftInput? _draftInput() {
    final state = ref.read(salesReturnProvider);
    final notifier = ref.read(salesReturnProvider.notifier);
    final invoice = state.selectedInvoice;
    if (invoice == null) return null;
    if (!state.returnQuantities.values.any((q) => q > 0)) {
      AppToast.show(context, tr('يرجى تحديد كمية للإرجاع'),
          type: ToastType.warning);
      return null;
    }
    // نفسُ سقف المستودع (`processSalesReturn`): المرتجَعُ ≤ المتاح.
    for (final item in state.invoiceItems) {
      final qty = state.returnQuantities[item.id] ?? 0;
      final available =
          item.quantity - (state.previouslyReturnedQty[item.id] ?? 0);
      if (qty > available + 0.001) {
        AppToast.show(
          context,
          tr('الكمية تتجاوز المتاح ({p0})', {'p0': available}),
          type: ToastType.error,
        );
        return null;
      }
    }
    final total = notifier.calculateReturnTotal();
    var tax = 0.0;
    for (final item in state.invoiceItems) {
      final qty = state.returnQuantities[item.id] ?? 0;
      if (qty > 0 && item.quantity > 0) {
        tax += item.taxAmount * (qty / item.quantity);
      }
    }
    final split = SalesReturnRefundSplit.from(
      invoiceTotal: invoice.total,
      openRemaining: state.openDebt,
      paymentMethod: invoice.paymentMethod,
      cashPaid: invoice.cashPaid,
      bankPaid: invoice.bankPaid,
      totalReturn: total,
      hasCustomer: invoice.customerId != null,
      invoiceRoundingAdjustment: invoice.roundingAdjustment,
    );
    return ReturnDraftInput(
      id: _draftId,
      kind: ReturnDraftKind.sales,
      originalInvoiceId: invoice.id,
      quantities: Map<int, double>.from(state.returnQuantities),
      partyId: invoice.customerId,
      branchId: invoice.branchId,
      warehouseId: invoice.warehouseId,
      reason: returnReasonController.text.trim(),
      reasonCategory: selectedReasonCategory,
      isFullReturn: state.isFullReturn,
      isDamaged: state.isDamaged,
      subtotal: total - tax,
      tax: tax,
      total: total,
      settlement: settlementFromParts(
        balance: split.arRefund,
        cash: split.cashRefund,
        bank: split.bankRefund,
      ),
      userId: ref.read(authProvider).user?.id,
    );
  }

  /// «حفظ مسودة» — يعيد معرّفَ المسوّدة أو `null` إن لم تُحفَظ.
  Future<int?> saveDraft({bool silent = false}) async {
    if (_savingDraft) return null;
    final input = _draftInput();
    if (input == null) return null;
    setState(() => _savingDraft = true);
    try {
      final id =
          await ref.read(returnDraftsRepositoryProvider).saveDraft(input);
      if (!mounted) return id;
      setState(() => _draftId = id);
      ref.invalidate(salesReturnRecordsProvider);
      if (!silent) {
        AppToast.show(context, tr('تم حفظ المسودة — لم يتحرّك مخزونٌ ولا قيد'),
            type: ToastType.success);
      }
      return id;
    } catch (e, stack) {
      if (mounted && !silent) AppErrorHandler.handle(context, e, stack);
      return null;
    } finally {
      if (mounted) setState(() => _savingDraft = false);
    }
  }

  /// الاعتمادُ يفصل عن ردّ المبلغ (قرار المحاسب، البند 8): «اعتماد وصرف نقدي
  /// الآن» (متاحٌ مع وردية مفتوحة على هذا الدرج، بتأكيدٍ صريح) أو «اعتماد
  /// كمستحق للعميل» بلا نقد. `null` = أُلغي.
  Future<ReturnRefundMode?> _chooseApprovalMode() async {
    final state = ref.read(salesReturnProvider);
    final invoice = state.selectedInvoice;
    if (invoice == null) return null;
    final total = ref.read(salesReturnProvider.notifier).calculateReturnTotal();
    final cash = SalesReturnRefundSplit.from(
      invoiceTotal: invoice.total,
      openRemaining: state.openDebt,
      paymentMethod: invoice.paymentMethod,
      cashPaid: invoice.cashPaid,
      bankPaid: invoice.bankPaid,
      totalReturn: total,
      hasCustomer: invoice.customerId != null,
      invoiceRoundingAdjustment: invoice.roundingAdjustment,
    ).cashRefund;
    final userId = ref.read(authProvider).user?.id;
    var hasShift = false;
    try {
      hasShift = userId != null &&
          await ref.read(treasuryRepositoryProvider).getCurrentOpenShift(userId) !=
              null;
    } catch (_) {}
    final canSeeFigures = await ref.read(
      screenFiguresVisibilityProvider(ScreenId.salesReturns).future,
    );
    if (!mounted) return null;
    final amountLabel = canSeeFigures
        ? cash.toStringAsFixed(AppConstants.decimalPlaces)
        : maskedFinancialFigure;
    final canPayNow = cash <= 0 || hasShift;
    final canDefer = invoice.customerId != null;
    final mode = await showDialog<ReturnRefundMode>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(tr('اختر طريقة اعتماد المرتجع')),
          content: Text(canPayNow
              ? tr('الاعتماد لا يصرف المبلغ إلا إن اخترت الصرف النقدي الآن.')
              : tr('الصرف النقدي الآن يتطلب وردية مفتوحة على هذا الدرج.')),
          actions: [
            TextButton(
              key: const Key('approval_cancel'),
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('إلغاء')),
            ),
            if (canDefer)
              ElevatedButton(
                key: const Key('approval_deferred'),
                onPressed: () => Navigator.pop(ctx, ReturnRefundMode.deferred),
                child: Text(tr('اعتماد كمستحق للعميل')),
              ),
            if (canPayNow)
              ElevatedButton(
                key: const Key('approval_pay_now'),
                onPressed: () => Navigator.pop(ctx, ReturnRefundMode.immediate),
                child: Text(tr('اعتماد وصرف نقدي الآن')),
              ),
          ],
        ),
      ),
    );
    if (mode != ReturnRefundMode.immediate || cash <= 0 || !mounted) {
      return mode;
    }
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          content: Text(
              tr('اعتماد وصرف {p0} من صندوق الكاشير؟', {'p0': amountLabel})),
          actions: [
            TextButton(
              key: const Key('approval_pay_now_no'),
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('إلغاء')),
            ),
            ElevatedButton(
              key: const Key('approval_pay_now_yes'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('تأكيد')),
            ),
          ],
        ),
      ),
    );
    return sure == true ? mode : null;
  }

  /// «اعتماد كمستحق للعميل»: المرتجع يُرحَّل بلا صرف (`deferred`) ولا وردية.
  /// المسار القائم (`processReturn`) لا يمرّر وضع الردّ، فيُستدعى المستودعُ
  /// هنا بعد ضوابطه نفسِها: حدُّ موافقة المدير ثم حفظ المسوّدة ثم الختم.
  Future<void> _approveDeferred() async {
    final state = ref.read(salesReturnProvider);
    final invoice = state.selectedInvoice;
    if (invoice == null) return;
    final repo = ref.read(returnDraftsRepositoryProvider);
    final returns = ref.read(returnsRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    final notifier = ref.read(salesReturnProvider.notifier);
    final reason = returnReasonController.text.trim();
    final total = notifier.calculateReturnTotal();
    final auth = ref.read(authProvider);
    final hadDraft = _draftId != null;
    try {
      final threshold = await loadReturnApprovalThreshold(() =>
          ref.read(settingValueReaderProvider)('return_approval_threshold'));
      if (threshold > 0 && total > threshold && mounted) {
        final approved = await requestManagerApproval(context,
            actionName: tr('اعتماد مرتجع بقيمة {p0}',
                {'p0': total.toStringAsFixed(AppConstants.decimalPlaces)}));
        if (!approved) return;
      }
      if (!mounted) return;
      final draftId = await saveDraft(silent: true);
      if (draftId == null && hadDraft) return;
      final ok = await returns.processSalesReturn(
        invoice: invoice,
        returnQuantities: state.returnQuantities,
        productCache: state.productCache,
        reason: reason,
        userId: auth.user?.id ?? 1,
        userName: auth.user?.displayName ?? 'User',
        isFullReturn: state.isFullReturn,
        isDamaged: state.isDamaged,
        refundMode: ReturnRefundMode.deferred,
      );
      if (ok && draftId != null) {
        final draft = await repo.getDraft(draftId);
        if (draft != null) await repo.markPosted(draft);
      } else if (!ok && !hadDraft && draftId != null) {
        await repo.deleteDraft(draftId);
      }
      container.invalidate(salesReturnRecordsProvider);
      if (!ok) return;
      returnReasonController.clear();
      if (!mounted) return;
      _draftId = null;
      notifier.resetForm();
      await notifier.loadInvoices();
      AppToast.show(
          context, tr('تم اعتماد المرتجع كمستحق للعميل — لم يخرج نقد'),
          type: ToastType.success);
      if (widget.popOnDone) {
        Navigator.of(context).pop(
          ReturnFormResult(originalInvoiceId: invoice.id, posted: true),
        );
      }
    } catch (e, stack) {
      if (mounted) AppErrorHandler.handle(context, e, stack);
    }
  }
  /// «مراجعة واعتماد» — يحفظ المسوّدةَ ثمّ يرحّلها بالمسار القائم.
  Future<void> approveReturn() async {
    if (!readReturnPermission(ref, PermissionCodes.salesReturnApprove)) {
      AppToast.show(context, tr('لا تملك صلاحية «مراجعة واعتماد» المرتجع'),
          type: ToastType.error);
      return;
    }
    final mode = await _chooseApprovalMode();
    if (mode == null) return;
    if (mode == ReturnRefundMode.deferred) {
      await _approveDeferred();
      return;
    }
    final invoiceId = ref.read(salesReturnProvider).selectedInvoice?.id;
    final hadDraft = _draftId != null;
    // يُحفَظ قبل الترحيل: الشاشةُ قد تُغلَق أثناءه و`ref` بعد ذلك يرمي، فلا
    // يُختَم الصفُّ (كان يبقى «مسودة» بجانب مرتجعٍ مرحَّل).
    final repo = ref.read(returnDraftsRepositoryProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    int? draftId;
    final posted = await processReturn(beforePost: () async {
      draftId = await saveDraft(silent: true);
      // مسوّدةٌ قائمةٌ لم تُحدَّث لا تُرحَّل بحالةٍ تخالف ما حُفظ؛ أمّا
      // الاستمارةُ الجديدة فالمسوّدةُ فيها سجلٌّ لا شرطٌ للترحيل.
      return draftId != null || !hadDraft;
    });
    if (posted) {
      if (draftId != null) {
        try {
          final draft = await repo.getDraft(draftId!);
          if (draft != null) await repo.markPosted(draft);
        } catch (e) {
          debugPrint('[J2] mark sales draft posted failed: $e');
        }
      }
      container.invalidate(salesReturnRecordsProvider);
      if (!mounted) return;
      _draftId = null;
      if (widget.popOnDone && invoiceId != null) {
        Navigator.of(context).pop(
          ReturnFormResult(originalInvoiceId: invoiceId, posted: true),
        );
      }
    } else if (!hadDraft && draftId != null) {
      // الترحيلُ لم يقع: المسوّدةُ التي وُلدت في هذه الخطوة تُحذَف.
      try {
        await repo.deleteDraft(draftId!);
      } catch (_) {}
      container.invalidate(salesReturnRecordsProvider);
      if (mounted) setState(() => _draftId = null);
    }
  }
}
