import 'package:flutter/material.dart';

import '../../../core/i18n/tr.dart';
import '../../../domain/printing/template_document.dart';

enum ColumnMenuAction { rename, align, width, toggle, remove }

Future<ColumnMenuAction?> showColumnQuickMenu({
  required BuildContext context,
  required RelativeRect position,
  required TableColumn column,
  required bool canRemove,
}) => showMenu<ColumnMenuAction>(
  context: context,
  position: position,
  requestFocus: false,
  items: [
    PopupMenuItem(
      value: ColumnMenuAction.rename,
      child: Text(tr('إعادة تسمية العمود')),
    ),
    PopupMenuItem(value: ColumnMenuAction.align, child: Text(tr('محاذاة'))),
    PopupMenuItem(
      value: ColumnMenuAction.width,
      enabled: canRemove,
      child: Text(tr('عرض العمود بالمليمتر')),
    ),
    PopupMenuItem(
      value: ColumnMenuAction.toggle,
      enabled: canRemove,
      child: Text(tr(column.visible ? 'إخفاء العمود' : 'إظهار العمود')),
    ),
    const PopupMenuDivider(),
    PopupMenuItem(
      value: ColumnMenuAction.remove,
      enabled: canRemove,
      child: Text(tr('حذف العمود')),
    ),
  ],
);

Future<ColumnAlign?> showColumnAlignmentMenu(
  BuildContext context,
  RelativeRect position,
) {
  final rtl = Directionality.of(context) == TextDirection.rtl;
  return showMenu<ColumnAlign>(
    context: context,
    position: position,
    items: [
      PopupMenuItem(
        value: rtl ? ColumnAlign.start : ColumnAlign.end,
        child: Text(tr('يمين')),
      ),
      PopupMenuItem(value: ColumnAlign.center, child: Text(tr('وسط'))),
      PopupMenuItem(
        value: rtl ? ColumnAlign.end : ColumnAlign.start,
        child: Text(tr('يسار')),
      ),
    ],
  );
}

class ColumnDropIndicator extends StatelessWidget {
  const ColumnDropIndicator({
    super.key,
    required this.left,
    required this.height,
  });

  final double left;
  final double height;

  @override
  Widget build(BuildContext context) => Positioned(
    left: left - 1.5,
    top: 2,
    width: 3,
    height: height,
    child: const IgnorePointer(child: ColoredBox(color: Color(0xFF2583FF))),
  );
}
