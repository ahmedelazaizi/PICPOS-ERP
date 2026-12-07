// v201 (schema_201_spec_v2 §8): the master-list rows of the v201 codes now live
// in the registry and are generated into permission_codes.dart. This file keeps
// only the hand-maintained knownUnenforced slice (batch 2 leaves knownUnenforced
// manual; move it into the registry later).

import 'permission_codes.dart';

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
  PermissionCodes.salesOrdersCreate,
  PermissionCodes.salesOrdersEdit,
  PermissionCodes.salesOrdersDelete,
  // sales_orders_approve: مُنفَّذ (kSalesOrderApprovePermission في api_sales_order_status).
  // sales_orders_convert/_cancel وquotes_manage: مُنفَّذة (P3-ج2: مسارات المضيف
  // ApiSalesConversionHandler بفرع المستند).
  PermissionCodes.salesOrdersEditApproved,
  PermissionCodes.salesOrdersAttach,
  PermissionCodes.quotesEditPrices,
  PermissionCodes.salesInvoiceCorrectPayment,
  // customer_refund: مُنفَّذ (موجة الاسترداد د: `customer_refund_service.dart` في
  // `createPaymentVoucher` + بوّابة المضيف بفرع المستند + حوار سند الصرف).
  // user_permissions_manage: مُنفَّذ (P3-ب2: شاشة «الفروع والصلاحيات» وبند قائمة
  // المستخدم في lib/presentation/user_branch_permissions، والمسارات على المضيف).
};