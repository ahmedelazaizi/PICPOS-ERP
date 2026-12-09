import '../../core/utils/arabic_utils.dart';

/// مطابقةُ نصِّ الطرف الذي ملأه المساعدُ في كشف الحساب.
///
/// يُطبِّع الألفَ والياءَ والتاءَ المربوطةَ والتشكيلَ بأداة المشروع القائمة
/// ([ArabicUtils.normalize]) فيجد «عميل نقدي» و«احمد» لـ«أحمد». ولا تُستعمل
/// إلا حين يفتح المساعدُ المنتقيَ؛ بحثُ المنتقي لغيره يبقى كما كان.
bool assistantPartyMatches({
  required String name,
  String? code,
  String? phone,
  required String query,
}) {
  final q = _norm(query);
  if (q.isEmpty) return false;
  final hay = _norm(name);
  if (hay.contains(q)) return true;
  // كلُّ كلمةٍ مكتوبةٍ موجودةٌ في الاسم (ترتيبُ الكلمات لا يهمّ).
  final tokens = q.split(' ');
  if (tokens.length > 1 && tokens.every(hay.contains)) return true;
  return _norm(code ?? '').contains(q) || (phone ?? '').contains(query.trim());
}

String _norm(String s) =>
    ArabicUtils.normalize(s).toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
