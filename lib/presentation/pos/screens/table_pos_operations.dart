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

  Future<void> _handleBack() async {
    final cartState = ref.read(cartControllerProvider);
    if (cartState.items.isNotEmpty) {
      final shouldLeave = await showDialog<bool>(
            context: context,
            builder: (ctx) => Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                title:  Text(tr('تنبيه')),
                content:  Text(
                    tr('يوجد أصناف في السلة. هل تريد الخروج من شاشة الطاولة؟ (ستبقى مشغولة)')),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child:  Text(tr('لا')),
                  ),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.error,
                    ),
                    child:  Text(tr('خروج')),
                  ),
                ],
              ),
            ),
          ) ??
          false;
      if (shouldLeave && mounted) {
        Navigator.of(context).pop();
      }
    } else {
      final repo = ref.read(restaurantRepositoryProvider);
      // السلّةُ نفسُها للبيع السريع: لا تبقى على ضريبة هذه الطاولة.
      ref.read(cartControllerProvider.notifier).clearCart();
      try {
        await repo.updateTableStatus(widget.tableId, 'available');
      } on TableTransitionException catch (e) {
        // الرفضُ يُعرَض ولا يحبس الكاشيرَ في الشاشة.
        if (mounted) {
          AppToast.show(context, e.message, type: ToastType.error);
        }
      }
      if (mounted) Navigator.of(context).pop();
    }
  }

  void _handleProductTap(ProductEntity product) async {
    if (product.isSoldByWeight) {
      if (!await ensurePosWeightDialogPermission(ref, context)) return;
      if (!mounted) return;
      final weight = await PosDialogs.showWeightInput(context, ref, product);
      if (weight != null && weight > 0) {
        await _addProductWithModifiers(product, quantity: weight);
      }
    } else {
      // If an active offer requires a minQuantity and the product isn't in
      // the cart yet, add that minQuantity so the offer triggers automatically.
      double tapQuantity = 1;
      try {
        final cartItems = ref.read(cartControllerProvider).items;
        final alreadyInCart = cartItems.any((i) => i.productId == product.id);
        if (!alreadyInCart) {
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
      await _addProductWithModifiers(product, quantity: tapQuantity);
    }
    barcodeFocus.requestFocus();
  }

  Future<void> _addProductWithModifiers(ProductEntity product,
      {double quantity = 1}) async {
    try {
      final productRepo = ref.read(productRepositoryProvider);
      final hasModifiers = await productRepo.productHasModifiers(product.id);

      if (hasModifiers && mounted) {
        final modifierGroups =
            await productRepo.getProductModifiers(product.id);
        if (modifierGroups.isNotEmpty && mounted) {
          final selected = await ModifierSelectionDialog.show(
            context,
            productName: product.name,
            modifierGroups: modifierGroups,
          );
          if (selected == null) return;

          final extraPrice =
              selected.fold<double>(0, (sum, m) => sum + m.extraPrice);
          final modifierNote = selected.isNotEmpty
              ? selected
                  .map((m) {
                    if (m.isOption) {
                      final levelLabel = m.quantityLevel.label;
                      final optionText = levelLabel.isNotEmpty
                          ? '$levelLabel ${m.itemName}'
                          : m.itemName;
                      return '(${m.groupName}: $optionText)';
                    }
                    return '+${m.itemName}${m.extraPrice > 0 ? " (+${m.extraPrice.toStringAsFixed(0)} ${AppConstants.currencySymbolEn})" : ""}';
                  })
                  .join(' | ')
              : null;

          ref.read(cartControllerProvider.notifier).addItem(
                product,
                quantity: quantity,
                customPrice:
                    extraPrice > 0 ? product.salePrice + extraPrice : null,
                note: modifierNote,
              );
          return;
        }
      }
    } catch (e) {
      debugPrint('[Modifiers] Check failed: $e');
    }
    ref
        .read(cartControllerProvider.notifier)
        .addItem(product, quantity: quantity);
  }

  Future<void> _searchBarcode(String barcode) async {
    final cartBefore = ref.read(cartControllerProvider);
    final totalQtyBefore = cartBefore.items.fold<double>(0, (s, i) => s + i.quantity);

    await ref
        .read(posSearchControllerProvider.notifier)
        .searchBarcode(barcode);

    // NOTE: No duplicate-weight warning here. Barcode scans (including
    // scale-label barcodes) must never raise the duplicate popup — that
    // guard is exclusive to the LIVE digital-scale flow.

    // If cart changed (product was added/merged), skip error dialog
    final cartAfter = ref.read(cartControllerProvider);
    final totalQtyAfter = cartAfter.items.fold<double>(0, (s, i) => s + i.quantity);
    if (totalQtyAfter > totalQtyBefore) {
      ref.read(posSearchControllerProvider.notifier).clearSearchResults();
      return;
    }

    // Check if barcode was not found → play alert sound + show quick-add dialog
    final searchState = ref.read(posSearchControllerProvider);
    if (searchState.error != null && mounted) {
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
          await ref.read(posSearchControllerProvider.notifier).searchBarcode(barcode);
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
    if (screenLines.isNotEmpty) {
      try {
        await ref
            .read(tableKitchenDispatchProvider)
            .syncOrderToCart(orderId, screenLines);
      } on TableTransitionException catch (e) {
        if (mounted) await showTableHostMessage(context, e.message);
        return;
      }
      if (!mounted) return;
    }

    final tableItems = await restaurantRepo.getTableOrderItems(orderId);
    if (!mounted) return;
    if (tableItems.isEmpty) {
      AppToast.show(context, tr('لا يوجد أصناف في الطلب للتحصيل'),
          type: ToastType.warning);
      return;
    }

    // ── السلّةُ تُبنى على صورة الطلب، لا على صورة المنتجات ────────────────
    // المحرّكان (`CalculateInvoiceTotalsUseCase` هنا و`TableOrderTotals`
    // هناك) صارا يحسبان بالقاعدة نفسِها، فلا يتطابقان إلّا إن تطابقت
    // **مدخلاتُهما** كذلك. ولذلك تُنسَخ الضريبةُ ونسبتُها ونِسَبُ البنود
    // وخصمُ الطلب من صفِّ الطلب لا من بطاقة المنتج: نسبةُ البند لقطةٌ أُخذت
    // ساعةَ الطلب، وقراءتُها الآن من المنتج تُعطي رقماً آخر لو غُيّرت
    // البطاقةُ في أثناء الوجبة — وهو الفارقُ الذي كان يوقف التحصيل.
    final order = await restaurantRepo.getActiveOrderForTable(widget.tableId);

    final cartNotifier = ref.read(cartControllerProvider.notifier);
    cartNotifier.clearCart();
    await cartNotifier.refreshPricesIncludeTax();
    cartNotifier.useOrderTax(
        enabled: order?.taxEnabled ?? false,
        rate: order?.taxRate ?? ref.read(cartControllerProvider).taxRate);
    final productRepo = ref.read(productRepositoryProvider);
    for (final item in tableItems) {
      final product = await productRepo.getProductById(item.productId);
      if (product != null) {
        cartNotifier.addItem(
          product,
          quantity: item.quantity,
          customPrice: item.unitPrice,
          // صفرٌ ليس «معفىً» بل «يقع على نسبة الطلب» — وهي دلالةُ
          // `item.taxRate > 0 ? item.taxRate : taxPercent` في المحرّكين معاً.
          taxRate: item.taxRate,
          // سطرٌ لكلّ بند: ضمُّ بندَين يغيّر تقريبَ الضريبة عمّا على الطلب.
          forceNewEntry: true,
        );
      }
    }

    // خصمُ الطلب يُنقل إلى السلّة كذلك، وإلّا شُحن الزبونُ بلا خصمٍ ثبّته
    // له الكاشير. و«المبلغُ المقطوع» يُعبَّر عنه نسبةً لأن السلّة لا تعرف
    // إلّا النسبة؛ والحارسُ أسفلَه يبقى الفيصلَ إن بقي فرقُ كسرٍ.
    if (order != null && order.discountValue > 0) {
      final gross = tableItems.fold<double>(
          0, (sum, i) => sum + i.quantity * i.unitPrice);
      if (order.discountType == 'percent') {
        cartNotifier.setDiscount(order.discountValue);
      } else if (order.discountType == 'amount' && gross > 0) {
        cartNotifier.setDiscount(order.discountValue / gross * 100);
      }
    }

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
      return;
    }
    final mismatch = checkTableCharge(charged: total, expected: due);
    if (mismatch != null) {
      if (mounted) {
        AppToast.show(context, mismatch.message, type: ToastType.error);
      }
      return;
    }

    if (!mounted) return;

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
          onConfirm: (paymentResult) => Navigator.pop(ctx, paymentResult),
          onCancel: () => Navigator.pop(ctx),
        ),
      ),
    );

    if (result == null || !mounted) return;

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

    if (!mounted) return;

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
        return;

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
        return;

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
        return;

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
