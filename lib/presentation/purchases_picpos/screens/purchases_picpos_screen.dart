import 'package:picpos_erp/presentation/widgets/picpos_date_range_dialog.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/data/providers/financial_figures_providers.dart';
import 'package:flutter/material.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/widgets/app_shortcuts.dart';
import 'package:picpos_erp/core/widgets/app_toast.dart';
import 'package:picpos_erp/presentation/widgets/print_decision_toast.dart';
import 'dart:ui' as ui;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/config/app_config.dart';
import '../../../core/config/business_profile_provider.dart';
import '../../../core/navigation/screen_id.dart';
import '../../../core/enums/app_screen.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../domain/models/branch_assignment_scope.dart';
// دفعة ٩ — حارس purchases_print على زرار الطباعة في قائمة الفواتير.
import '../../widgets/permission_guard.dart';
import '../../../core/edition/edition_features.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_state_view.dart';

import '../../../data/providers/providers.dart';
import '../../../data/repositories/purchase_void_on_host.dart';
import '../../../data/providers/screen_navigation_provider.dart';
import '../../../core/navigation/dirty_screens_registry.dart';
import '../../touch_keyboard/providers/touch_mode_provider.dart';
import '../../../data/services/purchase_cost_policy.dart';
import '../../../services/invoice_generator.dart';
import '../../../core/constants/app_constants.dart' hide InvoiceStatus;
import '../../../domain/entities/invoice_entity.dart';
import '../../../domain/models/sales_invoice_net_settlement.dart';
import '../../../domain/repositories/purchases_repository.dart';
import '../../../core/tax/line_tax_rate_override.dart';
import 'purchases_picpos_tax_lines.dart';
import '../../screens/purchases/purchase_invoices_controller.dart';
import '../../screens/purchase_orders_screen.dart';
import 'purchase_order_link.dart';
import '../../../data/services/excel_service.dart';
import '../../widgets/common/common.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../shell/child_screen_navigation_scope.dart';
// تصميمُ 2026-08-21 — شاشةُ «فاتورة جديدة» المشتركة بين النمطَين.
import '../../invoice_form_picpos/picpos_invoice_form.dart';
import '../../invoice_form_picpos/picpos_invoice_scope.dart';
import '../../invoice_form_picpos/kept_route_page.dart';
import '../../../domain/models/picpos_invoice_draft.dart';
import '../../../domain/models/purchase_doc.dart';
import '../../../domain/models/purchase_line_discount.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../shared_widgets/b_panel_actions.dart';
// نمطُ ديالوجات PicPos — الغلافُ وحوارُ التأكيد المشتركان.
import '../../picpos_shell/picpos_dialog.dart';
import '../../picpos_shell/picpos_attachments_panel.dart';
import 'purchases_picpos_account_choices.dart';
import 'purchase_supplier_reference.dart';
import 'purchase_invoice_sub_lines.dart';
import 'wh_receipts_inbox_dialog.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_surface.dart';

// ── Part files (mixin-based extraction — faithful copy of the UralCash
// `part of` mixins; see purchases_picpos_crud.dart / purchases_picpos_details.dart
// for the copy-discipline note). ─────────────────────────────────────────
part 'purchases_picpos_crud.dart';
part 'purchases_picpos_details.dart';

// ── Design part files (تصميمُ PicPos 2026-08-21) — مرآةُ شكلٍ لثلاثةِ
// مكوّناتِ شاشة المبيعات، وفروقُها المقيسةُ موثَّقةٌ في رأس كلِّ ملفّ. ───────
part 'purchases_totals_bar.dart';
part 'purchases_filter_bar.dart';
part 'purchases_invoices_table.dart';
part 'purchase_invoice_panel.dart';

