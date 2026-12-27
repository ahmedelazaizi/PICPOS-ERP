part of 'offers_picpos_screen.dart';

// ═══════════════════════════════════════════════════════════════════════════
// OFFER CARDS — Card UI, status toggle, delete, print barcode
// ═══════════════════════════════════════════════════════════════════════════

/// هل [permissions] تسمح بتعديل عرض؟
///
/// مستخرجة كدالة top-level (مش method جوه الـState) — فعل التعديل/الحذف بينده
/// عليهم `PopupMenuButton.onSelected` لكل كارت عرض، فمفيش ودجت واحد يتلف
/// بـ`PermissionGuard` (نفس وضع `canCancelEInvoice` في Task 6a): الـ
/// `PopupMenuItem` نفسه بيمسك الضغطة ويقفل الميني قبل ما أي حارس جواه يشتغل.
bool canEditOffer(List<String> permissions) {
  final isAdmin =
      permissions.contains('system_admin') || permissions.contains('*');
  return isAdmin || permissions.contains(PermissionCodes.offersEdit);
}

/// هل [permissions] تسمح بحذف عرض؟ نفس منطق [canEditOffer].
bool canDeleteOffer(List<String> permissions) {
  final isAdmin =
      permissions.contains('system_admin') || permissions.contains('*');
  return isAdmin || permissions.contains(PermissionCodes.offersDelete);
}

// ── فيكس المراجعة (Task 6b) ──────────────────────────────────────────────
// المراجعة رصدت إن `canEditOffer`/`canDeleteOffer` كانوا متفحوصين لوحدهم
// بس — لو حد شال شرط `if (!canEditOffer(perms))` من جوه `onSelected` وسايب
// الدالة زي ما هي، كل الاختبارات كانت هتفضل خضرا (نفس شكل باج f8d3fa9:
// الفحص موجود، لكن السلك اللي بينده عليه مش مضمون). عشان الفحص ده يتثبت
// فعلاً، اتنقلت `PopupMenuButton` كلها (مع منطق `onSelected`) لودجت
// top-level مستقل (`OfferCardActionsMenu`) — بيتبنى هنا لوحده في اختبار
// widget (فتح الميني، اختيار عنصر، والتأكد إن الـcallback اتنفذ أو لأ)
// من غير ما نحتاج شاشة `OffersScreen`/قاعدة بيانات حقيقية، لإن الـcallbacks
// (`onEdit`/`onDelete`/`onToggle`/`onPrintBarcode`) بقوا بارامترات بسيطة.
@visibleForTesting
class OfferCardActionsMenu extends ConsumerWidget {
  final bool offerIsActive;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onToggle;
  final VoidCallback onPrintBarcode;

  /// أزرارٌ ظاهرةٌ (لوحةُ المختار، B1) بدل القائمة — ببوّابة الصلاحية نفسِها.
  final bool asButtons;

