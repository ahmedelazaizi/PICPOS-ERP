import 'dart:math' as math;

import 'package:flutter/material.dart';

/// عرض نافذة اختيار نطاق الفترة المضغوطة (DEFECT-316).
///
/// السبب (مصدر Flutter 3.41.2، `material/date_picker.dart`):
/// `_DateRangePickerDialogState.build` في وضع التقويم يضبط
/// `size = MediaQuery.sizeOf(context)` و`insetPadding = EdgeInsets.zero`،
/// أي أن حجم النافذة هو حجم الشاشة كلها مهما لُفَّ `builder` بـ
/// `Center/ConstrainedBox` (القيد يُطبَّق على `Dialog` الذي يفرض بدوره
/// `AnimatedContainer` بعرض الشاشة وارتفاعها). الحل: `DateRangePickerDialog`
/// واجهة عامة، فنعرضها داخل `showDialog` ونُمرِّر لها `MediaQuery` بحجم
/// مضغوط فيرسمها `Dialog` بذلك الحجم لا بحجم الشاشة.
///
/// التوقيع متوافق مع `showDateRangePicker` للمعاملات المستعملة في المشروع.
const double picposDateRangeDialogWidth = 560;
const double picposDateRangeDialogHeight = 560;

Future<DateTimeRange?> showPicposDateRangePicker(
  BuildContext context, {
  required DateTime firstDate,
  required DateTime lastDate,
  DateTimeRange? initialDateRange,
  Locale? locale,
  TransitionBuilder? builder,
  String? helpText,
  String? saveText,
  DatePickerEntryMode initialEntryMode = DatePickerEntryMode.calendar,
}) {
  // كما يفعل `showDateRangePicker`: الحدود تاريخ بلا وقت.
  DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
  final first = dateOnly(firstDate);
  final last = dateOnly(lastDate);
  final initial = initialDateRange == null
      ? null
      : DateTimeRange(
          start: dateOnly(initialDateRange.start),
          end: dateOnly(initialDateRange.end),
        );

  return showDialog<DateTimeRange>(
    context: context,
    useSafeArea: false,
    builder: (dialogContext) {
      Widget dialog = DateRangePickerDialog(
        firstDate: first,
        lastDate: last,
        initialDateRange: initial,
        currentDate: dateOnly(DateTime.now()),
        initialEntryMode: initialEntryMode,
        helpText: helpText,
        saveText: saveText,
      );
      dialog = _CompactMediaQuery(child: dialog);
      if (locale != null) {
        dialog = Localizations.override(
          context: dialogContext,
          locale: locale,
          child: dialog,
        );
      }
      return builder == null ? dialog : builder(dialogContext, dialog);
    },
  );
}

/// يُنقص `MediaQuery.size` إلى حجم النافذة المضغوط ليرسم
/// `DateRangePickerDialog` نفسه بهذا الحجم (راجع التعليق أعلاه).
class _CompactMediaQuery extends StatelessWidget {
  const _CompactMediaQuery({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = Size(
      math.min(picposDateRangeDialogWidth, mq.size.width - 32),
      math.min(picposDateRangeDialogHeight, mq.size.height - 48),
    );
    // ترويسة مدى يعبر سنتين (تاريخان كاملان) تتجاوز 560 عرضاً عند نسبة 1.3
    // التي يسمح بها Flutter؛ فنحدّها بـ1.1 داخل هذه النافذة فقط.
    return MediaQuery(
      data: mq.copyWith(size: size),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.1,
        child: child,
      ),
    );
  }
}