/// شاشة المشتريات بهوية PicPos. تُختار بالعلامة في app_main_screen.
/// أثقل fork حتى الآن: منطق الحفظ (`createNewInvoice` / `editInvoice` /
/// `_handleSavePurchaseSimple`) كان في mixin **خاص** (`part of`) داخل شاشة
/// UralCash الأصلية، فما ينفعش يتعمله import — اتنسخ حرفياً هنا بنفس أسلوب
/// `picpos_pos_operations.dart`. تنادي نفس `purchasesRepositoryProvider`
/// (`createInvoice`/`updateInvoice`)، نفس `PurchaseInvoiceForm`، نفس
/// `AppDataTable`/`AppKpiCard`/`AppStateView`. الهيدر يستبدل `AppBar`.
/// راجع lib/presentation/screens/purchase_invoices_screen.dart (الأصل).
class PurchasesPicposScreen extends ConsumerStatefulWidget {
  /// S4.1 — مدخل «فاتورة مشتريات» (`PurchaseInvoiceCreatePage`): يفتح نموذجَ
  /// الإنشاء القائم مرّةً واحدةً بعد أوّل إطار.
  final bool openCreateOnStart;

  const PurchasesPicposScreen({super.key, this.openCreateOnStart = false});

  @override
  ConsumerState<PurchasesPicposScreen> createState() =>
      _PurchasesPicposScreenState();
}

