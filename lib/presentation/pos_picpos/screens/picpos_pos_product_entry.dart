part of 'picpos_pos_screen.dart';

/// Product tap, unit/quantity prompts, add-to-cart and oversell/weight dialogs.
extension _PicPosProductEntryOps on _PicPosOperations {
  /// Tapping a card in the product grid.
  ///
  /// `cartController.addItem` owns the price level, the stock guard and the
  /// negative-sale policy, so there is nothing to decide here. It refuses
  /// silently for an out-of-stock item (the card already renders «غير متوفر»),
  /// which is why the cart length is compared before and after rather than
  /// assuming the add landed.
  ///
  /// A weighed item cannot be added on a tap alone — it has no quantity until
  /// something weighs it. PicPos used to add it as quantity 1, i.e. one
  /// kilogram of whatever the cashier tapped, while still rendering the scale
  /// badge on the card. The weight prompt below closes that gap; it is the
  /// same `PosDialogs.showWeightInput` UralCash uses, which short-circuits
  /// silently when a live scale is connected and stable.
  Future<void> _handleProductTap(ProductEntity product) async {
    // وضعُ المرتجع (المهمّة ٧، جولةُ إصلاح ١): لمسُ الشبكة أثناء المرتجع كان
    // يضيف صنفاً **مبيعاً حقيقياً** بسعر شاشة الأصناف إلى سلّةٍ لا علاقةَ لها
    // بالمرتجع (السلّةُ لا تُكتَب من محرِّر أسطر المرتجع عمداً) ثم يُهمَل
    // صامتاً عند الحفظ — بلاغُ المراجع C2. رفضٌ صريحٌ برسالةٍ ظاهرة بدل
    // إهمالٍ صامت. `blocksCartMutation` مُختبَرةٌ في
    // `picpos_quick_return_lines_test.dart`.
    //
    // 2026-11-04: الحارسُ باقٍ (لا كتابةَ على سلّة البيع)، لكنّ الرفضَ الشاملَ
    // صار توجيهاً: اللمسُ يزيد سطرَ هذا الصنف في **وضع المرتجع** نفسِه، أو
    // يرفض برسالةٍ ظاهرة إن لم يُبَع في الفاتورة — كان الرفضُ يترك الكاشيرَ
    // أمام سلّةٍ فارغةٍ بلا طريقٍ لإضافة الصنف المرتجَع (‏quick_return_cart).
    final returnMode = ref.read(posReturnModeProvider);
    if (blocksCartMutation(returnMode)) {
      _addProductToQuickReturn(returnMode!, product.id,
          productName: product.name);
      return;
    }
    // وضعُ إدخال المرتجع بلا فاتورة (بند ٤): الصنفُ سطرُ مرتجعٍ لا بيع، فلا
    // سؤالَ «غير متوفر» (المرتجعُ يزيد المخزون) ولا منتقيَ وحدة.
    if (ref.read(posReturnEntryModeProvider)) {
      await _addReturnLine(product);
      return;
    }
    await _enterProduct(product);
  }
  /// كميّةُ السطر قبل الإضافة — `null` تعني «ألغى الكاشيرُ فلا يُضاف شيء».
  ///
  /// ⚠️ **تنتظر السياسةَ ولا تخمّنها.** كانت تقرأ `asData?.value` متزامناً
  /// فترجع `null` قبل أن يسخن المزوِّدُ ⇒ لا يظهر الحوارُ أبداً. والمزوِّدُ
  /// مُسخَّنٌ الآن بـ`ref.watch` في بناء الشاشة، لكنّ `await` هنا يجعل
  /// الصحّةَ مستقلّةً عن ترتيب المسارات لا معتمدةً عليه.
  Future<double?> _askLineQuantity(ProductEntity product) async {
    final policy = await ref.read(quickSalePolicyProvider.future);
    if (!mounted) return null;
    if (!policy.isOn(kQuickSaleRows.firstWhere((r) => r.id == 'askqty'))) {
      return 1;
    }

    // نفسُ سقف «أقصى كمية في السطر» المطبَّق في حوار تعديل السطر — وإلّا
    // قَبِلَ بابُ الدخولِ رقماً يرفضه بابُ التعديل، وهو تناقضٌ يراه
    // الكاشيرُ خطأً في النظام لا حدّاً مقصوداً.
    final maxQty = quickSaleMaxLineQty(policy);
    final qty = await PicPosNumericKeypadDialog.show(
      context,
      title: product.name,
      initialValue: 1,
      decimals: 0,
      min: 1,
      max: maxQty,
    );
    if (!mounted) return null;
    if (qty == null || qty <= 0) {
      _refocusScanner();
      return null;
    }
    return qty;
  }

