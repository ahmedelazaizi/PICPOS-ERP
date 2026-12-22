import 'package:drift/drift.dart' show Variable;
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/permissions/permission_codes.dart';
import '../../core/theme/app_colors.dart';
import '../../data/providers/providers.dart';
import '../../domain/entities/product_entity.dart';
import '../picpos_shell/picpos_dialog.dart';
import '../widgets/permission_guard.dart';
import 'bom_validation.dart';

/// سطر مكوّنٍ قيد التحرير (متحكّمات نصية + اختيار الخامة والوحدة).
class _LineDraft {
  _LineDraft({
    this.materialId,
    String quantity = '1',
    String factor = '1',
    String wastage = '0',
    String? unit,
  })  : quantity = TextEditingController(text: quantity),
        factor = TextEditingController(text: factor),
        wastage = TextEditingController(text: wastage),
        unit = unit ?? tr('قطعة');

  int? materialId;
  String unit;
  final TextEditingController quantity;
  final TextEditingController factor;
  final TextEditingController wastage;

  BomLineInput toInput() => BomLineInput(
        rawMaterialId: materialId,
        quantity: double.tryParse(quantity.text.trim()),
        baseFactor: double.tryParse(factor.text.trim()),
        wastagePercent: double.tryParse(wastage.text.trim()),
      );

  void dispose() {
    quantity.dispose();
    factor.dispose();
    wastage.dispose();
  }
}

/// محرر قائمة المكوّنات: مكوّنات متعددة (إضافة/حذف/تعديل)، ويحفظ التحميل والربح
/// والهالك وعلم الخصم التلقائي كما هي عند التحرير.
class BomEditorDialog extends ConsumerStatefulWidget {
  const BomEditorDialog({super.key, required this.products, this.bomId});
  final List<ProductEntity> products;
  final int? bomId;

  @override
  ConsumerState<BomEditorDialog> createState() => _BomEditorDialogState();
}

class _BomEditorDialogState extends ConsumerState<BomEditorDialog> {
  final _code = TextEditingController();
  final _expected = TextEditingController(text: '1');
  final _overhead = TextEditingController(text: '0');
  final _profit = TextEditingController(text: '0');
  final _pieceWeight = TextEditingController();
  final List<_LineDraft> _lines = [_LineDraft()];
  final List<_LineDraft> _removed = []; // تُتلف مع النافذة (المتحكّم قد يبقى مرسوماً لإطارٍ واحد)
  int? _finishedProduct;
  String _basis = 'after_overhead';
  String? _notes;
  bool _autoDeplete = false;
  bool _saving = false;
  String? _error;
  BomCostPreview? _preview;

  static List<String> get _knownUnits => [tr('جرام'), tr('كجم'), tr('قطعة')];

  @override
  void initState() {
    super.initState();
    if (widget.bomId != null) Future.microtask(_loadExistingBom);
  }