class _PurchasesPicposScreenState extends ConsumerState<PurchasesPicposScreen>
    with _PurchasesPicposDetails, _PurchasesPicposCrud {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_searchController.text.isNotEmpty) {
        ref
            .read(purchaseInvoicesControllerProvider.notifier)
            .updateSearchQuery(_searchController.text);
      }
      if (widget.openCreateOnStart && mounted) {
        // TABS-2: أيُّ خروجٍ من النموذج يُنهي هذه الفرعيّة.
        final done = ChildScreenNavigationScope.maybeOf(context)?.onFinished;
        openPicPosInvoiceForm().whenComplete(() => done?.call());
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _openNewInvoiceFromList() async {
    if (!await ensurePermission(
      ref,
      context,
      PermissionCodes.purchasesCreate,
      actionName: tr('فاتورة مشتريات جديدة'),
    )) {
      return;
    }
    if (!mounted) return;
    ref.read(screenNavigationProvider.notifier).open(
      AppScreen.purchaseInvoiceCreate.value,
    );
  }

  /// هل لهذه الفاتورة قيدٌ مُرحَّلٌ في الأستاذ **فعلاً**؟
  ///
  /// المصدرُ الأوّلُ `postedInvoiceIds` المحمَّلةُ في حالة المتحكّم — وهي
  /// مخرَجُ `AppDatabase.postedPurchaseInvoiceIds` الذي يقرأ
  /// `journal_entries` بـ`kPurchaseJeReferenceTypes`، عينُ ما يقرؤه مسارُ
  /// العكس عند التعديل.
  ///
  /// ⚠️ و`null` فيها **«لم يُعرَف بعد»** لا «لا شيءَ مُرحَّل»: الاستعلامُ يصل
  /// بعد التحميل الأوّل وقد يُخفق. فتُسأل القاعدةُ حينئذٍ بدل تخطّي التحذير
  /// صامتاً — وتخطّيه هو بعينه العطبُ الذي صُحِّح هنا.
  ///
  /// وتعذُّرُ القراءة (أو فاتورةٌ بلا معرِّف) ⇒ `true`: ثمنُ تحذيرٍ زائدٍ
  /// نقرةٌ، وثمنُ إسقاطه دفترُ أستاذٍ يُعكَس ويُعاد ترحيلُه بلا علم المستخدم.
  Future<bool> _hasPostedJournalEntry(InvoiceEntity invoice) async {
    final id = invoice.id;
    if (id == null) return true;
    final known = ref.read(purchaseInvoicesControllerProvider).postedInvoiceIds;
    if (known != null) return known.contains(id);
    try {
      final posted =
          await ref.read(databaseProvider).postedPurchaseInvoiceIds([id]);
      return posted.contains(id);
    } catch (_) {
      return true;
    }
  }

  /// Edit with confirmation if invoice has payments — verbatim from
  /// purchase_invoices_screen.dart's `_confirmEditInvoice`.
  Future<void> _confirmEditInvoice(InvoiceEntity invoice) async {
    // خطران يستدعيان التأكيد: مبلغٌ مدفوعٌ، **أو قيدٌ في الأستاذ**.
    //
    // ⚠️ **ولم يعد المقروءُ `isLocked`.** نصُّ الحوار يصف ما يحدث فعلاً —
    // عكسُ القيد وحركةِ المخزون والتكلفةِ المتوسّطة ثمّ إعادةُ ترحيلها —
    // لكنّ الشرطَ كان يقيس رايةً لا تعني ذلك: `updatePurchaseInvoice` ينادي
    // `_reverseOldPurchaseJournalEntry` **بلا شرط** ثمّ يعيد الترحيل، بينما
    // `createPurchaseInvoice` يرحّل قيدَه مُدمَجاً و**لا يرفع الرايةَ قطّ**
    // (موثَّقٌ حرفيّاً في `purchase_dao.dart` عند مسار الإلغاء).
    //
    // فالفاتورةُ الآجلةُ المنشأةُ من هذه الشاشة — `paid == 0` و
    // `isLocked == false` وقيدُها في الأستاذ — كانت تُعدَّل فيُعكَس قيدُها
    // ويُعاد ترحيلُه **بلا تحذيرٍ أصلاً**، وهي الحالةُ الشائعة.
    final isPosted = await _hasPostedJournalEntry(invoice);
    // القراءةُ قد تكون استعلاماً، فقد تُفكَّك الشاشةُ قبل أن يعود.
    if (!mounted) return;
    if (invoice.paid > 0 || isPosted) {
      // نمطُ ديالوجات PicPos — ونصُّ التأكيد لم يتغيّر حرفاً.
      final confirmed = await showPicPosConfirm(
        context,
        icon: PhosphorIconsBold.warning,
        accent: AppColors.warning,
        title: isPosted
            ? tr('تعديل فاتورة مُرحّلة محاسبياً')
            : tr('تعديل فاتورة مدفوعة'),
        message: isPosted
            ? tr('هذه الفاتورة مُرحّلة إلى دفتر الأستاذ. عند تغيير ما يؤثر (كالأصناف أو المبالغ أو المورد أو المستودع أو طريقة الدفع) يُعكس القيد المحاسبي وحركة المخزون والتكلفة المتوسطة ثم يُعاد ترحيلها بالقيم الجديدة، ويُسجَّل ذلك في سجل التدقيق. تعديل الملاحظات وحدها لا يعكس شيئاً.\n\nهل تريد المتابعة؟')
            : tr('هذه الفاتورة تم دفع مبلغ منها. عند تغيير ما يؤثر يُعكس القيد المحاسبي وحركة المخزون ويُعاد تطبيقهما. تعديل الملاحظات وحدها لا يعكس شيئاً.\n\nهل تريد المتابعة؟'),
        confirmLabel: tr('تعديل الفاتورة'),
      );
      // `bool` غيرُ لاغٍ الآن، فـ`!confirmed` تكافئ `confirmed != true`
      // السابقةَ بلا اعتمادٍ على انتباه المستدعي إلى `null`.
      if (!confirmed) return;
    }
    editInvoice(invoice);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(purchaseInvoicesControllerProvider);
    final controller = ref.read(purchaseInvoicesControllerProvider.notifier);

    // Purchase-edit policy (owner decision 2026-07-22): the edit button is
    // gated by the `purchases_edit` permission ONLY — never by `isLocked`.
    // Identical gate to purchase_invoices_screen.dart.
    final canEditPurchase =
        ref.watch(hasPermissionProvider(PermissionCodes.purchasesEdit)).value ??
            false;

    final narrowHeader = MediaQuery.sizeOf(context).width < 1200;
    return AppShortcuts(
      searchFocusNode: _searchFocusNode,
      searchController: _searchController,
      onNew: widget.openCreateOnStart
          ? openPicPosInvoiceForm
          : _openNewInvoiceFromList,
      child: PicPosScreenScaffold(
        // S4.1 — العنوانُ يطابق مدخلَ القائمة في PicPos. والشاشةُ لـPicPos
        // وحدَها (الفرع الآخر يبني `PurchaseInvoicesScreen`).
        title: tr('الاستعلام عن فواتير المشتريات'),
        icon: PhosphorIconsBold.receipt,
        // عند ١١٠٠ كان العنوانُ يُبتر أمام خمسة أزرار: يأخذ عرضَه، وتسقط
        // أيقوناتُ الأزرار النصّية دون ١٢٠٠.
        keepTitle: true,
        headerActions: [
          IconButton(
            icon: const Icon(PhosphorIconsBold.arrowClockwise),
            tooltip: tr('تحديث'),
            onPressed: () => ref.invalidate(purchaseInvoicesControllerProvider),
          ),
          const SizedBox(width: 8),
          _buildExcelMenu(context, ref),
          const SizedBox(width: 8),
          // WH-002: the accountant converts the receipts the warehouse phones
          // submitted (service re-checks `purchases_create`).
          if (ref.watch(hasPermissionProvider(PermissionCodes.purchasesCreate)).value ?? false) ...[
            OutlinedButton.icon(
              key: const Key('purchases.whReceipts'),
              onPressed: () => showWhReceiptsInboxDialog(context),
              icon: narrowHeader
                  ? null
                  : const Icon(PhosphorIconsBold.package, size: IconScale.small),
              label: Text(tr('استلامات المخازن')),
            ),
            const SizedBox(width: 8),
          ],
          OutlinedButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const PurchaseOrdersScreen()),
              );
            },
            icon: narrowHeader
                ? null
                : const Icon(PhosphorIconsBold.clipboardText,
                    size: IconScale.small),
            label:  Text(tr('طلبات الشراء')),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: widget.openCreateOnStart
                ? openPicPosInvoiceForm
                : _openNewInvoiceFromList,
            icon: narrowHeader
                ? null
                : const Icon(PhosphorIconsBold.plus, size: IconScale.action),
            label:  Text(tr('فاتورة جديدة')),
          ),
        ],
        // Day 11: unified loading / empty state via AppStateView.
        body: AppStateView(
          isLoading: state.isLoading,
          isEmpty: state.allInvoices.isEmpty && !state.isLoading,
          emptyMessage: tr('لا توجد فواتير مشتريات'),
          emptyIcon: PhosphorIconsBold.shoppingCart,
          child: Column(
            children: [
               SyncPendingBanner(
                tableName: 'purchase_invoices',
                label: tr('فاتورة مشتريات'),
              ),
              // شريطُ الإجماليّات — نحيفٌ نهائيّاً بقرار المالك 2026-09-18.
              const PurchasesTotalsBar(),

              // شريطُ الترشيح — حبّاتٌ دائريّةٌ + شرائحُ حالةٍ بعدّادات.
              PurchasesFilterBar(
                searchController: _searchController,
                searchFocusNode: _searchFocusNode,
              ),
              const SizedBox(height: 8),

              // ملاحظةُ تخطيط: `PurchasesInvoicesTable` ترجع `Expanded` من
              // جوّاها، فلا تُلَفّ بحاويةٍ بينها وبين الـ`Flex`.
              PurchasesInvoicesTable(
                onView: showInvoiceDetails,
                onEdit: _confirmEditInvoice,
                onPrint: printInvoice,
                canEdit: canEditPurchase,
                batchPanel: _buildBatchPanel(state, controller),
              ),
            ],
          ), // Column
        ), // AppStateView
      ),
    );
  }

  // ── Excel import/export menu — verbatim logic from the PopupMenuButton in
  // purchase_invoices_screen.dart (lines ~141-188), extracted as a helper. ──
  Widget _buildExcelMenu(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      icon: const Icon(PhosphorIconsBold.fileXls),
      tooltip: tr('استيراد / تصدير Excel'),
      onSelected: (value) async {
        final excelService = ref.read(excelServiceProvider) as ExcelService?;
        if (excelService == null) return;
        if (value == 'export_template') {
          final path = await excelService.exportPurchaseInvoicesTemplate();
          if (context.mounted) {
            AppToast.show(
              context,
              path != null ? tr('تم تصدير القالب بنجاح') : tr('فشل تصدير القالب'),
              type: path != null ? ToastType.success : ToastType.error,
            );
          }
        } else if (value == 'import') {
          final result = await excelService.importPurchaseInvoices();
          if (context.mounted) {
            AppToast.show(
              context,
              result.message,
              type: result.success ? ToastType.success : ToastType.error,
            );
            if (result.success) {
              ref.invalidate(purchaseInvoicesControllerProvider);
            }
          }
        }
      },
      itemBuilder: (context) => [
         PopupMenuItem(
          value: 'export_template',
          child: ListTile(
            leading: const Icon(PhosphorIconsBold.export),
            title: Text(tr('تصدير قالب فارغ')),
            dense: true,
          ),
        ),
         PopupMenuItem(
          value: 'import',
          child: ListTile(
            leading: const Icon(PhosphorIconsBold.upload),
            title: Text(tr('استيراد من Excel')),
            dense: true,
          ),
        ),
      ],
    );
  }

  /// لوحةُ التحديد الجماعيّ — تحلّ محلَّ لوحة الفاتورة حين يُحدَّد شيء.
  Widget _buildBatchPanel(PurchaseInvoicesScreenState state, PurchaseInvoicesController controller) {
    return PicPosDetailPanel(
      title: tr('تم تحديد {p0} فاتورة مسجلة', {'p0': state.selectedInvoices.length}),
      children: const [],
      actions: [
        PicPosWideAction(
          BPanelActions(
            actions: [
              TextButton.icon(
                onPressed: () {
                  controller.clearSelection();
                },
                icon: const Icon(PhosphorIconsBold.x, size: IconScale.small),
                label: Text(tr('إلغاء التحديد')),
              ),
              OutlinedButton.icon(
                onPressed: () => _batchPrint(state),
                icon: const Icon(PhosphorIconsBold.printer, size: IconScale.small),
                label: Text(tr('طباعة المحددة')),
              ),
              PicPosWideAction(
                Builder(
                  builder: (context) => OutlinedButton.icon(
                    style: PicPosButtonStyles.dangerOutlined(context),
                    onPressed: () async {
                      // حوارُ تأكيدٍ مدمِّر — أحمرُ وأيقونةُ سلّة، والافتراضُ
                      // **الرفضُ** حتى لو أُغلق بالنقر في الفراغ.
                      final confirm = await showPicPosConfirm(
                        this.context,
                        icon: PhosphorIconsBold.warning,
                        danger: true,
                        title: tr('تأكيد الحذف المجمع'),
                        message: tr('هل أنت متأكد من حذف {p0} فاتورة مشتريات محددة؟', {'p0': state.selectedInvoices.length}),
                        confirmLabel: tr('حذف الجميع'),
                      );

                      if (confirm) {
                        await _batchDelete(state, controller);
                      }
                    },
                    icon: const Icon(PhosphorIconsBold.trash, size: IconScale.small),
                    label: Text(tr('حذف المحددة')),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
  /// رفضُ فاتورةٍ لا يوقف الباقي، ولا يُعلَن نجاحٌ وقد رُفض منها شيء.
  Future<void> _batchDelete(PurchaseInvoicesScreenState state,
      PurchaseInvoicesController controller) async {
    final selected = state.selectedInvoices.toList();
    final refused = <String>[];
    var waiting = 0; // client device: sent, the main device has not answered
    for (final invoiceId in selected) {
      final inv = state.allInvoices.firstWhere((e) => e.id == invoiceId);
      try {
        await controller.deleteInvoice(invoiceId, inv.invoiceNumber, inv.total);
      } on PurchaseVoidPendingException {
        waiting++;
      } catch (e, st) {
        debugPrint('⚠️ batch delete ${inv.invoiceNumber}: $e\n$st');
        final reason = e.toString().replaceFirst('Exception: ', '').trim();
        final readable = RegExp(r'[\u0600-\u06FF]').hasMatch(reason);
        refused.add(
            '${inv.invoiceNumber}: ${readable ? reason : tr('تعذّر الحذف')}');
      }
    }
    controller.clearSelection();
    if (!mounted) return;
    final onHold = waiting == 0
        ? ''
        : tr(
            '{p0} من الفواتير المحددة بانتظار الجهاز الرئيسي — تبقى قائمة حتى يقبل إلغاءها',
            {'p0': waiting});
    if (refused.isEmpty) {
      AppToast.show(
          context, waiting == 0 ? tr('تم حذف الفواتير المحددة بنجاح') : onHold,
          type: waiting == 0 ? ToastType.success : ToastType.warning);
      return;
    }
    final more = refused.length > 3 ? '\n… +${refused.length - 3}' : '';
    AppToast.show(
      context,
      tr('حُذف {p0} ورُفض حذف {p1} من الفواتير المحددة:\n{p2}', {
            'p0': selected.length - refused.length - waiting,
            'p1': refused.length,
            'p2': '${refused.take(3).join('\n')}$more',
          }) +
          (waiting == 0 ? '' : '\n$onHold'),
      type: ToastType.error,
    );
  }

  void _batchPrint(PurchaseInvoicesScreenState state) {
    final selected = state.selectedInvoices;
    if (selected.isEmpty) return;

    final invoicesToPrint = state.allInvoices
        .where((inv) => selected.contains(inv.id))
        .toList();

    if (invoicesToPrint.isEmpty) {
      AppToast.show(context, tr('لم يتم العثور على الفواتير المحددة'), type: ToastType.warning);
      return;
    }

    // Fire-and-forget each print — printInvoice() handles its own errors and toasts
    for (final invoice in invoicesToPrint) {
      printInvoice(invoice);
    }

    AppToast.show(
      context,
      tr('جاري طباعة {p0} فاتورة...', {'p0': invoicesToPrint.length}),
      type: ToastType.info,
    );
  }

}

/// Compact badge surfaced next to a purchase invoice number when the
/// invoice has been returned (fully or partially) via the returns-screen
/// flow. Verbatim copy of `_PurchaseReturnBadge` from
/// purchase_invoices_screen.dart — private class, separate library, no
/// name clash with the UralCash original.
class _PurchaseReturnBadge extends StatelessWidget {
  final bool full;
  const _PurchaseReturnBadge({required this.full});

  @override
  Widget build(BuildContext context) {
    final color = full ? AppColors.error : AppColors.warning;
    return Tooltip(
      message: full
          ? tr('تم إرجاع الفاتورة بالكامل — راجع شاشة مرتجع المشتريات للتفاصيل')
          : tr('تم إرجاع جزء من الفاتورة — راجع شاشة مرتجع المشتريات للتفاصيل'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              full ? Icons.undo_rounded : Icons.rotate_left_rounded,
              size: IconScale.micro,
              color: color,
            ),
            const SizedBox(width: 3),
            Text(
              full ? tr('مُرتجعة') : tr('مُرتجعة جزئياً'),
              style: TextStyle(
                fontSize: FontScale.micro,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
