// واجهةُ مُوقِّع مستندات ETA — **مجرَّدةٌ عمداً**.
//
// ═══ ما يقوله الدليلُ الرسميّ ═══
//
// (https://sdk.invoicing.eta.gov.eg/signature-creation/): المستندُ بلا عنصر
// التوقيع ⇒ التسلسلُ القانونيّ ⇒ UTF-8 ⇒ SHA-256 ⇒ **توقيعُ CAdES-BES** ⇒
// Base64 ⇒ يُدرَج في `signatures`. وتنبّه الصفحةُ إلى أنّ بعض التنفيذات (مثل
// `SignedCms` في .NET) تفعل التهشيرَ والتوقيعَ معاً في خطوةٍ واحدة.
//
// فالواجهةُ تأخذ **بايتاتِ التسلسل القانونيّ** لا الهشَّ، ويتولّى المنفِّذُ
// التهشيرَ — فيصحّ أيُّ منهما (توقيعٌ على الهشّ أو على المحتوى) دون تغييرها.
//
// ═══ ما ليس هنا ═══
//
// **لا تنفيذَ حقيقيَّ لـCAdES-BES هنا ولا اعتماديّةَ native** (الدفعة ب). والقرارُ:
// شهادةٌ على USB token، والتوقيعُ على المضيف المحلّيّ داخل عامل الإرسال.
// ولا توقيعَ مزيَّفٌ في الإنتاج أبداً: غيابُ المُوقِّع ⇒ فشلٌ صريحٌ
// [kEtaSignerNotConfigured] وحالةٌ واضحة، لا إرسالَ بلا توقيع لنسخة 1.0.
library;

import 'dart:typed_data';

import 'eta_canonical_serializer.dart';
import 'eta_json.dart';

/// رمزُ الفشل حين تلزم النسخةُ توقيعاً ولا مُوقِّعَ مضبوط.
const String kEtaSignerNotConfigured = 'signer_not_configured';

/// رمزُ الفشل حين رمى المُوقِّعُ (token غائب، رقمٌ سرّيٌّ خاطئ، ...).
const String kEtaSigningFailed = 'signing_failed';

/// مُوقِّعُ مستندٍ واحدٍ بتوقيع المُصدِر (`signatureType = I`).
abstract interface class EtaSigner {
  /// يوقّع [canonicalUtf8Bytes] (= بايتاتُ `EtaCanonicalSerializer.canonicalBytes`)
  /// ويُرجع **Base64 لبنية CAdES-BES** (شهادةُ المُوقِّع + الهشّ + التوقيع).
  ///
  /// ⚠️ أيُّ سرٍّ (الرقمُ السرّيُّ للـtoken) يبقى في الذاكرة داخل المنفِّذ ولا
  /// يُكتب في قاعدةٍ ولا سجلٍّ ولا رسالةِ خطأ.
  Future<String> signCanonical(Uint8List canonicalUtf8Bytes);
}

/// فشلٌ صريحٌ في مسار التوقيع، برمزٍ ثابتٍ تقرؤه الواجهةُ والسجلّ.
class EtaSigningException implements Exception {
  const EtaSigningException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

/// يوقّع شجرةَ مستندٍ ويُرجع **نسخةً** فيها `signatures` (الأصلُ لا يُمَسّ).
///
/// نوعُ التوقيع `I` (المُصدِر) — اسمُ الحقل `signatureType` كما في الأمثلة
/// الرسميّة (`one-doc-I.json` ومجموعةُ Postman)، بينما جدولُ الصفحة يسمّيه
/// `type` ‏[لم يُحسَم؛ يُؤكَّد على preprod في الدفعة ب].
Future<Map<String, Object?>> signEtaDocument(
  Map<String, Object?> document,
  EtaSigner? signer,
) async {
  if (signer == null) {
    throw const EtaSigningException(kEtaSignerNotConfigured,
        'لا مُوقِّعَ مضبوط: لا يُرسَل مستندٌ بنسخة 1.0 بلا توقيع');
  }
  final bytes = EtaCanonicalSerializer.canonicalBytes(document);
  final String value;
  try {
    value = await signer.signCanonical(bytes);
  } on EtaSigningException {
    rethrow;
  } catch (e) {
    // نوعُ الاستثناء فقط — نصُّه قد يحمل مساراً أو تلميحاً سرّيّاً.
    throw EtaSigningException(kEtaSigningFailed, 'تعذّر التوقيع (${e.runtimeType})');
  }
  if (value.trim().isEmpty) {
    throw const EtaSigningException(kEtaSigningFailed, 'المُوقِّع أرجع توقيعاً فارغاً');
  }
  final signed = <String, Object?>{...document};
  signed.remove(EtaCanonicalSerializer.signaturesField);
  signed[EtaCanonicalSerializer.signaturesField] = <Object?>[
    <String, Object?>{'signatureType': 'I', 'value': value},
  ];
  // تحقّقٌ ذاتيّ: إدراجُ التوقيع لا يغيّر النصَّ الموقَّع.
  assert(EtaCanonicalSerializer.serialize(signed) ==
      EtaCanonicalSerializer.serialize(document));
  return signed;
}

/// جسمُ الإرسال `{"documents":[...]}` من مستنداتٍ جاهزة — بالنصِّ نفسِه الموقَّع.
String encodeEtaSubmissionBody(List<Map<String, Object?>> documents) =>
    '{"documents":[${documents.map(EtaJson.encode).join(',')}]}';
