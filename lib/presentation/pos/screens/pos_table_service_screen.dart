import 'package:picpos_erp/core/i18n/tr.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/design_system/spacing.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/providers.dart';
import '../../../data/providers/table_desk_providers.dart';
import '../../../data/providers/table_session_view_providers.dart';
import '../../../domain/entities/product_entity.dart';
import '../../../domain/entities/cart_item_entity.dart';
import '../../../domain/models/line_config.dart';
import '../../../domain/models/order_cart_rows.dart';
import '../../../domain/models/table_charge_check.dart';
import '../../../domain/models/table_order_totals.dart';
import '../providers/pos_controller.dart';
import '../providers/cart_controller.dart';
import '../providers/checkout_controller.dart';
import '../providers/pos_notification_provider.dart';
import '../providers/table_cart_loader.dart';
import '../providers/table_cart_scope.dart';
import '../widgets/catalog/pos_catalog.dart';
import '../widgets/pos_product_selection_panel.dart';
import '../widgets/payment_sheet.dart';
import '../widgets/pos_dialogs.dart' hide PaymentResult;
import '../widgets/table_pos/table_guests_dialog.dart';
import '../widgets/table_pos/table_held_payment.dart';
import '../widgets/table_pos/table_pos_header.dart';
import '../widgets/table_pos/table_pos_cart_panel.dart';
import '../widgets/table_pos/table_pos_summary.dart';
import '../dialogs/quick_add_product_dialog.dart';
import '../dialogs/unit_selection_dialog.dart';
// `TableSettleStatus` / `TableSettleOutcome` — نتيجةُ حلقةِ حجز→ترحيل→تثبيت.
import '../../../services/table_checkout_coordinator.dart';
import '../../../services/table_unbilled_lines.dart';
import '../../../services/tables_net/table_replica_sync.dart';
// `KitchenCartLine` — سطرُ السلّة كما يُحفَظ ويُرسَل.
import '../../../services/table_kitchen_dispatch.dart';
import '../../../core/logging/app_logger.dart';
import '../../../services/table_session_meta_service.dart';
import '../../../services/table_session_service.dart'
    show TableTransitionException;
import '../../../services/tables_net/branch_table_gateway.dart';
import '../../../services/tables_net/table_wire.dart' show TableErrorCode;
import '../../picpos_shell/picpos_surface.dart';
import '../../pos_picpos/providers/picpos_search_controller.dart';
import '../../screens/tables/table_action_gate.dart';
import '../../tables_picpos/widgets/restaurant_frame.dart';
import '../../tables_picpos/widgets/restaurant_style.dart';
import '../../widgets/table_host_status.dart';

// ── Part files (logic and operations) ──────────────────────────────────
part 'table_pos_dialogs.dart';
part 'table_pos_draft.dart';
part 'table_pos_head.dart';
part 'table_pos_kitchen_send.dart';
part 'table_pos_operations.dart';
part 'table_pos_remaining.dart';

class TablePosScreen extends ConsumerStatefulWidget {
  final int tableId;
  final String tableName;

  /// طباعةُ حساب الضيف — الفعلُ القائم في إدارة الطاولات، ومعه صلاحيّتُه.
  final Future<void> Function(BuildContext context)? onPrintBill;

  const TablePosScreen({
    super.key,
    required this.tableId,
    required this.tableName,
    this.onPrintBill,
  });

  @override
  ConsumerState<TablePosScreen> createState() => _TablePosScreenState();
}

