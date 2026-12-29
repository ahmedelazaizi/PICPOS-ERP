import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'report_grid_columns.dart';

const double kReportGridRowHeight = 36;
const double kReportGridHeaderHeight = 38;

/// رأس عمود: اسمه، واتجاه فرزه، ورتبته حين يتعدد الفرز.
class ReportGridHeaderCell extends StatelessWidget {
  const ReportGridHeaderCell({
    super.key,
    required this.column,
    required this.active,
    required this.onSort,
    this.descending,
    this.sortRank,
  });

  final ReportGridColumn column;
  final bool active;
  final void Function({required bool additive}) onSort;

  /// `null` = لا فرز بهذا العمود.
  final bool? descending;
  final int? sortRank;

  @override
  Widget build(BuildContext context) {
    final down = descending;
    return Semantics(
      button: true,
      label: down == null
          ? null
          : down
              ? tr('مفروز تنازلياً')
              : tr('مفروز تصاعدياً'),
      child: InkWell(
        // التنقل بلوحة المفاتيح يديره الجدول كله، لا كل خلية وحدها.
        canRequestFocus: false,
        onTap: () => onSort(additive: _additivePressed),
        onLongPress: () => onSort(additive: true),
        child: _CellBox(
          active: active,
          activeColor: Colors.white,
          numeric: column.isMeasure,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  column.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: FontScale.compat125,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textOnDark,
                  ),
                ),
              ),
              if (down != null) ...[
                const SizedBox(width: 3),
                Icon(
                  down ? Icons.arrow_downward : Icons.arrow_upward,
                  size: IconScale.compact,
                  color: AppColors.textOnDark,
                ),
                if (sortRank != null)
                  Text(
                    '$sortRank',
                    style: const TextStyle(
                      fontSize: FontScale.micro,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textOnDark,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// خلية قيمة في صف أو في سطر مجموع.
class ReportGridValueCell extends StatelessWidget {
  const ReportGridValueCell({
    super.key,
    required this.text,
    this.numeric = false,
    this.active = false,
    this.strong = false,
    this.tooltip = false,
    this.onTap,
    this.onOpen,
  });

  final String text;
  final bool numeric;
  final bool active;
  final bool strong;

  /// للنصوص التي قد تُقص.
  final bool tooltip;
  final VoidCallback? onTap;

  /// يفتح المستند. وجوده يرسم القيمة رابطاً.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    Widget label = Text(
      picposSigned(text),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: FontScale.bodySmall,
        fontWeight: strong || onOpen != null ? FontWeight.w800 : FontWeight.w600,
        color: onOpen == null ? context.picposText : context.picposBrandInk,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    // مبلغ أعرض من عموده يصغر خطه ولا تُقص خاناته.
    if (numeric) label = FittedBox(fit: BoxFit.scaleDown, child: label);
    if (tooltip) {
      label = Tooltip(
        message: text,
        waitDuration: const Duration(milliseconds: 600),
        child: label,
      );
    }
    final box = _CellBox(
      active: active,
      activeColor: AppColors.primary,
      numeric: numeric,
      child: label,
    );
    final tap = onOpen ?? onTap;
    return tap == null
        ? box
        : InkWell(
            canRequestFocus: false,
            onTap: () {
              onTap?.call();
              onOpen?.call();
            },
            child: box,
          );
  }
}

class _CellBox extends StatelessWidget {
  const _CellBox({
    required this.child,
    required this.active,
    required this.activeColor,
    required this.numeric,
  });

  final Widget child;
  final bool active;
  final Color activeColor;

  /// الأرقام إلى اليمين في اللغتين، فتتحاذى فواصلها العشرية.
  final bool numeric;

  @override
  Widget build(BuildContext context) => Container(
        height: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: numeric
            ? Alignment.centerRight
            : AlignmentDirectional.centerStart,
        foregroundDecoration: active
            ? BoxDecoration(
                border: Border.all(color: activeColor, width: 2),
                borderRadius: BorderRadius.circular(4),
              )
            : null,
        child: child,
      );
}

/// Ctrl أو Shift مع النقر = فرز بأكثر من عمود. واللمس بالضغط المطوّل.
bool get _additivePressed {
  final keys = HardwareKeyboard.instance;
  return keys.isShiftPressed || keys.isControlPressed;
}