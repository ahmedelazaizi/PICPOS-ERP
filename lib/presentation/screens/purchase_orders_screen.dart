import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:intl/intl.dart' hide TextDirection;
import '../../core/design_system/type_scale.dart';
import '../../core/edition/edition_features.dart';
import '../../core/tax/effective_item_tax_rate.dart';
import '../../core/utils/financial_utils.dart';
import '../picpos_shell/b/picpos_b.dart';
import '../picpos_shell/picpos_page_header.dart';
import '../picpos_shell/picpos_surface.dart';
import '../../data/providers/providers.dart';
import '../../domain/repositories/parties_repository.dart';
import '../../domain/repositories/branch_repository.dart';
import 'package:drift/drift.dart' hide Column;
import '../../core/widgets/app_toast.dart';
import '../../services/server_rejected_exception.dart' show serverRejectionOf;
import 'purchase_orders_widgets.dart';

part 'purchase_orders_form.dart';
part 'purchase_orders_screen_sections.dart';

final _dateFormat = DateFormat('yyyy/MM/dd');

// في هذا الملفّ لأنّ بطاقةَ المساعد `proc.purchase_order` ترسو عليه.
String get _convertLabel => tr('استلام وتحويل لفاتورة');

String _money(double v) => v.toStringAsFixed(AppConstants.decimalPlaces);

Map<String, (String, PicPosTone)> get _statuses => {
  'draft': (tr('مسودة'), PicPosTone.neutral),
  'sent': (tr('مُرسل'), PicPosTone.brand),
  'confirmed': (tr('مؤكد'), PicPosTone.warn),
  'received': (tr('مُستلم'), PicPosTone.ok),
  'cancelled': (tr('ملغي'), PicPosTone.bad),
};

/// Purchase Orders Screen — Full PO lifecycle management.
///
/// ترتيبُ B1: قائمةٌ بأدواتها وتذييلِ مجموعها، ولوحةُ الأمر المختار بأفعاله.
class PurchaseOrdersScreen extends ConsumerStatefulWidget {
  const PurchaseOrdersScreen({super.key});

  @override
  ConsumerState<PurchaseOrdersScreen> createState() => _PurchaseOrdersScreenState();
}

class _PurchaseOrdersScreenState extends ConsumerState<PurchaseOrdersScreen> {
  String _statusFilter = 'all';
  final _searchController = TextEditingController();
  String _searchQuery = '';
  int? _selectedId;
  bool _actionBusy = false;

