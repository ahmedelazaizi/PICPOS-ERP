// العقدُ الموحَّد لـ«الطاولات عبر الجهاز الرئيسي» (دفعة د-0).
//
// الحقيقةُ على الرئيسي. الفرعيُّ والهاتفُ يرسلان أوامرَ ولا يكتبان؛ وعند
// الانقطاع تتوقّف عملياتُ الطاولات ولا يُكتب ولا يُصفّ شيء. يستورد المستهلكون
// هذا الملفَّ وحدَه؛ فهو يصدّر الأخطاءَ والأوامرَ والنتائجَ والواجهات.
//
// قواعدُ السلك
// - الهويّةُ `global_id` (لاحقةُ `Gid`) لا المعرّفُ المحلّيّ.
// - هويّةُ الفاعل لا تسافر في الجسم: يشتقّها الرئيسي من الجلسة ([TableActor]).
// - كلُّ أمرٍ كاتبٍ يحمل [kTableIdempotencyHeader]. الرئيسي يخزّن النتيجةَ في
//   `processed_messages` **داخل معاملة الأمر** بـ`actionType =
//   TableCommand.actionType` ومعها `TableCommand.fingerprint`: المفتاحُ نفسُه
//   بالبصمة نفسِها يعيد النتيجةَ المخزَّنة، وببصمةٍ أخرى
//   `idempotency_key_reused`.
// - ترتيبُ القفل على PostgreSQL: الطاولاتُ (`ORDER BY id FOR UPDATE`) ثم
//   الطلبات، وبـ`lock_timeout` دون مهلة العميل (٨ ث) فيعود `table_busy`.
//
// ── حسمُ افتراضات د-0 ────────────────────────────────────────────────────
//
// ١) مزوّدُ خدمة الطاولات: `tableSessionServiceProvider` في
//    `data/providers/providers.dart` (يبني `GuardedTableSessionService`)، ومنه
//    يأخذ `tableCheckoutCoordinatorProvider`. تبديلُه بصنفٍ فرعيٍّ يبلغ
//    المنسّقَ. لكنّه **لا يغطّي كلَّ الكتابة**: `tableKitchenDispatchProvider`
//    (‏`syncOrderToCart`) و`restaurantRepositoryProvider` و
//    `kitchenRepositoryProvider` (في `repository_providers.dart`) تكتب مباشرةً،
//    ومنها `pos_controller.dart` (‏`createTableOrder` عند فتح الشاشة) و
//    `table_order_panel.dart` (‏`updateTableStatus`).
//
// ٢) `global_id` للجداول الستّة: **لا مشغّلَ يختمه**، لا على SQLite ولا على
//    PostgreSQL (المشغّلان يختمان `last_modified_at`/`row_version` فقط)، ولا
//    يمرّره أيُّ مسارِ إدراجٍ اليوم؛ فالصفوفُ تولد بـ`NULL`. **على الرئيسي** أن
//    يولّده عند كلِّ إدراج (‏`tables_dao`، `kitchen_dao`، `_insertOrder`،
//    `_reserve` بـ`paymentGid`) وأن يملأ القائمَ الفارغَ (NULL فقط) قبل أن يعيد
//    صفّاً على السلك.
//
// ٣) `saleType='table'` في حمولة الفرعي: **يصل** من التحصيل الكامل
//    (‏`table_pos_operations` ← `TableCheckoutCoordinator.settleFull`).
//    **ولا يصل** من مسارَي التقسيم (`split_table_dialog.dart` و
//    `split_bill_persons_dialog.dart` لا يمرّران `saleType`)، فعلى د-7 تمريرُه
//    وإلّا أفلتت فاتورةُ التقسيم من الرابط ومن رفض `table_payment_required`.
library;

import '../../core/permissions/permission_codes.dart';
import '../../core/utils/uuid_v7.dart';

export 'table_apis.dart';
export 'table_wire_commands.dart';
export 'table_wire_errors.dart';
export 'table_wire_results.dart';

