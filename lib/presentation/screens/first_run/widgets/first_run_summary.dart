// قائمةُ «عنوان / قيمة» للمراجعة (‏dl) ورأسُ قسمٍ بزرّ «تعديل».
import 'package:flutter/material.dart';

import '../../../../core/i18n/tr.dart';
import '../../../picpos_shell/picpos_surface.dart';
import 'first_run_path_text.dart';

class FirstRunSummarySection extends StatelessWidget {
  const FirstRunSummarySection({
    super.key,
    required this.title,
    required this.rows,
    this.onEdit,
    this.editKey,
    this.pathRows = const {},
  });

  final String title;
  final List<(String, String)> rows;
  final VoidCallback? onEdit;
  final Key? editKey;

  /// فهارسُ الصفوف التي قيمتُها مسارُ ملفٍّ: سطرٌ LTR بقصٍّ وسطيٍّ (انظر
  /// [FirstRunPathText]) بدل التفاف النصّ العاديّ.
  final Set<int> pathRows;

  @override
  Widget build(BuildContext context) {
    final valueStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: context.picposText,
    );
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.picposCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.picposHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: context.picposText,
                  ),
                ),
              ),
              if (onEdit != null)
                TextButton(
                  key: editKey,
                  onPressed: onEdit,
                  child: Text(tr('تعديل')),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (final (i, (label, value)) in rows.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 170,
                    child: Text(
                      label,
                      style: TextStyle(fontSize: 13, color: context.picposMuted),
                    ),
                  ),
                  Expanded(
                    child: pathRows.contains(i)
                        ? FirstRunPathText(value, style: valueStyle)
                        : Text(value, style: valueStyle),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