  /// تدفّقٌ واحدٌ للأوامر: المرشِّحُ على المعروض، فلا يُعاد الاشتراكُ مع كلّ رسم.
  late final Stream<List<PurchaseOrderData>> _orders =
      ref.read(purchaseOrdersRepositoryProvider).watchPurchaseOrders();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      // لا تجاوزَ للخلفيّة: الثيمُ يعرّف `scaffoldBackgroundColor` للوضعَين.
      child: Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PicPosPageHeader(
              title: tr('أوامر الشراء'),
              icon: PhosphorIconsBold.clipboardText,
              keepTitle: true,
              actions: [
                ElevatedButton.icon(
                  key: const Key('po.new'),
                  onPressed: _openCreateForm,
                  icon: const Icon(PhosphorIconsBold.plus, size: IconScale.action),
                  label: Text(tr('أمر شراء جديد')),
                ),
              ],
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: StreamBuilder<List<PurchaseOrderData>>(
                  stream: _orders,
                  builder: (context, snapshot) {
                    // Issue 13 (Feature 018): without an explicit hasError
                    // branch a Drift stream error bubbles up as the default
                    // ErrorWidget — the "blue screen" reported on back-button.
                    if (snapshot.hasError) {
                      return Center(
                        child: Text(
                          tr('تعذّر تحميل أوامر الشراء: {p0}', {'p0': snapshot.error}),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: context.picposSecondary),
                        ),
                      );
                    }
                    final all = snapshot.data;
                    if (all == null) {
                      return const PicPosSkeleton(rows: 6);
                    }
                    return _buildSplit(context, all);
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSplit(BuildContext context, List<PurchaseOrderData> all) {
    final orders = [
      for (final o in all)
        if ((_statusFilter == 'all' || o.status == _statusFilter) &&
            (_searchQuery.isEmpty ||
                o.orderNumber.toLowerCase().contains(_searchQuery) ||
                (o.notes ?? '').toLowerCase().contains(_searchQuery)))
          o,
    ];
    final selected =
        orders.where((o) => o.id == _selectedId).firstOrNull ?? orders.firstOrNull;
    final partiesRepo = ref.watch(partiesRepositoryProvider);

    return PicPosSplitLayout(
      list: PicPosListBox(
        toolbar: [
          SizedBox(
            width: 200,
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: tr('بحث عن أمر شراء...'),
                prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass, size: IconScale.small),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _searchQuery = v.trim().toLowerCase()),
            ),
          ),
          for (final entry in {'all': tr('الكل'), for (final e in _statuses.entries) e.key: e.value.$1}.entries)
            ChoiceChip(
              key: Key('po.filter.${entry.key}'),
              label: Text(entry.value),
              selected: _statusFilter == entry.key,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => setState(() => _statusFilter = entry.key),
            ),
        ],
        footer: orders.isEmpty
            ? const []
            : [
                Text(tr('عدد الأوامر: {p0}', {'p0': orders.length})),
                Text(tr('الإجمالي: {p0}', {'p0': _money(orders.fold<double>(0, (s, o) => s + o.total))})),
              ],
        child: orders.isEmpty
            ? _buildEmptyState(context)
            : ListView.builder(
                itemCount: orders.length,
                itemBuilder: (context, i) => _OrderRow(
                  order: orders[i],
                  partiesRepo: partiesRepo,
                  selected: orders[i].id == selected?.id,
                  onTap: () => setState(() => _selectedId = orders[i].id),
                ),
              ),
      ),
      panel: selected == null
          ? PicPosDetailPanel(
              title: '',
              empty: Center(
                child: Text(tr('اختر أمر شراء'), style: TextStyle(color: context.picposMuted)),
              ),
              children: const [],
            )
          : _OrderPanel(
              key: ValueKey('po.panel.${selected.id}'),
              order: selected,
              busy: _actionBusy,
              onStatus: (status) => _setStatus(selected, status),
              onDelete: () => _runAction(
                  () => ref.read(purchaseOrdersRepositoryProvider).deletePurchaseOrder(selected.id)),
              onConvert: () => _convert(selected),
            ),
    );
  }

  Future<void> _setStatus(PurchaseOrderData order, String status) => _runAction(() async {
        await ref.read(purchaseOrdersRepositoryProvider).updatePurchaseOrderStatus(order.id, status);
        if (status == 'draft' && mounted) {
          AppToast.show(context, tr('تم إعادة تفعيل الطلب كمسودة'));
        }
      });

  Future<void> _convert(PurchaseOrderData order) => _runAction(() async {
        await ref.read(purchaseOrdersRepositoryProvider).convertPOToInvoice(order.id);
        if (mounted) {
          AppToast.show(context, tr('تم تحويل {p0} إلى فاتورة مشتريات', {'p0': order.orderNumber}));
        }
      });

  /// فعلٌ واحدٌ في المرّة، ورفضُه يُقال للمستخدم.
  Future<void> _runAction(Future<void> Function() action) async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        // رفضُ الرئيسي بنصّه لا كجسم HTTP.
        AppToast.show(context, tr('خطأ: {p0}', {'p0': serverRejectionOf(e)?.message ?? e.toString()}), type: ToastType.error);
      }
    } finally {
      // Issue 13 (Feature 018): guard setState after a pop while awaiting.
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _openCreateForm() async {
    final db = ref.read(databaseProvider);
    final branchRepo = ref.read(branchRepositoryProvider);
    try {
      final products = await ref.read(productRepositoryProvider).getAllProducts();
      final data = _PoFormData(
        products: products,
        suppliers: await ref.read(partiesRepositoryProvider).getSuppliers(),
        warehouses: await branchRepo.getScopedWarehouses(),
        costCenters: await ref.read(accountingRepositoryProvider).getActiveCostCenters(),
        // نسبةُ السطر = نسبةُ فاتورة المشتريات: المعفى صفر، وإلّا نسبةُ الصنف
        // ثمّ نسبةُ المنشأة.
        exempt: await db.getTaxExemptProductIds(products.map((p) => p.id)),
        defaultTax: await ref.read(posDefaultTaxPercentProvider.future),
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        useRootNavigator: false,
        barrierDismissible: false,
        builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: Dialog.fullscreen(
            child: _PurchaseOrderForm(data: data, branchRepo: branchRepo),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        AppToast.show(context, tr('خطأ: {p0}', {'p0': e.toString()}), type: ToastType.error);
      }
    }
  }
}
