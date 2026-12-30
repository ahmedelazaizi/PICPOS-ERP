import 'package:picpos_erp/presentation/widgets/picpos_date_range_dialog.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/design_system/type_scale.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../widgets/unified_product_search_field.dart';
// دفعة ٩ — حرّاس sales_print و sales_amounts_view في ملفات الـpart تحت.
import '../../widgets/permission_guard.dart';
import '../../../core/permissions/permission_codes.dart';
import 'dart:ui' as ui;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/widgets/app_shortcuts.dart';
import '../../../core/utils/app_error_handler.dart';
import '../../../core/logging/diagnostic_logger.dart';
import '../../../core/widgets/app_toast.dart';
import '../../widgets/print_decision_toast.dart';
import '../../../services/dual_approval_service.dart';
import '../../../core/edition/edition_features.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/financial_utils.dart';
import '../../../core/utils/sale_rejection_text.dart';
import '../../../core/utils/time_display.dart';
import '../../../core/widgets/app_state_view.dart';

import '../../../data/providers/providers.dart';
import '../../../data/providers/invoice_edit_policy_provider.dart';
import '../../../data/repositories/void_on_host.dart' show VoidPendingException;
import '../../../data/repositories/invoice_shown_lines.dart';
import '../../../data/repositories/channel_price_book.dart';
import '../../../core/navigation/dirty_screens_registry.dart';
import '../../touch_keyboard/providers/touch_mode_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../data/database/sales_employee_link.dart';
import '../../../data/database/sync_interceptor.dart';
import '../../../domain/models/warehouse_branch_scope.dart';
import '../../../domain/models/default_tax_rate.dart';
import '../../../services/network_service.dart';
import '../../../core/constants/app_constants.dart' hide InvoiceStatus;
import '../../../core/enums/app_screen.dart';
import '../../../data/providers/screen_navigation_provider.dart';
import '../../screens/sales_invoices_controller.dart';

// Additional imports for sales_invoice_dialogs.dart / sales_invoice_save_edit.dart
import '../../widgets/searchable_unit_selection_dialog.dart';
import '../../../domain/entities/cart_item_entity.dart';
import '../../screens/quotations/quotations_controller.dart';
import '../../../services/quotations/quotation_save_bridge.dart';
// Fix round 1 (owner decision): full parity with UralCash — the Quotations
// tab is reused as-is, not copied (its own file, not a `part of`).
import '../../screens/quotations/quotations_tab.dart';
import '../../../domain/entities/quotation_entity.dart';
import '../../../domain/entities/invoice_entity.dart';
import '../../../domain/models/sales_invoice_net_settlement.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../shared_widgets/b_panel_actions.dart';
import '../../../domain/printing/cash_tender_tag.dart';
import '../../../domain/repositories/sales_repository.dart';
import '../../../core/tax/line_tax_rate_override.dart';
import 'sales_picpos_line_tax_audit.dart';
import '../../../domain/repositories/inventory_repository.dart' show WarehouseData;

import '../../../services/profit_margin_analysis_service.dart';
import '../../../domain/usecases/sales/calculate_profit_margin_usecase.dart';
import '../../widgets/common/common.dart';
// Spec 090 — the extracted full-screen sales-invoice form, standalone
// widget (NOT a part-file), reused as-is — see task brief §Reuse.
import '../../screens/widgets/sales_invoices/sales_invoice_form.dart';
import '../../screens/widgets/sales_invoices/quotation_save_lines.dart';

import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../shell/child_screen_navigation_scope.dart';
// تصميمُ 2026-08-21 — شاشةُ «فاتورة جديدة» المشتركة بين النمطَين.
import '../../invoice_form_picpos/picpos_invoice_form.dart';
import '../../invoice_form_picpos/picpos_invoice_scope.dart';
import '../../invoice_form_picpos/kept_route_page.dart';
// نموذجُ سطرِ الطباعة — لمعاينة A4 قبل الحفظ.
import '../../../services/printing/printing_models.dart' as print_models;
import '../../../domain/models/picpos_invoice_draft.dart';
import '../../shared_widgets/whatsapp_send_dialog.dart';
import '../../shared_widgets/sale_approval_retry.dart';
import '../../../domain/models/whatsapp_message.dart';
import '../../picpos_shell/picpos_attachments_panel.dart';
// J3 — «عميل نقدي»: الاسمُ لمرّةٍ واحدة و«حفظ كعميل دائم».
import '../../../domain/models/distribution_model.dart';
import '../../../web/web_write_guard.dart';
import 'permanent_customer_dialog.dart';
import 'sales_invoice_print_actions.dart';
import '../../widgets/any_permission_masked_text.dart';
import '../../widgets/sales_invoice_figures.dart';
import '../../shared_widgets/sales_invoice_returns_link.dart';

