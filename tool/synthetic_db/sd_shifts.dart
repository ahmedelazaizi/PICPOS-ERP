// الورديات: فتح/إغلاق عبر الخدمة نفسها بعدٍّ فعلي مختلف عن المتوقع (فروق متنوعة).
import 'dart:async';

import 'package:picpos_erp/data/database/database.dart';

import 'sd_core.dart';
import 'sd_state.dart';
import 'sd_world.dart';

/// مجموع ms الانتظار المتعمَّد بعد إغلاق الوردية (يُبلَّغ في سجل التقدم).
int shiftWaitMs = 0;

// فجوة الثانية مطلوبة فقط بين إغلاق وردية وفتح وردية تالية على نفس الدرج (نافذة الوردية شاملة الطرفين بدقة ثانية،
// ونطاق الدرج computeShiftDrawerScope يُحدَّد بالخزن/الفرع) — ورديات الفروع الأخرى لا تتأثر فلا انتظار لها.
final _gapUntilMs = <int?, int>{};

Future<int?> openShiftFor(SynthWorld w, SynthState s, int userId, int branchId) async {
  try {
    {
      final left = (_gapUntilMs[branchId] ?? 0) - DateTime.now().millisecondsSinceEpoch;
      if (left > 0) {
        shiftWaitMs += left;
        await Future<void>.delayed(Duration(milliseconds: left));
      }
    }
    final id = await w.db.openShift(userId, 0, branchId: branchId);
    s.bump('shifts_opened');
    return id;
  } catch (e) {
    s.fail('open_shift', e);
    return null;
  }
}

/// فرق العدّ: أغلب الورديات مطابقة، وبعضها عجز/زيادة صغيرة وقليل منها كبير.
double pickVariance(Rng rng) {
  final k = rng.weighted(['zero', 'small_short', 'small_over', 'big_short', 'big_over'], [0.66, 0.16, 0.10, 0.05, 0.03]);
  switch (k) {
    case 'small_short':
      return -r2(0.25 + rng.nextDouble() * 4.75);
    case 'small_over':
      return r2(0.25 + rng.nextDouble() * 3.75);
    case 'big_short':
      return -r2(10 + rng.nextDouble() * 60);
    case 'big_over':
      return r2(10 + rng.nextDouble() * 40);
  }
  return 0;
}

/// يغلق الوردية. يرجع الفرق المُسجَّل (أو null عند الفشل).
Future<double?> closeShiftFor(SynthWorld w, SynthState s, Rng rng, int shiftId) async {
  try {
    final shift = await (w.db.select(w.db.shifts)..where((x) => x.id.equals(shiftId))).getSingle();
    final scope = await w.db.computeShiftDrawerScope(shift, DateTime.now());
    final v = pickVariance(rng);
    var actual = r2(scope.expectedCash + v);
    if (actual < 0) actual = 0;
    await w.db.closeShiftWithAudit(shiftId, actual, notes: v == 0 ? null : 'فرق عدّ (اصطناعي)');
    s.bump('shifts_closed');
    if (v.abs() > 0.01) s.bump('shifts_with_variance');
    // لا تبدأ وردية/عملية بنفس الثانية التي أُغلقت فيها (نوافذ الورديات شاملة الطرفين بدقة ثانية).
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _gapUntilMs[shift.branchId] = nowMs + (1010 - nowMs % 1000);
    return v;
  } catch (e) {
    s.fail('close_shift', e);
    return null;
  }
}
