import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../data/providers/providers.dart' show WarehouseLocationNode;
import '../../../domain/repositories/warehouse_locations_repository.dart';
import '../../picpos_shell/picpos_dialog.dart';
import 'warehouse_ui_common.dart';

/// العُقَدُ مسطّحةً بترتيب الشجرة (الأبُ قبل أبنائه).
List<WarehouseLocationNode> flattenLocationTree(
  List<WarehouseLocationNode> roots,
) {
  final out = <WarehouseLocationNode>[];
  void walk(WarehouseLocationNode n) {
    out.add(n);
    n.children.forEach(walk);
  }

  roots.forEach(walk);
  return out;
}

/// حوارُ إضافة/تعديل موقع: الرمز · الاسم · النوع · الموقع الأب · ملاحظات.
/// يُرجِع المسوّدةَ أو null عند الإلغاء. الحفظُ نفسُه عند المنادي.
Future<LocationDraft?> showLocationEditDialog(
  BuildContext context, {
  required int warehouseId,
  required List<WarehouseLocationNode> tree,
  WarehouseLocationNode? existing,
}) => showDialog<LocationDraft>(
  context: context,
  builder: (_) => _LocationEditDialog(
    warehouseId: warehouseId,
    tree: tree,
    existing: existing,
  ),
);

class _LocationEditDialog extends StatefulWidget {
  const _LocationEditDialog({
    required this.warehouseId,
    required this.tree,
    this.existing,
  });

  final int warehouseId;
  final List<WarehouseLocationNode> tree;
  final WarehouseLocationNode? existing;

  @override
  State<_LocationEditDialog> createState() => _LocationEditDialogState();
}

class _LocationEditDialogState extends State<_LocationEditDialog> {
  late final TextEditingController _code;
  late final TextEditingController _name;
  late final TextEditingController _notes;
  String? _type;
  int? _parentId;
  String? _error;

  @override
  void initState() {
    super.initState();
    final row = widget.existing?.row;
    _code = TextEditingController(text: row?['bin_code'] as String? ?? '');
    _name = TextEditingController(text: row?['name'] as String? ?? '');
    _notes = TextEditingController(text: row?['notes'] as String? ?? '');
    _type = row?['location_type'] as String?;
    _parentId = (row?['parent_id'] as num?)?.toInt();
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  /// أبٌ صالحٌ: ليس «بدون موقع» ولا خانةً ولا الموقعَ نفسَه ولا أحدَ فروعه.
  List<WarehouseLocationNode> _parentChoices() {
    final self = widget.existing;
    final banned = <int>{};
    if (self != null) {
      for (final n in flattenLocationTree([self])) {
        banned.add(n.id);
      }
    }
    return [
      for (final n in flattenLocationTree(widget.tree))
        if (!n.isDefault &&
            n.row['location_type'] != 'bin' &&
            !banned.contains(n.id))
          n,
    ];
  }

  void _submit() {
    final code = _code.text.trim();
    if (code.isEmpty) {
      setState(() => _error = tr('رمز الموقع مطلوب'));
      return;
    }
    Navigator.pop(
      context,
      LocationDraft(
        id: widget.existing?.id,
        warehouseId: widget.warehouseId,
        code: code,
        name: _name.text,
        type: _type,
        parentId: _parentId,
        notes: _notes.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final choices = _parentChoices();
    final validParent = choices.any((n) => n.id == _parentId)
        ? _parentId
        : null;
    return PicPosDialog(
      icon: PhosphorIconsBold.mapPin,
      title: widget.existing == null ? tr('إضافة موقع') : tr('تعديل الموقع'),
      width: 520,
      primaryAction: PicPosDialogAction(label: tr('حفظ'), onPressed: _submit),
      cancelLabel: tr('إلغاء'),
      body: [
        TextField(
          controller: _code,
          decoration: InputDecoration(
            labelText: tr('رمز الموقع'),
            errorText: _error,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _name,
          decoration: InputDecoration(labelText: tr('الاسم')),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String?>(
          initialValue: _type,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('النوع')),
          items: [
            DropdownMenuItem<String?>(value: null, child: Text(tr('بدون نوع'))),
            for (final t in kLocationTypeOrder)
              DropdownMenuItem<String?>(
                value: t,
                child: Text(locationTypeLabel(t)),
              ),
          ],
          onChanged: (v) => setState(() => _type = v),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int?>(
          initialValue: validParent,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('الموقع الأب')),
          items: [
            DropdownMenuItem<int?>(value: null, child: Text(tr('بدون (جذر)'))),
            for (final n in choices)
              DropdownMenuItem<int?>(
                value: n.id,
                child: Text(
                  '${'— ' * (n.depth - 1)}${n.code}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => setState(() => _parentId = v),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _notes,
          maxLines: 2,
          decoration: InputDecoration(labelText: tr('ملاحظات')),
        ),
      ],
    );
  }
}
