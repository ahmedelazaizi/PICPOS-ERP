// أكوادُ أخطاء الطاولات ورسائلُها. تُستورَد عبر `table_wire.dart`.
import 'dart:convert';

import '../../core/i18n/tr.dart';
import '../sync/host_epoch_wire.dart';
import '../table_session_service.dart' show TableTransitionException;

/// كودُ الخطأ على السلك. [status] صفرٌ للأكواد التي يولّدها العميلُ وحدَه.
enum TableErrorCode {
  /// الأمرُ **لم يُرسَل** (لا اتصال). لم يُحفظ شيء.
  hostUnreachable('host_unreachable', 0),

  /// أُرسل ولم يعد ردّ: قد يكون نُفِّذ. يُعاد بالمفتاح نفسِه، وللدفع يُستعلَم.
  outcomeUnknown('outcome_unknown', 0),

  /// الرئيسي لا يعلن `tables_host_v1`.
  hostTooOld('host_too_old', 0),

  /// الرئيسي لا يعلن `tables_host_v2`. لم يُرسَل الأمر.
  hostNeedsV2('host_needs_v2', 0),

  /// الرئيسي يعمل على القاعدة البديلة.
  hostDegraded('host_degraded', 503),

  /// استُعيدت نسخةٌ على الرئيسي، والمديرُ لم يراجع هذا الجهاز بعد.
  hostDataRestored(kHostDataRestoredCode, kHostDataRestoredStatus),
  unauthenticated('unauthenticated', 401),
  permissionDenied('permission_denied', 403),
  approvalRequired('approval_required', 403),
  deviceScope('device_scope', 403),
  validationFailed('validation_failed', 422),
  notFound('table_target_not_found', 404),

  /// حارسٌ من آلة الحالات رفض؛ رسالةُ الرئيسي هي التي تُعرَض.
  transitionRejected('table_transition_rejected', 409),

  /// بنودُ الطلب تغيّرت من جهازٍ آخر منذ حُمِّلت السلّة.
  orderChanged('table_order_changed', 409),
  paymentInProgress('table_payment_in_progress', 409),
  paymentNotReserved('table_payment_not_reserved', 409),

  /// 422 لا 409: لا يصل إلا من جهازٍ بإصدارٍ قديم، وعاملُ مزامنته يعدّ كلَّ 409
  /// «موجوداً على الرئيسي» فيعلّم البيعَ «تمت مزامنته» ويضيع. و422 يضعه في
  /// المرفوضات بسببه.
  paymentRequired('table_payment_required', 422),
  paymentAlreadySettled('table_payment_already_settled', 409),
  paymentExceedsDue('table_payment_exceeds_due', 409),

  /// `paymentGid` مستعمَلٌ لطلبٍ أو مبلغٍ آخر، أو مجموعُ الحجز لا يطابق الفاتورة.
  paymentMismatch('table_payment_mismatch', 409),
  totalBelowPaid('table_total_below_paid', 409),
  idempotencyKeyReused('idempotency_key_reused', 409),

  /// انتهت مهلةُ القفل.
  busy('table_busy', 409),
  internal('internal_error', 500);

  const TableErrorCode(this.wire, this.status);
  final String wire;
  final int status;

  static TableErrorCode? fromWire(String? wire) {
    for (final c in values) {
      if (c.wire == wire) return c;
    }
    return null;
  }