  @override
  void dispose() {
    for (final c in [_code, _expected, _overhead, _profit, _pieceWeight]) {
      c.dispose();
    }
    for (final l in [..._lines, ..._removed]) {
      l.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PicPosDialog(
        icon: PhosphorIconsBold.listDashes,
        title: widget.bomId == null ? tr('قائمة مكوّنات جديدة') : tr('تحرير قائمة المكوّنات'),
        subtitle: tr('التكلفة والتحميل والهامش والوزن والقطع'),
        width: 900,
        body: [
          TextField(controller: _code, decoration: InputDecoration(labelText: tr('كود القائمة'))),
          DropdownButtonFormField<int>(
            value: _finishedProduct,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('المنتج التام')),
            items: [for (final p in widget.products) DropdownMenuItem(value: p.id, child: Text(p.name, overflow: TextOverflow.ellipsis))],
            onChanged: (value) => setState(() => _finishedProduct = value),
          ),
          TextField(
            controller: _expected,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('كمية الناتج المتوقعة')),
          ),
          Text(tr('المكوّنات ({p0})', {'p0': _lines.length}), style: const TextStyle(fontWeight: FontWeight.w700)),
          for (final line in _lines) _lineRow(line),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('bom-add-component'),
              onPressed: () => setState(() => _lines.add(_LineDraft())),
              icon: const Icon(PhosphorIconsBold.plus),
              label: Text(tr('إضافة مكوّن')),
            ),
          ),
          Row(children: [
            Expanded(child: TextField(controller: _overhead, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('التحميل %')))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: _profit, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('الربح %')))),
          ]),
          DropdownButtonFormField<String>(
            value: _basis,
            decoration: InputDecoration(labelText: tr('أساس الربح')),
            items: [
              DropdownMenuItem(value: 'after_overhead', child: Text(tr('بعد التحميل'))),
              DropdownMenuItem(value: 'materials_only', child: Text(tr('المواد فقط'))),
            ],
            onChanged: (value) => setState(() => _basis = value ?? 'after_overhead'),
          ),
          TextField(controller: _pieceWeight, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('وزن القطعة بالجرام (اختياري)'))),
          if (widget.bomId != null)
            Row(key: const ValueKey('bom-auto-deplete'), children: [
              Icon(_autoDeplete ? PhosphorIconsBold.checkCircle : PhosphorIconsBold.circle, size: IconScale.action),
              const SizedBox(width: 8),
              Expanded(
                child: Text(_autoDeplete
                    ? tr('الخصم التلقائي عند البيع: مفعّل على هذه القائمة (يُحفظ كما هو).')
                    : tr('الخصم التلقائي عند البيع: غير مفعّل (يُحفظ كما هو).')),
              ),
            ]),
          Text(tr('معاينة التكلفة: المواد + مبلغ التحميل = الإجمالي'), style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(tr('السعر المقترح: {p0}', {'p0': _preview?.suggestedSellingPrice.toStringAsFixed(2) ?? '—'})),
          Text(tr('عدد القطع: {p0}', {'p0': _preview?.pieces?.toString() ?? '—'})),
          if (_error != null)
            Text(_error!, key: const ValueKey('bom-error'), style: const TextStyle(color: AppColors.error, fontWeight: FontWeight.w700)),
        ],
        primaryAction: PicPosDialogAction(label: tr('حفظ'), icon: PhosphorIconsBold.floppyDisk, busy: _saving, onPressed: _saving ? null : _save),
        secondaryActions: [PicPosDialogAction(label: tr('تطبيق كسعر بيع'), icon: PhosphorIconsBold.tag, onPressed: _applySalePrice)],
        onCancel: () => Navigator.pop(context),
      );

  Widget _lineRow(_LineDraft line) {
    final materials = widget.products.where((p) => p.id != _finishedProduct).toList();
    final units = {..._knownUnits, line.unit}.toList();
    return Padding(
      key: ObjectKey(line),
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          flex: 4,
          child: DropdownButtonFormField<int>(
            value: materials.any((p) => p.id == line.materialId) ? line.materialId : null,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('الخامة')),
            items: [for (final p in materials) DropdownMenuItem(value: p.id, child: Text(p.name, overflow: TextOverflow.ellipsis))],
            onChanged: (value) => setState(() => line.materialId = value),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(flex: 2, child: TextField(controller: line.quantity, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('كمية الخامة')))),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: DropdownButtonFormField<String>(
            value: line.unit,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('وحدة الخامة')),
            items: [for (final u in units) DropdownMenuItem(value: u, child: Text(u))],
            onChanged: (value) => setState(() => line.unit = value ?? line.unit),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(flex: 2, child: TextField(controller: line.factor, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('معامل التحويل')))),
        const SizedBox(width: 8),
        Expanded(flex: 2, child: TextField(controller: line.wastage, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr('الهالك %')))),
        IconButton(
          tooltip: tr('حذف المكوّن'),
          onPressed: _lines.length <= 1 ? null : () => setState(() {
                _lines.remove(line);
                _removed.add(line);
              }),
          icon: const Icon(PhosphorIconsBold.trash),
        ),
      ]),
    );
  }

  Future<void> _loadExistingBom() async {
    final database = ref.read(databaseProvider);
    final bom = await database.getBOM(widget.bomId!);
    final components = await database.getBOMComponents(widget.bomId!);
    if (!mounted || bom == null) return;
    await database.ensureManufacturingV180Schema();
    final row = await database.customSelect(
      '''SELECT overhead_percent, profit_percent, profit_basis, piece_weight
         FROM bill_of_materials WHERE id = ?''',
      variables: [Variable<int>(widget.bomId!)],
    ).getSingleOrNull();
    if (!mounted) return;
    String fmt(Object? v) => v == null ? '' : '${(v as num).toDouble()}';
    setState(() {
      _code.text = bom.bomCode;
      _expected.text = '${bom.expectedQuantity}';
      _finishedProduct = bom.finishedProductId;
      _notes = bom.notes;
      _autoDeplete = bom.autoDepleteOnSale;
      if (row != null) {
        _overhead.text = fmt(row.data['overhead_percent']).isEmpty ? '0' : fmt(row.data['overhead_percent']);
        _profit.text = fmt(row.data['profit_percent']).isEmpty ? '0' : fmt(row.data['profit_percent']);
        _basis = (row.data['profit_basis'] as String?) == 'materials_only' ? 'materials_only' : 'after_overhead';
        _pieceWeight.text = fmt(row.data['piece_weight']);
      }
      _removed.addAll(_lines);
      _lines
        ..clear()
        ..addAll([
          for (final c in components)
            _LineDraft(
              materialId: c.rawMaterialId,
              quantity: '${c.quantity}',
              factor: '${c.quantityInBase}',
              wastage: '${c.wastagePercent}',
              unit: c.unit,
            ),
        ]);
      if (_lines.isEmpty) _lines.add(_LineDraft());
    });
    _preview = await database.getBomCostPreview(widget.bomId!);
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    final inputs = [for (final l in _lines) l.toInput()];
    final invalid = validateBomInput(
      code: _code.text,
      finishedProductId: _finishedProduct,
      expectedQuantity: double.tryParse(_expected.text.trim()),
      lines: inputs,
    );
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    final overhead = double.tryParse(_overhead.text.trim());
    final profit = double.tryParse(_profit.text.trim());
    if (overhead == null || overhead < 0 || profit == null || profit < 0) {
      setState(() => _error = tr('نسبتا التحميل والربح يجب أن تكونا رقمين غير سالبين.'));
      return;
    }
    await ref.read(currentUserPermissionsProvider.future); // حتى لا يُقرأ كاش فارغ قبل التحميل
    if (!mounted) return;
    final allowed = await ensurePermission(
      ref,
      context,
      PermissionCodes.manufacturingManage,
      actionName: tr('حفظ قائمة المكوّنات'),
    );
    if (!allowed) {
      if (mounted) setState(() => _error = tr('ليست لديك صلاحية حفظ قائمة المكوّنات (manufacturing_manage).'));
      return;
    }
    final database = ref.read(databaseProvider);
    final cycle = await findBomCycle(
      finishedProductId: _finishedProduct!,
      componentIds: [for (final i in inputs) i.rawMaterialId!],
      childrenOf: (productId) async {
        final rows = await database.customSelect(
          '''SELECT bc.raw_material_id AS id FROM bill_of_materials b
             JOIN bom_components bc ON bc.bom_id = b.id
             WHERE b.finished_product_id = ? AND b.is_active = 1''',
          variables: [Variable<int>(productId)],
        ).get();
        return [for (final r in rows) r.read<int>('id')];
      },
    );
    if (cycle != null) {
      if (mounted) setState(() => _error = cycle);
      return;
    }
    final components = [
      for (final l in _lines)
        {
          'rawMaterialId': l.materialId!,
          'quantity': double.parse(l.quantity.text.trim()),
          'quantityInBase': double.parse(l.factor.text.trim()),
          'wastagePercent': double.parse(l.wastage.text.trim()),
          'unit': l.unit,
        },
    ];
    final repository = ref.read(manufacturingRepositoryProvider);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.bomId == null) {
        await repository.createBOM(
          finishedProductId: _finishedProduct!,
          bomCode: _code.text.trim(),
          expectedQuantity: double.parse(_expected.text.trim()),
          components: components,
          overheadPercent: overhead,
          profitPercent: profit,
          profitBasis: _basis,
          pieceWeight: double.tryParse(_pieceWeight.text.trim()),
        );
      } else {
        await repository.updateBOM(
          bomId: widget.bomId!,
          finishedProductId: _finishedProduct!,
          bomCode: _code.text.trim(),
          expectedQuantity: double.parse(_expected.text.trim()),
          notes: _notes,
          components: components,
          overheadPercent: overhead,
          profitPercent: profit,
          profitBasis: _basis,
          pieceWeight: double.tryParse(_pieceWeight.text.trim()),
        );
      }
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _applySalePrice() async {
    if (widget.bomId == null) return;
    final confirmed = await showPicPosConfirm(
      context,
      icon: PhosphorIconsBold.tag,
      title: tr('تطبيق كسعر بيع'),
      message: tr('سيُستبدل سعر بيع المنتج التام بالسعر المقترح.'),
      confirmLabel: tr('تأكيد'),
    );
    if (confirmed) await ref.read(databaseProvider).applyBomSuggestedSalePrice(widget.bomId!);
  }
}
