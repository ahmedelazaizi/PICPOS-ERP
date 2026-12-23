// lib/core/navigation/default_screen_resolver.dart
//
// الشاشةُ الأولى بعد الدخول — محلِّلٌ خالصٌ بلا Flutter.
//
// قرارُ مالك النظام (HOME-1): من يرى الشاشةَ الرئيسية يفتح عليها دائماً،
// و«الكاشير على البيع السريع»،
// و`users.default_screen` و`default_home_screen` لا يغيّران ذلك. القيمتان
// باقيتان في القاعدة والمزامنة، و[parseStoredScreen] يقرأهما للعرض فقط.
//
// المخزَّن نصٌّ. الصيغةُ الجديدة `ScreenId.name`
// (مثل `salesInvoices`). والقيمُ القديمةُ تُفهم كلُّها:
//   • المفاتيحُ الخمسة القديمة `pos|dashboard|tables|products|inventory`
//     — وهي أسماءُ `ScreenId` نفسِها بنفس الفهارس (1·0·3·4·8)، فلا جدولَ
//     ترجمةٍ ثانٍ يتباعد؛ يقيسه `default_screen_resolver_test`.
//   • فهرسٌ رقميٌّ (`'0'` · `'12'`) كما كتبه إعدادُ `default_home_screen`.
//   • أيُّ شيءٍ آخر ⇒ يُتجاهل (لا استثناء، ولا شاشةٌ عشوائية).
import 'screen_id.dart';

/// فهرسُ التنقّل الذي يقصده [stored]، أو `null` إن لم يُفهم.
int? parseStoredScreen(String? stored) {
  final v = stored?.trim();
  if (v == null || v.isEmpty) return null;
  for (final id in ScreenId.values) {
    if (id.name == v) return id.navigationIndex;
  }
  return int.tryParse(v);
}

/// الفهرسُ الذي يُفتح عند الدخول من بين [allowed].
///
/// الترتيب: الشاشةُ الرئيسية ← البيعُ السريع ← أولُ شاشةٍ مسموحة.
/// و[homeHidden] (الرئيسيةُ مخفيّةٌ عن المستخدم في القائمة الجانبية) يُسقطها من
/// الترتيب، إلا إن لم يُسمَح له بغيرها.
/// و`null` إن كانت [allowed] فارغةً (مستخدمٌ لا يفتح أيَّ شاشة ⇒ حالةُ «لا
/// شاشات»، لا شاشةً غيرَ مسموحة) — B-7.
int? resolveDefaultScreenIndex(List<int> allowed, {bool homeHidden = false}) {
  final home = ScreenId.dashboard.navigationIndex;
  final shown = [
    for (final i in allowed)
      if (!homeHidden || i != home) i,
  ];
  final candidates = shown.isEmpty ? allowed : shown;
  for (final id in const [ScreenId.dashboard, ScreenId.pos]) {
    if (candidates.contains(id.navigationIndex)) return id.navigationIndex;
  }
  return candidates.isNotEmpty ? candidates.first : null;
}
