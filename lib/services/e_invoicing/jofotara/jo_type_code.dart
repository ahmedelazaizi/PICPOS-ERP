// مصفوفة رمز نوع الفاتورة في JoFotara (`cbc:InvoiceTypeCode name="..."`).
//
// الرمز ثلاثة أرقام: [نوع الفاتورة][الدفع][فئة المكلَّف]
//   الأول: 0 محلية، 1 تصدير، 2 مناطق تنموية، 3 ترانزيت، 4 تجارة خارجية،
//          5 تنازل داخل المناطق الحرة.
//   الثاني: 1 نقدي، 2 ذمم.
//   الثالث: 1 دخل، 2 مبيعات عامة، 3 مبيعات خاصة.
// والقيمة داخل الوسم 388 فاتورة جديدة و381 إرجاع.
//
// المصدر: الدليل الرسمي v1.5 (ملف النص D:\qa\replies_06_12\jofotara_tech_guide.txt،
// أرقام الأسطر بترقيم أداة القراءة) والملحق §2.4 (جدول الصفحات 12-13 و33 و58).
// جداول الرموز في الدليل صور في معظمها؛ فنص الدليل يحمل بعض الرموز حرفياً فقط
// (القائمة [_inGuideText] بأسطرها). الباقي ورد في جدول الملحق وحده فهو
// [لم أتحقق] منه في نص الدليل، ويُرفع بـ[JoUnsupportedError] لا بتخمين.
library;

/// فئة المكلَّف (الدليل ص10)، وتحدد الرقم الثالث من الرمز.
enum JoTaxpayerKind {
  income(1),
  generalSales(2),
  specialSales(3);

  const JoTaxpayerKind(this.digit);
  final int digit;
}

/// نوع الفاتورة (الدليل ص12-13 و33 و58)، ويحدد الرقم الأول من الرمز.
enum JoInvoiceKind {
  local(0),
  export(1),
  devZone(2),
  transit(3),
  foreignTrade(4),
  freeZoneAssign(5);

  const JoInvoiceKind(this.digit);
  final int digit;
}

/// طريقة الدفع، وتحدد الرقم الثاني.
enum JoPayment {
  cash(1),
  receivable(2);

  const JoPayment(this.digit);
  final int digit;
}

/// ما لا يدعمه المولّد صراحةً (خارج النص المتحقَّق منه أو مؤجَّل).
final class JoUnsupportedError extends UnsupportedError {
  JoUnsupportedError(super.message);
}

/// رمز نوع واحد من المصفوفة الكاملة (36 رمزاً = 6 أنواع × 2 دفع × 3 فئات).
final class JoTypeCode {
  const JoTypeCode._(this.taxpayer, this.kind, this.payment);

  final JoTaxpayerKind taxpayer;
  final JoInvoiceKind kind;
  final JoPayment payment;

  /// قيمة الخاصية `name`، مثل `011`.
  String get name => '${kind.digit}${payment.digit}${taxpayer.digit}';

  /// قيمة عنصر `InvoiceTypeCode`: 388 فاتورة، 381 إرجاع.
  static String documentCode({required bool isReturn}) => isReturn ? '381' : '388';

  /// هل الرمز مكتوب حرفياً في نص الدليل؟ (وإلا فمن جدول الملحق وحده.)
  bool get inGuideText => _inGuideText.containsKey(name);

  /// أسطر الدليل التي يرد فيها الرمز (فارغة إن لم يرد).
  List<int> get guideLines => _inGuideText[name] ?? const [];

  static JoTypeCode of(JoTaxpayerKind t, JoInvoiceKind k, JoPayment p) =>
      JoTypeCode._(t, k, p);

  /// من رمز مكتوب (`'012'`)، أو `null` إن لم يكن من المصفوفة.
  static JoTypeCode? tryParse(String name) {
    for (final c in all) {
      if (c.name == name) return c;
    }
    return null;
  }

  /// المصفوفة الكاملة بترتيب الفئة ثم النوع ثم الدفع.
  static final List<JoTypeCode> all = [
    for (final t in JoTaxpayerKind.values)
      for (final k in JoInvoiceKind.values)
        for (final p in JoPayment.values) JoTypeCode._(t, k, p),
  ];

  /// يرفع [JoUnsupportedError] صراحةً حين لا يكون الرمز مدعوماً:
  /// المبيعات الخاصة مؤجَّلة (خطة د3 ف-11: مجموعتا ضريبة `OTH` و`VAT`)،
  /// وما لم يرد حرفياً في نص الدليل [لم أتحقق].
  void requireSupported() {
    if (taxpayer == JoTaxpayerKind.specialSales) {
      throw JoUnsupportedError(
          'فاتورة المبيعات الخاصة ($name) غير مدعومة بعد (مؤجَّلة)');
    }
    if (!inGuideText) {
      throw JoUnsupportedError(
          'رمز النوع $name غير مدعوم: لم يرد في نص الدليل [لم أتحقق]');
    }
  }

  @override
  bool operator ==(Object other) => other is JoTypeCode && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => 'JoTypeCode($name)';
}

/// الرموز المكتوبة حرفياً في نص الدليل، مع أسطرها (ترقيم أداة القراءة).
/// الدخل: 011 (190،499،516) 021 (500) 111/121 (501) 321 (162) 511/521 (160).
/// العامة: الاثنا عشر كلها في جدول السطور 802-805 وأمثلتها 807-810 و1171-1176.
/// الخاصة: 013 (1536،1557،1970،1989) 023 (1971) 323 (1537) 423/513 (1538).
const Map<String, List<int>> _inGuideText = {
  '011': [162, 190, 499, 516],
  '021': [500],
  '111': [501],
  '121': [501],
  '321': [162],
  '511': [160],
  '521': [160],
  '012': [802, 807, 827, 1171, 1192],
  '022': [802, 1172],
  '112': [803, 1173],
  '122': [803, 1174],
  '212': [804, 1175],
  '222': [804, 1176],
  '312': [805],
  '322': [805, 808],
  '412': [805],
  '422': [805, 810],
  '512': [805, 809],
  '522': [805],
  '013': [1536, 1557, 1970, 1989],
  '023': [1971],
  '323': [1537],
  '423': [1538],
  '513': [1538],
};
