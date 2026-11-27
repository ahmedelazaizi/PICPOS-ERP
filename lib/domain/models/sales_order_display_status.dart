// تسميةُ عرضِ حالة طلب البيع (schema 201 P3-ج3) — دالةٌ نقيّةٌ بلا تبعيات
// تستعملها كلُّ الواجهات (النموذج النقي والقائمة القديمة) فلا يتكرّر المنطق.
//
// قرار المالك 2026-11-26: الطلبُ `cancelled` الذي فُوتر بعضُه (`invoiced_qty` > 0
// على أي سطر) يُعرض «مفوتر جزئياً»؛ والملغى بلا مفوتر يبقى «ملغى». تسميةُ عرضٍ
// مشتقّة فقط: لا تغيير في `status` المخزَّن ولا في قيود الانتقال.
import 'sales_order_flow.dart';

enum SalesOrderDisplayStatus {
  draft,
  confirmed,
  partiallyConverted,
  invoiced,
  cancelled,
  cancelledPartiallyInvoiced,
}

/// [hasInvoicedQty]: هل على أي سطرٍ من الطلب `invoiced_qty` > 0.
SalesOrderDisplayStatus salesOrderDisplayStatus(
        String status, bool hasInvoicedQty) =>
    switch (salesOrderStageOf(status)) {
      SalesOrderStage.draft => SalesOrderDisplayStatus.draft,
      SalesOrderStage.confirmed => hasInvoicedQty
          ? SalesOrderDisplayStatus.partiallyConverted
          : SalesOrderDisplayStatus.confirmed,
      SalesOrderStage.invoiced => SalesOrderDisplayStatus.invoiced,
      SalesOrderStage.cancelled => hasInvoicedQty
          ? SalesOrderDisplayStatus.cancelledPartiallyInvoiced
          : SalesOrderDisplayStatus.cancelled,
    };

/// الاسمُ العربيّ المعياريّ للتسمية.
String salesOrderDisplayStatusLabelAr(SalesOrderDisplayStatus s) => switch (s) {
      SalesOrderDisplayStatus.draft => 'مسودة',
      SalesOrderDisplayStatus.confirmed => 'معتمد',
      SalesOrderDisplayStatus.partiallyConverted => 'محوَّل جزئياً',
      SalesOrderDisplayStatus.invoiced => 'مفوتر',
      SalesOrderDisplayStatus.cancelled => 'ملغى',
      SalesOrderDisplayStatus.cancelledPartiallyInvoiced => 'مفوتر جزئياً',
    };
