// حالةُ «ملزم بالفوترة الإلكترونية؟» (LITE-2b · البند ٤).
//
// ═══ ما هذا وما ليس هو ═══
// **توثيقٌ فقط**: يسجّل المالكُ هل وصله خطابُ تسجيلٍ من الجهة الضريبية وهل سُجّل.
// لا يفعّل إرسالاً ولا يُثبت امتثالاً ضريبياً؛ تفعيلُ الربط خطوةٌ منفصلة (وحدةُ
// الفوترة، `einvoice_gate.dart`) بقرار مدير النظام المخوَّل. فلا شيءَ هنا يقرؤه
// حكمُ «هل الفوترةُ فعّالة؟» ولا أيُّ مسارِ إرسال (قراءةٌ للاستعمال لاحقاً).
// قرارُ المالك (`owner_decision_optional_einvoicing_20261212`): الفوترةُ وحدةٌ
// اختياريةٌ لكلّ عميل، و«الحدّ» يحدّده خطابٌ من الجهة الضريبية.
//
// ═══ التخزين ═══
// ثلاثةُ مفاتيحَ عاديّة بلا مخطط ولا رمز جديد. تُكتب على المضيف محلّياً وتهبط
// بالمزامنة ولا تصعد عبر `POST /api/settings` (نمطُ `isEditionConfigSettingKey`
// كمفاتيح الفوترة والمساعد). والتحريرُ بـ`settings_company` منحاً غيرَ مشروط
// مع تدقيقٍ قبل/بعد (مجموعةٌ حسّاسة SEC-1 في `sensitive_settings_guard.dart`).
//
// خالصٌ بلا قاعدةٍ ولا ودجت.
library;

const String kEInvoiceObligationStatusKey = 'einvoice_obligation_status';
const String kEInvoiceObligationLetterDateKey =
    'einvoice_obligation_letter_date';
const String kEInvoiceObligationRegistrationNoKey =
    'einvoice_obligation_registration_no';

const List<String> kEInvoiceObligationSettingKeys = <String>[
  kEInvoiceObligationStatusKey,
  kEInvoiceObligationLetterDateKey,
  kEInvoiceObligationRegistrationNoKey,
];

bool isEInvoiceObligationSettingKey(String key) =>
    kEInvoiceObligationSettingKeys.contains(key);

/// حالةُ الالتزام. [storageValue] هو ما يُكتب في الإعداد.
enum EInvoiceObligationStatus {
  /// غيرُ ملزم — الافتراضيّ.
  notObliged('not_obliged'),

  /// وصل خطابُ تسجيلٍ من الجهة الضريبية.
  letterReceived('letter_received'),

  /// مسجَّلٌ في الفوترة الإلكترونية.
  registered('registered');

  const EInvoiceObligationStatus(this.storageValue);
  final String storageValue;

  /// الغائبُ والمجهولُ والتالفُ = [notObliged] (لا ادّعاءَ التزامٍ بلا قيدٍ صريح).
  static EInvoiceObligationStatus parse(String? raw) {
    final t = raw?.trim();
    for (final s in values) {
      if (s.storageValue == t) return s;
    }
    return notObliged;
  }
}

/// القيمةُ المقروءة. التاريخُ والرقمُ **لا يُعتدّ بهما** للحالة الأولى.
class EInvoiceObligation {
  const EInvoiceObligation({
    this.status = EInvoiceObligationStatus.notObliged,
    this.letterDate,
    this.registrationNo,
  });

  final EInvoiceObligationStatus status;

  /// تاريخُ الخطاب بصيغة `yyyy-MM-dd`، أو `null`.
  final String? letterDate;
  final String? registrationNo;

  /// هل تظهر حقولُ التاريخ والرقم؟ (لغير الحالة الأولى فقط).
  bool get showsDetails => status != EInvoiceObligationStatus.notObliged;

  /// يبني القيمةَ من خريطة الإعدادات الخام؛ التفاصيلُ تُهمل للحالة الأولى.
  factory EInvoiceObligation.fromRaw({
    String? status,
    String? letterDate,
    String? registrationNo,
  }) {
    final s = EInvoiceObligationStatus.parse(status);
    if (s == EInvoiceObligationStatus.notObliged) {
      return const EInvoiceObligation();
    }
    String? clean(String? v) {
      final t = v?.trim();
      return (t == null || t.isEmpty) ? null : t;
    }

    return EInvoiceObligation(
      status: s,
      letterDate: clean(letterDate),
      registrationNo: clean(registrationNo),
    );
  }

  /// ما يُكتب في الإعدادات. الحالةُ الأولى تمسح التاريخَ والرقم (فارغان).
  Map<String, String> toSettings() => {
        kEInvoiceObligationStatusKey: status.storageValue,
        kEInvoiceObligationLetterDateKey: showsDetails ? (letterDate ?? '') : '',
        kEInvoiceObligationRegistrationNoKey:
            showsDetails ? (registrationNo ?? '') : '',
      };

  @override
  bool operator ==(Object other) =>
      other is EInvoiceObligation &&
      other.status == status &&
      other.letterDate == letterDate &&
      other.registrationNo == registrationNo;

  @override
  int get hashCode => Object.hash(status, letterDate, registrationNo);
}

/// صيغةُ التاريخ المقبولة `yyyy-MM-dd` وتاريخٌ حقيقيّ (لا `2026-13-45`).
bool isValidObligationLetterDate(String? v) {
  if (v == null) return false;
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v)) return false;
  final d = DateTime.tryParse(v);
  if (d == null) return false;
  final y = int.parse(v.substring(0, 4));
  final m = int.parse(v.substring(5, 7));
  final day = int.parse(v.substring(8, 10));
  return d.year == y && d.month == m && d.day == day;
}
