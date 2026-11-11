// نصوصُ اعتماد فرقِ الوردية وسجلُّه — بعيداً عن `pos_closing_controller.dart`
// (عند سقفِ حجمِ الملفات). قرارُ المالك: الفرقُ لا يُرفض أبداً؛ فوق «الحد
// الحرج» يعتمده مديرٌ آخر ويُسجَّل اسمُه.
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../data/providers/providers.dart';

/// سطرُ ملاحظة الوردية — يُكتب بجانب «سبب الفرق». `null` بلا معتمِد.
String? shiftVarianceApprovalNote(String? approver) =>
    approver == null || approver.trim().isEmpty
        ? null
        : tr('اعتمد الفرق: {p0}', {'p0': approver.trim()});

String _closerName(User? closer) => closer?.displayName ?? tr('الكاشير');

/// ما يُلحَق بوصف قيد التسوية: من أغلق (دائماً) ومن اعتمد (إن وُجد).
String shiftSettlementAttribution(User? closer, String? approver) => [
      tr('أغلقها: {p0}', {'p0': _closerName(closer)}),
      ?shiftVarianceApprovalNote(approver),
    ].join(' — ');

/// صفُّ تدقيقٍ مستقلّ لاعتماد الفرق (`shift_variance_approved`).
Future<void> logShiftVarianceApproval(
  AppDatabase db,
  User? closer,
  int shiftId,
  String approver,
  double variance,
) =>
    db.logActivity(
      userId: closer?.id,
      userName: _closerName(closer),
      action: 'shift_variance_approved',
      entityType: 'shift',
      entityId: shiftId,
      description: tr(
        'اعتماد فرق وردية #{p0}: أغلقها {p1} واعتمد الفرق {p2}',
        {'p0': shiftId, 'p1': _closerName(closer), 'p2': approver},
      ),
      amount: variance.abs(),
    );
