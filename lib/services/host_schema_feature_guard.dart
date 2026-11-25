import 'package:flutter/foundation.dart';

/// مخطط 201 §10 «مضيف 200 ← عميل 201»: حارس ميزات على العميل.
///
/// عميل 201 يتكلم مع مضيف قد يبقى على 200 (ترتيب الترقية: المضيف أولاً، لكنه
/// ليس مفروضاً). ميزات 201 التي تحتاج جدولاً أو عموداً غير موجود على المضيف
/// **تُعطَّل** بدل أن تفشل عند الكتابة: إذن التسليم، والمنح الفردية لكل فرع،
/// وحقول الطلب والعرض الجديدة. الرسالة الموحَّدة: «تتطلب ترقية الخادم إلى 201».
///
/// المنطق نقي: ما يُقارن هو مخطط **المضيف** كما أعلنه `/api/health` أو
/// `/api/system` (`schemaVersion`). ويُغذّى الحامل [instance] من فحص الصحة
/// الدوري في `ServerProxy.refreshServerClock`.
enum HostSchemaFeature {
  /// إذن التسليم (`delivery_notes` و`delivery_note_items`).
  deliveryNotes,

  /// المنح والمنع الفردي لكل مستخدم ولكل فرع (`user_branch_permissions`).
  individualBranchGrants,

  /// حقول الطلب الجديدة (17 + 4 أعمدة).
  salesOrderFields,

  /// حقول العرض الجديدة (11 + 3 أعمدة).
  quotationFields,
}

class HostSchemaFeatureGuard {
  HostSchemaFeatureGuard._();
  static final HostSchemaFeatureGuard instance = HostSchemaFeatureGuard._();

  /// أدنى مخطط مضيف تعمل عليه ميزات 201.
  static const int requiredHostSchema = 201;

  /// الرسالة الموحَّدة التي تظهر بدل الميزة المعطَّلة.
  static const String upgradeMessage = 'تتطلب ترقية الخادم إلى 201';

  int? _observedHostSchema;

  /// آخر مخطط مضيف رُصد، أو `null` إن لم يُرصد بعد.
  int? get observedHostSchema => _observedHostSchema;

  /// يقرأ `schemaVersion` من جسم `/api/health` أو `/api/system`. يتجاهل غير
  /// الصالح (لا يمسح قيمة سابقة سليمة).
  void observeHostJson(Map<String, dynamic> json) {
    final v = json['schemaVersion'];
    final schema = v is num ? v.toInt() : int.tryParse('$v');
    if (schema != null && schema > 0) _observedHostSchema = schema;
  }

  /// هل [feature] متاحة؟
  ///
  /// - جهاز يحمل المضيف نفسه (خادم أو مستقل): مخططه المحلي هو المضيف.
  /// - عميل: المخطط المرصود؛ **مجهول ⇒ معطَّلة** (الفشل المغلق: لا يُفترض
  ///   مضيف حديث قبل أن يُعلن عن نفسه).
  bool isEnabled(
    HostSchemaFeature feature, {
    required bool isClientMode,
    required int localSchema,
  }) {
    final host = isClientMode ? _observedHostSchema : localSchema;
    return host != null && host >= requiredHostSchema;
  }

  /// الرسالة الواجب عرضها للميزة المعطَّلة، أو `null` إن كانت متاحة.
  String? disabledReason(
    HostSchemaFeature feature, {
    required bool isClientMode,
    required int localSchema,
  }) =>
      isEnabled(feature,
              isClientMode: isClientMode, localSchema: localSchema)
          ? null
          : upgradeMessage;

  @visibleForTesting
  void resetForTest() => _observedHostSchema = null;
}