  String get message => switch (this) {
        hostUnreachable => tr(
            'لا اتصال بالجهاز الرئيسي. عمليات الطاولات متوقفة حتى عودة الاتصال، ولم يُحفظ شيء.'),
        outcomeUnknown => tr(
            'انقطع رد الجهاز الرئيسي ولم يتأكد تنفيذ العملية. تحقق من الطاولة قبل إعادتها، ولا تحصّل مرة ثانية.'),
        hostTooOld => tr('حدّث الجهاز الرئيسي: إصداره لا يدعم الطاولات على الشبكة.'),
        hostNeedsV2 => tr(
            'حدّث الجهاز الرئيسي: إصداره لا يدعم الحجز وتعديل بيانات الجلسة.'),
        hostDegraded => tr(
            'الجهاز الرئيسي يعمل على قاعدة بديلة، وعمليات الطاولات متوقفة حتى إصلاحه.'),
        hostDataRestored => tr(
            'استُعيدت نسخة احتياطية على الجهاز الرئيسي. عمليات الطاولات متوقفة على هذا الجهاز حتى يراجعه المدير من «إدارة المزامنة»، ولم يُحفظ شيء.'),
        unauthenticated => tr('انتهت الجلسة. سجّل الدخول من جديد.'),
        permissionDenied => tr('ليس لديك صلاحية تنفيذ هذه العملية'),
        approvalRequired => tr('هذه العملية تحتاج موافقة المدير.'),
        deviceScope => tr('هذا الجهاز غير مسموح له بعمليات الطاولات.'),
        validationFailed => tr('بيانات العملية غير صالحة.'),
        notFound => tr('لم يعد هذا العنصر موجوداً على الجهاز الرئيسي.'),
        transitionRejected => tr('رفض الجهاز الرئيسي العملية.'),
        orderChanged => tr('تغيّر الطلب من جهاز آخر. أعد فتحه ثم كرّر التعديل.'),
        paymentInProgress => tr('قيد الدفع من جهاز آخر'),
        paymentNotReserved =>
          tr('لا حجز دفعة معلّق لهذه الفاتورة، فلم تصدر.'),
        paymentRequired => tr(
            'فاتورة الطاولة تحتاج حجز دفعة على الجهاز الرئيسي. حدّث هذا الجهاز.'),
        paymentAlreadySettled => tr('هذه الدفعة مثبّتة على فاتورة ولا تُحرَّر.'),
        paymentExceedsDue => tr('الدفعة تتجاوز المتبقي على الطلب.'),
        paymentMismatch => tr('بيانات الدفعة لا تطابق الحجز على الجهاز الرئيسي.'),
        totalBelowPaid => tr('لا يمكن إنقاص الطلب دون المبلغ المدفوع.'),
        idempotencyKeyReused => tr('مفتاح العملية مستعمل لعملية أخرى.'),
        busy => tr('الطاولة مشغولة بعملية أخرى. أعد المحاولة.'),
        internal => tr('تعذّر تنفيذ العملية على الجهاز الرئيسي.'),
      };
}

/// الخطأُ الوحيدُ الذي ترميه واجهاتُ الطاولات، على الرئيسي وعلى العميل.
///
/// يحقّق [TableTransitionException] فتعرضه مواضعُ الالتقاط القائمةُ في الشاشات
/// بلا تعديل. ⚠️ عند `outcomeUnknown` لا يُفترَض أنّ شيئاً لم يحدث.
class TableApiException implements TableTransitionException {
  TableApiException(this.code, {this.serverMessage, this.permission});

  final TableErrorCode code;

  /// رسالةُ الرئيسي. تُعرَض فقط حيث لا يكفي الكود (رفضُ حارسٍ أو تحقّق).
  final String? serverMessage;
  final String? permission;

  bool get _prefersServerMessage =>
      code == TableErrorCode.transitionRejected ||
      code == TableErrorCode.validationFailed ||
      // أيُّ صلاحيةٍ نقصت داخل أمرٍ أُذن بمساره.
      code == TableErrorCode.permissionDenied ||
      // فيها من حجز الدفعةَ ومتى.
      code == TableErrorCode.paymentInProgress;

  @override
  String get message =>
      _prefersServerMessage && (serverMessage?.isNotEmpty ?? false)
          ? serverMessage!
          : code.message;

  /// جسمُ الرد. `error` و`code` معاً لأنّ `ServerRejectedException` يقرأ كليهما.
  Map<String, dynamic> toBody() => {
        'error': code.wire,
        'code': code.wire,
        'message': message,
        'permission': ?permission,
      };

  /// يفهم أيضاً أجسامَ الوسيط القائمة (`permission_denied:x`،
  /// `lacks permission: x`)، و٤٠٤ بلا كودٍ تعني رئيسياً بلا هذه المسارات.
  factory TableApiException.fromResponse(int status, String body) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      decoded = null;
    }
    final map = decoded is Map ? decoded : const <String, dynamic>{};
    final error = map['error'] is String ? map['error'] as String : null;
    final rawCode = map['code'] is String ? map['code'] as String : error;
    final permission = map['permission'] is String
        ? map['permission'] as String
        : RegExp(r'(?:permission_denied:|lacks permission: )([a-z_0-9]+)')
            .firstMatch(error ?? '')
            ?.group(1);
    final code = TableErrorCode.fromWire(rawCode) ??
        switch (status) {
          401 => TableErrorCode.unauthenticated,
          403 => TableErrorCode.permissionDenied,
          404 => TableErrorCode.hostTooOld,
          409 => TableErrorCode.transitionRejected,
          422 || 400 => TableErrorCode.validationFailed,
          503 => TableErrorCode.hostDegraded,
          _ => TableErrorCode.internal,
        };
    return TableApiException(code,
        serverMessage: map['message'] is String
            ? map['message'] as String
            : null,
        permission: permission);
  }

  @override
  String toString() => message;
}
