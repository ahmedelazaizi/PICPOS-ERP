import 'package:picpos_erp/core/i18n/tr.dart';
// منطق منسوخ من stock_transfer_screen.dart (monolith) — أي إصلاح منطقي
// يتصلّح في المصدر أولاً ثم patch (مصيدة النسخ §٥.٨).
//
// `_ProductSearchDialog` كلاس داخلي خاص في الأصل ويُنسخ حرفياً هنا. 
// `stockTransferControllerProvider` و`TransferItemModel` و`allWarehousesProvider`
// و`allProductsProvider` و`searchProductsProvider` مُعاد استخدامهم من UralCash.
//
// P8 + Q10 (قرار المالك): التحويل بين المستودعات صار دورة موافقة — طلب تحويل ←
// اعتماد ← قيد الطريق ← استلام ← إغلاق — عبر `WhDeskTransfers` (نفس خدمة
// تطبيق المستودع، فيرى الهاتف والمكتب نفس المستندات). الإعداد «تفعيل دورة موافقة
// التحويل بين المستودعات» (افتراضياً مفعّل)؛ عند إيقافه يبقى التحويل الفوري
// القديم (`saveTransfer`) مع حقلَي الموقع الجديدين. القطع الجديدة في
// lib/presentation/stock_transfer_picpos/ (حدّ حجم الملفات).
import 'package:picpos_erp/core/utils/friendly_error.dart';
import 'package:flutter/material.dart';
import 'package:picpos_erp/core/widgets/app_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../core/permissions/warehouse_permission_codes.dart';
import '../../../core/widgets/shimmer_loading.dart';
import '../../../domain/entities/product_entity.dart';
import '../../../data/providers/desk_transfer_provider.dart';
import '../../../data/providers/providers.dart';
import '../../screens/inventory/providers/stock_transfer_controller.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../picpos_shell/picpos_content_card.dart';
import '../../picpos_shell/picpos_toolbar.dart';
import '../../widgets/permission_guard.dart';
import '../transfer_endpoint_panel.dart';
import '../transfer_documents_view.dart';
import '../transfer_goods_table.dart';
import '../transfer_status_bar.dart';

/// شاشة التحويل المخزني بهوية PicPos. تُختار بالعلامة في app_main_screen
/// (`Brand.isPicPos`). تبويبان: «تحويل جديد» (النموذج) و«قائمة التحويلات».
class StockTransferPicposScreen extends ConsumerStatefulWidget {
  const StockTransferPicposScreen({super.key});

  @override
  ConsumerState<StockTransferPicposScreen> createState() =>
      _StockTransferPicposScreenState();
}

