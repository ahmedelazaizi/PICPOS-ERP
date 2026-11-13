import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/app_button.dart';
import '../../core/permissions/permission_codes.dart';
import '../../core/theme/app_colors.dart';
import '../../data/providers/providers.dart';
import '../../domain/repositories/manufacturing_repository.dart';
import '../picpos_shell/picpos_data_table.dart';
import '../picpos_shell/picpos_dialog.dart';
import 'mfg_guide.dart';

class ManufacturingOrdersTab extends ConsumerWidget {
  const ManufacturingOrdersTab({
    super.key,
    required this.orders,
    required this.boms,
    required this.warehouses,
    this.selectedOrderId,
    this.onSelectOrder,
  });

  final List<ManufacturingOrderData> orders;
  final List<BillOfMaterialData> boms;
  final List<Warehouse> warehouses;

  /// الأمر الذي يصفه شريط «دليل التشغيل» (يُختار بالنقر على الصف).
  final int? selectedOrderId;
  final ValueChanged<int>? onSelectOrder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bomNames = {for (final bom in boms) bom.id: bom.bomCode};
    final repository = ref.read(manufacturingRepositoryProvider);
    // نفس الكود الذي تستعمله الشاشات القديمة و`/api/manufacturing/action`.
    // من يملك `manufacturing_view` فقط يرى الأوامر ولا يغيّرها؛ والمستودع يعيد
    // الفحص قبل أي أثر (PermissionGatedManufacturingRepository).
    final canManage = ref.watch(hasPermissionProvider(PermissionCodes.manufacturingManage)).value ?? false;
    Future<void> runAction(Future<void> Function() action, String success) async {
      try {
        await action();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(success)));
        }
      } catch (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_arabicError(error)), backgroundColor: AppColors.error),
          );
        }
      }
    }

    return PicPosDataTable(
      title: tr('أوامر الإنتاج'),
      subtitle: tr('إنشاء وبدء وإكمال وإلغاء أوامر الإنتاج مع قيد المخزون'),
      headerAction: !canManage
          ? null
          : AppButton.primary(
              onPressed: () async {
                if (boms.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(tr('أنشئ قائمة مكوّنات أولاً من تبويب «قوائم المكوّنات».')),
                    backgroundColor: AppColors.error,
                  ));
                  return;
                }
                final form = await showProductionOrderDialog(
                  context,
                  boms: boms,
                  warehouses: warehouses,
                );
                if (form == null) return;
                await runAction(
                  () => repository.createManufacturingOrder(
                    bomId: form.bomId,
                    orderedQty: form.quantity,
                    warehouseId: form.warehouseId,
                    startDate: DateTime.now(),
                    notes: form.notes,
                  ).then((_) {}),
                  tr('تم إنشاء أمر الإنتاج'),
                );
              },
              icon: const Icon(PhosphorIconsBold.plus),
              child: Text(tr('أمر إنتاج جديد')),
            ),
      columns: [
        PicPosTableColumn(tr('الأمر'), flex: 1.3),
        PicPosTableColumn(tr('قائمة المكونات'), flex: 1.4),
        PicPosTableColumn(tr('الكمية')),
        PicPosTableColumn(tr('الحالة')),
        PicPosTableColumn(tr('الخطوة التالية'), flex: 1.5),
        PicPosTableColumn(tr('الإجراء'), flex: 1.2),
        PicPosTableColumn(tr('تراجع'), flex: 1.2),
      ],
      rows: [
        for (final order in orders)
          PicPosTableRow(
            selected: order.id == selectedOrderId,
            onTap: onSelectOrder == null ? null : () => onSelectOrder!(order.id),
            cells: [
              PicPosTextCell(order.orderNumber, bold: true),
              PicPosTextCell(bomNames[order.bomId] ?? '—'),
              PicPosTextCell('${order.orderedQty}'),
              PicPosPillCell(_statusLabel(order.status), _statusColor(order.status)),
              _nextStepCell(order),
              _actionCell(context, repository, order, runAction, canManage),
              _cancelCell(context, repository, order, runAction, canManage),
            ],
          ),
      ],
    );
  }

  PicPosCell _nextStepCell(ManufacturingOrderData order) {
    final step = mfgGuideStepFor(hasBom: true, orderStatus: order.status);
    return PicPosTextCell(step == null ? '—' : mfgGuideStepLabel(step));
  }

  PicPosCell _actionCell(
    BuildContext context,
    ManufacturingRepository repository,
    ManufacturingOrderData order,
    Future<void> Function(Future<void> Function(), String) runAction,
    bool canManage,
  ) {
    if (!canManage) return PicPosTextCell(tr('عرض فقط'));
    if (order.status == 'draft') {
      return PicPosButtonCell(
        tr('بدء'),
        icon: PhosphorIconsBold.play,
        tint: Colors.blue,
        onPressed: () => runAction(
          () => repository.startProduction(order.id),
          tr('بدأ أمر الإنتاج وتم صرف الخامات'),
        ),
      );
    }
    if (order.status == 'in_progress') {
      return PicPosButtonCell(
        tr('إكمال'),
        icon: PhosphorIconsBold.check,
        tint: Colors.green,
        onPressed: () async {
          final quantity = await showActualQuantityDialog(context, order.orderedQty);
          if (quantity == null) return;
          await runAction(
            () => repository.completeProduction(order.id, actualProducedQty: quantity),
            tr('اكتمل أمر الإنتاج'),
          );
        },
      );
    }
    // مكتمل/ملغى: للقراءة فقط. عكس المكتمل غير مدعوم في طبقة البيانات (يُرفض
    // دائماً: لا يمكن إرجاع المنتج التام وعكس WAC والقيود بأمان) — القرار للمالك.
    return PicPosTextCell(order.status == 'completed' ? tr('مكتمل — للقراءة فقط') : '—');
  }

  /// «إلغاء» للمسودة (بلا مخزون ولا قيد) و«إلغاء وإرجاع الخامات» للأمر قيد
  /// التنفيذ (يعيد الخامات ويعكس قيد WIP) — كلاهما عبر `cancelManufacturingOrder`.
  PicPosCell _cancelCell(
    BuildContext context,
    ManufacturingRepository repository,
    ManufacturingOrderData order,
    Future<void> Function(Future<void> Function(), String) runAction,
    bool canManage,
  ) {
    final draft = order.status == 'draft';
    if (!canManage || (!draft && order.status != 'in_progress')) return const PicPosTextCell('—');
    return PicPosButtonCell(
      draft ? tr('إلغاء') : tr('إلغاء وإرجاع الخامات'),
      icon: PhosphorIconsBold.x,
      tint: AppColors.error,
      onPressed: () async {
        final confirmed = await showPicPosConfirm(
          context,
          icon: PhosphorIconsBold.x,
          title: tr('إلغاء أمر الإنتاج'),
          message: draft
              ? tr('سيُلغى الأمر {p0} (مسودة: بلا أثر على المخزون أو القيود).', {'p0': order.orderNumber})
              : tr('سيُلغى الأمر {p0} وتُعاد الخامات المصروفة إلى المخزن ويُعكس قيد الإنتاج تحت التشغيل.', {'p0': order.orderNumber}),
          danger: true,
          confirmLabel: tr('إلغاء الأمر'),
        );
        if (!confirmed) return;
        await runAction(
          () => repository.cancelManufacturingOrder(order.id),
          draft ? tr('تم إلغاء الأمر') : tr('تم إلغاء الأمر وإرجاع الخامات'),
        );
      },
    );
  }
}
class ProductionOrderForm {
  const ProductionOrderForm({
    required this.bomId,
    required this.quantity,
    required this.warehouseId,
    this.notes,
  });

