import 'package:picpos_erp/core/i18n/tr.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import '../../../core/design_system/type_scale.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_api_client/picpos_api_client.dart'
    show normalizeScannedBarcode;

import '../../../core/theme/app_colors.dart';
import '../../../core/config/quick_sale_kitchen_print_policy.dart';
import '../../../core/logging/diagnostic_logger.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/utils/number_utils.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/widgets/app_toast.dart';
import '../../widgets/invoice_ref_text.dart';
import '../../widgets/print_decision_toast.dart';
import '../../../data/providers/providers.dart';
import '../../../data/providers/quick_sale_policy_providers.dart';
import '../../../services/client_write_interceptor.dart';
import '../../../services/manager_approval_cache.dart';
import '../../../services/shift_dialog_session_guard.dart';
import '../../../services/templated_invoice_service.dart'
    show TemplatePrintException;
import '../../widgets/permission_guard.dart'
    show requestManagerApproval, ensurePermission;
import '../../pos/widgets/pos_opening_balance_dialog.dart';
import '../../../domain/entities/cart_item_entity.dart';
import '../../../domain/entities/cart_meals.dart';
import '../../../domain/entities/product_entity.dart';
import '../widgets/picpos_payment_methods.dart';
import '../widgets/picpos_one_time_customer.dart'
    show posCashCustomerIdProvider;
import '../widgets/picpos_shift_conflict_dialog.dart';
import '../../../core/utils/financial_utils.dart';
import '../../../services/cash_drawer_voucher_trigger.dart';
import '../../../domain/models/quick_sale_policy.dart';
import '../../../domain/models/sales_return_refund_split.dart';
import '../../../domain/models/shift_open_gate.dart';
import '../../../services/delta_pull_service.dart';
import '../../../services/network_service.dart';
import '../../shift_close_picpos/screens/shift_close_picpos_screen.dart';
import '../../../domain/usecases/sales/add_to_cart_usecase.dart'
    show resolveStackingFlags;
import '../../../services/cash_drawer_service.dart';
import '../../../services/should_open_drawer.dart';
import '../../../services/journal_entry_diagnostics.dart';
import '../../widgets/dialogs/app_confirm_dialog.dart';
import '../../exchange/exchange_flow.dart';
import '../../pos/providers/cart_controller.dart';
import '../../pos/providers/checkout_controller.dart';
import '../../pos/logic/pos_catalog_rules.dart' show posCatalogShows;
import '../../pos/providers/pos_controller.dart';
import '../../pos/providers/pos_unavailable_products.dart';
import '../../pos/providers/pos_notification_provider.dart';
import '../providers/picpos_search_controller.dart';
import '../../pos/services/scale_barcode_handler.dart';
import '../../pos/dialogs/quick_add_product_dialog.dart';
import '../../pos/dialogs/unit_selection_dialog.dart';
import '../../pos/widgets/held_orders_dialog.dart';
import '../../pos/widgets/pos_cash_tendering_dialog.dart';
import '../../pos/widgets/pos_customer_selection_dialog.dart';
import '../../pos/widgets/pos_dialogs.dart' hide PaymentResult;
import '../../pos/widgets/pos_edit_invoice_dialog.dart';
import '../../pos/widgets/pos_previous_expenses_dialog.dart';
import '../../pos/widgets/pos_previous_invoices_dialog.dart';
import '../../pos/widgets/product_pricing_inquiry.dart';
import '../../shift_close_picpos/widgets/picpos_cashier_closing_dialog.dart';
import '../widgets/picpos_cost_required_dialog.dart';
import '../widgets/qs/qs_catalog_panel.dart';
import '../widgets/qs/qs_center_panel.dart';
import '../widgets/qs/qs_columns.dart';
import '../widgets/qs/qs_side_panel.dart';
import '../widgets/qs/qs_status_bar.dart';
import '../widgets/customer/qs_new_customer.dart';
import '../widgets/picpos_customer_receipt_button.dart'
    show openPicPosCustomerReceipt;
