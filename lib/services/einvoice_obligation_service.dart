// حفظُ حالة «ملزم بالفوترة الإلكترونية؟» (LITE-2b · البند ٤) — توثيقٌ فقط.
//
// المسارُ المحلّيُّ (واجهةُ سطح المكتب) لا يمرّ بـ`POST /api/settings`، فيعيد
// استعمالَ **نفس حارس SEC-1** (`screenSensitiveSettings`): المجموعةُ
// `einvoice_obligation` تشترط `settings_company` منحاً غيرَ مشروط، وكلُّ تغييرٍ
// مطبَّق يُدقَّق بالقيمتين قبل/بعد (من غيّر وماذا ومتى)، والمحجوبُ يُدقَّق
// محاولةً. لا يُكتب من جهازٍ عميل (المضيفُ فقط). لا شيءَ هنا يفعّل إرسالاً.
import '../core/config/einvoice_obligation_gate.dart';
import '../data/database/database.dart';
import 'api/sensitive_settings_guard.dart';

enum EInvoiceObligationSaveOutcome {
  /// حُفظ (أو لا تغيير).
  saved,

  /// جهازٌ عميل: الكتابةُ على المضيف فقط.
  clientDevice,

  /// ينقص `settings_company` غيرَ المشروط.
  permissionDenied,

  /// تاريخُ الخطاب ليس `yyyy-MM-dd` صالحاً.
  invalidDate,
}

/// يقرأ القيمةَ من الإعدادات (غائبٌ = «غير ملزم»).
Future<EInvoiceObligation> readEInvoiceObligation(AppDatabase db) async =>
    EInvoiceObligation.fromRaw(
      status: await db.getSettingValue(kEInvoiceObligationStatusKey),
      letterDate: await db.getSettingValue(kEInvoiceObligationLetterDateKey),
      registrationNo:
          await db.getSettingValue(kEInvoiceObligationRegistrationNoKey),
    );

Future<EInvoiceObligationSaveOutcome> saveEInvoiceObligation(
  AppDatabase db, {
  required int? userId,
  required bool isClient,
  required EInvoiceObligation value,
}) async {
  if (isClient) return EInvoiceObligationSaveOutcome.clientDevice;
  if (value.showsDetails &&
      value.letterDate != null &&
      !isValidObligationLetterDate(value.letterDate)) {
    return EInvoiceObligationSaveOutcome.invalidDate;
  }
  final allowed = value.toSettings();
  final verdict = await screenSensitiveSettings(db, userId, allowed);
  if (verdict.denied.isNotEmpty) {
    return EInvoiceObligationSaveOutcome.permissionDenied;
  }
  await db.saveSettings(allowed);
  await auditAppliedSensitiveSettings(db, userId, verdict);
  return EInvoiceObligationSaveOutcome.saved;
}
