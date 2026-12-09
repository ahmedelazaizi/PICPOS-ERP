import 'package:flutter/widgets.dart';

import '../../core/navigation/screen_id.dart';
import 'screen_prefill.dart';

export '../../core/navigation/screen_id.dart' show ScreenId;
export 'screen_prefill.dart';

/// وسيطُ تسليم التعبئة المسبقة من المساعد إلى **شاشةٍ لها `ScreenId`** (النوعُ
/// «أ» في دراسة التوجيه §3.6): شاشاتٌ خارجَ مركز التقارير تُفتح تاباً من
/// الهيكل (القوائم المالية، ميزان المراجعة، دفتر الأستاذ).
///
/// نفسُ نمطِ `pendingPicposReport` ولنفس أسبابه:
///  * **مُبلِّغٌ ثابتٌ لا مزوِّدُ Riverpod**: المزوّداتُ هنا `autoDispose`، والطلبُ
///    يُكتب **قبل** بناء الشاشة فلا مشترِكَ يُبقيه حيّاً فيصل فارغاً.
///  * **`ChangeNotifier` لا `ValueNotifier`**: نقرةٌ ثانيةٌ بنفس القيمة يجب أن
///    تُبلَّغ لا أن تُبتلَع.
///  * **استهلاكٌ لا قراءة** ([take]): الشاشةُ تُبنى مرّاتٍ، وطلبٌ يبقى مكتوباً
///    يُعيد تعبئتها في كلّ بناءٍ.
///
/// وبعد التعبئةِ طلبٌ **لا يُستهلَك** (شاشةٌ لم تُبنَ لأن بوّابتها — كلمةُ مرور
/// المحاسبة مثلاً — لم تُجتَز) يسقط بعد [ttl] كي لا يُطبَّق على فتحٍ لاحقٍ
/// يدويٍّ لم يطلبه المستخدم.
class PendingScreenPrefill extends ChangeNotifier {
  PendingScreenPrefill({
    this.ttl = const Duration(minutes: 2),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration ttl;
  final DateTime Function() _clock;
  final Map<ScreenId, ({ScreenPrefill prefill, DateTime at})> _pending = {};

  /// اطلب تعبئةَ [id] — ويُبلَّغ المستمعون دوماً.
  void request(ScreenId id, ScreenPrefill prefill) {
    _pending[id] = (prefill: prefill, at: _clock());
    notifyListeners();
  }

  /// خُذ تعبئةَ [id] وامحُها (مرّةً واحدةً)؛ و`null` إن لم توجد أو انتهت مهلتُها.
  /// طلبُ شاشةٍ أخرى يبقى كما هو.
  ScreenPrefill? take(ScreenId id) {
    final e = _pending.remove(id);
    if (e == null) return null;
    return _clock().difference(e.at) > ttl ? null : e.prefill;
  }

  /// تصفيرٌ بلا استهلاك — للاختبارات ولتبديل المستخدم.
  void clear() => _pending.clear();
}

/// النسخةُ الوحيدة.
final pendingScreenPrefill = PendingScreenPrefill();

/// يربط حالةَ شاشةٍ بـ[pendingScreenPrefill]: يستهلك الطلبَ بعد الإطار الأوّل
/// (طلبٌ كُتب قبل البناء) **وبمستمعٍ** (طلبٌ يصل والتابُ مبنيٌّ سلفاً فلا
/// `initState` ثانٍ يقرؤه). بلا طلبٍ لا يحدث شيء: الشاشةُ كما كانت تماماً.
mixin ScreenPrefillConsumer<T extends StatefulWidget> on State<T> {
  /// الشاشةُ التي تُستهلَك تعبئتُها.
  ScreenId get prefillScreenId;

  /// تطبيقُ التعبئة بتعديل الحقول فقط: يستدعيه المُستهلِكُ داخل setState.
  void applyScreenPrefill(ScreenPrefill prefill);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _consumePrefill());
    pendingScreenPrefill.addListener(_consumePrefill);
  }

  @override
  void dispose() {
    pendingScreenPrefill.removeListener(_consumePrefill);
    super.dispose();
  }

  void _consumePrefill() {
    if (!mounted) return;
    final p = pendingScreenPrefill.take(prefillScreenId);
    if (p != null) setState(() => applyScreenPrefill(p));
  }
}
