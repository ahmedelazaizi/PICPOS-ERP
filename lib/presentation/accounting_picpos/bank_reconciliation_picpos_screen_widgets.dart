part of 'bank_reconciliation_picpos_screen.dart';

/// يحوّل رقماً إلى أرقامٍ عربيّة — «طوبق ٣ سطراً» لا «طوبق 3 سطراً» (نفسُ
/// نمط `_ar` في `analytics_picpos_screen.dart` و`_arabicDigits` في
/// `excel_service.dart`).
String _arabicDigits(Object n) =>
    '$n'.replaceAllMapped(RegExp(r'\d'), (m) => '٠١٢٣٤٥٦٧٨٩'[int.parse(m[0]!)]);
