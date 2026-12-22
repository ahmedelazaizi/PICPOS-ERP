// سببُ فشل PostgreSQL **للعرض وحده**: ما تقوله المكتبةُ بالإنجليزيّة يصير جملةً
// مفهومة، والسببُ العربيُّ الجاهزُ (فحصُ اكتمال البيانات) يبقى بلا غلافه.
import '../../../../core/i18n/tr.dart';

final RegExp _arabic = RegExp(r'[\u0600-\u06FF]');

/// الغلافُ الذي يلصقه `'$e'` بمقدّمة رسالة `StateError` و`Exception`.
final RegExp _wrapper = RegExp(r'^(Bad state|Exception): ');

/// علاماتُ نصٍّ تقنيٍّ خام.
final RegExp _technical = RegExp(
  r'exception|error|severity\.|^unsupported operation|^invalid argument|^instance of|^type ',
  caseSensitive: false,
);

/// الأنماطُ بالترتيب: الأخصُّ أوّلاً (رمزُ PostgreSQL قبل عطل الشبكة).
String? _knownMessage(String lower) {
  bool has(String pattern) => RegExp(pattern).hasMatch(lower);
  if (has(r'invalid port')) {
    return tr('رقم المنفذ غير صالح. المنفذ رقم بين 1 و65535 (المعتاد 5432).');
  }
  if (has(r'28p01|password authentication failed|role .+ does not exist')) {
    return tr('اسم المستخدم أو كلمة المرور غير صحيحة.');
  }
  if (has(r'3d000|database .+ does not exist')) {
    return tr('قاعدة البيانات غير موجودة على الخادم. أنشئها أو صحّح اسمها.');
  }
  if (has(r'pg_hba|28000')) {
    return tr('الخادم يرفض اتصال هذا الجهاز أو المستخدم. راجع إعدادات الدخول في PostgreSQL.');
  }
  if (has(r'42501|permission denied')) {
    return tr('مستخدم PostgreSQL لا يملك الصلاحيات الكافية على القاعدة.');
  }
  if (has(r'failed host lookup')) {
    return tr('تعذّر العثور على المضيف. تحقّق من اسمه أو عنوانه.');
  }
  if (has(r'\bssl\b|handshake|certificate')) {
    return tr('تعذّر الاتصال المشفّر (SSL) بالخادم.');
  }
  if (has(r'socketexception|refused|time(d )?out|unreachable')) {
    return tr('تعذّر الوصول إلى الخادم. تحقّق من المضيف والمنفذ وأن خدمة PostgreSQL تعمل.');
  }
  return null;
}

String firstRunPgErrorText(String raw) {
  final payload = raw.replaceFirst(_wrapper, '');
  final known = _knownMessage(payload.toLowerCase());
  if (known != null) return known;
  final englishReady = uiLocaleCode == 'en' && payload == raw;
  if (!_technical.hasMatch(payload) &&
      (_arabic.hasMatch(payload) || englishReady)) {
    return payload;
  }
  return tr('تعذّر الاتصال بقاعدة PostgreSQL. تحقّق من البيانات وحاول مرة أخرى.');
}