import '../widgets/picpos_last_invoice_dialog.dart';
import '../widgets/picpos_numeric_keypad_dialog.dart';
import '../widgets/picpos_cart_permissions.dart';
import '../widgets/picpos_pos_shortcuts.dart';
import '../widgets/picpos_pos_text.dart';
import '../widgets/picpos_quick_return_lines_table.dart';
import '../widgets/picpos_switch_user_dialog.dart';
import '../widgets/picpos_top_bar.dart';
import '../widgets/quick_sale_shift_notice.dart';
import '../providers/pos_return_mode_provider.dart';
import '../providers/pos_exchange_mode_provider.dart';
import '../providers/pos_return_entry_provider.dart';
import '../../../domain/models/no_invoice_return_policy.dart';
import '../../../domain/usecases/sales/cart_settlement_plan.dart';
import '../state/pos_return_mode.dart';
import '../state/pos_exchange_mode.dart';
import '../../../domain/models/exchange_settlement.dart';
// `ExchangeResult` — نتيجةُ الاستبدال بأرقامِ الدرج المقيسة. مستودعٌ لا قاعدة:
// حارسُ `presentation_db_import_guard` يمنع `data/database` وحدَه.
import '../../../data/repositories/exchange_repository_impl.dart';
import '../../../domain/models/returnable_line.dart';
import '../../shared_widgets/open_shift_prompt.dart';
import '../../shared_widgets/shift_drawer_gate.dart';

part 'picpos_pos_operations.dart';
part 'picpos_pos_decisions.dart';
part 'picpos_pos_product_entry.dart';
part 'picpos_pos_barcode_scan.dart';
part 'picpos_pos_cart_edit.dart';
part 'picpos_pos_checkout.dart';
part 'picpos_pos_checkout_support.dart';
part 'picpos_pos_invoice_actions.dart';
part 'picpos_pos_return.dart';
part 'picpos_pos_exchange.dart';
part 'picpos_pos_drawer.dart';
part 'picpos_pos_quick_return_invoice_picker_dialog.dart';
part 'picpos_pos_quick_return_lines_editor_dialog.dart';
part 'picpos_pos_quick_return_cart.dart';
part 'picpos_pos_clear_cart.dart';
part 'picpos_pos_no_invoice_return.dart';
part 'picpos_pos_oversell_badge.dart';

/// PicPos point-of-sale screen.
///
/// Selected by BRAND, not by profile — see `app_main_screen.dart`. The layout
/// is the approved design document's: catalogue, cart, and the customer /
/// operations / totals column, under the navy bar and above the status bar.
///
/// It shares most of the engine: `cart_controller`, `checkout_controller`
/// and every dialog are the same objects the UralCash screen uses. Nothing
/// about pricing, stock or accounting is re-implemented here — this class
/// owns layout and key handling, and that is all.
///
/// ⚠️ **باستثناءٍ واحدٍ منذ 2026-08-29**: بحثُ الباركود صار نسخةً مستقلّةً
/// (`../providers/picpos_search_controller.dart`) ليحمل «سؤال عن الكمية
/// قبل الإضافة» على مسار المسح بلا أن يمسّ شاشتَي UralCash المجمّدتَين.
class PicPosPosScreen extends ConsumerStatefulWidget {
  final bool showBackButton;

  const PicPosPosScreen({super.key, this.showBackButton = false});

  @override
  ConsumerState<PicPosPosScreen> createState() => _PicPosPosScreenState();
}

