part of '../database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// WORKFLOW ENGINE — محرك الموافقات (v202، ثمانية جداول و118 عموداً)
// ═══════════════════════════════════════════════════════════════════════════
//
// المصدر: `.agents/qa/schema_202_design.md` §3-ب-4..§3-ب-10 معدَّلاً بـ
// `.agents/qa/schema_202_design_v2.md` §3-ب (ولا تعديل بعده: v3..v9 «بلا
// تغيير»). «الخمسة» = أعمدة المزامنة `global_id` و`last_modified_at` و
// `deleted_at` و`origin_client_id` و`row_version`.
//
// الفهارس الفريدة الجزئية (`ux_wf_*`) خام وتأتي مع موجة المحرك، لا هنا.
// الجداول غير مزامَنة بعد (موجة المزامنة لاحقاً)، والكتابة على المضيف وحده.

/// المسار لكل نوع مستند ونطاق فرع (12 عموداً: 7 + الخمسة).
class WfDefinitions extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// «اسم المسار».
  TextColumn get name => text().withLength(max: 100)();

  /// `sales_order` | `quotation` | … نص بلا CHECK (يتسع لاحقاً).
  TextColumn get documentType => text().withLength(max: 40)();

  /// `0` = كل الفروع. بلا FK: الصفر ليس فرعاً.
  IntColumn get branchId => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(false))();
  IntColumn get createdBy => integer().nullable().references(Users, #id)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

/// الإصدار المنشور غير القابل للتعديل (15 عموداً: 10 + الخمسة).
class WfDefinitionVersions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get definitionId => integer().references(WfDefinitions, #id)();
  IntColumn get versionNo => integer()();

  /// `draft` | `published` | `retired` — بلا CHECK.
  TextColumn get status => text().withDefault(const Constant('draft'))();
  TextColumn get specJson => text()();

  /// SHA-256 لـ`spec_json`.
  TextColumn get specHash => text().withLength(min: 64, max: 64)();
  DateTimeColumn get publishedAt => dateTime().nullable()();
  IntColumn get publishedBy => integer().nullable().references(Users, #id)();
  IntColumn get createdBy => integer().nullable().references(Users, #id)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

/// «نسخة تشغيل المستند» (20 عموداً: 15 + الخمسة). v2: سقط `document_hash`
/// وأُضيف `round_no`؛ مثيل واحد للمستند طوال عمره تتعاقب فيه الجولات.
@TableIndex(name: 'idx_wfi_doc', columns: {#documentType, #documentGlobalId})
@TableIndex(name: 'idx_wfi_status', columns: {#status, #currentStageKey})
class WfInstances extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// يُحدَّث عند بدء كل جولة إلى الإصدار المنشور الساري.
  IntColumn get definitionVersionId =>
      integer().references(WfDefinitionVersions, #id)();
  TextColumn get documentType => text().withLength(max: 40)();

  /// المرجع بين الأجهزة.
  TextColumn get documentGlobalId => text()();

  /// لقطة للوحة والبحث.
  TextColumn get documentNumber => text().nullable()();

  /// لقطة «العميل» — بلا FK.
  IntColumn get partyId => integer().nullable()();

  /// فرع المستند؛ عليه تُفحص كل صلاحية — بلا FK.
  IntColumn get branchId => integer().nullable()();

  /// `in_review` | `rejected` | `approved` | `withdrawn` | `cancelled`.
  TextColumn get status => text().withDefault(const Constant('in_review'))();
  TextColumn get currentStageKey => text().nullable()();

  /// يزيد عند كل إعادة إرسال بعد رفض.
  IntColumn get roundNo => integer().withDefault(const Constant(1))();

  /// المنشئ/المرسِل.
  IntColumn get startedBy => integer().references(Users, #id)();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get completedAt => dateTime().nullable()();
  DateTimeColumn get lastEventAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

/// مهام الموافقة (15 عموداً: 10 + الخمسة، بلا `created_at`). v2: كل مهمة
/// لمستخدم مسمّى.
@TableIndex(name: 'idx_wft_instance', columns: {#instanceId})
@TableIndex(name: 'idx_wft_user', columns: {#assigneeUserId, #status})
@TableIndex(name: 'idx_wft_delegate', columns: {#delegatedToUserId, #status})
class WfTasks extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get instanceId => integer().references(WfInstances, #id)();
  TextColumn get stageKey => text()();
  IntColumn get roundNo => integer().withDefault(const Constant(1))();
  IntColumn get assigneeUserId => integer().references(Users, #id)();

  /// المفوَّض الفعلي إن سرى تفويض لحظة الإسناد.
  IntColumn get delegatedToUserId =>
      integer().nullable().references(Users, #id)();

  /// `open` | `info_requested` | `approved` | `rejected` | `cancelled` |
  /// `superseded` — بلا CHECK.
  TextColumn get status => text().withDefault(const Constant('open'))();
  DateTimeColumn get assignedAt => dateTime()();
  DateTimeColumn get decidedAt => dateTime().nullable()();
  IntColumn get decidedBy => integer().nullable().references(Users, #id)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

/// سجل القرارات، إلحاق فقط (20 عموداً: 15 + الخمسة). v2: أُضيف `round_no`.
class WfEvents extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get instanceId => integer().references(WfInstances, #id)();
  IntColumn get taskId => integer().nullable().references(WfTasks, #id)();

  /// `submit` | `approve` | `accept_execution` | `reject` | … نص.
  TextColumn get eventType => text().withLength(max: 30)();

  /// المستخدم الفعلي.
  IntColumn get actorUserId => integer().references(Users, #id)();

  /// المفوِّض.
  IntColumn get onBehalfOfUserId =>
      integer().nullable().references(Users, #id)();
  TextColumn get stageKey => text().nullable()();
  TextColumn get fromStatus => text().nullable()();
  TextColumn get toStatus => text().nullable()();
  TextColumn get reason => text().nullable()();
  TextColumn get documentHash => text().nullable()();
  TextColumn get payloadJson => text().nullable()();

  /// من `X-Idempotency-Key`: إعادة الإرسال لا تنتج قراراً ثانياً.
  TextColumn get idempotencyKey => text().withLength(max: 64)();
  IntColumn get roundNo => integer().withDefault(const Constant(1))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

/// التفويضات (17 عموداً: 12 + الخمسة).
class WfDelegations extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// المفوِّض.
  IntColumn get fromUserId => integer().references(Users, #id)();

  /// المفوَّض.
  IntColumn get toUserId => integer().references(Users, #id)();

  /// NULL = كل الأنواع.
  TextColumn get documentType => text().nullable()();

  /// `0` = كل الفروع — بلا FK.
  IntColumn get branchId => integer().withDefault(const Constant(0))();
  DateTimeColumn get startsAt => dateTime()();
  DateTimeColumn get endsAt => dateTime()();
  TextColumn get reason => text().nullable()();
  IntColumn get createdBy => integer().references(Users, #id)();
  DateTimeColumn get revokedAt => dateTime().nullable()();
  IntColumn get revokedBy => integer().nullable().references(Users, #id)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();

  @override
  List<String> get customConstraints => ['CHECK (ends_at > starts_at)'];
}

/// إشعارات المحرك (7 أعمدة) — **مضيف فقط بلا مزامنة** وبلا أعمدة مزامنة.
class WfNotifications extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// المستلم.
  IntColumn get userId => integer().references(Users, #id)();
  IntColumn get instanceId => integer().references(WfInstances, #id)();

  /// الحدث المسبِّب.
  IntColumn get eventId => integer().references(WfEvents, #id)();

  /// `task_assigned` | `rejected` | `approved` | … نص.
  TextColumn get kind => text().withLength(max: 30)();
  DateTimeColumn get readAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// «ربط المستخدم بالمسار والمرحلة» (12 عموداً: 7 + الخمسة).
@TableIndex(name: 'idx_wfsm_user', columns: {#userId})
class WfStageMembers extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get definitionId => integer().references(WfDefinitions, #id)();

  /// مفتاح ثابت بين الإصدارات.
  TextColumn get stageKey => text().withLength(max: 40)();
  IntColumn get userId => integer().references(Users, #id)();

  /// `0` = كل فروع المسار — بلا FK.
  IntColumn get branchId => integer().withDefault(const Constant(0))();
  IntColumn get createdBy => integer().nullable().references(Users, #id)();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}
