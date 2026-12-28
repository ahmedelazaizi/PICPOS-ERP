part of 'picpos_pos_screen.dart';

/// Exchange mode: entering, damaged-lines prompt, cancelling and saving.
extension _PicPosExchangeOps on _PicPosOperations {
  /// يفتح وضعَ الاستبدال: نفسُ مُحدِّد الفاتورة ومحرِّرِ الأسطر، يليهما وسمُ
  /// العيب لكلِّ سطر.
  ///
  /// **وبخلاف `_showQuickReturn` لا يحذّر من سلّةٍ عامرة:** السلّةُ هنا هي
  /// سلّةُ البديل، فامتلاؤها هو الحالةُ المقصودةُ لا تعارضاً.
  Future<void> _showExchange() async {
    // الاستبدالُ شاشةٌ مستقلّةٌ بثلاث لوحات (المُرجَع · البديل · الملخّص) —
    // `openExchangeScreen` يفحص `pos_exchange` ثم `sales_return_create`
    // ويُنفّذ العمليةَ الذرّيةَ عبر `processExchange` ويطبع الإيصال. وضعُ
    // الاستبدال داخل السلّة (أدناه) لم يعد يُدخَل من أيّ زرّ؛ يبقى كودُه
    // مؤقّتاً لحين حذفه في تنظيفٍ لاحق لأنه يمسّ ملفّات الدفع/اللوحة.
    if (!mounted) return;
    final done = await openExchangeScreen(context, ref);
    if (!mounted) return;
    if (done) {
      setState(() => selectedIndex = null);
      barcodeController.clear();
    }
    _refocusScanner();
  }

  /// يُنهي وضعَ الاستبدال — **ويُفرّغ الشقَّين معاً**.
  ///
  /// **ولماذا تُفرَّغ سلّةُ البديل كذلك:** أصنافُها أُضيفت بوصفها بديلاً عن
  /// مرتجَعٍ مختار. وإبقاؤها بعد زوال الوضع يحوّلها صامتاً إلى سلّةِ بيعٍ
  /// عاديّة، فيبيع الكاشيرُ البديلَ بثمنٍ كاملٍ ولم يُرتجَع شيءٌ أصلاً — نصفُ
  /// استبدالٍ يُحفظ بالخطأ. والمخرجُ الوحيدُ إلى هنا هو `ESC`/«مسح الكل» خلف
  /// تأكيدٍ صريحٍ يقول إن السلّة ستُفرَّغ، فلا مسحَ صامت.
  ///
  /// ويُنادى كذلك بعد الحفظ الناجح — والسلّةُ حينها مُفرَّغةٌ سلفاً.
  void _cancelExchange() {
    ref.read(posExchangeModeProvider.notifier).state = null;
    ref.read(cartControllerProvider.notifier).clearCart();
    setState(() {
      _exchangeInvoice = null;
      _exchangeProductCache = const {};
    });
  }