class _PicPosPosScreenState extends ConsumerState<PicPosPosScreen>
    with _PicPosOperations {
  @override
  final TextEditingController barcodeController = TextEditingController();
  @override
  final FocusNode barcodeFocus = FocusNode();

  final FocusNode _keyboardFocus = FocusNode();
  late final VoidCallback _clearOnExit;

  @override
  int? selectedIndex;

  @override
  void initState() {
    super.initState();
    _clearOnExit = createQuickReturnModeExitReset(ref);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      barcodeFocus.requestFocus();
      unawaited(DiagnosticLogger.log('PICPOS-POS', 'screen mounted'));
      // Parity with UralCash PosScreenV2.initState: prompt the cashier to open
      // a shift (opening balance) on landing if none is open. Shares the
      // session guard with MainScreen._enforceShiftForCashier so it never
      // double-prompts. Was missing from this fork → PicPos cashiers/managers
      // never saw the open-shift dialog.
      _ensureShiftOpen();
    });
  }

  @override
  void dispose() {
    _clearOnExit();
    barcodeController.dispose();
    barcodeFocus.dispose();
    _keyboardFocus.dispose();
    super.dispose();
  }

  /// خريطة مفاتيح الشاشة — الأفعال. التسميات في [picposShortcutLabels].
  ///
  /// ── ليه خريطة ومش سلسلة `if/else` ─────────────────────────────────────
  /// كان فيه قائمة تسميات (`_shortcuts()`) للشريط السفلي وسلسلة `if/else`
  /// للمعالج، والتعليق القديم كان بيوعد إنهم من مصدر واحد فما يختلفوش. الشريط
  /// اتشال (طلب ٤) فالوعد ده مات — والـ `assert` تحت هو اللي بيحرسه بدلاً منه:
  /// مفتاح يتضاف هنا ويُنسى في التوثيق (أو العكس) بيفشل صريح في أول ضغطة زر
  /// في الديباج، مش بيبقى اختصار ميت بصمت في الإنتاج.
  Map<LogicalKeyboardKey, VoidCallback> _keyActions() {
    final actions = <LogicalKeyboardKey, VoidCallback>{
      LogicalKeyboardKey.f1: _focusSearch,
      LogicalKeyboardKey.f2: _saveOnly,
      LogicalKeyboardKey.f3: _showLastInvoice,
      LogicalKeyboardKey.f4: _handleCheckout,
      LogicalKeyboardKey.f5: _pickCustomer,
      LogicalKeyboardKey.f6: () => _unlessInMode(_holdOrder),
      LogicalKeyboardKey.f7: () => _unlessInMode(_showHeldOrders),
      LogicalKeyboardKey.f8: () => _unlessReturning(_editInvoiceDiscount),
      LogicalKeyboardKey.f9: _openPriceInquiry,
      LogicalKeyboardKey.f10: () => _unlessInMode(_quickReturnByKey),
      LogicalKeyboardKey.enter: () => _onSelectedLine(_editSelected),
      LogicalKeyboardKey.delete: () => _onSelectedLine(_deleteSelected),
      LogicalKeyboardKey.escape: _leaveMode,
      LogicalKeyboardKey.arrowDown: () => _moveSelection(1),
      LogicalKeyboardKey.arrowUp: () => _moveSelection(-1),
    };
    assert(
      actions.length == picposShortcutLabels.length &&
          actions.keys.every(picposShortcutLabels.containsKey),
      'اختصارات البيع السريع اختلفت عن توثيقها: '
      'أفعال=${actions.keys} توثيق=${picposShortcutLabels.keys}. '
      'حدِّث picpos_pos_shortcuts.dart مع أي تغيير هنا.',
    );
    return actions;
  }

  void _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return;
    final keys = HardwareKeyboard.instance;
    if (keys.isAltPressed || keys.isControlPressed || keys.isMetaPressed) {
      // المفتاحُ الفيزيائيّ: على اللوحة العربية V وZ حرفان آخران.
      if (keys.isAltPressed && event.physicalKey == PhysicalKeyboardKey.keyV) {
        _openCustomerVoucher();
      } else if (keys.isControlPressed &&
          event.physicalKey == PhysicalKeyboardKey.keyZ) {
        _unlessTyping(_undoRemove);
      }
      return; // Alt+F4 يغلق البرنامج، لا «دفع».
    }
    final key = event.logicalKey == LogicalKeyboardKey.numpadEnter
        ? LogicalKeyboardKey.enter
        : event.logicalKey;
    if (!picposShortcutAllowed(ref, key)) return; // زرٌّ مخفيّ
    _keyActions()[key]?.call();
  }

  bool get _inReturnOrExchange =>
      ref.read(posReturnModeProvider) != null ||
      ref.read(posExchangeModeProvider) != null;

  /// ما يعطّله وضعُ المرتجع أو الاستبدال في الأزرار يعطّله في المفاتيح.
  void _unlessInMode(VoidCallback action) {
    if (!_inReturnOrExchange) action();
  }

  void _unlessReturning(VoidCallback action) {
    if (ref.read(posReturnModeProvider) == null) action();
  }

  /// Enter وDelete وCtrl+Z مفاتيحُ كتابةٍ أيضاً: تعمل على السلّة فقط حين لا
  /// يُكتب شيء — حقلُ الباركود فارغٌ، أو لا حقلَ تحت المؤشّر. وEnter الذي
  /// يُنهي به الماسحُ مسحتَه يصل والحقلُ فيه نصُّها فلا يفتح شيئاً؛ ومهلةُ
  /// [_scanSuffix] لماسحٍ يُلحق بها سطراً ثانياً.
  void _unlessTyping(VoidCallback action) {
    final focus = FocusManager.instance.primaryFocus;
    final onBarcode = focus == barcodeFocus && barcodeController.text.isEmpty;
    if (!onBarcode && focus != _keyboardFocus) return;
    final last = _lastScanAt;
    if (last != null && DateTime.now().difference(last) < _scanSuffix) return;
    action();
  }

  static const Duration _scanSuffix = Duration(milliseconds: 400);
  DateTime? _lastScanAt;

  Future<void> _scan(String barcode) {
    if (barcode.trim().isNotEmpty) _lastScanAt = DateTime.now();
    return _searchBarcode(barcode);
  }

  void _focusSearch() {
    barcodeFocus.requestFocus();
    barcodeController.selection = TextSelection(
      baseOffset: 0,
      extentOffset: barcodeController.text.length,
    );
  }

  void _quickReturnByKey() {
    final perms =
        ref.read(currentUserPermissionsProvider).asData?.value ??
        const <String>[];
    // الزرُّ مخفيٌّ عمّن لا يملك المنحة، فمفتاحُه كذلك.
    if (showQuickReturnButtonCodes(perms)) _showQuickReturn();
  }

  /// Enter/Delete على السطر المحدَّد. بلا سطرٍ محدَّدٍ لا شيءَ ولا رسالة: هما
  /// مفتاحان يُضغطان عرضاً. وفي المرتجع الجدولُ المعروضُ ليس سلّةَ البيع.
  void _onSelectedLine(VoidCallback action) {
    if (selectedIndex == null) return;
    if (ref.read(posReturnModeProvider) == null) _unlessTyping(action);
  }

  /// Esc لا يمسح فاتورةَ بيع (قرارُ الوثيقة ١٦): يُنهي وضعَ المرتجع أو
  /// الاستبدال بتأكيده، وفيما عداه يعيد المؤشّرَ إلى الباركود. والنوافذُ
  /// المفتوحة تُغلقه بنفسها قبل أن يصل هنا.
  void _leaveMode() =>
      _inReturnOrExchange ? _cancelInvoice() : _refocusScanner();

  /// اختيارُ سطرٍ يعيد المؤشّرَ إلى الباركود كي تعمل المفاتيحُ والماسحُ بعده؛
  /// وحين تُطفئ السياسةُ ذلك تأخذه الشاشةُ نفسُها.
  void _selectLine(int index) {
    setState(() => selectedIndex = index);
    _refocusScanner();
    // طلبُ التركيز يُطبَّق بعد هذه الدالّة، فيُفحص أثرُه بعد الإطار لا هنا.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && FocusManager.instance.primaryFocus is FocusScopeNode) {
        _keyboardFocus.requestFocus();
      }
    });
  }

  void _moveSelection(int delta) {
    final items = ref.read(cartControllerProvider).items;
    // مكوّناتُ الوجبة تُتخطّى: السطرُ سطرُها.
    final lines = [
      for (final (index, i) in items.indexed)
        if (!i.comboPortion) index,
    ];
    if (lines.isEmpty) return;
    setState(() {
      final selected = selectedIndex;
      final current = selected == null
          ? (delta > 0 ? -1 : lines.length)
          : lines.lastIndexWhere((index) => index <= selected);
      selectedIndex = lines[(current + delta).clamp(0, lines.length - 1)];
    });
  }

  /// نصيبُ العمود الأوسط (السلّة) من عرض الشاشة — انظر [QsColumns].
  ///
  /// غيرُ مقفولٍ ⇒ يبدأ من الافتراضيّ والسحبُ هو المصدر. ومقفولٌ من الإعدادات
  /// ⇒ قيمةُ `pos_cart_ratio_value` هي المصدر (معناها هناك «السلّةُ كذا٪»)،
  /// مقصوصةً إلى المدى الذي تتّسع له ثلاثةُ أعمدة.
  double _centerShare = QsColumns.defaultCenterShare;

  double get centerShare {
    final locked = ref.watch(posCartRatioLockedProvider).value ?? false;
    if (locked) {
      return QsColumns.clampShare(
        ref.watch(posCartRatioValueProvider).value ??
            QsColumns.defaultCenterShare,
      );
    }
    return _centerShare;
  }

  @override
  Widget build(BuildContext context) {
    // ⚠️ **تسخينُ سياسة البيع السريع — لا تحذفها ظنّاً أنّها بلا استعمال.**
    //
    // `quickSalePolicyProvider` مستقبليٌّ، و`_refocusScanner` تقرأه **متزامناً**
    // لأنّها مسارٌ ساخنٌ يلمسه كلُّ مسحةٍ ولا يحتمل إطارَ انتظار. وبلا مراقبٍ
    // في الشجرة يبقى بارداً فترجع تلك القراءةُ `null` أبداً — فيسقط الكودُ
    // إلى «السلوك القائم» ويبدو الإعدادُ مُهمَلاً. (‏بلاغُ المالك 2026-08-30)
    //
    // والمراقبةُ هنا تُبقيه حيّاً وتُعيد جلبَه فورَ `invalidate` بعد الحفظ.
    ref.watch(quickSalePolicyProvider);

    // ⚠️ **ومزوّدُ التكديس معه — لا تحذفها ظنّاً أنّها بلا استعمال.**
    //
    // `preventItemStackingProvider` مستقبليٌّ أيضاً، ويُقرأ بارداً في
    // `_addProductWithUnits` وفي متحكّم المسح بـ`.value ?? false`. وبلا
    // مراقبٍ يبقى بارداً فترجع `null`، و`?? false` تقرؤها «التجميعُ
    // مسموح» — فمديرٌ يُطفئ «تجميع الصنف المتكرر» والقاعدةُ تحفظ `true`
    // والكاشيرُ يرى الأصنافَ تندمج. صفٌّ موسومٌ «منفَّذ» ولا يعمل.
    //
    // وهو نفسُ عطبِ القراءة الباردة في **مزوّدٍ ثانٍ**: إصلاحُ 2026-08-30
    // غطّى `quickSalePolicyProvider` وحدَه، و`merge` أحدُ صفَّين لا
    // يمرّان به. (‏بلاغُ اختبارات الوظائف 2026-08-30 · D1)
    ref.watch(preventItemStackingProvider);

    watchPicposShortcuts(ref);
    final isProcessing = ref.watch(
      posControllerProvider.select((s) => s.isProcessing),
    );
    // وضعُ المرتجع (جولةُ إصلاح ٢ — مانعٌ ١): تعطيلُ زرّ «الفواتير المعلّقة»
    // في الشريط العلويّ بصرياً، فوق حراسة `_showHeldOrders` نفسِها. راجع
    // تعليقَ `PicPosTopBar.onHeldOrders`.
    // ووضعُ الاستبدال يعطّله كذلك: `_showHeldOrders` **يحذف الطلبَ المعلَّق
    // من القاعدة** عند استرجاعه، فتركُه مفتوحاً أثناء استبدالٍ قائمٍ يُبيد
    // طلباً معلَّقاً نهائياً مقابل سلّةٍ لن تُحفَظ بيعاً عاديّاً.
    final returnModeActive =
        ref.watch(posReturnModeProvider) != null ||
        ref.watch(posExchangeModeProvider) != null;

    // تُبنى هنا لا داخل `LayoutBuilder`: قراءاتُ `ref.watch` فيها تخصّ `build`.
    final share = centerShare;
    final ratioLocked = ref.watch(posCartRatioLockedProvider).value ?? false;
    final gridColumns = ref.watch(posGridColumnsProvider).value ?? 8;
    final catalog = _buildBrowsePanel();
    final center = _buildCenterPanel();
    final side = _buildSidePanel();

    return Directionality(
      textDirection: Directionality.of(context),
      child: KeyboardListener(
        focusNode: _keyboardFocus,
        autofocus: true,
        onKeyEvent: _handleKey,
        child: Stack(
          children: [
            // ⚠️ **لا `backgroundColor` هنا.** كان `AppColors.posBackground`
            // وهو `#F1F5F9` ثابتُ الوضعِ الفاتحِ وحدَه، فأوسعُ سطحٍ في شاشة
            // الكاشير كان يبقى فاتحاً والثيمُ حولَه يقلب — وهو الشطرُ الأوّلُ
            // من بلاغ المالك 2026-08-29 («توزيعُ الوضع على الشاشة»).
            //
            // والتجاوزُ **يُحذَف ولا يُستبدَل**: `PicPosTheme` يعرّف
            // `scaffoldBackgroundColor` للوضعَين (`_canvas` · `_canvasDark`)،
            // فحذفُ السطر يجعل الشاشةَ تتبع الثيمَ كبقيّةِ شاشات PicPos بدل
            // أن تحمل رمزاً ثانياً يفترق عنه.
            Scaffold(
              body: Column(
                children: [
                  PicPosTopBar(
                    showBackButton: widget.showBackButton,
                    onBack: () => Navigator.of(context).maybePop(),
                    onHeldOrders: returnModeActive ? null : _showHeldOrders,
                    // Task 10B — يسدّ فجوة إن كاشير PicPos ما عندوش أي طريقة
                    // يقفل الوردية. الفعل نفسه (10C يبدّله للمعاد تصميمه)؛
                    // حارس الصلاحية يعيش داخل `PicPosTopBar` نفسها.
                    onCloseShift: () =>
                        PicposCashierClosingDialog.show(context),
                    onSwitchUser: _switchUser,
                    onCustomers: _pickCustomer,
                    onExpenses: _showExpenses,
                  ),
                  const QuickSaleShiftNotice(),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      // RTL: the first child renders on the RIGHT —
                      // catalogue, cart, then the customer/totals column.
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final columns = QsColumns.of(
                            box.maxWidth,
                            centerShare: share,
                          );
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                width: columns.catalog,
                                // نطاقٌ محلّيّ: الإعدادُ مشتركٌ مع الطاولات
                                // فلا يُمَسّ، ويُقصّ لهذا العمود وحدَه.
                                child: ProviderScope(
                                  overrides: [
                                    posGridColumnsProvider.overrideWithValue(
                                      AsyncData(
                                        columns.gridColumns(gridColumns),
                                      ),
                                    ),
                                  ],
                                  child: catalog,
                                ),
                              ),
                              _buildResizeHandle(
                                box.maxWidth,
                                locked: ratioLocked,
                              ),
                              SizedBox(width: columns.center, child: center),
                              const SizedBox(width: QsColumns.gap),
                              SizedBox(width: columns.side, child: side),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                  const QsStatusBar(),
                ],
              ),
            ),
            if (isProcessing) _buildProcessingOverlay(),
          ],
        ),
      ),
    );
  }

  /// Divider between the catalogue and the cart. Drag it to trade grid space
  /// for cart space; double-tap restores the default split.
  ///
  /// Collapses to a plain gap when `pos_cart_ratio_locked` is on — an admin
  /// who pinned the split does not want a cashier's stray drag to move it, and
  /// a handle that silently does nothing is worse than no handle.
  Widget _buildResizeHandle(double width, {required bool locked}) {
    if (locked) return const SizedBox(width: QsColumns.handle);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (details) {
        // The handle follows the pointer: in RTL the cart is LEFT of it, so
        // dragging right widens the cart; mirrored in LTR.
        final rtl = Directionality.of(context) == TextDirection.rtl;
        final grow = rtl ? details.delta.dx : -details.delta.dx;
        setState(() {
          _centerShare = QsColumns.clampShare(_centerShare + grow / width);
        });
      },
      onDoubleTap: () =>
          setState(() => _centerShare = QsColumns.defaultCenterShare),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeLeftRight,
        child: Container(
          width: QsColumns.handle,
          margin: const EdgeInsets.symmetric(vertical: 2),
          alignment: Alignment.center,
          child: Container(
            width: 4,
            decoration: BoxDecoration(
              color: context.picposHairline,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Center(
              child: Icon(
                PhosphorIconsBold.dotsSixVertical,
                size: 11,
                color: context.picposMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Browsing column — see [QsCatalogPanel].
  Widget _buildBrowsePanel() {
    return QsCatalogPanel(
      barcodeController: barcodeController,
      barcodeFocus: barcodeFocus,
      onSearchBarcode: _scan,
      onProductTap: _handleProductTap,
      onOffersClosed: _refocusScanner,
    );
  }

  /// Cart column — [QsCenterPanel] (header, lines).
  Widget _buildCenterPanel() {
    final returnMode = ref.watch(posReturnModeProvider);

    return QsCenterPanel(
      returnInvoiceNumber: _returnInvoiceNumber,
      exchangeInvoiceNumber: _exchangeInvoiceNumber,
      returnTable: returnMode != null
          ? _buildQuickReturnTable(returnMode)
          : null,
      selectedIndex: selectedIndex,
      onSelect: _selectLine,
      onRemove: _removeAt,
      onRefocusScanner: _refocusScanner,
      onShowLastInvoice: _showLastInvoice,
      onCancelInvoice: _cancelInvoice,
      sizeRatio: _centerShare,
      onSizeRatio: (r) =>
          setState(() => _centerShare = QsColumns.clampShare(r)),
      oversellBadge: const _OversellBadge(),
      returnEntryToggle: PicPosReturnEntryToggle(
        onToggle: _toggleReturnEntryMode,
      ),
      clearCartButton: PicPosClearCartButton(onClear: _cancelInvoice),
    );
  }

  /// Customer, operations, totals and payment — [QsSidePanel].
  Widget _buildSidePanel() {
    return QsSidePanel(
      onCheckout: _handleCheckout,
      onSave: _saveOnly,
      onLastInvoice: _showLastInvoice,
      onEditDiscount: _editInvoiceDiscount,
      onPickCustomer: _pickCustomer,
      onPreviousInvoices: _showPreviousInvoices,
      onOpenDrawer: _openDrawer,
      onExpense: _showExpenses,
      onHold: _holdOrder,
      onHeldOrders: _showHeldOrders,
      onQuickReturn: _showQuickReturn,
      onExchange: _showExchange,
      onPayWith: _payWith,
      onNewCustomer: _newCustomer,
      onCustomerVoucher: _openCustomerVoucher,
      onDialogClosed: _refocusScanner,
    );
  }

  Widget _buildProcessingOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.35),
        child: Center(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(tr('جاري المعالجة...')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
