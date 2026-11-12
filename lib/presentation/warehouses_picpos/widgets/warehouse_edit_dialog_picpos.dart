import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../data/providers/providers.dart' show Warehouse;
import '../../../domain/repositories/warehouse_locations_repository.dart';
import '../../picpos_shell/picpos_dialog.dart';
import 'warehouse_ui_common.dart';

/// حوارُ إضافة/تعديل مستودع: الاسم · الرمز · النوع · العنوان · ملاحظات.
Future<WarehouseDraft?> showWarehouseEditDialog(
  BuildContext context, {
  Warehouse? existing,
}) => showDialog<WarehouseDraft>(
  context: context,
  builder: (_) => _WarehouseEditDialog(existing: existing),
);

class _WarehouseEditDialog extends StatefulWidget {
  const _WarehouseEditDialog({this.existing});

  final Warehouse? existing;

  @override
  State<_WarehouseEditDialog> createState() => _WarehouseEditDialogState();
}

class _WarehouseEditDialogState extends State<_WarehouseEditDialog> {
  late final TextEditingController _name;
  late final TextEditingController _code;
  late final TextEditingController _address;
  late final TextEditingController _notes;
  late String _type;
  String? _error;

  @override
  void initState() {
    super.initState();
    final w = widget.existing;
    _name = TextEditingController(text: w?.name ?? '');
    _code = TextEditingController(text: w?.code ?? '');
    _address = TextEditingController(text: w?.address ?? '');
    _notes = TextEditingController(text: w?.notes ?? '');
    _type = kWarehouseTypeOrder.contains(w?.type) ? w!.type : 'general';
  }

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _address.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _submit() {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = tr('اسم المستودع مطلوب'));
      return;
    }
    Navigator.pop(
      context,
      WarehouseDraft(
        id: widget.existing?.id,
        name: _name.text,
        code: _code.text,
        type: _type,
        address: _address.text,
        notes: _notes.text,
        costCenterId: widget.existing?.costCenterId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PicPosDialog(
    icon: PhosphorIconsBold.warehouse,
    title: widget.existing == null ? tr('إضافة مستودع') : tr('تعديل المستودع'),
    width: 520,
    primaryAction: PicPosDialogAction(label: tr('حفظ'), onPressed: _submit),
    cancelLabel: tr('إلغاء'),
    body: [
      TextField(
        controller: _name,
        decoration: InputDecoration(
          labelText: tr('اسم المستودع'),
          errorText: _error,
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _code,
        decoration: InputDecoration(labelText: tr('رمز المستودع')),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        initialValue: _type,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr('النوع')),
        items: [
          for (final t in kWarehouseTypeOrder)
            DropdownMenuItem(value: t, child: Text(warehouseTypeLabel(t))),
        ],
        onChanged: (v) => setState(() => _type = v ?? 'general'),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _address,
        decoration: InputDecoration(labelText: tr('العنوان')),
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