  final int bomId;
  final double quantity;
  final int warehouseId;
  final String? notes;
}

Future<ProductionOrderForm?> showProductionOrderDialog(
  BuildContext context, {
  required List<BillOfMaterialData> boms,
  required List<Warehouse> warehouses,
}) {
  return showDialog<ProductionOrderForm>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ProductionOrderDialog(boms: boms, warehouses: warehouses),
  );
}

class _ProductionOrderDialog extends StatefulWidget {
  const _ProductionOrderDialog({required this.boms, required this.warehouses});
  final List<BillOfMaterialData> boms;
  final List<Warehouse> warehouses;

  @override
  State<_ProductionOrderDialog> createState() => _ProductionOrderDialogState();
}

class _ProductionOrderDialogState extends State<_ProductionOrderDialog> {
  final _quantity = TextEditingController(text: '1');
  final _notes = TextEditingController();
  int? _bomId;
  int? _warehouseId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _bomId = widget.boms.isEmpty ? null : widget.boms.first.id;
    _warehouseId = widget.warehouses.isEmpty ? null : widget.warehouses.first.id;
  }

  @override
  void dispose() {
    _quantity.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PicPosDialog(
        icon: PhosphorIconsBold.factory,
        title: tr('أمر إنتاج جديد'),
        subtitle: tr('اختر القائمة والكمية والمخزن قبل الترحيل'),
        body: [
          DropdownButtonFormField<int>(
            value: _bomId,
            decoration:  InputDecoration(labelText: tr('قائمة المكونات')),
            items: [
              for (final bom in widget.boms)
                DropdownMenuItem(value: bom.id, child: Text(bom.bomCode)),
            ],
            onChanged: (value) => setState(() => _bomId = value),
          ),
          TextField(
            controller: _quantity,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration:  InputDecoration(labelText: tr('الكمية المطلوبة')),
          ),
          DropdownButtonFormField<int>(
            value: _warehouseId,
            decoration:  InputDecoration(labelText: tr('المخزن')),
            items: [
              for (final warehouse in widget.warehouses)
                DropdownMenuItem(value: warehouse.id, child: Text(trData(warehouse.name))),
            ],
            onChanged: (value) => setState(() => _warehouseId = value),
          ),
          TextField(controller: _notes, decoration:  InputDecoration(labelText: tr('ملاحظات (اختياري)'))),
          if (_error != null) Text(_error!, key: const ValueKey('order-error'), style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w700)),
        ],
        primaryAction: PicPosDialogAction(
          label: tr('إنشاء'),
          icon: PhosphorIconsBold.floppyDisk,
          onPressed: () {
            final quantity = double.tryParse(_quantity.text);
            if (_bomId == null) return setState(() => _error = tr('اختر قائمة المكونات.'));
            if (_warehouseId == null) return setState(() => _error = tr('اختر المخزن.'));
            if (quantity == null || quantity <= 0) return setState(() => _error = tr('الكمية المطلوبة يجب أن تكون أكبر من صفر.'));
            Navigator.pop(
              context,
              ProductionOrderForm(
                bomId: _bomId!,
                quantity: quantity,
                warehouseId: _warehouseId!,
                notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
              ),
            );
          },
        ),
        onCancel: () => Navigator.pop(context),
      );
}

