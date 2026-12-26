// سجلُّ موافقات المسؤول — جسرٌ بين الواجهة وطبقة الخدمة.
//
// الواجهةُ تحصل على موافقةِ مسؤولٍ (`ManagerApprovalDialog`) ثم تُتمّ العمليةَ
// بعد دقائقَ في «حفظ الفاتورة». و`ManagerApprovalCache` وحيدُ الاستعمال وعمرُه
// ٦٠ ثانيةً — تستهلكه بوّابةُ الواجهة — فلا يبقى منه شيءٌ يراه الخدمةُ عند
// الحفظ. وبعد أن صار الإنفاذُ في طبقة الخدمة (DEFECT-001/002/006/007) لا بدّ
// أن تعرف الخدمةُ أنّ الإجراءَ **مُصادَقٌ عليه** وإلا رفضت كاشيراً بلا صلاحية
// حصل على موافقةٍ فعلاً.
//
// ما يُسجَّل هنا لا يأتي إلا من نجاح `ManagerApprovalFlow.approve` (كلمةُ مرور
// المسؤول تحقّق منها هذا الجهازُ أو النظامُ الرئيسيّ، وهو غيرُ الطالب وفي
// صلاحياته الكود). الإدخالُ مربوطٌ بالطالب فلا يُصرَف لمستخدمٍ آخر، وله عمرٌ
// محدود، ويُمسَح عند الخروج.
import 'package:flutter/foundation.dart';

class ManagerApprovalLedger {
  ManagerApprovalLedger._();
  static final ManagerApprovalLedger instance = ManagerApprovalLedger._();

  /// نافذةُ صلاحية الموافقة عند الحفظ — أطولُ من ذاكرة الواجهة (٦٠ث) لأن بين
  /// الموافقةِ على خصمٍ وإتمام الدفع زمناً، وأقصرُ من وردية.
  static const Duration ttl = Duration(minutes: 30);

  final Map<String, ({DateTime at, int approverId})> _entries = {};

  /// يُستخرَج في الاختبارات لتحريك الزمن.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  static String _key(String permission, int requesterId) =>
      '$permission@$requesterId';

  /// يسجّل موافقةً ناجحةً على [permission] طلبها [requesterId].
  /// [approverId] قد يكون `0` حين يردّ النظامُ الرئيسيّ دون معرّف المسؤول.
  void record(String permission, {required int requesterId, int? approverId}) {
    if (permission.isEmpty || requesterId <= 0) return;
    _entries[_key(permission, requesterId)] =
        (at: clock(), approverId: approverId ?? 0);
  }

  /// معرّفُ المسؤول الذي وافق (أو `0` إن جُهل) إذا وُجدت موافقةٌ حيّةٌ، وإلا `null`.
  int? approverFor(String permission, {required int requesterId}) {
    final e = _entries[_key(permission, requesterId)];
    if (e == null) return null;
    if (clock().difference(e.at) > ttl) {
      _entries.remove(_key(permission, requesterId));
      return null;
    }
    return e.approverId;
  }

  /// موافقةٌ على عمليةٍ واحدة تُسحَب بعد تنفيذها.
  void revoke(String permission, {required int requesterId}) =>
      _entries.remove(_key(permission, requesterId));

  void clear() => _entries.clear();
}
