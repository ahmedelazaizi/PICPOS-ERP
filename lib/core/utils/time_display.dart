// العرضُ الوحيد لوقت اليوم أمام المستخدم (شاشة · إيصال · تقرير).
// للعرض فقط: صيغُ التخزين والمزامنة والفوترة وأسماء الملفات لا تمرّ من هنا.
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:intl/intl.dart';

import '../i18n/tr.dart';
import 'windows_time_pattern_stub.dart'
    if (dart.library.ffi) 'windows_time_pattern_io.dart';

/// يحلّ محلّ صيغة ويندوز في الاختبارات.
@visibleForTesting
String? debugShortTimePattern;

String _two(int value) => value.toString().padLeft(2, '0');

/// الساعةُ بنظام ١٢ أو ٢٤ كما في «الوقت القصير» لويندوز. [arabic] تختار
/// «ص/م» أو `AM/PM`؛ والافتراضُ لغةُ الواجهة.
String formatClock(DateTime time, {bool seconds = false, bool? arabic}) {
  // النصُّ المقتبس في صيغة ويندوز حرفيٌّ لا رمزَ ساعة.
  final pattern =
      (debugShortTimePattern ?? deviceShortTimePattern() ?? 'HH:mm')
          .replaceAll(RegExp("'[^']*'"), '');
  final twelve = pattern.contains('h');
  final hour =
      twelve ? (time.hour % 12 == 0 ? 12 : time.hour % 12) : time.hour;
  final padded = pattern.contains(twelve ? 'hh' : 'HH');
  final clock = '${padded ? _two(hour) : hour}:${_two(time.minute)}'
      '${seconds ? ':${_two(time.second)}' : ''}';
  if (!twelve) return clock;
  final isAm = time.hour < 12;
  final marker = (arabic ?? uiLocaleCode == 'ar')
      ? (isAm ? 'ص' : 'م')
      : (isAm ? 'AM' : 'PM');
  return '$clock $marker';
}

/// تاريخٌ بصيغة [datePattern] يليه [formatClock].
String formatDateClock(DateTime time,
        {String datePattern = 'yyyy-MM-dd', bool? arabic}) =>
    '${DateFormat(datePattern).format(time)} '
    '${formatClock(time, arabic: arabic)}';