/// قدرةُ الرئيسي المعلَنةُ في `/api/health` (`hostFeatures`). فرعيٌّ أو هاتفٌ لا
/// يراها يقفل الطاولاتِ (`host_too_old`) ولا يعود إلى الكتابة المحلّية.
const String kTablesHostFeature = 'tables_host_v1';

/// رأسُ الطلب (الضيوف والعميل) وحجزُ الطاولة: أوامرُ [TableOp.needsV2]. رئيسيٌّ لا
/// يعلنها تختفي أزرارُها على الفرعي ولا يُكتب شيءٌ محلّياً.
const String kTablesHostFeatureV2 = 'tables_host_v2';

/// ترويسةُ مفتاح التكرار — نفسُ ترويسة `POST /api/sales` القائمة.
const String kTableIdempotencyHeader = 'X-Idempotency-Key';

/// حقلُ حمولة `POST /api/sales`: قائمةُ `paymentGid` التي تُثبَّت **داخل معاملة
/// الفاتورة**. قائمةٌ لأنّ التقسيمَ بالتساوي أو بمبلغٍ فاتورةٌ واحدةٌ لعدّة حصص.
const String kSaleTablePaymentGidsField = 'tablePaymentGids';

/// قيمةُ `saleType` لفاتورة الطاولة.
const String kTableSaleType = 'table';

/// جداولُ الطاولات: لا يكتبها الفرعيُّ إلا بالسحب، ويبثّها الرئيسي بعد كلِّ أمر.
/// وصفوفُ `table_bookings` لا تخرج على مسارات الهاتف: فيها اسمُ الضيف وهاتفُه.
const List<String> kTableNetTables = <String>[
  'restaurant_tables',
  'table_orders',
  'table_order_items',
  'table_order_payments',
  'work_orders',
  'work_order_items',
  'table_bookings',
];

/// مفتاحُ تكرارٍ لأمرٍ جديد. إعادةُ المحاولة تستعمل المفتاحَ نفسَه.
String newTableCommandKey() => UuidV7.generate();

/// `table_order_payments.global_id` — يولّده الجهازُ **قبل أيّ اتصال** ليستعلم
/// به إن انقطع الرد.
String newPaymentGid() => UuidV7.generate();

/// جذرُ المسار على السلك.
enum TableRouteRoot {
  tables('/api/tables'),
  kitchen('/api/kitchen');

  const TableRouteRoot(this.lan);
  final String lan;
}

/// كلُّ عمليةٍ على السلك: الفعلُ ونمطُ `shelf_router` والصلاحية. المساراتُ
/// والعملاءُ يُبنَون من هنا، فلا يُنسَخ مسارٌ ولا رمزُ صلاحية.
///
/// `reservePayment` تشترط `tables_split_bill` فوق صلاحيتها متى حمل الأمرُ أكثرَ
/// من حصّةٍ أو حصّةً مسمّاة.
enum TableOp {
  live('GET', TableRouteRoot.tables, '/live', PermissionCodes.tablesView,
      phone: true),
  open('POST', TableRouteRoot.tables, '/<tableGid>/open',
      PermissionCodes.tablesPosAccess, phone: true),
  openOnPaid('POST', TableRouteRoot.tables, '/<tableGid>/open-on-paid',
      PermissionCodes.tablesPosAccess, phone: true),
  setStatus('POST', TableRouteRoot.tables, '/<tableGid>/status',
      PermissionCodes.tablesManage),
  cart('POST', TableRouteRoot.tables, '/orders/<orderGid>/cart',
      PermissionCodes.tablesAddItems, phone: true),
  discardEmptyOrder('POST', TableRouteRoot.tables,
      '/orders/<orderGid>/discard', PermissionCodes.tablesPosAccess,
      phone: true),
  discount('POST', TableRouteRoot.tables, '/orders/<orderGid>/discount',
      PermissionCodes.tablesDiscount),
  tax('POST', TableRouteRoot.tables, '/orders/<orderGid>/tax',
      PermissionCodes.tablesPosAccess),
  itemNotes('POST', TableRouteRoot.tables,
      '/orders/<orderGid>/items/<itemGid>/notes',
      PermissionCodes.tablesPosAccess, phone: true),
  billRequest('POST', TableRouteRoot.tables, '/orders/<orderGid>/bill-request',
      PermissionCodes.tablesPrintBill, phone: true),
  transfer('POST', TableRouteRoot.tables, '/orders/<orderGid>/transfer',
      PermissionCodes.tablesTransfer),
  merge('POST', TableRouteRoot.tables, '/orders/<orderGid>/merge',
      PermissionCodes.tablesMerge),
  cancel('POST', TableRouteRoot.tables, '/orders/<orderGid>/cancel',
      PermissionCodes.tablesCancel),
  close('POST', TableRouteRoot.tables, '/orders/<orderGid>/close',
      PermissionCodes.tablesPosAccess),
  reservePayment('POST', TableRouteRoot.tables, '/orders/<orderGid>/payments',
      PermissionCodes.tablesCheckout),
  paymentStatus('GET', TableRouteRoot.tables, '/payments/<paymentGid>',
      PermissionCodes.tablesCheckout),
  releasePayment('POST', TableRouteRoot.tables,
      '/payments/<paymentGid>/release', PermissionCodes.tablesCheckout),
  confirmPayment('POST', TableRouteRoot.tables,
      '/payments/<paymentGid>/confirm', PermissionCodes.tablesCheckout),

