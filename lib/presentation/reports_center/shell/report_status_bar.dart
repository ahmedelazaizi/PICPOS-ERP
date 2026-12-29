import 'package:flutter/material.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../grid/report_value_format.dart';

/// عدد النتائج والصفحة والعملة ووقت الاستخراج، وأزرار الصفحات.
class ReportStatusBar extends StatelessWidget {
  const ReportStatusBar({
    super.key,
    required this.result,
    required this.busy,
    required this.onPage,
    this.onPageSize,
    this.selected = 0,
    this.onClearSelection,
  });

  final ReportResult result;
  final bool busy;
  final ValueChanged<int> onPage;

  /// من دونه لا يُعرض اختيار حجم الصفحة.
  final ValueChanged<int>? onPageSize;

  /// صفوف مختارة للتصدير في كل الصفحات.
  final int selected;
  final VoidCallback? onClearSelection;

  static const List<int> _pageSizes = [25, 50, 100, 200];

  @override
  Widget build(BuildContext context) {
    final page = result.page, last = result.pageCount;
    final strong = TextStyle(
      fontSize: FontScale.caption,
      fontWeight: FontWeight.w700,
      color: context.picposText,
    );
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.picposHairline)),
      ),
      child: Row(
        children: [
          Text(
            tr('عدد النتائج: {count}',
                {'count': ReportValueFormat.count(result.rowCount)}),
            style: strong,
          ),
          if (selected > 0) ...[
            const SizedBox(width: 6),
            TextButton(
              key: const Key('report_clear_selection'),
              style: PicPosButtonStyles.dense(),
              onPressed: onClearSelection,
              child: Text(
                tr('إلغاء تحديد {count}',
                    {'count': ReportValueFormat.count(selected)}),
                style: strong.copyWith(color: context.picposBrandInk),
              ),
            ),
          ],
          const SizedBox(width: 14),
          _step(Icons.first_page, tr('الصفحة الأولى'), page > 1, 1),
          const SizedBox(width: 4),
          _step(Icons.chevron_left, tr('السابق'), page > 1, page - 1),
          const SizedBox(width: 8),
          Text(
            tr('الصفحة {page} من {count}', {
              'page': ReportValueFormat.count(page),
              'count': ReportValueFormat.count(last),
            }),
            style: strong,
          ),
          const SizedBox(width: 8),
          _step(Icons.chevron_right, tr('التالي'), page < last, page + 1),
          const SizedBox(width: 4),
          _step(Icons.last_page, tr('الصفحة الأخيرة'), page < last, last),
          if (onPageSize case final pick?) ...[
            const SizedBox(width: 10),
            _sizeMenu(context, strong, pick),
          ],
          const SizedBox(width: 14),
          Text(tr('العملة: {code}', {'code': result.currencyCode}),
              style: strong),
          const SizedBox(width: 12),
          Expanded(
            child: Tooltip(
              message: tr('رقم التنفيذ: {id}', {'id': result.executionId}),
              child: Text(
                tr('آخر تحديث: {time}',
                    {'time': ltrMoment(result.extractedAt)}),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: FontScale.caption,
                  fontWeight: FontWeight.w600,
                  color: context.picposMuted,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _step(IconData icon, String tooltip, bool enabled, int target) =>
      PicPosIconButton(
        icon: icon,
        tooltip: tooltip,
        dense: true,
        onPressed: enabled && !busy ? () => onPage(target) : null,
      );

  Widget _sizeMenu(
    BuildContext context,
    TextStyle style,
    ValueChanged<int> onPick,
  ) =>
      MenuAnchor(
        menuChildren: [
          for (final size in _pageSizes)
            MenuItemButton(
              onPressed: () => onPick(size),
              child: Text('$size'),
            ),
        ],
        builder: (context, menu, _) => Tooltip(
          message: tr('عدد الصفوف في الصفحة'),
          child: TextButton(
            key: const Key('report_page_size'),
            style: PicPosButtonStyles.dense(),
            onPressed: busy
                ? null
                : () => menu.isOpen ? menu.close() : menu.open(),
            child: Text(tr('{count} لكل صفحة', {'count': result.pageSize}),
                style: style),
          ),
        ),
      );
}
