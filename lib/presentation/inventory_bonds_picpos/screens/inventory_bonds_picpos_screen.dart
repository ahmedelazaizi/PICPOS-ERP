import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/theme/app_colors.dart';
// منطق منسوخ أصلاً من inventory_bonds_screen.dart (حُذف مع إزالة UralCash،
// الموجة 3) — فهذا الملف هو المصدر الآن ويُصلَح هنا مباشرةً.
//
// الشاشة الأصل (lib/presentation/screens/inventory/inventory_bonds_screen.dart)
// مونوليث ٤٦٠ سطر بلا `part of` files. الـ State (_InventoryBondsScreenState)
// بما فيها initState (تحميل المستودع الافتراضي + توليد رقم السند التلقائي)
// وإضافة/حذف صنف وحفظ/تصفير السند بعد النجاح — كل ده مكتوب inline. بما إنه
// مفيش part نقدر نستوردها، فالفورك هنا بينسخ جسم الدوال دي حرفياً بلا أي
// تعديل منطقي (بما فيها تعليقات المواصفة على رسائل النجاح/التصفير بعد الحفظ)
// — يتغيّر بس اسم الكلاس وطبقة العرض (تستخدم picpos_shell بدل
// Scaffold+AppBar+FloatingActionButton). `_ProductSearchDialog` كلاس داخلي
// خاص (private) في الأصل فبينُسخ حرفياً هنا كمان (نفس قاعدة النسخ).
// `inventoryBondsControllerProvider` و`BondItemModel` و`allWarehousesProvider`
// و`allProductsProvider` و`searchProductsProvider` مُعاد استخدامهم من UralCash
// زي ما هم (import، مش نسخ).
import 'package:flutter/material.dart';
import 'package:picpos_erp/core/widgets/app_toast.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/widgets/shimmer_loading.dart';
import '../../../domain/entities/product_entity.dart';

import '../../../data/providers/providers.dart';
import '../../assistant_picpos/assistant_fab.dart' show kAssistantFabClearance;
import '../../screens/inventory/providers/inventory_bonds_controller.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../picpos_shell/picpos_content_card.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../widgets/bond_location_dropdown.dart';

/// شاشة سندات المخزون بهوية PicPos. تُختار بالعلامة في app_main_screen
/// (كتالوج الشاشات). تعيد استخدام نفس `inventoryBondsControllerProvider`
/// (وتوابعه `InventoryBondsState`/`InventoryBondsNotifier`/`BondItemModel`)
/// و`allWarehousesProvider`/`allProductsProvider`/`searchProductsProvider` من
/// UralCash — فقط طبقة العرض تبدّلت لـ picpos_shell (هيدر + PicPosContentCard
/// حول جدول الأصناف بدل Scaffold+AppBar، وPicPosToolbar بدل
/// FloatingActionButton).
///
/// FULL PARITY مع الأصل: قائمة نوع السند (رصيد افتتاحي/سند إضافة)، قائمة
/// المستودع (مطلوبة)، رقم السند التلقائي (BND- + طابع زمني)، حقل الملاحظات،
/// جدول الأصناف بأعمدته الثمانية (الصنف/التصنيف/المورد/الرصيد الحالي/الكمية
/// المضافة/سعر التكلفة/سعر البيع/حذف) بحقوله القابلة للتعديل مباشرة، حوار بحث
/// الصنف (`_ProductSearchDialog`)، حفظ السند وتصفير النموذج بعد النجاح مع
/// إبقاء المستودع مختاراً، وكل رسائل التوست/التحقق.
///
/// راجع lib/presentation/screens/inventory/inventory_bonds_screen.dart (الأصل).
class InventoryBondsPicposScreen extends ConsumerStatefulWidget {
  /// [isIssue] = «سند إخراج» (ينقص المخزون عبر `createIssueBond`)؛ الأصلُ
  /// «سند إدخال» (رصيد افتتاحي/إضافة). الشاشتان نفسُ النموذج باتجاهين.
  const InventoryBondsPicposScreen({super.key, this.isIssue = false});

  final bool isIssue;

  @override
  ConsumerState<InventoryBondsPicposScreen> createState() =>
      _InventoryBondsPicposScreenState();
}