// ── Part files (منسوخة حرفياً من lib/presentation/screens/widgets/sales_invoices/
// — الشاشة الأصل `part of _SalesInvoicesScreenState` خاصة فما ينفعش تتعمل
// import، فبتنتقل بنسخ حرفي هنا؛ راجع تعليق مصيدة النسخ في رأس كل ملف). ─────
part 'sales_summary_cards.dart';
part 'sales_invoices_table.dart';
part 'sales_invoices_table_cells.dart';
part 'sales_filter_bar.dart';
part 'sales_invoice_dialogs.dart';
part 'sales_invoice_actions.dart';
part 'sales_invoice_save_edit.dart';
part 'sales_batch_action_bar.dart';
part 'sales_invoice_panel.dart';
part 'sales_invoice_cash_customer.dart';
part 'sales_invoice_employee.dart';

/// شاشة فواتير البيع بهوية PicPos. تُختار بالعلامة في app_main_screen
/// (كتالوج الشاشات). تعيد استخدام نفس `salesInvoicesControllerProvider` /
/// `SalesInvoiceForm` / `AddProductDialog` / `SearchableUnitSelectionDialog` /
/// `SyncPendingBanner` من UralCash — فقط طبقة العرض تبدّلت لـ `picpos_shell`.
///
/// Fix round 1 (owner decision) — parity: الأصل `sales_invoices_screen.dart`
/// يعرض تبويبَين دايماً وبلا أي شرط/صلاحية (`DefaultTabController(length: 2)`
/// ثابت، مفيش `PermissionGuard`/feature flag يلفّهم) — «فواتير المبيعات» و
/// «عروض الأسعار». هنا نفس الترتيب ونفس عدم الاشتراط، فقط التبويب مبني بـ
/// `TabController` صريح (نفس أسلوب `inventory_picpos_screen.dart`) عشان
/// الـ `TabBar` يتحط في `subHeader` بتاع `PicPosScreenScaffold` بدل ما يتحط
/// في `AppBar.bottom` الأصلي. تبويب «عروض الأسعار» يعيد استخدام `QuotationsTab`
/// و`quotationsControllerProvider` كما هما (بلا نسخ منطق). زر «حفظ كعرض سعر»
/// داخل `SalesInvoiceForm` نفسه (`onSaveQuotation`) يبقى شغّال بلا تغيير لأن
/// النموذج يُعاد استخدامه كما هو.
///
/// راجع lib/presentation/screens/sales_invoices_screen.dart (الأصل).
class SalesInvoicesPicposScreen extends ConsumerStatefulWidget {
  final bool quotationsOnly;

  /// S4.1 — مدخل «فاتورة مبيعات» (`SalesInvoiceCreatePage`): يفتح نموذجَ
  /// الإنشاء القائم مرّةً واحدةً بعد أوّل إطار.
  final bool openCreateOnStart;

  const SalesInvoicesPicposScreen({super.key, this.openCreateOnStart = false})
      : quotationsOnly = false;

  const SalesInvoicesPicposScreen.quotations({super.key})
      : quotationsOnly = true,
        openCreateOnStart = false;

  @override
  ConsumerState<SalesInvoicesPicposScreen> createState() =>
      _SalesInvoicesPicposScreenState();
}

/// عروض الأسعار — شاشةٌ مستقلّةٌ بمدخلها الجانبيّ تحت «فواتير المبيعات»
/// (كانت تبويباً ثانياً هنا). تعيد استعمال `QuotationsTab` وقِمع
/// `_createNewInvoice` نفسَه، فتعديلُ العرض وتحويلُه لفاتورة لم يتغيّرا.
class QuotationsPicposScreen extends SalesInvoicesPicposScreen {
  const QuotationsPicposScreen({super.key}) : super.quotations();
}