class _StockTransferPicposScreenState
    extends ConsumerState<StockTransferPicposScreen> {
  final _formKey = GlobalKey<FormState>();
  final _notesController = TextEditingController();

  int? _fromWarehouseId;
  int? _toWarehouseId;
  int? _fromLocationId;
  int? _toLocationId;
  final List<TransferItemModel> _items = [];
  bool _isSaving = false;
  bool _showList = false;

  @override
  void initState() {
    super.initState();
    _loadDefaultWarehouse();
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadDefaultWarehouse() async {
    final warehouseId = await ref
        .read(stockTransferControllerProvider.notifier)
        .getDefaultWarehouseId();
    if (warehouseId != null && mounted) {
      setState(() {
        _fromWarehouseId = warehouseId;
      });
    }
  }

  /// المتاح بالمصدر (في موقع الإرسال المختار) لكل صنف في الجدول.
  Future<void> _refreshAvailability() async {
    final from = _fromWarehouseId;
    if (from == null) return;
    final gw = ref.read(deskTransferGatewayProvider);
    for (final item in _items) {
      item.available = await gw.available(item.product.id, from, _fromLocationId);
    }
    if (mounted) setState(() {});
  }

  void _addItem() async {
    if (_fromWarehouseId == null) {
      AppToast.show(context, tr('يرجى اختيار مستودع المصدر أولاً'));
      return;
    }

    final product = await showDialog<ProductEntity>(
      context: context,
      builder: (context) => _ProductSearchDialog(),
    );

    if (product != null) {
      if (_items.any((item) => item.product.id == product.id)) {
        if (!mounted) return;
        AppToast.show(context, tr('هذا الصنف موجود بالفعل في القائمة'));
        return;
      }

      // Resolve the warehouse-specific average cost
      final warehouseCost = await ref
          .read(stockTransferControllerProvider.notifier)
          .getProductWarehouseCost(product.id, _fromWarehouseId!);

      setState(() {
        _items.add(TransferItemModel(
          product: product,
          quantity: 1,
          costPrice: warehouseCost,
        ));
      });
      await _refreshAvailability();
    }
  }

  void _removeItem(int index) {
    setState(() {
      _items.removeAt(index);
    });
  }

  Future<void> _saveTransfer(bool approvalFlow) async {
    if (!_formKey.currentState!.validate()) return;
    if (_items.isEmpty) {
      AppToast.show(context, tr('يجب إضافة أصناف للتحويل'));
      return;
    }
    if (_fromWarehouseId == null || _toWarehouseId == null) {
      AppToast.show(context, tr('يرجى اختيار مستودع المصدر والوجهة'));
      return;
    }
    if (_fromWarehouseId == _toWarehouseId) {
      AppToast.show(context, tr('لا يمكن التحويل لنفس المستودع'));
      return;
    }
    // الكمية موجبة ولا تتجاوز المتاح في موقع الإرسال.
    for (final i in _items) {
      if (i.quantity <= 0 ||
          (i.available != null && i.quantity > i.available! + 1e-9)) {
        AppToast.show(
          context,
          tr('الكمية المطلوبة من "{p0}" غير صالحة أو أكبر من المتاح بالمصدر',
              {'p0': i.product.name}),
          type: ToastType.error,
        );
        return;
      }
    }

    setState(() => _isSaving = true);

    final notifier = ref.read(stockTransferControllerProvider.notifier);
    final success = approvalFlow
        ? await notifier.requestTransfer(
            fromWarehouseId: _fromWarehouseId!,
            toWarehouseId: _toWarehouseId!,
            notes: _notesController.text,
            items: _items,
            fromLocationId: _fromLocationId,
            toLocationId: _toLocationId,
          )
        : await notifier.saveTransfer(
            fromWarehouseId: _fromWarehouseId!,
            toWarehouseId: _toWarehouseId!,
            notes: _notesController.text,
            items: _items,
            fromLocationId: _fromLocationId,
            toLocationId: _toLocationId,
          );

    if (!mounted) return;
    setState(() => _isSaving = false);

    if (success) {
      AppToast.show(
        context,
        approvalFlow
            ? tr('أُرسل طلب التحويل بانتظار الاعتماد — لا يتأثر المخزون قبل الإرسال، وتجده في «قائمة التحويلات»')
            : tr('تمت عملية التحويل بنجاح'),
        type: ToastType.success,
      );

      setState(() {
        _items.clear();
        _notesController.clear();
        if (approvalFlow) _showList = true;
      });
      ref.invalidate(pendingTransferApprovalsProvider);
    } else {
      // Spec 117 (Bug I) — قبلاً عند فشل التحويل، لا toast يظهر فالـ user
      // يرى الزر مرّ بدون أي feedback (silent failure). الآن نعرض
      // الـ controller error كـ toast مع fallback عام.
      final errorMsg = ref.read(stockTransferControllerProvider).error
          ?? tr('تعذّر حفظ التحويل المخزني — حاول مرة أخرى');
      AppToast.show(
        context,
        errorMsg,
        type: ToastType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final warehouses = ref.watch(allWarehousesProvider);
    final choices = warehouses.whenData(
      (list) => [for (final w in list) (id: w.id, name: trData(w.name))],
    );
    final perms = ref.watch(currentUserPermissionsProvider).value ?? const <String>[];
    bool can(String code) => hasPermissionWithAdminBypass(perms, code);
    final canTransfer = can(PermissionCodes.inventoryTransfer);
    final canApprove = can(WarehousePermissionCodes.stockAdjustApprove);
    final canSettings = can(PermissionCodes.settingsEdit);
    final auth = ref.watch(authProvider);
    final approvalOn = ref.watch(deskTransferApprovalEnabledProvider).value ?? true;
    // شارةُ «بانتظار الاعتماد» لمن يملك الاعتماد (تتحدّث عند فتح الشاشة/القائمة).
    final pendingApprovals =
        canApprove ? (ref.watch(pendingTransferApprovalsProvider).value ?? 0) : 0;
    final names = {
      for (final c in choices.value ?? const <WarehouseChoice>[]) c.id: c.name,
    };

    return PicPosScreenScaffold(
      title: tr('سند تحويل اصناف'),
      subtitle: tr('نقل الأصناف بين المستودعات'),
      icon: PhosphorIconsBold.arrowsLeftRight,
      headerActions: [
        if (!_showList)
          IconButton(
            icon: const Icon(PhosphorIconsBold.check),
            tooltip: approvalOn ? tr('إرسال طلب التحويل') : tr('تنفيذ التحويل'),
            onPressed: _isSaving || !canTransfer ? null : () => _saveTransfer(approvalOn),
          ),
      ],
      toolbar: PicPosToolbar(
        children: [
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text(tr('تحويل جديد'))),
              ButtonSegment(
                value: true,
                label: Badge(
                  key: const ValueKey('pending-approvals-badge'),
                  isLabelVisible: canApprove && pendingApprovals > 0,
                  label: Text('$pendingApprovals'),
                  offset: const Offset(-14, -10),
                  child: Text(tr('قائمة التحويلات')),
                ),
              ),
            ],
            selected: {_showList},
            onSelectionChanged: (s) => setState(() => _showList = s.first),
          ),
          if (!_showList)
            ElevatedButton.icon(
              onPressed: _addItem,
              icon: const Icon(PhosphorIconsBold.plus),
              label: Text(tr('إضافة صنف للتحويل')),
            ),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Switch(
              key: const ValueKey('approval-setting'),
              value: approvalOn,
              onChanged: canSettings
                  ? (v) async {
                      await ref.read(deskTransferGatewayProvider).setApprovalEnabled(v);
                      ref.invalidate(deskTransferApprovalEnabledProvider);
                    }
                  : null,
            ),
            Text(tr('تفعيل دورة موافقة التحويل بين المستودعات')),
          ]),
          if (ref.watch(stagedTransfersEnabledProvider).value case final staged?)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Switch(
                key: const ValueKey('staged-setting'),
                value: staged,
                onChanged: canSettings
                    ? (v) async {
                        await ref.read(setStagedTransfersEnabledProvider)(v);
                        ref.invalidate(stagedTransfersEnabledProvider);
                      }
                    : null,
              ),
              Text(tr('تفعيل التحويل المرحلي من تطبيق المستودع')),
            ]),
        ],
      ),
      body: _showList
          ? PicPosContentCard(
              padding: const EdgeInsets.all(12),
              child: TransferDocumentsView(
                canTransfer: canTransfer,
                canApprove: canApprove,
                isAdmin: auth.isAdmin,
                userId: auth.user?.id ?? 0,
                warehouseNames: names,
              ),
            )
          : Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header Section
            PicPosContentCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  if (approvalOn) ...[
                    const TransferStatusBar(state: 'draft'),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TransferEndpointPanel(
                          isSource: true,
                          warehouses: choices,
                          warehouseId: _fromWarehouseId,
                          locationId: _fromLocationId,
                          onWarehouse: (v) {
                            setState(() {
                              _fromWarehouseId = v;
                              _fromLocationId = null;
                            });
                            _refreshAvailability();
                          },
                          onLocation: (v) {
                            setState(() => _fromLocationId = v);
                            _refreshAvailability();
                          },
                        ),
                      ),
                      const SizedBox(width: 16),
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Icon(
                          PhosphorIconsBold.arrowRight,
                          color: theme.primaryColor,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: TransferEndpointPanel(
                          isSource: false,
                          warehouses: choices,
                          warehouseId: _toWarehouseId,
                          locationId: _toLocationId,
                          onWarehouse: (v) => setState(() {
                            _toWarehouseId = v;
                            _toLocationId = null;
                          }),
                          onLocation: (v) => setState(() => _toLocationId = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _notesController,
                    decoration:  InputDecoration(
                      labelText: tr('ملاحظات التحويل'),
                      border: const OutlineInputBorder(),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Items Table
            Expanded(
              child: PicPosContentCard(
                padding: const EdgeInsets.all(8),
                child: _items.isEmpty
                    ?  Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32.0),
                          child: Text(
                            tr('أضف الأصناف المراد تحويلها'),
                            style: const TextStyle(color: Colors.grey),
                          ),
                        ),
                      )
                    : TransferGoodsTable(
                        editable: true,
                        rows: [
                          for (final i in _items)
                            TransferGoodsRow(
                              productId: i.product.id,
                              name: i.product.name,
                              quantity: i.quantity,
                              available: i.available,
                              lot: i.product.trackExpiry ? tr('تلقائي (الأقرب انتهاءً)') : '',
                            ),
                        ],
                        onQty: (idx, q) => setState(() => _items[idx].quantity = q),
                        onRemove: _removeItem,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProductSearchDialog extends ConsumerStatefulWidget {
  @override
  ConsumerState<_ProductSearchDialog> createState() => _ProductSearchDialogState();
}

class _ProductSearchDialogState extends ConsumerState<_ProductSearchDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title:  Text(tr('اختيار صنف للتحويل')),
      content: SizedBox(
        width: 500,
        height: 600,
        child: Column(
          children: [
            TextField(
              decoration:  InputDecoration(
                labelText: tr('بحث بالاسم أو الباركود...'),
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
              ),
              onChanged: (val) {
                setState(() {
                  _query = val;
                });
              },
            ),
            const SizedBox(height: 10),
            Expanded(
              child: Consumer(
                builder: (context, ref, _) {
                  final productsAsync = _query.isEmpty
                      ? ref.watch(allProductsProvider)
                      : ref.watch(searchProductsProvider(_query));

                  return productsAsync.when(
                    data: (products) {
                      if (products.isEmpty) {
                        return  Center(
                          child: Text(tr('لا توجد نتائج مطابقة')),
                        );
                      }
                      return ListView.builder(
                        itemCount: products.length,
                        itemBuilder: (context, index) {
                          final p = products[index];
                          return ListTile(
                            title: Text(p.name),
                            subtitle: Text(
                              tr('باركود: {p0} | المخزون الكلي: {p1}', {'p0': p.code, 'p1': p.currentStock}),
                            ),
                            trailing: const Icon(Icons.add_circle_outline),
                            onTap: () => Navigator.pop(context, p),
                          );
                        },
                      );
                    },
                    loading: () => Padding(
                      padding: const EdgeInsets.all(16),
                      child: ShimmerLoading.list(itemCount: 6),
                    ),
                    error: (e, s) => Text(friendlyError(e)),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child:  Text(tr('إلغاء')),
        ),
      ],
    );
  }
}
