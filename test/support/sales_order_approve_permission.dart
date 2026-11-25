// الصلاحية المتوقَّعة لاعتماد طلب البيع على المضيف — **الثابت الوحيد** في
// الاختبارات (يقابله ثابت واحد في lib: `kSalesOrderApprovePermission` في
// `lib/services/api/data/api_sales_order_status.dart`).
//
// اليوم `sales_edit` لأنّ الكود `sales_orders_approve` غير معرَّف في
// `PermissionCodes`/البذرة (يُضاف مع خطوة P1 من مخطط 201، قرار م-12).
// حين يُعرَّف: بدّل هذا السطر وثابت lib بالقيمة `sales_orders_approve`
// (واختبار الحارس `sales_order_approve_permission_guard_test.dart` يفشل عمداً
// إن عُرِّف الكود ولم يُبدَّل الثابتان).
const String kExpectedSalesOrderApprovePermission = 'sales_orders_approve';
