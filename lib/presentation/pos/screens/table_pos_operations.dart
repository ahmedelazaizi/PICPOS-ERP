part of 'pos_table_service_screen.dart';

/// فحص صريح قبل فتح ديالوج الميزان — نفس الفحص الموجود في
/// `pos_main_operations.dart`/`picpos_pos_operations.dart`، مكرَّر هنا لأن
/// `TablePosScreen` (خدمة الطاولات) فورك تالت مستقل كان ناقص من التريَّاج
/// الأول (اتلقّى اتنين بس: UralCash وPicPos) — راجع تعليق رأس
/// `pos_main_operations.dart` عن الفورك التالت ده.
@visibleForTesting
bool canOpenPosWeightDialog(List<String> permissions) {
  final isAdmin =
      permissions.contains('system_admin') || permissions.contains('*');
  return isAdmin || permissions.contains(PermissionCodes.posWeightDialog);
}

/// نسخة أعلى مستوى بتقرا الصلاحيات من `ref` وتعرض توست الرفض — سطر واحد في
/// نقطة الاستدعاء (زي باقي الأفرع).
@visibleForTesting
Future<bool> ensurePosWeightDialogPermission(
  WidgetRef ref,
  BuildContext context,
) async {
  final permissions =
      ref.read(currentUserPermissionsProvider).asData?.value ??
          const <String>[];
  if (canOpenPosWeightDialog(permissions)) return true;
  if (context.mounted) {
    showPosToast(
      context,
      ref,
      tr('ليس لديك صلاحية استخدام الميزان'),
      type: PosNotificationType.error,
    );
  }
  return false;
}

