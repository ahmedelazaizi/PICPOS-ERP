part of 'purchases_picpos_screen.dart';

// نسخة حرفية من lib/presentation/screens/purchase_invoices/purchase_invoice_crud.dart
// (mixin `_PurchaseInvoiceCrudMixin` في شاشة UralCash). الملف الأصل `part of`
// خاص فما ينفعش يتعمله import، فبينتقل بنسخ حرفي هنا — نفس الأسلوب المعتمد في
// picpos_pos_operations.dart. التغيير الوحيد: السطر الأول واسم الـ mixin/قيد
// `on`. جسم الدوال بدون أي تعديل.
//
// مصيدة النسخ (موثّقة): أي باج منطقي يُصلَّح هنا لاحقاً، افحص أصله في
// purchase_invoice_crud.dart — يُصلَّح بكوميت منفصل + patch لـ UralCash.
mixin _PurchasesPicposCrud on ConsumerState<PurchasesPicposScreen> {
  // ═══ النموذجان القديمان حُذفا ═══════════════════════════════════════
  //
  // ‏`createNewInvoice` و`editInvoice` كانا يفتحان `PurchaseInvoiceForm`
  // القديم. والشاشةُ لم تعد تصل إلى الأوّل منذ شُحنت شاشةُ التصميم، ووُجِّه
  // الثاني إليها بقرار المالك 2026-09-19 — فلم يبقَ لهما منادٍ.
  //
  // 🔴 **وحذفُهما ليس تنظيفاً**: النموذجُ القديمُ يحمل زرَّ «مسودة» بسلوكه
  // القديم (فاتورةٌ آجلةٌ مرحَّلة)، ويملأ التكلفةَ من المخزَّن **صافيةً**
  // مع الخصم كاملاً فيُعاد توزيعُه عند كلّ حفظ. فبقاؤهما بابٌ يُفتَح
  // بتوصيلِ سطرٍ واحد.
  //
  // والنموذجُ نفسُه يبقى لشاشة `purchase_invoice_crud.dart` الأصليّة —
  // قاعدةُ ح‑٣: يُنسَخ ولا يُشارَك.

  /// يعيد بناءَ حالةِ النموذج من فاتورةٍ **مخزَّنة**.
  ///
  /// ═══ 🔴 عكسان لا واحد ═══
  ///
  /// المخزَّنُ ليس ما يقبله المحرّك:
  ///
  ///   • تكلفةُ السطر مخزَّنةٌ **صافيةً** بعد توزيع الخصم، والمحرّكُ يستقبل
  ///     **إجماليّةً** ويوزّع بنفسه. فملؤها كما هي يوزّع الخصمَ مرّةً
  ///     ثانيةً — **وكلُّ حفظٍ يخفّض التكلفة** ولو لم يُغيَّر حرف.
  ///   • و`invoice.discount` هو **مجموعُ** الخصم (الترويسة + السطور)،
  ///     والنموذجُ يجمعهما بنفسه. فملءُ الحقل بالمجموع يحسبه مرّتَين.
  ///
  /// وكلاهما لا يظهر على الشاشة: الفاتورةُ تبدو سليمةً، والرقمُ الذي ينزل
  /// هو **متوسّطُ تكلفة الصنف**.
  PicPosInvoiceInitial _initialFromInvoice(
    PurchaseInvoiceData invoice,
    List<PurchaseInvoiceItemWithProduct> rows,
  ) {
    final gross = resolvePurchaseLineGross(
      netPerLine: [for (final r in rows) r.item.quantity * r.item.unitCost],
      explicitDiscountPerLine: [for (final r in rows) r.item.discount],
      documentDiscount: invoice.discount,
    );
    final explicitSum =
        rows.fold<double>(0, (a, r) => a + (r.item.discount > 0 ? r.item.discount : 0));
    final headerOnly = invoice.discount - explicitSum;

    return PicPosInvoiceInitial(
      partyId: invoice.supplierId,
      warehouseId: invoice.warehouseId,
      costCenterId: invoice.costCenterId,
      supplierInvoiceNumber: invoice.supplierInvoiceNumber ?? '',
      notes: invoice.notes ?? '',
      date: invoice.invoiceDate,
      paid: invoice.paid,
      paymentMethod: invoice.paymentMethod,
      headerDiscount: headerOnly > 0 ? headerOnly : 0,
      lines: [
        for (var i = 0; i < rows.length; i++)
          PicPosInvoiceLine(
            productId: rows[i].item.productId,
            productName: rows[i].product.name,
            categoryId: rows[i].product.categoryId,
            quantity: rows[i].item.quantity,
            unitPrice: rows[i].item.quantity > 0
                ? gross[i] / rows[i].item.quantity
                : 0,
            discount: rows[i].item.discount,
            taxRate: rows[i].item.taxRate,
            // سطرٌ معفىً يبقى معفىً: الحبّةُ تتبع المبلغَ المخزَّن لا النسبة.
            taxEnabled: rows[i].item.taxAmount > 0,
            unitName: rows[i].item.unitName ?? tr('قطعة'),
            trackExpiry: rows[i].product.trackExpiry,
            batchNumber: rows[i].item.batchNumber,
            expiryDate: rows[i].item.expiryDate,
          ),
      ],
    );
  }

  /// يفتح شاشةَ التصميم الجديدة — **إنشاءً وتحريراً معاً**.
  ///
  /// 🔴 **ولماذا دالّةٌ واحدة:** كان التحريرُ يفتح `PurchaseInvoiceForm`
  /// القديم، فكلُّ ما أُعيد تصميمُه — عمودُ الخصم، ومرآةُ الاستحقاق، وقشرةُ
  /// الشاشة — **لا يُرى عند فتح فاتورةٍ للتعديل**. وأسوأُ من ذلك أنّ النموذجَ
  /// القديمَ يحمل زرَّ «مسودة» بسلوكه القديم، ويملأ التكلفةَ من المخزَّن
  /// (صافيةً) مع الخصم كاملاً فيُعاد توزيعُه.
  ///
  /// [initial] تُبنى بـ[_initialFromInvoice] — وهي التي تعكس التخزينَ إلى
  /// ما يقبله المحرّك.
  Future<void> openPicPosInvoiceForm({
    InvoiceEntity? editing,
    PicPosInvoiceInitial? initial,
  }) async {
    if (!mounted) return;
    // نفسُ حارسِ [createNewInvoice] — يغطّي الزرَّ و**F5** معاً.
    //
    // ⚠️ **والصلاحيةُ تتبع الفعل**: التحريرُ يعكس قيداً ويعيد ترحيلَه، فلا
    // يحكمه إذنُ الإنشاء. والمحرّكُ يفرض `purchases_edit` عند الحفظ على
    // أيّ حال، وهذا يمنع فتحَ شاشةٍ سيُرفَض حفظُها.
    if (!await ensurePermission(
        ref,
        context,
        editing == null
            ? PermissionCodes.purchasesCreate
            : PermissionCodes.purchasesEdit,
        actionName: editing == null
            ? tr('فاتورة مشتريات جديدة')
            : tr('تعديل فاتورة مشتريات'))) {
      return;
    }
    if (!mounted) return;

    // ═══ 🔴 «الزرُّ لا يستجيب» — بلاغُ المالك على البناء المنشور ═══
    //
    // كانت خمسةُ `await` عاريةٍ تسبق فتحَ الحوار. وأيُّ واحدٍ منها يرمي أو
    // يتعلّق يجعل الزرَّ **ميّتاً بصمت**: `onPressed` يرجع `Future` فلا أحدَ
    // يمسك رميَه، ولا رسالةَ ولا دوّارة — نقرةٌ لا يتبعها شيء.
    //
    // ونظيرُ المبيعات لا ينتظر: يقرأ `.value ?? []` من مزوِّدات شريط الفلاتر.
    //
    // ═══ 🔴 والسببُ المقيسُ من بلاغ المالك الثاني ═══
    //
    // الرسالةُ التي أظهرها `try/catch` قالتها بالحرف:
    //
    //     Bad state: The provider StreamProvider<List<CostCenter>> was
    //     disposed during loading state, yet no value could be emitted.
    //
    // `allCostCentersProvider` **`autoDispose`**، و`ref.read(p.future)` **لا
    // يُنشئ مستمعاً يُبقيه حيّاً**. فتُبنى نسختُه، ويبدأ البثُّ، وتُرمى
    // النسخةُ قبل أن يصل أوّلُ عنصر — فلا يكتمل المستقبَلُ أبداً.
    //
    // وقاعدةُ المالك بلا مراكزِ تكلفةٍ أصلاً (`costCenters=0` في سجلّ
    // المبيعات)، فالبثُّ يتأخّر لحظةً قبل أن يُصدر قائمةً فارغة — وتلك
    // اللحظةُ تكفي.
    //
    // فالعلاجُ **إبقاءُ المزوِّدات حيّةً طوالَ الانتظار** بـ`listenManual`،
    // وإغلاقُها في `finally` فلا تتسرّب. والمهلةُ و`try/catch` يبقيان: هما
    // ما حوّلا الصمتَ إلى رسالةٍ قادت إلى هذا السطر.
    final keepAlive = <ProviderSubscription<Object?>>[
      ref.listenManual(allWarehousesProvider, (_, _) {}),
      ref.listenManual(allCostCentersProvider, (_, _) {}),
      // ⚠️ **المئويُّ هو المقروء، فهو الذي يُبقى حيّاً.** وإبقاءُ الخامِ
      // وحدَه لا يكفي: `posDefaultTaxPercentProvider` نسخةٌ مستقلّةٌ يُرمى
      // قبل أن يكتمل مستقبَلُه — وهو عينُ التعلّق الموصوف أعلاه. وإبقاؤه
      // يُبقي الخامَ تبعاً لأنّه يراقبه.
      ref.listenManual(posDefaultTaxPercentProvider, (_, _) {}),
      // 🔴 أسماءُ الفروع (بلاغٌ ميدانيٌّ 2026-09-22): قراءتُها بلا إبقاءٍ منعت
      // فتحَ فاتورة المشتريات («disposed during loading state»). يقرنهما
      // `future_reads_are_kept_alive_test`.
      ref.listenManual(allBranchesProvider, (_, _) {}),
    ];
    try {
      final controller = ref.read(purchaseInvoicesControllerProvider.notifier);
      // ⚠️ `getSuppliers()` تنتظر **أوّلَ بثٍّ** (`watchSuppliers().first`).
      // وبثٌّ لا يُصدر شيئاً يجعل هذا الانتظارَ أبديّاً — وهو أرجحُ مواضع
      // التعلّق في هذا المسار.
      final suppliers =
          await controller.getSuppliers().timeout(const Duration(seconds: 10));
      final products =
          await controller.getProducts().timeout(const Duration(seconds: 10));

      // ⚠️ `allCostCentersProvider` مزوِّدُ بثٍّ **`autoDispose`**، و
      // `ref.read(p.future)` عليه لا يُبقيه حيّاً بنفسِه. فإن لم يكن أحدٌ
      // يراقبه في تلك اللحظة، تُرمى نسختُه فور القراءة ولا يكتمل المستقبَلُ
      // أبداً. والمهلةُ تحوّل ذلك من تعلّقٍ صامتٍ إلى رسالةٍ تُقرأ.
      final warehouses = await ref
          .read(allWarehousesProvider.future)
          .timeout(const Duration(seconds: 10));
      final costCenters = await ref
          .read(allCostCentersProvider.future)
          .timeout(const Duration(seconds: 10));
      // أسماءُ الفروع — لحقل «الفرع» المقفول على فرع المخزن.
      //
      // ⚠️ **خريطةٌ لا قائمة**: الحقلُ يسأل عن فرعِ مخزنٍ بعينه، والبحثُ
      //    الخطّيُّ في كلّ إعادة بناءٍ داخلَ ودجتٍ تُبنى مع كلّ حرف.
      final branchNames = <int, String>{
        for (final b in await ref
            .read(allBranchesProvider.future)
            .timeout(const Duration(seconds: 10)))
          b.id: b.name,
      };
      // النسبةُ من الإعداد لا رقمٌ مطبوع — «١٤٪» في التصميم قيمةُ عيّنة.
      //
      // ⚠️ **مئويّةٌ لا كسر**: `PicPosInvoiceForm` تعرضها بـ
      // `toStringAsFixed(0)` وتستعملها احتياطاً لصنفٍ بلا نسبةٍ خاصّةٍ بجوار
      // `Products.taxRate` المئويّة. وكان يُمرَّر هنا الكسرُ (‏٠٫١٦) فتعرض
      // الشريحةُ «ضريبة 0%» ويُحسَب السطرُ بـ٠٫١٦٪ بدل ١٦٪.
      final taxRate = await ref
          .read(posDefaultTaxPercentProvider.future)
          .timeout(const Duration(seconds: 10));
      // B3 (owner decision) — an «معفى» item carries no input VAT either:
      // the purchase line resolves to 0 % through `effectiveItemTaxRate`.
      final exemptProductIds = await ref
          .read(databaseProvider)
          .getTaxExemptProductIds(products.map((p) => p.id));

      // أوامرُ الشراء **المفتوحة** — «ربط أمر شراء» (قرارُ المالك 2026-09-18).
      //
      // ⚠️ **ولا تُحمَّل خارجَ نطاقِها**: `ScreenId.purchaseOrders` في
      // `ScreenRegistry.unified` وحدَه، ففي بقيّة الأنماط لا وجودَ للمستند
      // ولا لشاشته. والقائمةُ الفارغةُ تُخفي الشريطَ كلَّه.
      //
      // 🔴 **والمرشِّحُ `convertedToInvoiceId` لا الحالة**: الرابطُ هو
      // **واقعةُ** الاستهلاك، والحالةُ وسمٌ يُبدَّل بلا أن يقع شيء. وعرضُ
      // أمرٍ مستهلَكٍ يعِد المستخدمَ بسحبٍ سيرفضه المحرّكُ عند الحفظ.
      //
      // ⚠️ **ولا ربطَ على التحرير**: `updatePurchaseInvoice` لا يستهلك
      // أمراً، فزرٌّ هنا يسحب بنوداً ويترك الأمرَ مفتوحاً — وهو عينُ
      // العطب الذي حُرس في مسار الإنشاء.
      final openOrders = <PicPosPurchaseOrderOption>[];
      if (editing == null &&
          AppConfig.allowedScreenIds.contains(ScreenId.purchaseOrders)) {
        try {
          final poRepo = ref.read(purchaseOrdersRepositoryProvider);
          final rows = await poRepo
              .watchPurchaseOrders()
              .first
              .timeout(const Duration(seconds: 10));
          final byId = {for (final s in suppliers) s.id: s.name};
          for (final o in rows) {
            if (o.convertedToInvoiceId != null) continue;
            if (o.status == 'cancelled') continue;
            openOrders.add(PicPosPurchaseOrderOption(
              id: o.id,
              orderNumber: o.orderNumber,
              supplierId: o.supplierId,
              supplierName: byId[o.supplierId] ?? tr('مورد #{p0}', {'p0': o.supplierId}),
              orderDate: o.orderDate,
              total: o.total,
            ));
          }
        } catch (_) {
          // الفاتورةُ تعمل بلا ربط — ولا يُحجَب إنشاؤها لأجل قائمةٍ إضافيّة.
        }
      }
      // J1b — «حساب المشتريات»: حساباتُ المصروف/الأصل التفصيليّة النشطة،
      // وافتراضُه الحسابُ المربوطُ الذي يدين له القيدُ اليوم، والمخزَّنُ على
      // الفاتورة عند التحرير.
      final costEditable = await ref.read(hasPermissionProvider(PermissionCodes.purchasesCostEdit).future);
      final purchaseCosts = await PurchaseCostPolicy(ref.read(databaseProvider))
          .defaults(products.map((p) => p.id));
      final accountChoices = await loadPurchaseAccountChoices(
        ref.read(databaseProvider),
        editingInvoiceId: editing?.id,
      );
      int? chosenPurchaseAccountId;
      // سياسةُ/إذنُ الائتمان (مركزُ الكلفة حرٌّ للمشتريات فلا يُمرَّر).
      final scope = await loadPicPosInvoiceScope(ref,
          isSales: false, validCostCenterIds: const []);
      if (!mounted) return;

    showGeneralDialog(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      barrierLabel: 'PicPos Purchase Invoice',
      pageBuilder: (dialogContext, anim1, anim2) => Scaffold(
        body: PicPosInvoiceForm(
          touchMode: ref.read(touchModeProvider),
          dirtyRegistry: ref.read(dirtyScreensRegistryProvider),
          creditPolicy: scope.creditPolicy,
          canOverrideCreditLimit: scope.canOverrideCreditLimit,
          onCreditOverride: scope.overrideLogger(ref, isSales: false),
          kind: PicPosInvoiceKind.purchase,
          purchaseCostEditable: costEditable,
          onCreateProduct: (c) => addNewProduct(ref, c),
          purchaseAccounts: accountChoices.options,
          defaultPurchaseAccountId: accountChoices.defaultAccountId,
          initialPurchaseAccountId: accountChoices.storedAccountId,
          onPurchaseAccountChanged: (id) => chosenPurchaseAccountId = id,
          parties: [
            for (final s in suppliers)
              PicPosPartyOption(
                id: s.id,
                name: s.name,
                meta: s.phone ?? '',
                // مصدرُ «تاريخ الاستحقاق» المعروض.
                paymentTermsDays: s.paymentTermsDays,
                creditLimit: s.creditLimit,
                balance: s.balance,
              ),
          ],
          products: [
            for (final p in products)
              PicPosProductOption(
                id: p.id,
                name: p.name,
                sub: p.barcode ?? '',
                salePrice: p.salePrice,
                costPrice: purchaseCosts[p.id] ?? p.costPrice,
                categoryId: p.categoryId,
                taxRate: p.taxRate,
                taxExempt: exemptProductIds.contains(p.id),
                barcode: p.barcode ?? '',
                trackExpiry: p.trackExpiry,
              ),
          ],
          warehouses: [
            for (final w in warehouses)
              PicPosWarehouseOption(
                id: w.id,
                name: w.name,
                branchName:
                    w.branchId == null ? null : branchNames[w.branchId],
              ),
          ],
          costCenters: [
            for (final c in costCenters)
              PicPosNamedOption(id: c.id, name: c.name),
          ],
          systemTaxRate: taxRate,
          // الرقمُ يولّده الخادمُ تسلسليّاً عند الحفظ، فلا يُدَّعى رقمٌ
          // بعينه قبل أن يُحجَز.
          invoiceNumberPreview:
              editing?.invoiceNumber ?? tr('يُولَّد تلقائياً'),
          initial: initial,
          initialWarehouseId:
              warehouses.length == 1 ? warehouses.first.id : null,
          onCancel: () => Navigator.pop(dialogContext),
          purchaseOrders: openOrders,
          // سحبُ البنود عند الاختيار وحدَه — الأمرُ الواحدُ قد يحمل عشرات،
          // والقائمةُ تُحمَّل لتُعرَض.
          //
          // الكمّيّةُ كمّيّةُ الأمر: ما فيه استلامٌ لا يُعرَض هنا (WH-021).
          onPullPurchaseOrder: (orderId) async {
            final poRepo = ref.read(purchaseOrdersRepositoryProvider);
            final items = await poRepo.getPurchaseOrderItems(orderId);
            final byId = {for (final p in products) p.id: p};
            return [
              for (final it in items)
                if (byId[it.productId] != null)
                  PicPosInvoiceLine(
                    productId: it.productId,
                    productName: byId[it.productId]!.name,
                    categoryId: byId[it.productId]!.categoryId,
                    quantity: it.quantity,
                    unitPrice: it.unitCost,
                    discount: it.discount,
                    trackExpiry: byId[it.productId]!.trackExpiry,
                    taxRate: it.taxRate,
                    // الضريبةُ مشعلةٌ متى حمل السطرُ مبلغاً فعليّاً — وسطرٌ
                    // معفىً في الأمر يبقى معفىً في الفاتورة.
                    taxEnabled: it.taxAmount > 0,
                  ),
            ];
          },
          onSave: ({
            required int? partyId,
            required String supplierInvoiceNumber,
            required DateTime date,
            required double subtotal,
            required double discount,
            required double tax,
            required double net,
            required double paid,
            required String notes,
            required List<Map<String, dynamic>> items,
            required int? warehouseId,
            required int? costCenterId,
            required String paymentMethod,
            required bool printAfterSave,
            required int? sourceOrderId,
          }) async {
            await _handleSavePurchaseSimple(
              partyId: partyId,
              // فارغٌ ⇒ يولّد الخادمُ `PINV-N` — نفسُ سلوك النموذج القديم.
              invoiceNumber: '',
              supplierInvoiceNumber: supplierInvoiceNumber,
              date: date,
              total: subtotal,
              discount: discount,
              tax: tax,
              netAmount: net,
              paidAmount: paid,
              notes: notes,
              items: items,
              warehouseId: warehouseId,
              costCenterId: costCenterId,
              paymentMethod: paymentMethod,
              safeId: null,
              printAfterSave: printAfterSave,
              editInvoiceId: editing?.id,
              // 🔴 يصل المحرّكَ فيستهلك الأمرَ في **نفس معاملة الفاتورة**.
              // ولو سقط هنا لبقي الأمرُ مفتوحاً بعد أن دخلت بضاعتُه.
              sourceOrderId: sourceOrderId,
              purchaseAccountId: chosenPurchaseAccountId,
            );
            if (dialogContext.mounted) Navigator.pop(dialogContext);
          },
          // 🔴 **لا فعلَ مسوّدةٍ هنا** — قرارُ المالك 2026-09-19: خطوةٌ
          // واحدةٌ كما في مردود المشتريات.
          //
          // كان الزرُّ ينادي هذه الدالّةَ بـ`isDraft: true`، والمعاملُ
          // **مُعلَنٌ في ثلاث دوالَّ ولا يُقرأ في موضعٍ واحد**. فالمسوّدةُ
          // كانت فاتورةً آجلةً مرحَّلةً كاملةً: مخزونٌ يتحرّك وقيدٌ يُرحَّل
          // وذمّةُ مورّدٍ تُقيَّد — وعلى **أوّل مخزنٍ في النطاق** لأنّ
          // النداءَ كان يمرّر `warehouseId: null`، لا على ما اختاره
          // المستخدمُ في النموذج.
        ),
      ),
      );
    } catch (e) {
      // لا يبقى مسارٌ يفشل بلا أن يقول — راجع تعليقَ رأسِ الدالّة.
      if (mounted) {
        AppToast.show(
          context,
          tr('تعذّر فتحُ فاتورة المشتريات: {e}', {'e': e}),
          type: ToastType.error,
        );
      }
    } finally {
      for (final s in keepAlive) {
        s.close();
      }
    }
  }

  /// Edit existing invoice — **بشاشة التصميم الجديدة**.
  ///
  /// كان يفتح `PurchaseInvoiceForm` القديم، فلا يرى المستخدمُ شيئاً ممّا
  /// أُعيد تصميمُه حين يفتح فاتورةً قائمة.
  void editInvoice(InvoiceEntity invoice) async {
    final purchasesRepo = ref.read(purchasesRepositoryProvider);
    final rawInvoice = await purchasesRepo.getRawInvoiceById(invoice.id!);
    if (!mounted || rawInvoice == null) return;
    final rows = await purchasesRepo.getInvoiceItemsWithProduct(invoice.id!);
    if (!mounted) return;

    await openPicPosInvoiceForm(
      editing: invoice,
      initial: _initialFromInvoice(rawInvoice, rows),
    );
  }

  /// Centralized handler for saving
  Future<void> _handleSavePurchaseSimple({
    required int? partyId,
    required String invoiceNumber,
    required String supplierInvoiceNumber,
    required DateTime date,
    required double total,
    required double discount,
    required double tax,
    required double netAmount,
    required double paidAmount,
    required String notes,
    required List<Map<String, dynamic>> items,
    required int? warehouseId,
    required int? costCenterId,
    required String paymentMethod,
    int? sourceOrderId,
    int? editInvoiceId,
    int? safeId,
    bool printAfterSave = false,
    int? purchaseAccountId,
  }) async {
    // ترشيحُ المنتقي يحرس **المعروض**، وهذا يحرس **المحفوظ**: المخزنُ يُحسَم
    // من نفسِ المصدرِ الذي عرضه المنتقي، فلا يُختم على الفاتورةِ مخزنٌ خارجَ
    // نطاقِ فرعِ الجهاز — ومنه يُشتقُّ فرعُها ومركزُ تكلفتها
    // (`purchase_dao.dart:589-594`). وكان `warehouseId ?? 1` يخترع المخزنَ
    // رقم ١ حين لا اختيار.
    //
    // ورميٌ لا رسالة: هذه الدالةُ تبتلع أخطاءَها في `catch` أدناه، فالعودةُ
    // منها تبدو للنموذجِ نجاحاً فيُغلق ويضيع ما أدخله المستخدم. والرمي قبل
    // `try` يبلغ `catch` النموذجِ فيبقى مفتوحاً برسالةِ الحارس.
    //
    // ومسارُ التعديل يمرّ كما هو: `null` هناك تعني «اترك المخزنَ كما هو»
    // (`UpdatePurchaseInvoiceParams.warehouseId` قابلٌ للعدم بهذا المعنى)،
    // وما هو مختومٌ فعلاً لا يُجمَّد وإلا تعذّر تحريرُ فاتورةِ فرعٍ آخر.
    final int? resolvedWarehouseId = editInvoiceId != null
        ? warehouseId
        : resolveAssignedWarehouseId(
            selected: warehouseId,
            scopedWarehouseIds:
                (await ref.read(assignableWarehousesProvider(null).future))
                    .map((w) => w.id)
                    .toList(),
          );

    if (!await supplierRefOk(this, partyId, supplierInvoiceNumber, editInvoiceId)) {
      return;
    }

    try {
      assertLineTaxRatesAllowed(items);
      final purchasesRepo = ref.read(purchasesRepositoryProvider);

      // Convert items to PurchaseItemParams
      final purchaseItems = items.map((item) => PurchaseItemParams(
        productId: item['productId'] as int,
        quantity: (item['quantity'] as num).toDouble(),
        unitCost: (item['unitCost'] as num).toDouble(),
        salePrice: 0,
        taxRate: (item['taxRate'] as num?)?.toDouble() ?? 0,
        taxAmount: (item['taxAmount'] as num?)?.toDouble() ?? 0,
        unitName: item['selectedUnitName'] as String?,
        batchNumber: item['batchNumber'] as String?,
        expiryDate: item['expiryDate'] as DateTime?,
        // خصمُ الصنف — يكتبه عمودُ «الخصم» في النموذج
        // (`PicPosInvoiceLine.toSaveMap`). وغيابُ المفتاح يعني نمطاً لا
        // يدعمه، فصفرٌ هو الصواب لا خطأ.
        discount: (item['discount'] as num?)?.toDouble() ?? 0,
      )).toList();

      final auth = ref.read(authProvider);
      int savedInvoiceId = editInvoiceId ?? 0;
      if (editInvoiceId != null) {
        // Update existing invoice
        await purchasesRepo.updateInvoice(UpdatePurchaseInvoiceParams(
          invoiceId: editInvoiceId,
          supplierId: partyId,
          warehouseId: warehouseId,
          items: purchaseItems,
          paid: paidAmount,
          paymentMethod: paymentMethod,
          notes: notes.isEmpty ? null : notes,
          supplierInvoiceNumber: supplierRefOrNull(supplierInvoiceNumber),
          costCenterId: costCenterId,
          // Purchase-edit policy — the `purchases_edit` gate in the DAO is
          // evaluated against this id. Omitting it denied every edit.
          userId: auth.user?.id,
          // ح-1: the edit branch dropped the discount the same form collects,
          // so re-saving a discounted invoice restored its gross total.
          discount: discount,
          // J1b: the form always reports the choice on edit (`null` = back to
          // the mapped default), so the stored account follows what was shown.
          changePurchaseAccount: true,
          purchaseAccountId: purchaseAccountId,
        ));
      } else {
        // Create new invoice — returns the new invoice ID so we can auto-print.
        savedInvoiceId = await purchasesRepo.createInvoice(CreatePurchaseInvoiceParams(
          supplierId: partyId ?? 0,
          // محسومٌ بحارسِ رأسِ الدالة — لا اختراعَ لمخزنٍ هنا.
          warehouseId: resolvedWarehouseId!,
          items: purchaseItems,
          paid: paidAmount,
          paymentMethod: paymentMethod,
          notes: notes.isEmpty ? null : notes,
          supplierInvoiceNumber: supplierRefOrNull(supplierInvoiceNumber),
          date: date,
          costCenterId: costCenterId,
          safeId: safeId,
          userId: auth.user?.id,
          createdByUsername: auth.user?.username,
          // ح-1: was collected by the form and silently dropped here.
          discount: discount,
          sourceOrderId: sourceOrderId,
          purchaseAccountId: purchaseAccountId,
        ));
      }

      // Auto-print A4 purchase invoice when the user clicked "حفظ وطباعة".
      // Mirrors the sales-invoice flow; POS path is unaffected.
      if (printAfterSave && savedInvoiceId > 0) {
        final printingService = ref.read(printingServiceProvider);
        await printingService.printPurchaseInvoiceA4(savedInvoiceId);
        if (mounted) showPrintDecisionIfAny(context);
      }

      // Log Activity
      final activityLogRepo = ref.read(activityLogRepositoryProvider);
      await activityLogRepo.logActivity(
        userId: auth.user?.id,
        userName: auth.user?.displayName ?? 'Admin',
        action: editInvoiceId != null ? 'edit_purchase' : 'create_purchase',
        entityType: 'purchase_invoice',
        description: editInvoiceId != null
            ? tr('تعديل فاتورة مشتريات #{editInvoiceId}', {'editInvoiceId': editInvoiceId})
            : tr('إنشاء فاتورة مشتريات'),
        amount: total,
      );

      await auditLineTaxes(ref, items, savedInvoiceId);

      if (mounted) {
        AppToast.show(
          context,
          tr('تم الحفظ بنجاح'),
          type: ToastType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(context, tr('فشلت العملية: {e}', {'e': e}), type: ToastType.error);
      }
    }
  }
}
