part of '../database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// SCHEMA v203 — الكومبو وإتاحة الصنف ومحطته وحجز الطاولة ومركز التقارير
// (9 جداول، 132 عموداً)
// ═══════════════════════════════════════════════════════════════════════════
//
// غياب الصفوف = سلوك اليوم: صنف بلا `product_channels` متاح في كل مكان، وبلا
// `product_stations` يتبع محطة تصنيفه، وبلا `combo_groups` صنف عادي.
//
// القيود الفريدة **فهارس** (`@TableIndex(unique: true)`) لا `uniqueKeys`: مطابقة
// PostgreSQL تبني الجدول بلا قيود UNIQUE وتبني الفهارس، فالفهرس وحده يصل
// المحركين معاً. الأعداد والأنواع يقفلها
// `test/structural/schema_v203_columns_guard_test.dart`.

/// مجموعة اختيار في صنف كومبو (12 عموداً).
@DataClassName('ComboGroupData')
class ComboGroups extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// صنف الكومبو (الأب).
  IntColumn get productId => integer().references(Products, #id)();
  TextColumn get name => text()();
  IntColumn get minSelect => integer().withDefault(const Constant(1))();
  IntColumn get maxSelect => integer().withDefault(const Constant(1))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

/// مكوّن يمكن اختياره داخل مجموعة كومبو (13 عموداً).
@DataClassName('ComboItemData')
@TableIndex(name: 'idx_combo_items_group', columns: {#groupId})
class ComboItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get groupId => integer().references(ComboGroups, #id)();
  IntColumn get componentProductId => integer().references(Products, #id)();

  /// بوحدة المكوّن الأساسية.
  RealColumn get quantity => real().withDefault(const Constant(1))();
  RealColumn get extraPrice => real().withDefault(const Constant(0))();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

/// إتاحة الصنف لكل فرع وقناة (10 أعمدة).
///
/// `branch_id = 0` كل الفروع و`channel = ''` كل القنوات: قيمتان لا NULL، لأن
/// الفهرس الفريد لا يمنع تكرار NULL على أي من المحركين. الصفر ليس فرعاً، فلا
/// مفتاح أجنبي عليه.
@DataClassName('ProductChannelData')
@TableIndex(
  name: 'ux_product_channels_scope',
  columns: {#productId, #branchId, #channel},
  unique: true,
)
class ProductChannels extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get productId => integer().references(Products, #id)();
  IntColumn get branchId => integer().withDefault(const Constant(0))();
  TextColumn get channel => text().withDefault(const Constant(''))();
  BoolColumn get isAvailable => boolean().withDefault(const Constant(true))();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

/// محطة تحضير خاصة بالصنف (8 أعمدة).
@DataClassName('ProductStationData')
@TableIndex(
  name: 'ux_product_stations_pair',
  columns: {#productId, #stationId},
  unique: true,
)
class ProductStations extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get productId => integer().references(Products, #id)();
  IntColumn get stationId => integer().references(KitchenStations, #id)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

/// حجز طاولة بلا عربون وبلا أثر مالي (19 عموداً).
///
/// ليس `table_reservations` المتقاعد منذ 201 (`kRetiredSyncTables`): ذاك باقٍ
/// فعلياً بشكل آخر في القواعد المرقّاة.
@DataClassName('TableBookingData')
@TableIndex(
  name: 'idx_table_bookings_table_start',
  columns: {#tableId, #startsAt},
)
class TableBookings extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get tableId => integer().references(RestaurantTables, #id)();

  /// العميل المسجَّل إن وُجد — بلا مفتاح أجنبي.
  IntColumn get partyId => integer().nullable()();
  TextColumn get guestName => text()();

  /// بيانات شخصية: لا تخرج في أي مسار لهاتف الضيف.
  TextColumn get phone => text().nullable()();
  IntColumn get guestCount => integer().withDefault(const Constant(1))();
  DateTimeColumn get startsAt => dateTime()();
  IntColumn get durationMin => integer().withDefault(const Constant(90))();

  /// booked · seated · cancelled · no_show · expired — قائمة مفتوحة بلا CHECK.
  TextColumn get status => text().withDefault(const Constant('booked'))();

  /// الطلب الذي فُتح عند حضور الضيف — بلا مفتاح أجنبي.
  IntColumn get tableOrderId => integer().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get cancelReason => text().nullable()();
  IntColumn get createdBy => integer().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  // أعمدة المزامنة الخمسة
  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

// ───────────────────────────────────────────────────────────────────────────
// مركز التقارير (4 جداول، 70 عموداً) — D:\qa\reports_20261227\plan.md §1.
// لا تُسحب ولا تُزامَن عمداً، وبلا مفاتيح أجنبية.
// ───────────────────────────────────────────────────────────────────────────

/// عرض محفوظ أو تقرير مخصص (15 عموداً).
@DataClassName('ReportViewData')
@TableIndex(name: 'idx_report_views_user_key', columns: {#userId, #reportKey})
class ReportViews extends Table {
  IntColumn get id => integer().autoIncrement()();
  /// المالك — بلا مفتاح أجنبي.
  IntColumn get userId => integer()();
  /// view = عرض محفوظ لتقرير قائم · custom = تقرير من المصمم.
  TextColumn get kind => text().withDefault(const Constant('view'))();
  /// معرّف التقرير الثابت في المسجّل؛ وللمخصص: مصدر البيانات المعتمد.
  TextColumn get reportKey => text()();
  TextColumn get name => text()();
  /// الفلاتر والأعمدة والتجميع والفرز، مع رقم صيغة داخلها.
  TextColumn get configJson => text()();
  /// private · branch · all
  TextColumn get visibility => text().withDefault(const Constant('private'))();
  /// يُقرأ مع visibility = branch فقط.
  IntColumn get branchId => integer().nullable()();
  /// العرض الذي يُفتح به التقرير لمالكه.
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

/// المفضلة وآخر استخدام، صف لكل مستخدم وتقرير (11 عموداً).
@DataClassName('ReportUserStateData')
@TableIndex(
  name: 'ux_report_user_state_key',
  columns: {#userId, #reportKey},
  unique: true,
)
class ReportUserState extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get userId => integer()();
  /// معرّف التقرير، أو `view:<global_id>` لعرض محفوظ.
  TextColumn get reportKey => text()();
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get lastOpenedAt => dateTime().nullable()();

  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

/// جدولة تقرير (22 عموداً). التنفيذ على الجهاز الرئيسي وحده.
@DataClassName('ReportScheduleData')
@TableIndex(name: 'idx_report_schedules_due', columns: {#isActive, #nextRunAt})
class ReportSchedules extends Table {
  IntColumn get id => integer().autoIncrement()();
  /// يُشغَّل التقرير بصلاحيات هذا المستخدم وقت التشغيل.
  IntColumn get ownerUserId => integer()();
  TextColumn get name => text()();
  TextColumn get reportKey => text()();
  /// لقطة العرض وقت الجدولة؛ تعديل العرض لاحقاً لا يغيّرها.
  TextColumn get configJson => text()();
  /// today · yesterday · this_week · last_week · this_month · last_month · this_year
  TextColumn get relativePeriod => text()();
  /// daily · weekly · monthly
  TextColumn get frequency => text()();
  /// دقيقة اليوم بالتوقيت المحلي (0–1439).
  IntColumn get runAtMinute => integer()();
  /// أيام الأسبوع 1–7 مفصولة بفواصل؛ للأسبوعي.
  TextColumn get weekdays => text().nullable()();
  /// 1–31؛ للشهري، واليوم غير الموجود = آخر الشهر.
  IntColumn get monthDay => integer().nullable()();
  /// pdf · xlsx · csv
  TextColumn get fileFormat => text().withDefault(const Constant('pdf'))();
  /// [{"channel":"inapp|email|folder","userId":5,"address":"…"}]
  TextColumn get recipientsJson => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get maxAttempts => integer().withDefault(const Constant(3))();
  IntColumn get retryMinutes => integer().withDefault(const Constant(15))();
  DateTimeColumn get nextRunAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  TextColumn get globalId => text().nullable().unique()();
  DateTimeColumn get lastModifiedAt => dateTime().nullable()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get originClientId => text().nullable()();
  IntColumn get rowVersion => integer().withDefault(const Constant(0))();
}

/// تشغيل واحد: مجدول أو تصدير خلفي (22 عموداً). محلي على الجهاز المنفّذ.
@DataClassName('ReportRunData')
@TableIndex(
  name: 'ux_report_runs_schedule_due',
  columns: {#scheduleId, #dueAt},
  unique: true,
)
@TableIndex(name: 'idx_report_runs_status', columns: {#status, #nextRetryAt})
class ReportRuns extends Table {
  IntColumn get id => integer().autoIncrement()();
  /// معرّف التنفيذ المعروض والمطبوع على الملف.
  TextColumn get globalId => text().nullable().unique()();
  /// فارغ للتصدير اليدوي؛ والفارغ لا يصطدم في الفهرس الفريد.
  IntColumn get scheduleId => integer().nullable()();
  TextColumn get reportKey => text()();
  /// schedule · manual
  TextColumn get runSource => text().withDefault(const Constant('manual'))();
  /// موعد الاستحقاق؛ مع schedule_id يمنع التشغيل المزدوج.
  DateTimeColumn get dueAt => dateTime().nullable()();
  IntColumn get userId => integer()();
  /// queued · running · succeeded · partial · failed · cancelled · denied · missed
  TextColumn get status => text().withDefault(const Constant('queued'))();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextRetryAt => dateTime().nullable()();
  /// تشغيل running بعد هذا الوقت يُعدّ منقطعاً ويُستعاد.
  DateTimeColumn get leaseUntil => dateTime().nullable()();
  DateTimeColumn get startedAt => dateTime().nullable()();
  DateTimeColumn get finishedAt => dateTime().nullable()();
  IntColumn get rowCount => integer().nullable()();
  /// الفلاتر والفترة الفعلية بعد حلّ الفترة النسبية.
  TextColumn get paramsJson => text().nullable()();
  TextColumn get fileFormat => text().nullable()();
  TextColumn get filePath => text().nullable()();
  DateTimeColumn get fileExpiresAt => dateTime().nullable()();
  /// نتيجة كل مستلم: القناة، الحالة، الوقت، الخطأ.
  TextColumn get deliveriesJson => text().nullable()();
  TextColumn get errorCode => text().nullable()();
  TextColumn get errorMessage => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}