mixin _TablePosOperationsMixin on ConsumerState<TablePosScreen> {
  late final TextEditingController barcodeController;
  late final FocusNode barcodeFocus;

  void _initOperations() {
    barcodeController = TextEditingController();
    barcodeFocus = FocusNode();
  }

  void _disposeOperations() {
    barcodeController.dispose();
    barcodeFocus.dispose();
  }

  /// ما على الشاشة صار هو المحفوظ على الطلب.
  void _markSaved();

  Future<Map<int, double>?> _askRemaining(TableOrder order);

  Future<void> _handleProductTap(ProductEntity product) async {
    if (product.isSoldByWeight) {
      await _enterProduct(product, askQuantity: () => _askWeight(product));
    } else {
      // غيرُ المتوفّر يُرفض قبل سؤاله عن الوحدة.
      final blocked = ref.read(cartControllerProvider.notifier).isBlockedByStock(
          product,
          globalNegativeSales:
              ref.read(enableNegativeSalesProvider).value ?? false);
      final picked = blocked
          ? (unit: null)
          : await pickSaleUnit(context, ref.read, product);
      if (picked == null || !mounted) return;
      final unit = picked.unit;
      // If an active offer requires a minQuantity and the product isn't in
      // the cart yet, add that minQuantity so the offer triggers automatically.
      double tapQuantity = 1;
      try {
        final cartItems = ref.read(cartControllerProvider).items;
        final alreadyInCart = cartItems.any((i) => i.productId == product.id);
        // حدُّ العرض بالحبّات، فلا يُضرَب في عدد الكراتين.
        if (!alreadyInCart && (unit?.quantityInBase ?? 1) == 1) {
          // ISS-06: Route through offersRepositoryProvider instead of direct DB access
          final offersRepo = ref.read(offersRepositoryProvider);
          final activeOffers = await offersRepo.getActiveOffers();
          for (final offer in activeOffers) {
            if (offer.minQuantity == null || offer.minQuantity! <= 1) continue;
            if (!offersRepo.isOfferWithinTimeWindow(offer)) continue;
            if (offer.maxUses != null &&
                offer.currentUses >= offer.maxUses!) continue;

            bool matches = false;
            if (offer.categoryId != null &&
                offer.categoryId == product.categoryId) {
              matches = true;
            }
            if (!matches) {
              final offerItems = await offersRepo.getOfferItems(offer.id);
              if (offerItems.any((oi) => oi.productId == product.id)) {
                matches = true;
              }
            }
            if (matches) {
              tapQuantity = offer.minQuantity!.toDouble();
              break;
            }
          }
        }
      } catch (_) {}
      await _enterProduct(product, quantity: tapQuantity, unit: unit);
    }
    barcodeFocus.requestFocus();
  }

  /// اللمسُ والمسحُ يدخلان السلّةَ من المسار الموحَّد ([PosItemEntry]).
  Future<void> _enterProduct(
    ProductEntity product, {
    double quantity = 1,
    PosEntryUnit? unit,
    Future<double?> Function()? askQuantity,
  }) async {
    final result = await PosItemEntry(ref.read).add(
      product,
      quantity: quantity,
      unit: unit,
      askQuantity: askQuantity,
      configure: _configureLine,
      chooseCombo: _chooseCombo,
      offerOptional: true,
    );
    final message = result.outcome == PosEntryOutcome.outOfStock
        ? tr('الصنف غير متوفر')
        : result.message;
    if (message != null && mounted) {
      AppToast.show(context, message, type: ToastType.warning);
    }
  }

  /// `null` = لا صلاحيةَ أو ألغى الكاشير.
  Future<double?> _askWeight(ProductEntity product) async {
    if (!await ensurePosWeightDialogPermission(ref, context)) return null;
    if (!mounted) return null;
    final weight = await PosDialogs.showWeightInput(context, ref, product);
    return weight == null || weight <= 0 ? null : weight;
  }

  Future<ComboChoiceResult?> _chooseCombo(
    ProductEntity product,
    ComboMenu menu, {
    required double unitPrice,
    required double quantity,
  }) async {
    if (!mounted) return null;
    return ComboChoiceDialog.show(context,
        productName: product.name,
        menu: menu,
        unitPrice: unitPrice,
        quantity: quantity);
  }

  Future<ModifierSelectionResult?> _configureLine(
    ProductEntity product,
    List<ModifierGroupWithItems> groups, {
    required double unitPrice,
    required double quantity,
    String? unitName,
  }) async {
    if (!mounted) return null;
    return ModifierSelectionDialog.showForEntry(
      context,
      productName:
          unitName == null ? product.name : '${product.name} ($unitName)',
      modifierGroups: groups,
      unitPrice: unitPrice,
      quantity: quantity,
      weighed: product.isSoldByWeight,
    );
  }

  Future<PicposSearchState> _scan(String barcode) async {
    final search = ref.read(picposSearchControllerProvider.notifier)
      ..clearSearchResults()
      ..askQuantity = null
      ..configureLine = _configureLine
      ..chooseCombo = _chooseCombo;
    await search.searchBarcode(barcode);
    return ref.read(picposSearchControllerProvider);
  }

  Future<void> _searchBarcode(String barcode) async {
    // NOTE: No duplicate-weight warning here. Barcode scans (including
    // scale-label barcodes) must never raise the duplicate popup — that
    // guard is exclusive to the LIVE digital-scale flow.
    final found = await _scan(barcode);
    if (!mounted) return;

    final error = found.error;
    if (error != null &&
        found.errorKind != PicposBarcodeSearchErrorKind.notFound) {
      AppToast.show(context, error, type: ToastType.error);
    } else if (error != null) {
      // Unknown barcode → offer the quick add.
      final shouldAdd = await showDialog<bool>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title:  Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 28),
                const SizedBox(width: 8),
                Text(tr('صنف غير معرف')),
              ],
            ),
            content: Text(tr('الباركود "{barcode}" غير مسجل في النظام.\nهل تريد إضافته كصنف جديد؟', {'barcode': barcode})),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child:  Text(tr('لا')),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
                child:  Text(tr('نعم — إضافة سريعة')),
              ),
            ],
          ),
        ),
      );

      if (shouldAdd == true && mounted) {
        final newProductId = await QuickAddProductDialog.show(context, barcode);
        if (newProductId != null) {
          await _scan(barcode);
        }
      }
    }

    barcodeController.clear();
    barcodeFocus.requestFocus();
  }

  /// تفعيلُ ضريبة الطلب أو إطفاؤها من زرّ الشاشة.
  ///
  /// تُكتب على الطلب أوّلاً، ولا تُحدَّث السلّةُ إلّا بعد نجاح الكتابة —
  /// فمفتاحٌ يتحرّك على الشاشة بينما الطلبُ لم يتغيّر هو بالضبط الفارقُ الذي
  /// يوقف التحصيلَ بعد ذلك برسالةٍ لا يفهمها الكاشير.
  Future<void> _toggleOrderTax(bool enabled) async {
    final orderId = ref.read(posControllerProvider).orderId;
    if (orderId == null) {
      AppToast.show(context, tr('لا يوجد طلب مفتوح لهذه الطاولة'),
          type: ToastType.warning);
      return;
    }
    final user = ref.read(authProvider).user;
    try {
      await ref.read(tableSessionServiceProvider).setOrderTax(
            orderId: orderId,
            enabled: enabled,
            userId: user?.id,
            userName: user?.displayName ?? tr('مجهول'),
          );
    } catch (e) {
      if (mounted) {
        AppToast.show(context, tr('تعذّر تعديلُ الضريبة: {e}', {'e': e}),
            type: ToastType.error);
      }
      return;
    }
    ref.read(cartControllerProvider.notifier).toggleTax(enabled);
  }

  Future<void> _checkoutTable() async {
    final restaurantRepo = ref.read(restaurantRepositoryProvider);
    final posState = ref.read(posControllerProvider);
    final orderId = posState.orderId;

    if (orderId == null) {
      AppToast.show(context, tr('لا يوجد طلب مفتوح لهذه الطاولة'),
          type: ToastType.warning);
      return;
    }

    // ما على الشاشة هو ما يُحاسَب: كان التحصيلُ يعيد بناءَ السلّة من الطلب
    // المحفوظ فيُسقط صنفاً أُضيف ولم يُرسَل إلى المطبخ بعد — يدفع الزبونُ
    // ثمنَ ما رآه على الشاشة وتخرج الفاتورةُ (والمخزونُ) بدونه. لذلك يُوفَّق
    // الطلبُ مع السلّة أوّلاً (بالفرق لا بالجمع).
    final screenLines = _kitchenCartLinesOf(ref);
    final user = ref.read(authProvider).user;
    try {
      if (screenLines.isEmpty) {
        await ref.read(tableSessionServiceProvider).resolveLeftOvers(orderId);
      } else {
        await ref
            .read(tableKitchenDispatchProvider)
            .syncOrderToCart(orderId, screenLines,
                userId: user?.id, userName: user?.displayName);
      }
    } on TableTransitionException catch (e) {
      if (mounted) await showTableHostMessage(context, e.message);
      return;
    }
    if (!mounted) return;

    final tableItems = await restaurantRepo.getTableOrderItems(orderId);
    if (!mounted) return;
    if (tableItems.isEmpty) {
      AppToast.show(context, tr('لا يوجد أصناف في الطلب للتحصيل'),
          type: ToastType.warning);
      return;
    }

    // السلّةُ تُبنى على صورة الطلب، لا على صورة المنتجات: وإلا اختلف المحصَّلُ
    // عن المسجَّل ووقف التحصيل.
    final order = await restaurantRepo.getActiveOrderForTable(widget.tableId);
    final cartNotifier = ref.read(cartControllerProvider.notifier);
    // العميلُ المختارُ من رأس الطلب يبقى للفاتورة.
    final chosen = ref.read(cartControllerProvider);
    Future<void> fill([Map<int, double>? quantities]) async {
      await fillCartFromTableOrder(ref.read,
          order: order, rows: tableItems, quantities: quantities);
      cartNotifier
        ..setCustomer(chosen.selectedCustomerId, chosen.selectedCustomerName)
        ..setAdhocCustomer(
            name: chosen.adhocCustomerName, phone: chosen.adhocCustomerPhone);
      _markSaved();
    }

    // دُفع منه جزء: تُشحَن الأسطرُ التي لم تصدر بها فاتورةٌ وحدَها، بالقاعدة
    // التي تُحصَّل بها حصّةُ التقسيم بالأصناف.
    if (order == null || order.paidAmount <= 0) {
      await fill();
      await _settleCart(orderId, chosen, tableItems);
      return;
    }
    final unbilled = await _askRemaining(order);
    if (unbilled == null || !mounted) return;
    var collected = false;
    try {
      await fill(unbilled);
      final due =
          await ref.read(tableSessionServiceProvider).amountDue(orderId);
      alignCartToShare(ref.read, due);
      collected = await _settleCart(orderId, chosen, tableItems);
    } finally {
      // لم يُحصَّل: الشاشةُ تعود إلى الطلب كلِّه، وإلّا حُفظ الباقي وحدَه عليه.
      if (!collected && mounted) await fill();
    }
  }

  /// يحصّل ما في السلّة من الطلب [orderId]. `true` = صدرت فاتورتُه وسُجِّلت.
  /// [shown] أسطرُ الطلب التي مُلئت منها السلّة.
  Future<bool> _settleCart(
      int orderId, CartState chosen, List<TableOrderItem> shown) async {
    final cartState = ref.read(cartControllerProvider);
    final total = cartState.total;

    // ── فحصٌ قبليّ: ما يُشحَن = ما يُسجَّل ─────────────────────────────────
    // السلّةُ والطلبُ يحسبان بمحرّكين مختلفين: `cartState.total` يضيف
    // الضريبةَ فوق ويطرح خصومَ السلّة والعروض، بينما `recordPayment` يقيس
    // على `effectiveTotal(order) - paidAmount`. فإن اختلفا — ضريبةٌ مفعّلةٌ
    // من مفتاح هذه الشاشة نفسِها، أو صنفٌ حُذف فتُخطّي من السلّة، أو تقسيمٌ
    // جزئيٌّ سبق فالسلّةُ تُعيد شحنَ الإجماليِّ كاملاً — فالفشلُ اليوم يقع
    // **بعد** `processPayment`، أي بعد ترحيل الفاتورة محاسبةً ومخزوناً،
    // فتبقى فاتورةٌ يتيمةٌ وطاولةٌ لا تُغلَق ولا تُلغى.
    //
    // فيُنقل الرفضُ إلى ما قبل أيّ ترحيل: فاتورةٌ لم تصدر لا تحتاج تسوية.
    final double due;
    try {
      due = await ref.read(tableSessionServiceProvider).amountDue(orderId);
    } catch (e) {
      if (mounted) {
        AppToast.show(context, tr('تعذّر قراءةُ مستحقِّ الطلب: {e}', {'e': e}),
            type: ToastType.error);
      }
      return false;
    }
    final mismatch = checkTableCharge(charged: total, expected: due);
    if (mismatch != null) {
      if (mounted) {
        AppToast.show(context, mismatch.message, type: ToastType.error);
      }
      return false;
    }

    if (!mounted) return false;

    final result = await showModalBottomSheet<PaymentResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: PaymentSheet(
          total: total,
          subtotal: cartState.netSubtotal,
          discount: cartState.totals.totalDiscount,
          tax: cartState.totals.taxAmount,
          selectedCustomerId: chosen.selectedCustomerId,
          onConfirm: (paymentResult) => Navigator.pop(ctx, paymentResult),
          onCancel: () => Navigator.pop(ctx),
        ),
      ),
    );

    if (result == null || !mounted) return false;

    // ── حجزٌ → ترحيلٌ → تثبيت ───────────────────────────────────────────
    // الحلقةُ كلُّها في `TableCheckoutCoordinator.settleFull`: الحراسُ تعمل
    // في الحجز **قبل** أن يُنادى الترحيل، فإن رفضت لم تصدر فاتورةٌ تحتاج
    // تسوية. وما بعد الترحيل تثبيتٌ لا تردّه قاعدةُ عمل.
    //
    // والحجزُ يقع هنا — **بعد** ورقةِ الدفع — عن قصد: عمرُه يصير زمنَ آلةٍ
    // (أجزاءَ الثانية التي يستغرقها الترحيل) لا زمنَ إنسان، فلا تُجمَّد
    // طاولةٌ بحجزٍ عالقٍ لأن الكاشير تردّد أمام الورقة.
    final checkoutCtrl = ref.read(checkoutControllerProvider.notifier);
    final user = ref.read(authProvider).user;
    final outcome = await ref.read(tableCheckoutCoordinatorProvider).settleFull(
          orderId: orderId,
          amount: total,
          shown: shown,
          userId: user?.id,
          userName: user?.displayName,
          postInvoice: () async {
            final success = await checkoutCtrl.processPayment(
              method: result.method,
              total: total,
              cashAmount: result.cashAmount,
              bankAmount: result.bankAmount,
              // P-1/1: ساقُ كليك كان يسقط من الدفع المختلط.
              clickAmount: result.clickAmount,
              bankSafeId: ref.read(cartControllerProvider).bankSafeId,
              customerId: result.customerId,
              // P-1/7: نوعُ البيع 'table' عند الإنشاء لا تعديلاً بعد الإصدار.
              saleType: 'table',
            );
            if (!success) return null;

            return ref.read(checkoutControllerProvider).lastInvoiceId;
          },
        );

    if (!mounted) return false;

    // على الفرعي تبقى رسالةُ الرفض حتى تُغلَق: منها «لا تحصّل مرة ثانية».
    Future<void> refused(String message) async {
      if (BranchTableGateway.isBranch) {
        await showTableHostMessage(context, message);
      } else {
        AppToast.show(context, message, type: ToastType.error);
      }
    }

    switch (outcome.status) {
      case TableSettleStatus.rejected:
        // لم يُرحَّل شيء — رسالةٌ واحدةٌ تكفي ولا تسويةَ تُطلَب.
        await refused(outcome.message ?? tr('تعذّر التحصيل'));
        return false;

      case TableSettleStatus.aborted:
        final error = ref.read(checkoutControllerProvider).error;
        // على الفرعي يرفض الرئيسي البيعَ نفسَه، فرسالتُه أصدقُ من «أُلغيت طريقةُ
        // الدفع» — إلا حين لا يُعرَف هل صدرت الفاتورة.
        final saleRefusal = BranchTableGateway.isBranch &&
                outcome.message != TableErrorCode.outcomeUnknown.message
            ? error
            : null;
        await refused(saleRefusal ??
            outcome.message ??
            tr('فشل الدفع: {error}', {'error': error}));
        return false;

      case TableSettleStatus.reconcileNeeded:
        // المالُ مسجَّلٌ على الطاولة بمبلغه الصحيح والفاتورةُ صدرت — الناقصُ
        // ربطُهما. يُسجَّل بصوتٍ عالٍ كي لا يمرّ صامتاً.
        try {
          await ref.read(activityLogRepositoryProvider).logActivity(
                userId: user?.id,
                userName: user?.displayName ?? tr('مجهول'),
                action: 'table_payment_reconcile_needed',
                entityType: 'table',
                entityId: widget.tableId,
                description: outcome.message ?? '',
                amount: total,
              );
        } catch (_) {}
        if (mounted) {
          // بلا رقمِ فاتورةٍ هنا: صدرت على الرئيسي ولم تُحفظ على هذا الجهاز.
          await refused(outcome.invoiceId == null
              ? outcome.message ?? tr('تعذّر التحصيل')
              : tr('⚠️ فاتورة #{p0} صدرت والمبلغُ مسجَّلٌ على {p1}، لكن تعذّر ربطُهما — راجع الطاولةَ يدويّاً', {'p0': outcome.invoiceId, 'p1': widget.tableName}));
        }
        return false;

      case TableSettleStatus.success:
        break;
    }

    // الطاولةُ تصير 🟠 لا 🟢: الدفعُ لا يُغلق، والإغلاقُ خطوةٌ صريحةٌ يقوم
    // بها الموظف بعد تجهيز الطاولة. والخدمةُ كتبت سطرَ السجلِّ عند الحجز.
    final invoiceId = outcome.invoiceId;

    if (mounted) {
      barcodeController.clear();
      barcodeFocus.requestFocus();
      AppToast.show(
        context,
        tr('✅ تم تحصيل {p0} — فاتورة #{invoiceId} — الطاولةُ مدفوعةٌ بانتظار الإغلاق', {'p0': widget.tableName, 'invoiceId': invoiceId}),
        type: ToastType.success,
      );
      Navigator.pop(context);
    }
    return true;
  }

  Future<void> _handleClearTable() async {
    final cart = ref.read(cartControllerProvider);
    if (cart.items.isEmpty) return;
    
    final shouldClear = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title:  Text(tr('إفراغ الطاولة'), style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.bold)),
          content:  Text(tr('هل أنت متأكد من إفراغ هذه الطاولة؟ سيتم حذف جميع الطلبات وإرجاع الطاولة لحالة (متاحة).')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child:  Text(tr('إلغاء'))),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
              child:  Text(tr('إفراغ وتحويل لمتاحة')),
            ),
          ],
        ),
      ),
    ) ?? false;

    if (!shouldClear) return;

    final posState = ref.read(posControllerProvider);
    final orderId = posState.orderId;
    if (orderId != null) {
      final restaurantRepo = ref.read(restaurantRepositoryProvider);
      try {
        await restaurantRepo.clearTableOrderItems(orderId);
        // وإلا قورن الطلبُ الفارغُ بما حُمِّل قبل إفراغه، فقيل «تغيّر من جهاز آخر».
        ref.read(tableKitchenDispatchProvider).cartLoaded(orderId, const []);
        await restaurantRepo.updateTableStatus(widget.tableId, 'available');
      } on TableTransitionException catch (e) {
        if (mounted) {
          AppToast.show(context, e.message, type: ToastType.error);
        }
        return;
      }
    }

    // الشاشةُ باقيةٌ على الطلب نفسِه، فتبقى ضريبتُه.
    ref.read(cartControllerProvider.notifier)
      ..clearCart()
      ..useOrderTax(enabled: cart.taxEnabled, rate: cart.taxRate);
    _markSaved();

    try {
        final authState = ref.read(authProvider);
        final actRepo = ref.read(activityLogRepositoryProvider);
        await actRepo.logActivity(
          userId: authState.user?.id,
          userName: authState.user?.displayName ?? '',
          action: 'clear_table',
          entityType: 'table',
          entityId: widget.tableId,
          description: tr('تم إفراغ وتصفير طاولة ({p0})', {'p0': widget.tableName}),
        );
    } catch (_) {}

    if (mounted) AppToast.show(context, tr('تم إفراغ السلة'));
  }

  void _autoSelectFirstCategory() {
    final catsAsync = ref.read(visibleCategoriesProvider);
    catsAsync.whenData((cats) {
      final visible = cats.where((c) => !c.isLocked && !c.isExcluded && c.showInPos).toList();
      if (visible.isNotEmpty) {
        ref.read(posControllerProvider.notifier).setCategoryFilter(visible.first.id);
      }
    });
  }
}