  /// مسارُ حفظ الاستبدال — الفرعُ الذي يأخذه `_processPaymentAndSave` حين
  /// يكون `posExchangeModeProvider` غيرَ `null`.
  Future<void> _processExchangeSave(PosExchangeMode mode) async {
    final invoice = _exchangeInvoice;
    if (invoice == null || invoice.id != mode.invoiceId) {
      showPosToast(context, ref, tr('تعذّر تحديد الفاتورة الأصليّة للاستبدال'),
          type: PosNotificationType.error);
      _cancelExchange();
      return;
    }

    final returnQuantities = mode.effectiveReturnQuantities;
    if (returnQuantities.isEmpty) {
      showPosToast(context, ref, tr('لا توجد كمياتٌ محدَّدةٌ للاستبدال'),
          type: PosNotificationType.info);
      return;
    }

    final cartState = ref.read(cartControllerProvider);
    if (cartState.items.isEmpty) {
      showPosToast(context, ref, tr('أضِف أصنافَ البديل إلى السلّة أوّلاً'),
          type: PosNotificationType.info);
      return;
    }

    final auth = ref.read(authProvider);
    final userId = auth.user?.id ?? 0;
    final userName = auth.user?.displayName ?? tr('مستخدم');

    // نفسُ مصادر مسار البيع (`CheckoutController`): المخزنُ الفعّال، والفرعُ
    // من الفرع الفعّال، ومركزُ التكلفة من المخزن ثم الفرع. تُقرأ هنا لأن
    // `processExchange` يستقبلها صراحةً — والمصدرُ واحدٌ لا اجتهادٌ ثانٍ.
    final warehouseId = await ref.read(activeWarehouseIdProvider.future);
    if (!mounted) return;
    final branch = await ref.read(branchRepositoryProvider).getActiveBranch();
    if (!mounted) return;

    ExchangeResult result;
    try {
      result = await ref.read(exchangeRepositoryProvider).processExchange(
            originalInvoice: invoice,
            returnQuantities: returnQuantities,
            returnProductCache: _exchangeProductCache,
            replacementItems: cartState.items,
            warehouseId: warehouseId,
            userId: userId,
            userName: userName,
            damagedItemIds: mode.effectiveDamagedItemIds,
            customerId: cartState.selectedCustomerId,
            taxPercent: cartState.taxRate * 100,
            taxEnabled: cartState.taxEnabled,
            // ⚠️ **صفرٌ دائماً.** تمريرُ الفرق خصماً يجعل تقريرَ المبيعات
            // يعرض تنزيلاً لم يحدث — ممنوعٌ صراحةً في المواصفة. الفرقُ
            // يُسوّى نقداً على الدرج لا على سطر الفاتورة.
            discountPercent: 0,
            branchId: branch?.id,
          );
    } catch (e) {
      if (mounted) {
        showPosToast(context, ref, tr('فشل الاستبدال: {e}', {'e': e}),
            type: PosNotificationType.error);
      }
      return;
    }

    if (!mounted) return;

    try {
      if (!kIsWeb && result.direction != ExchangeCashDirection.none) {
        final drawerPolicy = await ref.read(quickSalePolicyProvider.future);
        final trigger = result.direction == ExchangeCashDirection.refund
            ? DrawerTrigger.refund
            : DrawerTrigger.cashFlow;
        if (shouldOpenDrawer(
          trigger: trigger,
          enabled: drawerPolicy.isOn(
            kQuickSaleRows.firstWhere((row) => row.id == 'drawer'),
          ),
        )) {
          unawaited(_openCashDrawerQuietly());
        }
      }
    } catch (e) {
      debugPrint('[Exchange-Drawer] $e');
      if (mounted) {
        showPosToast(context, ref, tr('تعذّر فتح الدرج'),
            type: PosNotificationType.warning);
      }
    }
    if (!mounted) return;

    final invoiceNumber = invoice.invoiceNumber;
    // يُفرّغ الشقَّين معاً — السلّةُ داخلَه، فلا نداءَ ثانٍ لـ`clearCart`.
    _cancelExchange();
    setState(() => selectedIndex = null);
    barcodeController.clear();

    // **الرقمُ المعروضُ بعد الحفظ هو أثرُ الدرج المقيسُ داخل المعاملة**، لا
    // فرقُ الإجماليَّين. فاتورةٌ أصليّةٌ بنكيّةٌ تُردّ إلى قناتها بينما البديلُ
    // يُقبض نقداً كاملاً — وعرضُ الفرق حينها يكذب على الكاشير.
    final settlementText = switch (result.direction) {
      ExchangeCashDirection.collect =>
        tr('حُصِّل {p0}', {'p0': NumberUtils.formatCurrency(result.difference, symbol: AppConstants.currencySymbolEn)}),
      ExchangeCashDirection.refund =>
        tr('رُدّ {p0}', {'p0': NumberUtils.formatCurrency(result.difference, symbol: AppConstants.currencySymbolEn)}),
      ExchangeCashDirection.none => tr('بلا فرق'),
    };
    showPosToast(context, ref,
        tr('تم استبدال فاتورة {invoiceNumber} — {settlementText}', {'invoiceNumber': invoiceNumber, 'settlementText': settlementText}),
        type: PosNotificationType.success);
    _refocusScanner();
  }
}
