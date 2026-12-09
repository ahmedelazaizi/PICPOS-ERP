import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

/// تحويل الأرقام الهندية/العربية-الهندية/الفارسية إلى لاتينية.
String _toLatinDigits(String input) {
  final b = StringBuffer();
  for (final c in input.runes) {
    if (c >= 0x0660 && c <= 0x0669) {
      b.writeCharCode(c - 0x0660 + 0x30);
    } else if (c >= 0x06F0 && c <= 0x06F9) {
      b.writeCharCode(c - 0x06F0 + 0x30);
    } else {
      b.writeCharCode(c);
    }
  }
  return b.toString();
}

final RegExp _dateParts = RegExp(r'^(\d{1,4})[/\-.](\d{1,2})[/\-.](\d{1,4})$');

/// يقرأ تاريخاً مكتوباً يدوياً: يوم/شهر/سنة (الأساس) أو سنة/شهر/يوم.
/// يعيد null للصيغة غير المفهومة أو للتاريخ المستحيل.
DateTime? parsePicposDate(String? input) {
  if (input == null) return null;
  final m = _dateParts.firstMatch(_toLatinDigits(input.trim()));
  if (m == null) return null;
  final a = m.group(1)!;
  final b = int.parse(m.group(2)!);
  final c = m.group(3)!;
  final int y;
  final int mo;
  final int d;
  if (a.length == 4) {
    if (c.length > 2) return null;
    y = int.parse(a);
    mo = b;
    d = int.parse(c);
  } else {
    if (c.length != 4 || a.length > 2) return null;
    d = int.parse(a);
    mo = b;
    y = int.parse(c);
  }
  if (y < 1 || mo < 1 || mo > 12 || d < 1) return null;
  final date = DateTime(y, mo, d);
  if (date.year != y || date.month != mo || date.day != d) return null;
  return date;
}

String _two(int v) => v.toString().padLeft(2, '0');

/// ترجمة Material العربية مع تجاوز نافذة اختيار التاريخ فقط:
/// عرض `dd/MM/yyyy` بأرقام لاتينية وقبول الصيغ المألوفة عند الكتابة.
class PicposMaterialLocalizationAr extends MaterialLocalizationAr {
  const PicposMaterialLocalizationAr({
    super.localeName,
    required super.fullYearFormat,
    required super.compactDateFormat,
    required super.shortDateFormat,
    required super.mediumDateFormat,
    required super.longDateFormat,
    required super.yearMonthFormat,
    required super.shortMonthDayFormat,
    required super.decimalFormat,
    required super.twoDigitZeroPaddedFormat,
  });

  @override
  String formatCompactDate(DateTime date) =>
      '${_two(date.day)}/${_two(date.month)}/${date.year.toString().padLeft(4, '0')}';

  @override
  DateTime? parseCompactDate(String? inputString) =>
      parsePicposDate(inputString);

  @override
  String get dateHelpText => 'يوم/شهر/سنة';

  @override
  String get invalidDateFormatLabel =>
      'اكتب التاريخ بصيغة يوم/شهر/سنة، مثل 25/12/2026';
}

/// مفوِّض يسبق `GlobalMaterialLocalizations.delegate`: للعربية يعيد الصنف
/// المخصَّص، ولغيرها يفوّض للمفوِّض الافتراضي دون أي تغيير.
class PicposMaterialLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const PicposMaterialLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      GlobalMaterialLocalizations.delegate.isSupported(locale);

  @override
  Future<MaterialLocalizations> load(Locale locale) {
    // التحميل الأساسي يهيّئ بيانات التواريخ في intl.
    final base = GlobalMaterialLocalizations.delegate.load(locale);
    if (locale.languageCode != 'ar') return base;
    final name = intl.Intl.canonicalizedLocale(locale.toString());
    final loc = intl.DateFormat.localeExists(name) ? name : 'ar';
    final numLoc = intl.NumberFormat.localeExists(name) ? name : 'ar';
    return base.then<MaterialLocalizations>(
      (_) => SynchronousFuture<MaterialLocalizations>(
        PicposMaterialLocalizationAr(
          localeName: name,
          fullYearFormat: intl.DateFormat.y(loc),
          compactDateFormat: intl.DateFormat.yMd(loc),
          shortDateFormat: intl.DateFormat.yMMMd(loc),
          mediumDateFormat: intl.DateFormat.MMMEd(loc),
          longDateFormat: intl.DateFormat.yMMMMEEEEd(loc),
          yearMonthFormat: intl.DateFormat.yMMMM(loc),
          shortMonthDayFormat: intl.DateFormat.MMMd(loc),
          decimalFormat: intl.NumberFormat.decimalPattern(numLoc),
          twoDigitZeroPaddedFormat: intl.NumberFormat('00', numLoc),
        ),
      ),
    );
  }

  @override
  bool shouldReload(PicposMaterialLocalizationsDelegate old) => false;
}
