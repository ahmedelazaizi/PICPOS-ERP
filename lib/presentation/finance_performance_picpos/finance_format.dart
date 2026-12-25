// تنسيقُ الأرقام والتواريخ في «الأداء المالي» — أرقامٌ لاتينيّةٌ ثابتةُ العرض
// (كما في بقيّة لوحات PicPos) والعملةُ من `AppConstants` لا نصٌّ مكتوب.
import 'package:intl/intl.dart';

import '../../core/constants/app_constants.dart';

// تُبنى عند كلِّ قراءة: العملةُ (وخاناتُها) تُضبط من الإعدادات أثناء التشغيل.
NumberFormat get _money => NumberFormat.decimalPatternDigits(
    locale: 'en', decimalDigits: AppConstants.decimalPlaces);
final NumberFormat _compact = NumberFormat.compact(locale: 'en');
final DateFormat _date = DateFormat('yyyy-MM-dd', 'en');

/// `22,800.00 JOD`.
String fmtMoney(double v) => '${_money.format(v)} ${AppConstants.currencySymbolEn}';

/// رقمٌ بلا عملة — للجداول (العملةُ في ترويسة العمود).
String fmtAmount(double v) => _money.format(v);

/// مختصرٌ لمحور المخطّط (`16.4K`).
String fmtCompact(double v) => _compact.format(v);

String fmtDate(DateTime d) => _date.format(d);