class _InventoryBondsPicposScreenState
    extends ConsumerState<InventoryBondsPicposScreen> {
  final _formKey = GlobalKey<FormState>();
  final _bondNumberController = TextEditingController();
  final _notesController = TextEditingController();

  String _bondType = 'opening'; // opening, in
  int? _selectedWarehouseId;
  int? _selectedLocationId; // اختياريّ: null = «بدون موقع»
  final DateTime _bondDate = DateTime.now();

  // Items in the bond
  final List<BondItemModel> _items = [];

  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadDefaultWarehouse();
    _bondNumberController.text = 'BND-${DateTime.now().millisecondsSinceEpoch}';
  }

  Future<void> _loadDefaultWarehouse() async {
    final warehouseId = await ref
        .read(inventoryBondsControllerProvider.notifier)
        .getDefaultWarehouseId();
    if (warehouseId != null && mounted) {
      setState(() {
        _selectedWarehouseId = warehouseId;
      });
    }
  }

  void _addItem() async {
    // Open product search dialog
    final product = await showDialog<ProductEntity>(
      context: context,
      builder: (context) => _ProductSearchDialog(),
    );

    if (product != null) {
      // Check if already exists
      if (_items.any((item) => item.product.id == product.id)) {
        if (!mounted) return;
        AppToast.show(context, tr('هذا الصنف موجود بالفعل في السند'));
        return;
      }

      // Fetch extra details (Supplier, Category Name)
      final itemModel = await ref
          .read(inventoryBondsControllerProvider.notifier)
          .getProductDetailsForBond(product);
      if (itemModel != null) {
        setState(() {
          _items.add(itemModel);
        });
      }
    }
  }

  void _removeItem(int index) {
    setState(() {
      _items.removeAt(index);
    });
  }

  Future<void> _saveBond() async {
    if (!_formKey.currentState!.validate()) return;
    if (_items.isEmpty) {
      AppToast.show(context, tr('يجب إضافة أصناف للسند'));
      return;
    }
    if (_selectedWarehouseId == null) {
      AppToast.show(context, tr('يرجى اختيار المستودع'));
      return;
    }

    if (widget.isIssue && _items.any((i) => i.quantity <= 0)) {
      AppToast.show(context, tr('أدخل كمية أكبر من صفر لكل صنف'));
      return;
    }

    setState(() => _isSaving = true);

    final controller = ref.read(inventoryBondsControllerProvider.notifier);
    final success = widget.isIssue
        ? await controller.saveIssueBond(
            warehouseId: _selectedWarehouseId!,
            notes: _notesController.text,
            items: _items,
            date: _bondDate,
            locationId: _selectedLocationId,
          )
        : await controller.saveBond(
            bondType: _bondType,
            warehouseId: _selectedWarehouseId!,
            notes: _notesController.text,
            items: _items,
            date: _bondDate,
            locationId: _bondType == 'opening' ? null : _selectedLocationId,
          );

    setState(() => _isSaving = false);

    if (success && mounted) {
      // Spec 109 US2 — explicit success message naming what just happened
      // (JE + balances added) so the user knows the work is complete and
      // does not re-tap the save button.
      AppToast.show(
        context,
        widget.isIssue
            ? tr('تم حفظ سند الإخراج وخصم الأرصدة بنجاح')
            : tr('تم إضافة قيد السند المخزني وإضافة الأرصدة بنجاح'),
        type: ToastType.success,
      );

      // Reset form — full clear so a stray tap on save produces only the
      // "أضف أصنافاً" guard rather than a duplicate bond.
      _formKey.currentState?.reset();
      setState(() {
        _items.clear();
        _bondNumberController.text =
            'BND-${DateTime.now().millisecondsSinceEpoch}';
        _notesController.clear();
        // Warehouse selection is kept on purpose: cashiers typically add
        // multiple bonds for the same warehouse in a row.
      });
    } else if (mounted) {
      AppToast.show(
        context,
        tr('فشل حفظ السند — راجع البيانات وحاول مرة أخرى'),
        type: ToastType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final warehouses = ref.watch(allWarehousesProvider);

    final bondType = DropdownButtonFormField<String>(
      isExpanded: true,
      initialValue: _bondType,
      decoration: InputDecoration(labelText: tr('نوع السند')),
      items: [
        DropdownMenuItem(
          value: 'opening',
          child: Text(tr('رصيد افتتاحي (Opening Balance)'),
              overflow: TextOverflow.ellipsis),
        ),
        DropdownMenuItem(
          value: 'in',
          child: Text(tr('سند إضافة (Add Stock)')),
        ),
      ],
      onChanged: (val) => setState(() => _bondType = val!),
    );

    // بيانات المستند عموداً (B4).
    final fields = <Widget>[
      if (!widget.isIssue) bondType,
      warehouses.when(
        data: (list) => DropdownButtonFormField<int>(
          isExpanded: true,
          initialValue: _selectedWarehouseId,
          decoration: InputDecoration(labelText: tr('المستودع')),
          items: list
              .map(
                (w) => DropdownMenuItem(
                  value: w.id,
                  child: Text(trData(w.name)),
                ),
              )
              .toList(),
          onChanged: (val) => setState(() {
            _selectedWarehouseId = val;
            _selectedLocationId = null;
          }),
          validator: (val) => val == null ? tr('مطلوب') : null,
        ),
        loading: () => const LinearProgressIndicator(),
        error: (_, _) => Text(tr('خطأ في تحميل المستودعات')),
      ),
      if (_selectedWarehouseId != null &&
          !(!widget.isIssue && _bondType == 'opening'))
        BondLocationDropdown(
          warehouseId: _selectedWarehouseId!,
          value: _selectedLocationId,
          onChanged: (v) => setState(() => _selectedLocationId = v),
        ),
      TextFormField(
        controller: _bondNumberController,
        decoration: InputDecoration(labelText: tr('رقم السند')),
        readOnly: true, // Auto-generated for now
      ),
      TextFormField(
        controller: _notesController,
        minLines: 1,
        maxLines: 3,
        decoration: InputDecoration(labelText: tr('ملاحظات')),
      ),
    ];

    return PicPosScreenScaffold(
      title: widget.isIssue ? tr('سند إخراج') : tr('سند إدخال'),
      subtitle: widget.isIssue
          ? tr('إخراج أصناف من المستودع بسند')
          : tr('إدخال المخزون بالسندات'),
      icon: widget.isIssue
          ? PhosphorIconsBold.arrowCircleUp
          : PhosphorIconsBold.arrowCircleDown,
      body: Form(
        key: _formKey,
        child: PicPosDocumentLayout(
          side: PicPosBox(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, field) in fields.indexed) ...[
                  if (i > 0) const SizedBox(height: 10),
                  field,
                ],
              ],
            ),
          ),
          lines: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  onPressed: _addItem,
                  icon: const Icon(PhosphorIconsBold.plus),
                  label: Text(tr('إضافة صنف')),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(child: _buildItemsCard()),
            ],
          ),
          // شريطُ الحفظ ثابتٌ خارج التمرير.
          bar: PicPosSaveBar(
            primary: Padding(
              // لا يقع الزرُّ تحت زرّ المساعد العائم؛ ٣٠ يحجزها هامشُ الصفحة
              // (١٦) وحشوُ الشريط (١٤).
              padding: const EdgeInsetsDirectional.only(
                end: kAssistantFabClearance - 30,
              ),
              child: Tooltip(
                message: tr('حفظ السند'),
                child: FilledButton.icon(
                  onPressed: _isSaving ? null : _saveBond,
                  icon: const Icon(PhosphorIconsBold.floppyDisk),
                  label: Text(tr('حفظ السند')),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildItemsCard() {
    return PicPosContentCard(
      padding: const EdgeInsets.all(8),
      child: _items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Text(
                  tr('لم يتم إضافة أصناف بعد. اضغط على زر الإضافة (+)'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.picposMuted),
                ),
              ),
            )
          // Vertical scroll — a tall opening-balance/stock-take
          // bond can have dozens of rows; without this outer
          // scroller the card's clipBehavior silently hides rows
          // past the visible height (parity with the original's
          // outer `ListView` around the table).
          : LayoutBuilder(
              builder: (context, c) {
                // دون ٩٠٠ ينطوي التصنيفُ والمورّدُ تحت اسم الصنف.
                final narrow = c.maxWidth < 900;
                final fieldWidth = narrow ? 66.0 : 80.0;
                return SingleChildScrollView(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columnSpacing: narrow ? 10 : 20,
                      horizontalMargin: narrow ? 8 : 16,
                      dataRowMaxHeight: 60,
                      columns: [
                        DataColumn(label: Text(tr('الصنف'))),
                        if (!narrow) ...[
                          DataColumn(label: Text(tr('التصنيف'))),
                          DataColumn(label: Text(tr('المورد'))),
                        ],
                        DataColumn(label: Text(tr('الرصيد الحالي'))),
                        DataColumn(
                          label: Text(widget.isIssue
                              ? tr('الكمية المخرجة')
                              : tr('الكمية المضافة')),
                        ),
                        if (!widget.isIssue) ...[
                          DataColumn(label: Text(tr('سعر التكلفة'))),
                          DataColumn(label: Text(tr('سعر البيع'))),
                        ],
                        DataColumn(label: Text(tr('حذف'))),
                      ],
                      rows: _items.asMap().entries.map((entry) {
                        final index = entry.key;
                        final item = entry.value;
                        const bold = TextStyle(fontWeight: FontWeight.bold);
                        return DataRow(
                          cells: [
                            DataCell(
                              narrow
                                  ? ConstrainedBox(
                                      constraints: const BoxConstraints(
                                          maxWidth: 160),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(item.product.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: bold),
                                          Text(
                                            '${item.categoryName} · ${item.supplierName}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: FontScale.micro,
                                              color: context.picposMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  : Text(item.product.name, style: bold),
                            ),
                            if (!narrow) ...[
                              DataCell(Text(item.categoryName)),
                              DataCell(Text(item.supplierName)),
                            ],
                            DataCell(
                              Text(item.product.currentStock.toStringAsFixed(2)),
                            ),
                            DataCell(
                              SizedBox(
                                width: fieldWidth,
                                child: TextFormField(
                                  initialValue: item.quantity > 0
                                      ? item.quantity.toString()
                                      : '',
                                  keyboardType: TextInputType.number,
                                  decoration:
                                      const InputDecoration(hintText: '0'),
                                  onChanged: (val) {
                                    item.quantity = double.tryParse(val) ?? 0;
                                  },
                                ),
                              ),
                            ),
                            if (!widget.isIssue) ...[
                              DataCell(
                                SizedBox(
                                  width: fieldWidth,
                                  child: TextFormField(
                                    initialValue: item.costPrice.toString(),
                                    keyboardType: TextInputType.number,
                                    onChanged: (val) {
                                      item.costPrice =
                                          double.tryParse(val) ?? 0;
                                    },
                                  ),
                                ),
                              ),
                              DataCell(
                                SizedBox(
                                  width: fieldWidth,
                                  child: TextFormField(
                                    initialValue: item.salePrice.toString(),
                                    keyboardType: TextInputType.number,
                                    onChanged: (val) {
                                      item.salePrice =
                                          double.tryParse(val) ?? 0;
                                    },
                                  ),
                                ),
                              ),
                            ],
                            DataCell(
                              IconButton(
                                icon: const Icon(
                                  PhosphorIconsBold.trash,
                                  color: AppColors.error,
                                  size: IconScale.medium,
                                ),
                                onPressed: () => _removeItem(index),
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
class _ProductSearchDialog extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Simple search dialog
    return AlertDialog(
      title:  Text(tr('بحث عن صنف')),
      content: SizedBox(
        width: 500,
        height: 600,
        child: Column(
          children: [
            TextField(
              decoration:  InputDecoration(
                labelText: tr('بحث...'),
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
              ),
              onChanged: (val) {
                // Implement live search provider update here if needed
                // For now we assume the provider refetches or filters
                ref.invalidate(searchProductsProvider(val));
              },
            ),
            const SizedBox(height: 10),
            Expanded(
              child: Consumer(
                builder: (context, ref, _) {
                  // We'll use a specific provider for searching or just watchAllProducts and filter locally for simplicity in this specific ephemeral dialog
                  final allProducts = ref.watch(allProductsProvider);
                  return allProducts.when(
                    data: (products) {
                      // Local filtering for demo
                      return ListView.builder(
                        itemCount: products.length,
                        itemBuilder: (context, index) {
                          final p = products[index];
                          return ListTile(
                            title: Text(p.name),
                            subtitle: Text(
                              'Code: ${p.code} | Stock: ${p.currentStock}',
                            ),
                            trailing: Text('${p.salePrice}'),
                            onTap: () => Navigator.pop(context, p),
                          );
                        },
                      );
                    },
                    loading: () => Padding(
                      padding: const EdgeInsets.all(16),
                      child: ShimmerLoading.list(itemCount: 6),
                    ),
                    error: (e, s) => Text('Error: $e'),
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