  /// اللمسُ يدخل السلّةَ من مسار المسح نفسِه ([PosItemEntry]): هنا أسئلةُ
  /// الكاشير وحدَها. الترتيبُ (السالب قبل الميزان ومنتقي الوحدة) يملكه المسار.
  Future<void> _enterProduct(ProductEntity product) async {
    var duplicateWeight = false;
    final result = await PosItemEntry(ref.read).add(
      product,
      allowStock: _ensureOversellAllowed,
      askQuantity: () => _askTapQuantity(product),
      pickUnit: () => _pickUnit(product),
      configure: _configureLine,
      stacking: resolveStackingFlags(
        isSoldByWeight: product.isSoldByWeight,
        preventStacking: ref.read(preventItemStackingProvider).value ?? false,
      ),
    );
    if (!mounted) return;

    if (result.outcome == PosEntryOutcome.added) {
      // Live-scale duplicate-weight guard. Only for the tap → weight-dialog
      // flow: two identical PRE-PRINTED labels are two legitimate weighings,
      // so `searchBarcode` deliberately skips this check. Here, the same
      // (product, weight) twice within 30s usually means the cashier forgot to
      // change the item on the scale.
      if (product.isSoldByWeight && result.quantity > 0) {
        duplicateWeight = ref
            .read(picposSearchControllerProvider.notifier)
            .checkAndWarnDuplicateWeight(
              productId: product.id,
              productName: product.name,
              weightKg: result.quantity,
            );
      }
      setState(() => selectedIndex = result.index!);
    } else if (result.message != null) {
      showPosToast(context, ref, result.message!,
          type: PosNotificationType.error);
    }
    _refocusScanner();

    // Raised AFTER the add so the cart reflects reality when the cashier
    // acknowledges. The item stays in the cart either way — the popup only
    // makes sure a repeated weight cannot go unnoticed.
    if (duplicateWeight && mounted) {
      final msg = ref.read(picposSearchControllerProvider).duplicateWeightWarning;
      // Cleared immediately so a follow-up add with a new weight doesn't
      // re-trigger the popup from stale state.
      ref
          .read(picposSearchControllerProvider.notifier)
          .clearDuplicateWeightWarning();
      if (msg != null) _showDuplicateWeightDialog(msg);
    }
  }

  /// وزنُ الصنف الموزون، وإلا «سؤال عن الكمية». `null` = ألغى الكاشير.
  Future<double?> _askTapQuantity(ProductEntity product) async {
    if (!mounted) return null;
    if (!product.isSoldByWeight) return _askLineQuantity(product);
    if (!await ensurePosWeightDialogPermission(ref, context)) return null;
    if (!mounted) return null;
    final weight = await PosDialogs.showWeightInput(context, ref, product);
    // null = cashier cancelled. Adding nothing is the correct outcome.
    return weight == null || weight <= 0 ? null : weight;
  }

  /// منتقي الوحدة حين يُباع الصنفُ بأكثرَ من تغليف. `null` = ألغى الكاشير —
  /// guessing a unit would silently price the line wrong.
  Future<({PosEntryUnit? unit})?> _pickUnit(ProductEntity product) async {
    final units =
        await ref.read(productRepositoryProvider).getProductUnits(product.id);
    if (!mounted) return null;
    if (units.length <= 1) return (unit: null);

    final selected = await UnitSelectionDialog.show(
      context,
      productName: product.name,
      units: units,
    );
    if (selected == null) return null;
    return (
      unit: PosEntryUnit(
        id: selected.id,
        name: selected.unitName,
        quantityInBase: selected.quantityInBase,
        salePrice: selected.salePrice,
      )
    );
  }