Future<double?> showActualQuantityDialog(BuildContext context, double initial) {
  return showDialog<double>(
    context: context,
    builder: (_) => _ActualQuantityDialog(initial: initial),
  );
}

class _ActualQuantityDialog extends StatefulWidget {
  const _ActualQuantityDialog({required this.initial});
  final double initial;

  @override
  State<_ActualQuantityDialog> createState() => _ActualQuantityDialogState();
}

class _ActualQuantityDialogState extends State<_ActualQuantityDialog> {
  late final TextEditingController _quantity = TextEditingController(text: '${widget.initial}');
  String? _error;

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PicPosDialog(
        icon: PhosphorIconsBold.check,
        title: tr('إكمال أمر الإنتاج'),
        body: [
          TextField(
            controller: _quantity,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration:  InputDecoration(labelText: tr('الكمية الفعلية')),
          ),
          if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w700)),
        ],
        primaryAction: PicPosDialogAction(
          label: tr('إكمال'),
          icon: PhosphorIconsBold.check,
          onPressed: () {
            final value = double.tryParse(_quantity.text);
            if (value != null && value > 0) {
              Navigator.pop(context, value);
            } else {
              setState(() => _error = tr('الكمية الفعلية يجب أن تكون أكبر من صفر.'));
            }
          },
        ),
        onCancel: () => Navigator.pop(context),
      );
}

String _arabicError(Object error) {
  final text = error.toString().replaceFirst('Exception: ', '');
  return text.isEmpty ? tr('تعذر تنفيذ العملية') : text;
}

String _statusLabel(String status) => switch (status) {
      'draft' => tr('مسودة'),
      'in_progress' => tr('قيد التنفيذ'),
      'completed' => tr('مكتمل'),
      'reversed' => tr('معكوس'),
      'cancelled' => tr('ملغى'),
      _ => status,
    };

Color _statusColor(String status) => switch (status) {
      'completed' => Colors.green,
      'in_progress' => Colors.orange,
      'reversed' || 'cancelled' => AppColors.error,
      _ => Colors.blueGrey,
    };
