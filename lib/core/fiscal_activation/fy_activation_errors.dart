// FYA-B / d3-d4: why opening a fiscal year with an activation code can be
// refused, and the Arabic text shown for each reason (design.md section 6).
//
// Pure Dart. The data layer, the service and (later) the dialog share it, so
// the same reason reads the same everywhere.

import 'fy_activation_verifier.dart';

/// Every reason an activation attempt can stop, from the device check to the
/// database checks.
enum FyActivationFailure {
  clientDevice,
  webDevice,
  pgOffline,
  format,
  typo,
  version,
  unknownKey,
  notConfigured,
  signature,
  wrongCompany,
  expired,
  expiredClockRolledBack,
  clockBehind,
  alreadyUsed,
  wrongYear,
  yearExists,
  noPendingYear,
}

/// Maps a verifier rejection to the failure that carries its message.
FyActivationFailure fyFailureOf(FyActivationRejection reason,
    {bool clockRolledBack = false}) {
  switch (reason) {
    case FyActivationRejection.format:
      return FyActivationFailure.format;
    case FyActivationRejection.typo:
      return FyActivationFailure.typo;
    case FyActivationRejection.version:
      return FyActivationFailure.version;
    case FyActivationRejection.unknownKey:
      return FyActivationFailure.unknownKey;
    case FyActivationRejection.notConfigured:
      return FyActivationFailure.notConfigured;
    case FyActivationRejection.signature:
      return FyActivationFailure.signature;
    case FyActivationRejection.wrongCompany:
      return FyActivationFailure.wrongCompany;
    case FyActivationRejection.expired:
      return clockRolledBack
          ? FyActivationFailure.expiredClockRolledBack
          : FyActivationFailure.expired;
    case FyActivationRejection.clockBehind:
      return FyActivationFailure.clockBehind;
  }
}

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// The text shown for [failure]. The optional values fill the placeholders of
/// design.md section 6 and may be omitted when they are not known.
String fyActivationMessage(
  FyActivationFailure failure, {
  String? machineId,
  DateTime? fyStart,
  DateTime? requested,
  DateTime? issuedAt,
  DateTime? now,
  DateTime? usedAt,
  String? userName,
}) {
  switch (failure) {
    case FyActivationFailure.clientDevice:
    case FyActivationFailure.webDevice:
      return 'تفعيل السنة المالية يتم من جهاز المضيف (الخادم) فقط.';
    case FyActivationFailure.pgOffline:
      return 'قاعدة البيانات الرئيسية غير متصلة؛ لا يمكن فتح سنة مالية الآن. '
          'أعد المحاولة بعد عودة الاتصال.';
    case FyActivationFailure.format:
      return 'الرمز غير مكتمل أو يحوي أحرفاً غير مسموحة. '
          'انسخه كاملاً (27 مجموعة من 5 أحرف).';
    case FyActivationFailure.typo:
      return 'يبدو أن في الرمز خطأ نسخ. راجع المجموعات حرفاً حرفاً '
          'أو الصقه من الرسالة مباشرة.';
    case FyActivationFailure.version:
    case FyActivationFailure.unknownKey:
      return 'هذا الرمز صادر لنسخة أحدث من البرنامج. '
          'حدِّث البرنامج ثم أعد المحاولة.';
    case FyActivationFailure.notConfigured:
      return 'ميزة تفعيل السنة غير مهيّأة في هذه النسخة. تواصل مع Avalon.';
    case FyActivationFailure.signature:
      return 'رمز التفعيل غير صالح. تأكد أنه صادر من Avalon.';
    case FyActivationFailure.wrongCompany:
      return 'هذا الرمز صادر لجهاز أو منشأة أخرى. أرسل إلى Avalon رقم تعريف '
          'هذا الجهاز: ${machineId ?? '-'}.';
    case FyActivationFailure.wrongYear:
      return 'هذا الرمز لسنة مالية تبدأ في ${fyStart == null ? '-' : _ymd(fyStart)}'
          '، لا لتاريخ ${requested == null ? '-' : _ymd(requested)}. '
          'اختر ${fyStart == null ? '-' : _ymd(fyStart)} في «من تاريخ».';
    case FyActivationFailure.expired:
      return issuedAt == null
          ? 'انتهت صلاحية الرمز (صلاحيته 7 أيام من الإصدار). '
              'اطلب رمزاً جديداً من Avalon.'
          : 'انتهت صلاحية الرمز (صدر في ${_ymd(issuedAt)}، وصلاحيته 7 أيام). '
              'اطلب رمزاً جديداً من Avalon.';
    case FyActivationFailure.expiredClockRolledBack:
      return 'انتهت صلاحية الرمز. وتاريخ الجهاز يبدو أقدم من آخر تفعيل '
          'مسجَّل؛ تأكد من ضبط التاريخ.';
    case FyActivationFailure.clockBehind:
      return 'تاريخ الجهاز (${now == null ? '-' : _ymd(now)}) أقدم من تاريخ '
          'إصدار الرمز. صحّح تاريخ الجهاز وساعته ثم أعد المحاولة.';
    case FyActivationFailure.alreadyUsed:
      return usedAt == null
          ? 'استُعمل هذا الرمز من قبل. لكل سنة رمز واحد لمرة واحدة.'
          : 'استُعمل هذا الرمز من قبل (${_ymd(usedAt)}'
              '${userName == null || userName.isEmpty ? '' : ' بواسطة $userName'}). '
              'لكل سنة رمز واحد لمرة واحدة.';
    case FyActivationFailure.yearExists:
      return 'السنة المالية التي تبدأ في ${fyStart == null ? '-' : _ymd(fyStart)} '
          'موجودة بالفعل.';
    case FyActivationFailure.noPendingYear:
      return 'لا توجد سنة مالية معلَّقة بانتظار التفعيل تبدأ في ${fyStart == null ? '-' : _ymd(fyStart)}.';
  }
}

/// No pending authorisation reached the data layer.
class FiscalYearActivationRequired implements Exception {
  const FiscalYearActivationRequired(
      [this.message = 'فتح سنة مالية جديدة يتطلب رمز تفعيل من Avalon.']);

  final String message;

  @override
  String toString() => message;
}

/// The data layer refused to open the year for an activation reason. The text
/// is the Arabic message, so a screen can show the exception as it is.
class FiscalYearActivationRefused implements Exception {
  const FiscalYearActivationRefused(this.failure, this.message);

  final FyActivationFailure failure;
  final String message;

  @override
  String toString() => message;
}
