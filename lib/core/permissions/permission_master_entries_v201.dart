// v201 (schema_201_spec_v2 §8): صفوف masterList للأكواد الجديدة، مستخرجةً من
// permission_codes.dart (سقف حجم الملف) ومسجّلةً بسطر ... واحد هناك، على نمط
// mirror_permission_codes.dart. الثوابت في PermissionCodes.
import 'package:picpos_erp/core/i18n/tr.dart';

import 'permission_codes.dart';

/// Rows appended to `PermissionCodes.masterList`.
List<Map<String, String>> get v201PermissionEntries => [
  // ── v201 (schema_201_spec_v2 §8): إذن التسليم ──
  {
    'code': PermissionCodes.deliveryNotesView,
    'name': tr('عرض أذون التسليم'),
    'category': 'distribution',
  },
  {
    'code': PermissionCodes.deliveryNotesIssue,
    'name': tr('إصدار إذن تسليم من فاتورة'),
    'category': 'distribution',
  },
  {
    'code': PermissionCodes.deliveryNotesConfirm,
    'name': tr('تأكيد تسليم إذن'),
    'category': 'distribution',
  },
  {
    'code': PermissionCodes.deliveryNotesCancel,
    'name': tr('إلغاء إذن تسليم غير مسلَّم'),
    'category': 'distribution',
  },

  // ── v201: طلبات البيع (الأربعة الأولى قائمة صفوفاً منذ v77 بلا ثوابت) ──
  {
    'code': PermissionCodes.salesOrdersCreate,
    'name': tr('إنشاء طلب بيع'),
    'category': 'sales',
  },
  {
    'code': PermissionCodes.salesOrdersEdit,
    'name': tr('تعديل طلب بيع'),
    'category': 'sales',
  },
  {
    'code': PermissionCodes.salesOrdersDelete,
    'name': tr('حذف طلب بيع'),
    'category': 'sales',
  },
  {
    'code': PermissionCodes.salesOrdersConvert,
    'name': tr('تحويل طلب بيع لفاتورة'),
    'category': 'sales',
  },
  {
    'code': PermissionCodes.salesOrdersApprove,
    'name': tr('اعتماد طلب بيع'),
    'category': 'sales',
  },
  {
    'code': PermissionCodes.salesOrdersCancel,
    'name': tr('إلغاء طلب بيع'),
    'category': 'sales',
  },
  {
    'code': PermissionCodes.salesOrdersEditApproved,
    'name': tr('تعديل طلب بيع معتمد'),
    'category': 'sales',
  },
  {
    'code': PermissionCodes.salesOrdersAttach,
    'name': tr('مرفقات طلب البيع'),
    'category': 'sales',
  },

  // ── v201: عروض الأسعار والفواتير والعميل والصلاحيات ──
  {
    'code': PermissionCodes.quotesManage,
    'name': tr('إدارة عروض الأسعار'),
    'category': 'sales',
  },
  {
    'code': PermissionCodes.quotesEditPrices,
    'name': tr('تعديل أسعار عرض معتمد'),
    'category': 'sales',
  },
  {
    'code': PermissionCodes.salesInvoiceCorrectPayment,
    'name': tr('تصحيح طريقة دفع فاتورة بعد الترحيل'),
    'category': 'sales',
  },
  {
    'code': PermissionCodes.customerRefund,
    'name': tr('سند صرف للعميل (استرداد العربون)'),
    'category': 'customers',
  },
  {
    'code': PermissionCodes.userPermissionsManage,
    'name': tr('إدارة الصلاحيات الفردية لكل فرع'),
    'category': 'users',
  },
];

/// أكواد 201 التي لا نقطةَ إنفاذٍ لها في `lib/presentation` ولا `lib/core` بعد
/// (مسجّلةٌ في `PermissionEnforcementRegistry.knownUnenforced` بسببٍ موثَّق):
/// المرحلة P1 من schema_201_spec_v2 تُسلّم الجداول والأكواد فقط، والإنفاذ في
/// P3 (إنفاذ الصلاحيات بالفرع وربط الإذن بالفاتورة وسياسة المنع ومسار تصحيح
/// الدفع) وP5 (واجهات الصلاحيات الفردية والاسترداد). يُشطب كلُّ كودٍ من هنا
/// فور وصول سطحه (الحارسُ المعاكس يُمسك البقاء).
const Set<String> kV201UnenforcedPermissionCodes = {
  // delivery_notes_view/_issue/_confirm/_cancel: مُنفَّذة (P3-ج1: مسارات المضيف
  // `ApiDeliveryNotesHandler` بفرع المستند، وشاشة «أذون التسليم» في
  // lib/presentation/delivery_notes_picpos بـPermissionGuard).
  'sales_orders_create',
  'sales_orders_edit',
  'sales_orders_delete',
  // sales_orders_approve: مُنفَّذ (kSalesOrderApprovePermission في api_sales_order_status).
  // sales_orders_convert/_cancel وquotes_manage: مُنفَّذة (P3-ج2: مسارات المضيف
  // ApiSalesConversionHandler بفرع المستند).
  'sales_orders_edit_approved',
  'sales_orders_attach',
  'quotes_edit_prices',
  'sales_invoice_correct_payment',
  // customer_refund: مُنفَّذ (موجة الاسترداد د: `customer_refund_service.dart` في
  // `createPaymentVoucher` + بوّابة المضيف بفرع المستند + حوار سند الصرف).
  // user_permissions_manage: مُنفَّذ (P3-ب2: شاشة «الفروع والصلاحيات» وبند قائمة
  // المستخدم في lib/presentation/user_branch_permissions، والمسارات على المضيف).
};