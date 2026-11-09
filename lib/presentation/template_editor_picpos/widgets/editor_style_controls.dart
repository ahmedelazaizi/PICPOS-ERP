import 'package:flutter/material.dart';

import '../../../core/i18n/tr.dart';
import '../../../domain/printing/template_document.dart';

class ElementBoxControls extends StatelessWidget {
  const ElementBoxControls({
    super.key,
    required this.style,
    required this.onChanged,
  });
  final ElementBoxStyle style;
  final ValueChanged<ElementBoxStyle> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      StyleValueField(
        id: 'box-fill',
        label: tr('لون التعبئة'),
        value: style.fillHex ?? '',
        onChanged: (v) => onChanged(
          ElementBoxStyle(
            fillHex: v,
            borderHex: style.borderHex,
            borderWidth: style.borderWidth,
            radiusMm: style.radiusMm,
          ),
        ),
      ),
      StyleValueField(
        id: 'box-border',
        label: tr('لون الإطار'),
        value: style.borderHex ?? '',
        onChanged: (v) => onChanged(
          ElementBoxStyle(
            fillHex: style.fillHex,
            borderHex: v,
            borderWidth: style.borderWidth,
            radiusMm: style.radiusMm,
          ),
        ),
      ),
      StyleValueField(
        id: 'box-width',
        label: tr('سُمك الإطار'),
        value: '${style.borderWidth}',
        numeric: true,
        onChanged: (v) => onChanged(
          ElementBoxStyle(
            fillHex: style.fillHex,
            borderHex: style.borderHex,
            borderWidth: double.parse(v).clamp(0, 20),
            radiusMm: style.radiusMm,
          ),
        ),
      ),
      StyleValueField(
        id: 'box-radius',
        label: tr('استدارة الزوايا'),
        value: '${style.radiusMm}',
        numeric: true,
        onChanged: (v) => onChanged(
          ElementBoxStyle(
            fillHex: style.fillHex,
            borderHex: style.borderHex,
            borderWidth: style.borderWidth,
            radiusMm: double.parse(v).clamp(0, 100),
          ),
        ),
      ),
    ],
  );
}

class ElementLineControls extends StatelessWidget {
  const ElementLineControls({
    super.key,
    required this.style,
    required this.onChanged,
  });
  final ElementBoxStyle style;
  final ValueChanged<ElementBoxStyle> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      StyleValueField(
        id: 'element-stroke',
        label: tr('سُمك الخط'),
        value: '${style.strokePt}',
        numeric: true,
        onChanged: (v) => onChanged(
          ElementBoxStyle(
            strokePt: double.parse(v).clamp(.1, 20),
            dash: style.dash,
          ),
        ),
      ),
      DropdownButtonFormField<String>(
        key: const ValueKey('element-line-dash'),
        initialValue: style.dash,
        decoration: InputDecoration(labelText: tr('نمط الخط')),
        items: [
          for (final entry in const {
            'solid': 'متصل',
            'dashed': 'متقطع',
            'dotted': 'منقط',
          }.entries)
            DropdownMenuItem(value: entry.key, child: Text(tr(entry.value))),
        ],
        onChanged: (v) {
          if (v != null)
            onChanged(ElementBoxStyle(strokePt: style.strokePt, dash: v));
        },
      ),
    ],
  );
}

class TableStyleControls extends StatelessWidget {
  const TableStyleControls({
    super.key,
    required this.table,
    required this.onChanged,
  });
  final TableSpec table;
  final ValueChanged<TableSpec> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      StyleValueField(
        id: 'table-header-text',
        label: tr('لون نص الرأس'),
        value: table.headerTextHex ?? '',
        onChanged: (v) => onChanged(table.copyWith(headerTextHex: v)),
      ),
      StyleValueField(
        id: 'table-zebra',
        label: tr('لون الصفوف المتبادلة'),
        value: table.alternateRowHex ?? '',
        onChanged: (v) => onChanged(table.copyWith(alternateRowHex: v)),
      ),
      SwitchListTile(
        title: Text(tr('خط أسفل الرأس')),
        value: table.headerBottomRule,
        onChanged: (v) => onChanged(table.copyWith(headerBottomRule: v)),
      ),
      DropdownButtonFormField<String>(
        key: const ValueKey('table-line-dash'),
        initialValue:
            const ['solid', 'dashed', 'dotted'].contains(table.lineDash)
            ? table.lineDash
            : 'solid',
        decoration: InputDecoration(labelText: tr('نمط الخط')),
        items: [
          for (final entry in const {
            'solid': 'متصل',
            'dashed': 'متقطع',
            'dotted': 'منقط',
          }.entries)
            DropdownMenuItem(value: entry.key, child: Text(tr(entry.value))),
        ],
        onChanged: (v) {
          if (v != null) onChanged(table.copyWith(lineDash: v));
        },
      ),
    ],
  );
}

/// Row sizing of the items table: `autoRowHeight` and `itemLayout` (G4).
///
/// Both are optional style fields: leaving them off prints exactly what the
/// template printed before they existed.
class TableRowLayoutControls extends StatelessWidget {
  const TableRowLayoutControls({
    super.key,
    required this.table,
    required this.onChanged,
  });
  final TableSpec table;
  final ValueChanged<TableSpec> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(8),
    child: Column(
      children: [
        CheckboxListTile(
          key: const ValueKey('table-auto-row-height'),
          contentPadding: EdgeInsets.zero,
          title: Text(tr('ارتفاع الصف تلقائي')),
          subtitle: Text(tr('يكبر الصف ليتّسع لاسم الصنف الطويل')),
          value: table.autoRowHeight,
          onChanged: (v) =>
              onChanged(table.copyWith(autoRowHeight: v ?? false)),
        ),
        DropdownButtonFormField<String>(
          key: const ValueKey('table-item-layout'),
          isExpanded: true,
          initialValue: table.itemLayout == kItemLayoutStacked
              ? kItemLayoutStacked
              : kItemLayoutTable,
          decoration: InputDecoration(labelText: tr('شكل سطر الصنف')),
          items: [
            DropdownMenuItem(
              value: kItemLayoutTable,
              child: Text(tr('أعمدة')),
            ),
            DropdownMenuItem(
              value: kItemLayoutStacked,
              child: Text(tr('مكدّس (سطران)')),
            ),
          ],
          onChanged: (v) {
            if (v != null) onChanged(table.copyWith(itemLayout: v));
          },
        ),
      ],
    ),
  );
}

class StyleValueField extends StatelessWidget {
  const StyleValueField({
    super.key,
    required this.id,
    required this.label,
    required this.value,
    required this.onChanged,
    this.numeric = false,
  });
  final String id;
  final String label;
  final String value;
  final bool numeric;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: TextFormField(
      key: ValueKey(id),
      initialValue: value,
      decoration: InputDecoration(labelText: label),
      textDirection: TextDirection.ltr,
      onChanged: (v) {
        if (numeric &&
            (double.tryParse(v) == null || !double.parse(v).isFinite))
          return;
        if (!numeric &&
            v.isNotEmpty &&
            !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(v))
          return;
        onChanged(v);
      },
    ),
  );
}