class _TablePosScreenState extends ConsumerState<TablePosScreen>
    with
        _TablePosOperationsMixin,
        _TablePosKitchenMixin,
        _TablePosDialogsMixin,
        _TablePosDraftMixin,
        _TablePosHeadMixin,
        _TablePosRemainingMixin {
  /// شبكةُ الأصناف القديمة لترتيبها بالسحب.
  bool _arranging = false;

  /// فعلٌ جارٍ: ضغطةٌ ثانيةٌ أثناءه لا تُنشئ تذكرةً ولا تحصيلاً ثانياً.
  bool _busy = false;

  late final TableCartScope _cartScope;

  @override
  void initState() {
    super.initState();
    _cartScope = ref.read(tableCartScopeProvider.notifier)..enter();
    _initOperations();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      barcodeFocus.requestFocus();
      // Auto-select first category
      _autoSelectFirstCategory();
      _cartScope.startEmpty();
      // Load existing table order items into cart
      final refusal = await ref.read(posControllerProvider.notifier)
         .initTableOrder(widget.tableId, widget.tableName);
      if (!mounted) return;
      // لم يُفتح طلبٌ على الرئيسي: لا تبقى شاشةٌ على سلّةٍ ومعرّفِ طلبٍ سابقين.
      if (refusal != null) {
        AppToast.show(context, refusal, type: ToastType.error);
        Navigator.of(context).pop();
        return;
      }
      _markSaved();
    });
  }

  @override
  void dispose() {
    _disposeOperations();
    // المزوّداتُ لا تُكتب أثناء تفكيك الشجرة.
    final scope = _cartScope;
    Future.microtask(scope.leave);
    super.dispose();
  }

  Future<void> _once(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    try {
      await action();
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isProcessing = ref.watch(posControllerProvider.select((s) => s.isProcessing));
    final cart = ref.watch(cartControllerProvider);
    final session = ref.watch(liveTableSessionsProvider).value?[widget.tableId];
    final table = (ref.watch(activeRestaurantTablesProvider).value ?? const [])
        .where((t) => t.id == widget.tableId)
        .firstOrNull;
    final section = (ref.watch(restaurantSectionsProvider).value ?? const [])
        .where((s) => s.id == table?.sectionId)
        .firstOrNull;
    final rows = _rowsOf(cart, session);
    final headKnown = ref.watch(tablesHostV2Provider).value ?? false;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) return;
          await _once(_handleBack);
        },
        child: Stack(
          children: [
            RestaurantFrame(
              tab: RestaurantTab.order,
              onTab: (_) => _once(_handleBack),
              child: TableHostWatch(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final compact = box.maxHeight < 600;
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: RestaurantCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TablePosHeader(
                                  tableName: widget.tableName,
                                  sectionName: section?.name,
                                  guestCount: session?.guestCount,
                                  capacity: table?.capacity,
                                  sessionNo: session?.sessionNo,
                                  reference: session?.billReference,
                                  onGuests: headKnown && session != null
                                      ? () => _once(() => _editGuests(
                                          session, table?.capacity ?? 0))
                                      : null,
                                  onCustomerChanged:
                                      headKnown ? _saveCustomer : null,
                                  onBack: () => _once(_handleBack),
                                  arranging: _arranging,
                                  onToggleArrange: () => setState(
                                      () => _arranging = !_arranging),
                                ),
                                Divider(
                                    height: 1, color: context.picposHairline),
                                Expanded(
                                  child: PosProductSelectionPanel(
                                    barcodeController: barcodeController,
                                    barcodeFocus: barcodeFocus,
                                    onSearchBarcode: _searchBarcode,
                                    onProductTap: _handleProductTap,
                                    catalog: _arranging
                                        ? null
                                        : ColoredBox(
                                            color: context.picposCard,
                                            child: _catalog(),
                                          ),
                                  ),
                                ),
                                if (!compact)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 5),
                                    child: Text(
                                      tr('اختر الصنف لإضافته · التصنيفات الفعلية فقط · البحث يشمل جميع الأصناف'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: FontScale.micro,
                                          color: context.picposMuted),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: Spacing.md),
                        SizedBox(
                          width: box.maxWidth >= 1300
                              ? 424
                              : box.maxWidth >= 1000
                                  ? 372
                                  : 344,
                          child: RestaurantCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (session?.paymentPending ?? false)
                                  TableHeldPaymentBar(
                                      onResolve: () =>
                                          _once(_resolveHeldPayment)),
                                Expanded(child: _cartPanel(rows, session)),
                                TablePosSummary(
                                  rows: rows,
                                  stateKnown: session != null,
                                  totals: _totalsOf(cart, session),
                                  paid: session?.paid ?? 0,
                                  compact: compact,
                                  onSendToKitchen: () => _once(_sendToKitchen),
                                  onCheckout: () => _once(_checkoutTable),
                                  onSaveAndBack: () => _once(_saveAndBack),
                                  onPrintBill: () => _once(_printBill),
                                  onAccountSettings: () =>
                                      _showAccountSettings(session),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            if (isProcessing) _buildProcessingOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _catalog() => PosCatalog(
        onProductTap: _handleProductTap,
        defaultGroupKey: 'table_order_default_group',
        groupCaptions: ref.watch(categoryStationNamesProvider).value ?? const {},
        colors: PosCatalogColors(
          selectedFill: context.restaurantDueFill,
          onSelected: RestaurantColors.onFill,
          accent: context.restaurantBlueInk,
          accentFill: context.restaurantBlueFill,
          danger: context.restaurantRedInk,
        ),
      );

  Widget _cartPanel(List<OrderCartRow> rows, TableSessionSnapshot? session) {
    final cart = ref.read(cartControllerProvider.notifier);
    return TablePosCartPanel(
      rows: rows,
      stateKnown: session != null,
      onUpdateQuantity: cart.updateQuantity,
      onRemove: cart.removeFromCart,
      onAddNote: (index) async {
        if (!await ensurePosNoteAddPermission(ref, context)) return;
        final row = rows
            .where((r) =>
                r.cartIndex == index && r.kind == OrderRowKind.fresh)
            .firstOrNull;
        await _showNoteDialog(
            index, ref.read(cartControllerProvider).items[index],
            sentPart: row?.sentPart ?? 0);
      },
      onCorrectSent: (row) => _once(() => _correctSent(row)),
      onClearFresh: () => _once(() => _clearFresh(rows)),
      onClearTable: () => _once(_handleClearTable),
    );
  }

  void _showAccountSettings(TableSessionSnapshot? session) => showDialog<void>(
        context: context,
        builder: (_) => TableAccountSettingsDialog(
          discountType: session?.discountType,
          discountValue: session?.discountValue ?? 0,
          onToggleTax: _toggleOrderTax,
        ),
      );

  Widget _buildProcessingOverlay() {
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.5),
        child:  Center(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(tr('جاري تحميل الطلب...')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
