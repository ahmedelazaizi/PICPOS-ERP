import 'package:picpos_erp/core/design_system/type_scale.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// شريحةُ اسم القسم على بطاقة الطاولة — صغيرةٌ، بلونٍ محايدٍ من الثيم (لا لونَ
/// حالةٍ فتختلط بدلالة الحالة)، وتُقصّ بنقاطٍ عند الضيق. مستقلّةٌ ليعيد
/// استعمالَها تصميمُ اللوحة (P5).
class TableSectionChip extends StatelessWidget {
  const TableSectionChip({super.key, required this.name, this.color});

  final String name;

  /// لونُ النصِّ والأيقونة عند الرسم فوق تعبئةِ حالةٍ ملوّنة (تباينٌ مضمون).
  /// null = لونُ الثيم المحايد.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ink = color ?? cs.onSurfaceVariant;
    return Tooltip(
      message: tr('القسم: {p0}', {'p0': name}),
      child: Container(
        margin: const EdgeInsets.only(top: 3),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        constraints: const BoxConstraints(maxWidth: 110),
        decoration: BoxDecoration(
          color: ink.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color ?? cs.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(PhosphorIconsBold.mapPin, size: 11, color: ink),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: FontScale.micro,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