  /// نافذةُ الحجم والإضافات للّمس والمسح معاً.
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
  /// يتأكد إن [product] مسموح إضافته رغم إن مخزونه صفر أو أقل.
  ///
  /// `true` = كمّل الإضافة (مش مرفوض أصلاً، أو الكاشير سمح). `false` = وقف.
  ///
  /// ── ليه في اللحظة دي مش في إعداد ─────────────────────────────────────────
  /// المسار القديم كان «اضغط آجل قبل ما تسحب» — معرفة شفهية، ومربوطة بقرار
  /// مالي مالوش علاقة. والسؤال في لحظة الرفض هو أوضح مكان ممكن يتحط فيه:
  /// الكاشير شايف الصنف اللي اتوقف، وشايف الرصيد الحقيقي، وبياخد القرار وهو
  /// عارف نتيجته.
  ///
  /// السماح بيفضل مفتوح **لباقي الفاتورة** (`CartState.allowOversell`)، فمفيش
  /// سؤال متكرر على كل صنف في نفس البيعة. و`clearCart` بيصفّره.
  ///
  /// المحلات اللي البيع بالسالب عندها روتين بتفتح `enable_negative_sales` على
  /// مستوى التركيب — ساعتها الحارس ما بيوقفش أصلاً وما بيظهرش أي سؤال.
  Future<bool> _ensureOversellAllowed(ProductEntity product) async {
    final cart = ref.read(cartControllerProvider.notifier);
    final globalNegativeSales =
        ref.read(enableNegativeSalesProvider).value ?? false;

    if (!cart.isBlockedByStock(product,
        globalNegativeSales: globalNegativeSales)) {
      return true;
    }
    if (!mounted) return false;

    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: Directionality.of(ctx),
        child: AlertDialog(
          title:  Row(children: [
            const Icon(PhosphorIconsBold.warningDiamond,
                color: AppColors.warning, size: IconScale.large),
            const SizedBox(width: 8),
            Expanded(child: Text(tr('الصنف غير متوفر'))),
          ]),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(product.name, style: PicPosText.v(context, 15)),
              const SizedBox(height: 6),
              Text(
                tr('الرصيد الحالي: {p0}', {'p0': NumberUtils.formatQuantity(product.currentStock)}),
                style: PicPosText.v(context, 13, color: AppColors.error),
              ),
              const Divider(height: 18),
              Text(
                tr('تسمح بالبيع بالسالب في هذه الفاتورة؟ الرصيد هيبقى سالب ولازم جرد يصحّحه.'),
                style: PicPosText.l(context, 13),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('لا'), style: PicPosText.l(context, 14)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.warning,
                foregroundColor: Colors.white,
              ),
              child:  Text(tr('نعم، اسمح بالسالب')),
            ),
          ],
        ),
      ),
    );

    if (approved != true) return false;
    cart.setAllowOversell(true);
    return true;
  }

  /// Blocking popup for a repeated live-scale weight. The single button just
  /// acknowledges — the cart keeps the item.
  Future<void> _showDuplicateWeightDialog(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Directionality(
        textDirection: Directionality.of(ctx),
        child: AlertDialog(
          icon: const Icon(PhosphorIconsBold.warning,
              color: AppColors.warning, size: 44),
          title:  Text(
            tr('تنبيه: نفس الوزن'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: FontScale.section, fontWeight: FontWeight.bold),
          ),
          content: Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: FontScale.body),
          ),
          actionsAlignment: MainAxisAlignment.center,
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.warning,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(ctx).pop(),
              child:  Text(tr('متابعة')),
            ),
          ],
        ),
      ),
    );
    _refocusScanner();
  }
}