  /// حسمُ حجزٍ عالقٍ حجزه غيرُ المستدعي: بصلاحية من يُلغي طلباً، لا من يحصّل.
  resolvePayment('POST', TableRouteRoot.tables,
      '/payments/<paymentGid>/resolve', PermissionCodes.tablesCancel),
  workOrderStatus('POST', TableRouteRoot.kitchen,
      '/work-orders/<workOrderGid>/status', PermissionCodes.kitchenManage),
  reprint('POST', TableRouteRoot.kitchen,
      '/work-orders/<workOrderGid>/reprint', PermissionCodes.kitchenManage,
      phone: true),
  guests('POST', TableRouteRoot.tables, '/orders/<orderGid>/guests',
      PermissionCodes.tablesPosAccess, needsV2: true),
  customer('POST', TableRouteRoot.tables, '/orders/<orderGid>/customer',
      PermissionCodes.posCustomerSelect, needsV2: true),
  book('POST', TableRouteRoot.tables, '/<tableGid>/bookings',
      PermissionCodes.tablesPosAccess, needsV2: true),
  cancelBooking('POST', TableRouteRoot.tables, '/bookings/<bookingGid>/cancel',
      PermissionCodes.tablesPosAccess, needsV2: true),
  seatBooking('POST', TableRouteRoot.tables, '/bookings/<bookingGid>/seat',
      PermissionCodes.tablesPosAccess, needsV2: true),
  noShowBooking('POST', TableRouteRoot.tables,
      '/bookings/<bookingGid>/no-show', PermissionCodes.tablesPosAccess,
      needsV2: true);

  const TableOp(this.method, this.root, this.pattern, this.permission,
      {this.phone = false, this.needsV2 = false});

  final String method;
  final TableRouteRoot root;
  final String pattern;
  final String permission;

  /// هل للعملية نظيرٌ للهاتف؟ الهاتفُ في هذا التسليم نادلٌ لا يحصّل (ق-3).
  final bool phone;

  /// يلزمها رئيسيٌّ يعلن [kTablesHostFeatureV2].
  final bool needsV2;

  static const String _phoneRoot = '/api/m1/tables';

  /// نمطُ المسار الكامل كما يُسجَّل في الموجِّه.
  String routePattern({bool forPhone = false}) {
    assert(!forPhone || phone, '$name has no phone route');
    return '${forPhone ? _phoneRoot : root.lan}$pattern';
  }

  /// مسارُ الطلب بعد تعويض `<...>`. يرمي إن نقص معامل.
  String path(Map<String, String> params, {bool forPhone = false}) =>
      routePattern(forPhone: forPhone).replaceAllMapped(RegExp(r'<(\w+)>'), (m) {
        final value = params[m[1]];
        if (value == null || value.isEmpty) {
          throw ArgumentError('missing path parameter ${m[1]} for $name');
        }
        return Uri.encodeComponent(value);
      });
}
