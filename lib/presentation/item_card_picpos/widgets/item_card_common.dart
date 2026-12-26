import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../domain/stock_level.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_surface.dart';

String money(double v) => v.toStringAsFixed(3);

/// كمياتٌ ونِسَبٌ — ليست مبالغ، فلا تتبع خانات العملة.
String qty(double v) => v.toStringAsFixed(2);
String yesNo(bool v) => v ? tr('نعم') : tr('لا');

/// رسالة نتيجة حفظ (null = نجاح) كـSnackBar.
void showSaveResult(BuildContext context, String? error) {
  final text = switch (error) {
    null => tr('تم الحفظ'),
    'name' => tr('الاسم مطلوب'),
    'barcode' => tr('هذا الباركود مستخدم بالفعل لصنف آخر'),
    'price' => tr('سعر غير صالح'),
    'unit' => tr('معامل أو سعر وحدة غير صالح'),
    'client' => tr('هذا الحقل يُعدَّل على الخادم'),
    'brand' => tr('العلامة التجارية طويلة جدًا'),
    'reorder' => tr('حد إعادة الطلب غير صالح'),
    _ => tr('تعذّر حفظ التغييرات'),
  };
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

/// عمودان: العنوانُ والقيمة.
class FactGrid extends StatelessWidget {
  const FactGrid(this.facts, {super.key});

  final List<(String, String)> facts;

  @override
  Widget build(BuildContext context) {
    final muted = context.picposMuted;
    return Wrap(
      spacing: 24,
      runSpacing: 14,
      children: [
        for (final (label, value) in facts)
          SizedBox(
            width: 240,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: muted, fontSize: FontScale.caption)),
                const SizedBox(height: 2),
                Text(
                  value.isEmpty ? '—' : value,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// جدولٌ بسيطٌ بأعمدةٍ مرنةٍ (لا يفيض عرضاً).
class SimpleTable extends StatelessWidget {
  const SimpleTable({super.key, required this.headers, required this.rows, this.empty});

  final List<String> headers;
  final List<List<String>> rows;
  final String? empty;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return PicPosEmptyState(
        icon: PhosphorIconsBold.tray,
        title: empty ?? tr('لا توجد بيانات'),
      );
    }
    final head = Theme.of(context).textTheme.labelLarge?.copyWith(
      color: context.picposMuted,
      fontWeight: FontWeight.w700,
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              for (final h in headers) Expanded(child: Text(h, style: head)),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            itemCount: rows.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  for (final c in rows[i])
                    Expanded(child: Text(c, overflow: TextOverflow.ellipsis)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// حقلُ نصٍّ بعرضٍ ثابتٍ داخل Wrap (يُقفل عند [enabled] = false).
class ItemField extends StatelessWidget {
  const ItemField({
    super.key,
    required this.controller,
    required this.label,
    this.enabled = true,
    this.number = false,
    this.width = 240,
  });

  final TextEditingController controller;
  final String label;
  final bool enabled;
  final bool number;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: TextField(
      controller: controller,
      enabled: enabled,
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      decoration: InputDecoration(labelText: label, isDense: true),
    ),
  );
}

/// شارةُ مستوى المخزون: نفد (≤0) · منخفض (≤ الحدّ الأدنى) · جيد.
({String label, Color color}) stockStatus(
  BuildContext context,
  double total,
  double minStock, {
  double? reorderPoint,
}) {
  final scheme = Theme.of(context).colorScheme;
  if (total <= 0) return (label: tr('مخزون نافد'), color: scheme.error);
  if (isLowStockLevel(total, minStock, reorderPoint: reorderPoint)) {
    return (label: tr('مخزون منخفض'), color: Colors.orange.shade800);
  }
  return (label: tr('مخزون جيد'), color: Colors.green.shade700);
}