  const OfferCardActionsMenu({
    super.key,
    required this.offerIsActive,
    required this.onEdit,
    required this.onDelete,
    required this.onToggle,
    required this.onPrintBarcode,
    this.asButtons = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // `ref.watch` (مش `ref.read`) هنا مقصودة: بيخلّي الـFutureProvider يبدأ
    // يتحلّ من أول ما الودجت يتبني، فمفيش سباق زمني لو المستخدم ضغط على
    // القائمة قبل ما أول قراءة تحصل (اللي كانت بترجع `AsyncLoading` وتتفسّر
    // غلط كـ"مفيش صلاحيات"). اتكشف الباج ده عملياً في اختبار الودجت لما
    // الحالة "مع الصلاحية" كانت بتفشل رغم إن الـoverride مظبوط.
    final perms = ref.watch(currentUserPermissionsProvider).asData?.value ??
        const <String>[];
    void select(String value) {
        try {
          if (value == 'edit') {
            if (!canEditOffer(perms)) {
              AppToast.show(context, tr('ليس لديك صلاحية تعديل العروض'),
                  type: ToastType.error);
              return;
            }
            onEdit();
          } else if (value == 'delete') {
            if (!canDeleteOffer(perms)) {
              AppToast.show(context, tr('ليس لديك صلاحية حذف العروض'),
                  type: ToastType.error);
              return;
            }
            onDelete();
          } else if (value == 'toggle') {
            // تفعيل/إيقاف العرض بينده على `repo.updateOffer` — نفس فعل
            // الكتابة اللي وراء ديالوج التعديل بالظبط (مجرد تغيير حقل
            // `isActive` بدل فتح الفورم كله)، فبيتحمي بنفس كود
            // `offers_edit` مش كود جديد.
            if (!canEditOffer(perms)) {
              AppToast.show(context, tr('ليس لديك صلاحية تعديل العروض'),
                  type: ToastType.error);
              return;
            }
            onToggle();
          } else if (value == 'print_barcode') {
            onPrintBarcode();
          }
        } catch (e) {
          debugPrint('[OfferCards] Action error: $e');
          AppToast.show(context, tr('خطأ: {e}', {'e': e}), type: ToastType.error);
        }
    }

    if (asButtons) return _buttons(context, select);
    return PopupMenuButton<String>(
      onSelected: select,
      position: PopupMenuPosition.under,
      itemBuilder: (ctx) => [
         PopupMenuItem(
          value: 'edit',
          child: Row(
            children: [
              const Icon(PhosphorIconsBold.pencil, size: IconScale.action, color: AppColors.info),
              const SizedBox(width: 8),
              Text(tr('تعديل')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'toggle',
          child: Row(
            children: [
              Icon(
                offerIsActive ? PhosphorIconsBold.pause : PhosphorIconsBold.play,
                size: IconScale.action,
                color: AppColors.warning,
              ),
              const SizedBox(width: 8),
              Text(offerIsActive ? tr('إيقاف') : tr('تفعيل')),
            ],
          ),
        ),
         PopupMenuItem(
          value: 'print_barcode',
          child: Row(
            children: [
              const Icon(PhosphorIconsBold.barcode, size: IconScale.action, color: AppColors.primary),
              const SizedBox(width: 8),
              Text(tr('طباعة باركود')),
            ],
          ),
        ),
         PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              const Icon(PhosphorIconsBold.trash, size: IconScale.action, color: AppColors.error),
              const SizedBox(width: 8),
              Text(tr('حذف')),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buttons(BuildContext context, void Function(String) select) {
    Widget action(String value, IconData icon, String label,
            {ButtonStyle? style}) =>
        OutlinedButton.icon(
          key: Key('offer_action_$value'),
          style: style,
          onPressed: () => select(value),
          icon: Icon(icon, size: IconScale.small),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        );
    return BPanelActions(actions: [
      action('edit', PhosphorIconsBold.pencil, tr('تعديل')),
      action(
          'toggle',
          offerIsActive ? PhosphorIconsBold.pause : PhosphorIconsBold.play,
          offerIsActive ? tr('إيقاف') : tr('تفعيل')),
      PicPosWideAction(action('print_barcode', PhosphorIconsBold.barcode,
          tr('طباعة باركود'))),
      PicPosWideAction(action('delete', PhosphorIconsBold.trash, tr('حذف'),
          style: PicPosButtonStyles.dangerOutlined(context))),
    ]);
  }
}

mixin _OfferCardsMixin on ConsumerState<OffersPicPosScreen> {
  // Abstract — provided by the shell
  String offerTypeLabel(String type);
  Color offerTypeColor(String type);
  void showEditOfferDialog(BuildContext context, IOffersRepository repo, Offer offer);
  OfferStatus statusOf(Offer offer);

  (String, PicPosTone) _statusView(Offer offer) => switch (statusOf(offer)) {
        OfferStatus.inactive => (tr('غير فعال'), PicPosTone.neutral),
        OfferStatus.expired => (tr('منتهي'), PicPosTone.bad),
        OfferStatus.notStarted => (tr('لم يبدأ'), PicPosTone.neutral),
        OfferStatus.exhausted => (tr('بلغ حد الاستخدام'), PicPosTone.bad),
        OfferStatus.outsideHours => (tr('خارج ساعات العرض'), PicPosTone.warn),
        OfferStatus.live => (tr('فعال'), PicPosTone.ok),
      };

  String _priceText(Offer offer) =>
      '${offer.offerPrice.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}';

  /// سطرُ عرض (B1): الاسمُ ونوعُه، حالتُه، وسعرُه.
  Widget buildOfferRow(Offer offer,
      {required bool selected, required VoidCallback onTap}) {
    final (statusText, tone) = _statusView(offer);
    return Material(
      key: Key('offer_row_${offer.id}'),
      color: selected ? context.picposSel : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(
                color: selected ? AppColors.primary : Colors.transparent,
                width: 3,
              ),
              bottom: BorderSide(color: context.picposHairline),
            ),
          ),
          child: Row(
            children: [
              Icon(PhosphorIconsBold.tag,
                  size: IconScale.action,
                  color: offerTypeColor(offer.offerType)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      offer.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: FontScale.bodySmall,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      offerTypeLabel(offer.offerType),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: FontScale.caption,
                        color: context.picposMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              PicPosPill(statusText, tone: tone),
              const SizedBox(width: 12),
              Text(
                _priceText(offer),
                style: const TextStyle(
                  fontSize: FontScale.bodySmall,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// لوحةُ العرض المختار: السعرُ والمدّةُ والأصناف، وأفعالُه ظاهرة.
  Widget buildOfferPanel(Offer offer, IOffersRepository repo,
      IProductRepository productRepo) {
    final (statusText, tone) = _statusView(offer);
    return PicPosDetailPanel(
      title: offer.name,
      subtitle: offerTypeLabel(offer.offerType),
      tags: [PicPosPill(statusText, tone: tone)],
      children: [
        PicPosFigureGrid(figures: [
          PicPosFigure(label: tr('سعر العرض: '), value: _priceText(offer)),
        ]),
        if (offer.startDate != null || offer.endDate != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(PhosphorIconsBold.calendar,
                  size: IconScale.compact, color: context.picposMuted),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  formatDateRange(offer.startDate, offer.endDate),
                  style: TextStyle(
                    fontSize: FontScale.caption,
                    color: context.picposMuted,
                  ),
                ),
              ),
            ],
          ),
        ],
        const Divider(),
        FutureBuilder<List<OfferItem>>(
          key: ObjectKey(offer),
          future: repo.getOfferItems(offer.id),
          builder: (ctx, snap) {
            final items = snap.data ?? [];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PicPosPanelSection(
                    tr('{p0} أصناف في العرض', {'p0': items.length})),
                for (final item in items)
                  FutureBuilder<ProductEntity?>(
                    future: productRepo.getProductById(item.productId),
                    builder: (ctx, prodSnap) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              prodSnap.data?.name ??
                                  tr('صنف #{p0}', {'p0': item.productId}),
                              style: const TextStyle(
                                  fontSize: FontScale.caption),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            '×${item.quantity.toStringAsFixed(0)}',
                            style: TextStyle(
                              fontSize: FontScale.micro,
                              color: context.picposMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
      actions: [
        PicPosWideAction(OfferCardActionsMenu(
          key: ValueKey('offer_actions_${offer.id}'),
          asButtons: true,
          offerIsActive: offer.isActive,
          onEdit: () {
            if (!mounted) return;
            showEditOfferDialog(context, repo, offer);
          },
          onDelete: () {
            if (!mounted) return;
            _confirmDeleteOffer(repo, offer);
          },
          onToggle: () {
            if (!mounted) return;
            _toggleOfferStatus(repo, offer);
          },
          onPrintBarcode: () => _printOfferBarcode(offer),
        )),
      ],
    );
  }
  String formatDateRange(DateTime? start, DateTime? end) {
    if (start == null && end == null) return tr('غير محدد');
    if (start != null && end == null) {
      return tr('يبدأ {p0}/{p1}/{p2}', {'p0': start.day, 'p1': start.month, 'p2': start.year});
    }
    if (start == null && end != null) {
      return tr('ينتهي {p0}/{p1}/{p2}', {'p0': end.day, 'p1': end.month, 'p2': end.year});
    }
    return '${start!.day}/${start.month} - ${end!.day}/${end.month}/${end.year}';
  }

  Future<void> _toggleOfferStatus(IOffersRepository repo, Offer offer) async {
    final newStatus = !offer.isActive;
    await repo.updateOffer(offer.copyWith(isActive: newStatus));
    try {
      final auth = ref.read(authProvider);
      final logger = ref.read(activityLoggerProvider);
      await logger.logOfferToggle(
        auth.user?.id ?? 0,
        auth.user?.displayName ?? '',
        offer.name,
        newStatus,
      );
    } catch (e) {
      debugPrint('[ActivityLog] Error: $e');
    }
  }

  Future<void> _confirmDeleteOffer(IOffersRepository repo, Offer offer) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: PicPosDialog(
          icon: PhosphorIconsBold.warning,
          title: tr('حذف العرض'),
          accent: AppColors.error,
          width: 460,
          // ⚠️ الإلغاءُ يُرجع `false` صراحةً لا `null`: الشرطُ تحت
          //    `confirmed == true` فالعدمُ آمنٌ — لكنّ التصريحَ يبقي المعنى
          //    ظاهراً لمن يبدّل الشرطَ لاحقاً.
          onCancel: () => Navigator.pop(ctx, false),
          body: [
            Text(tr('هل أنت متأكد من حذف العرض "{p0}"؟', {'p0': offer.name})),
          ],
          primaryAction: PicPosDialogAction(
            label: tr('حذف'),
            icon: PhosphorIconsBold.trash,
            color: AppColors.error,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ),
      ),
    );
 
    if (confirmed == true) {
      await repo.deleteOfferItems(offer.id);
      await repo.deleteOffer(offer.id);
      try {
        final auth = ref.read(authProvider);
        final logger = ref.read(activityLoggerProvider);
        await logger.logOfferDelete(
          auth.user?.id ?? 0,
          auth.user?.displayName ?? '',
          offer.name,
        );
      } catch (e) {
        debugPrint('[ActivityLog] Error: $e');
      }
      if (mounted) {
        AppToast.show(context, tr('تم حذف العرض'), type: ToastType.success);
      }
    }
  }

  Future<void> _printOfferBarcode(Offer offer) async {
    if (offer.barcode == null || offer.barcode!.isEmpty) {
      if (mounted) {
        AppToast.show(
          context,
          tr('لا يوجد باركود مسجل لهذا العرض'),
          type: ToastType.warning,
        );
      }
      return;
    }

    final copiesController = TextEditingController(text: '1');
    final copies = await showDialog<int>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: PicPosDialog(
          icon: PhosphorIconsBold.printer,
          title: tr('طباعة باركود العرض'),
          subtitle: offer.name,
          width: 460,
          onCancel: () => Navigator.pop(ctx),
          body: [
            TextField(
              controller: copiesController,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration:  InputDecoration(
                labelText: tr('عدد النسخ'),
                prefixIcon: const Icon(PhosphorIconsBold.copy),
              ),
              onSubmitted: (_) =>
                  Navigator.pop(ctx, int.tryParse(copiesController.text) ?? 1),
            ),
          ],
          primaryAction: PicPosDialogAction(
            label: tr('طباعة'),
            icon: PhosphorIconsBold.printer,
            onPressed: () =>
                Navigator.pop(ctx, int.tryParse(copiesController.text) ?? 1),
          ),
        ),
      ),
    );

    if (copies == null || copies <= 0) return;

    try {
      final printed = await InvoiceGenerator.printBarcodeLabel(
        barcodeValue: offer.barcode!,
        productName: offer.name,
        price: offer.offerPrice,
        copies: copies,
      );

      // إلغاءٌ في الحوار ⇒ لا سطرَ نشاطٍ يدّعي طباعةً ولا رسالةَ نجاح.
      if (printed) {
        try {
          final user = ref.read(authProvider).user;
          final activityLogRepo = ref.read(activityLogRepositoryProvider);
          await activityLogRepo.logActivity(
            userId: user?.id,
            userName: user?.displayName ?? tr('مستخدم'),
            action: 'offer_print',
            entityType: 'offer',
            entityId: offer.id,
            description: tr('طباعة باركود عرض: {p0} — {copies} نسخة', {'p0': offer.name, 'copies': copies}),
          );
        } catch (_) {}
      }

      if (mounted) {
        AppToast.show(
          context,
          printed ? tr('تم إرسال {copies} نسخة للطباعة', {'copies': copies}) : tr('أُلغيت الطباعة'),
          type: printed ? ToastType.success : ToastType.warning,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(context, tr('خطأ في الطباعة: {e}', {'e': e}), type: ToastType.error);
      }
    }
  }
}
