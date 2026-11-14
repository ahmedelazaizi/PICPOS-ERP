// مهمةُ انتهاء صلاحية نقاط الولاء (المذكّرة 1-هـ): تعمل عند الإقلاع ثم كلَّ
// ست ساعات على الخادم/المستقلّ فقط — **لا على جهاز عميلٍ ولا مرآة** (الخادمُ
// مصدرُ الحقيقة، وإلا انتهت النقاطُ مرّتين). المنطقُ idempotent في
// `AppDatabase.runLoyaltyExpiry` (حركةٌ واحدةٌ لكلّ دفعة)، فتكرارُ التشغيل آمن.
import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;

import '../data/database/database.dart';
import '../data/database/loyalty_points_ledger.dart';
import '../data/database/sync_interceptor.dart';

class LoyaltyExpiryJob {
  LoyaltyExpiryJob._();

  static Timer? _timer;
  static bool _busy = false;

  /// يبدأ المهمة (مرّةً فوراً ثم دورياً). لا شيء في وضع العميل.
  static void start(AppDatabase db, {Duration interval = const Duration(hours: 6)}) {
    if (SyncInterceptor.isClientMode) return;
    stop();
    unawaited(tick(db));
    _timer = Timer.periodic(interval, (_) => unawaited(tick(db)));
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// تشغيلةٌ واحدة (للمجدوِل وللاختبار). لا تتداخل تشغيلتان.
  static Future<LoyaltyExpiryResult> tick(AppDatabase db, {DateTime? now}) async {
    if (_busy) return LoyaltyExpiryResult.none;
    _busy = true;
    try {
      final r = await db.runLoyaltyExpirySafe(now: now);
      if (r.lots > 0) {
        debugPrint('[LOYALTY] expired ${r.points} pts in ${r.lots} lot(s) '
            '(value ${r.value})');
      }
      return r;
    } finally {
      _busy = false;
    }
  }
}