class _SalesInvoicesPicposScreenState
    extends ConsumerState<SalesInvoicesPicposScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_searchController.text.isNotEmpty) {
        ref
            .read(salesInvoicesControllerProvider.notifier)
            .updateSearchQuery(_searchController.text);
      }
      if (widget.openCreateOnStart && mounted) {
        // TABS-2: أيُّ خروجٍ من النموذج يُنهي هذه الفرعيّة.
        final done = ChildScreenNavigationScope.maybeOf(context)?.onFinished;
        _createNewInvoice().whenComplete(() => done?.call());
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
    if (widget.quotationsOnly) {
      _createNewInvoice();
      return;
    }
    if (!await ensurePermission(
      ref,
      context,
      PermissionCodes.salesCreate,
      actionName: tr('فاتورة بيع جديدة'),
    )) {
      return;
    }
    if (!mounted) return;
    ref.read(screenNavigationProvider.notifier).open(
      AppScreen.salesInvoiceCreate.value,
    );
  }

  @override
  Widget build(BuildContext context) {
    final quotationsOnly = widget.quotationsOnly;
    final state = ref.watch(salesInvoicesControllerProvider);
    final body = quotationsOnly
        ? QuotationsTab(
            onEditQuotation: (quotation) => _createNewInvoice(
              editQuotation: quotation,
              isConvert: false,
            ),
            onConvertQuotation: (quotation) => _createNewInvoice(
              editQuotation: quotation,
              isConvert: true,
            ),
          )
        : AppStateView(
            isLoading: state.isLoading,
            isEmpty: state.allInvoices.isEmpty && !state.isLoading,
            emptyMessage: tr('لا توجد فواتير مبيعات'),
            emptyIcon: PhosphorIconsBold.receipt,
            child: Column(
              children: [
                SyncPendingBanner(
                  tableName: 'sales',
                  label: tr('فاتورة مبيعات'),
                ),
                const SalesSummaryRow(),
                const SalesFilterBar(),
                const SizedBox(height: 8),
                // ملاحظة تخطيط: SalesInvoicesTable بترجع Expanded من جوّاها،
                // فما تتلفّش بحاوية بينها وبين الـFlex.
                SalesInvoicesTable(
                  onView: _showInvoiceDetails,
                  onEdit: _editInvoice,
                  onPrint: _printInvoice,
                  onDelete: _deleteInvoice,
                  onWhatsApp: _sendInvoiceWhatsApp,
                ),
              ],
            ),
          );

    return AppShortcuts(
      searchFocusNode: _searchFocusNode,
      searchController: _searchController,
      onNew: _openNewInvoiceFromList,
      child: PicPosScreenScaffold(
        // S4.1 — العنوانُ يطابق مدخلَ القائمة (ص2 01 من طلبات الشركة).
        title: quotationsOnly
            ? tr('عروض الأسعار')
            : tr('الاستعلام عن فواتير المبيعات'),
        subtitle: quotationsOnly
            ? tr('إدارة عروض الأسعار وتحويلها إلى فواتير')
            : tr('إدارة فواتير المبيعات ومتابعة التحصيل'),
        icon: quotationsOnly
            ? PhosphorIconsBold.fileText
            : PhosphorIconsBold.receipt,
        headerActions: [
          if (!quotationsOnly) ...[
            SalesSearchField(
              controller: _searchController,
              focusNode: _searchFocusNode,
            ),
            const SizedBox(width: 8),
          ],
          IconButton(
            icon: const Icon(PhosphorIconsBold.arrowClockwise),
            tooltip: tr('تحديث'),
            onPressed: quotationsOnly
                ? () => ref
                    .read(quotationsControllerProvider.notifier)
                    .loadQuotations(refresh: true)
                : () => ref
                    .read(salesInvoicesControllerProvider.notifier)
                    .refresh(),
          ),
          // Recovery tool: push local sales that haven't reached the server
          // yet — verbatim from sales_invoices_screen.dart's AppBar actions.
          if (!quotationsOnly &&
              (NetworkService.instance.isClient ||
                  NetworkService.instance.isMirror))
            IconButton(
              icon: const Icon(PhosphorIconsBold.cloudArrowUp),
              tooltip: tr('دفع الفواتير المحلية للسيرفر'),
              onPressed: () async {
                final syncRepo = ref.read(syncRepositoryProvider);
                AppToast.show(
                  context,
                  tr('جارى دفع الفواتير المحلية إلى السيرفر...'),
                  type: ToastType.info,
                );
                final result = await syncRepo.pushLocalSalesToServer();
                if (!context.mounted) return;
                AppToast.show(
                  context,
                  result.message,
                  type: result.success ? ToastType.success : ToastType.warning,
                );
                ref.read(salesInvoicesControllerProvider.notifier).refresh();
              },
            ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: _openNewInvoiceFromList,
            icon: const Icon(PhosphorIconsBold.plus, size: IconScale.action),
            label: Text(
              quotationsOnly ? tr('عرض سعر جديد') : tr('فاتورة جديدة'),
            ),
          ),
        ],
        body: body,
      ),
    );
  }
}
