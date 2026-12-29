import '../../../core/i18n/tr.dart';
import '../report_contract.dart';

/// الأعمدة الوصفية، تعريف واحد لكل عمود مهما تكرر في المصادر.
List<ReportField> reportFields() => [
      // ── الزمن والمستند ─────────────────────────────────────────────────
      ReportField('date', ReportFieldType.date, () => tr('التاريخ')),
      ReportField('date_time', ReportFieldType.dateTime, () => tr('الوقت')),
      ReportField('month', ReportFieldType.month, () => tr('الشهر')),
      ReportField('due_date', ReportFieldType.date, () => tr('تاريخ الاستحقاق')),
      ReportField('document', ReportFieldType.document, () => tr('رقم المستند')),
      ReportField(
          'document_kind', ReportFieldType.choice, () => tr('نوع المستند')),
      ReportField('original_document', ReportFieldType.document,
          () => tr('الفاتورة الأصلية')),
      ReportField('status', ReportFieldType.choice, () => tr('الحالة')),
      ReportField('description', ReportFieldType.text, () => tr('البيان')),
      ReportField('currency', ReportFieldType.entity, () => tr('العملة')),
      ReportField(
          'exchange_rate', ReportFieldType.number, () => tr('سعر الصرف')),

      // ── الأبعاد المشتركة ───────────────────────────────────────────────
      ReportField('branch', ReportFieldType.entity, () => tr('الفرع')),
      ReportField('warehouse', ReportFieldType.entity, () => tr('المستودع')),
      ReportField('user', ReportFieldType.entity, () => tr('المستخدم')),
      ReportField('user_role', ReportFieldType.text, () => tr('الدور')),
      ReportField(
          'cost_center', ReportFieldType.entity, () => tr('مركز التكلفة')),
      ReportField('customer', ReportFieldType.entity, () => tr('العميل')),
      ReportField('supplier', ReportFieldType.entity, () => tr('المورد')),
      ReportField('party', ReportFieldType.entity, () => tr('الطرف')),
      ReportField('party_role', ReportFieldType.choice, () => tr('الصفة')),
      ReportField('rep', ReportFieldType.entity, () => tr('المندوب')),
      ReportField('product', ReportFieldType.entity, () => tr('الصنف')),
      // الوجبة لسطور مكوّناتها، والصنف نفسه لغيرها.
      ReportField(
          'sold_item', ReportFieldType.entity, () => tr('الوجبة أو الصنف')),
      ReportField('product_code', ReportFieldType.text, () => tr('رمز الصنف')),
      ReportField('category', ReportFieldType.entity, () => tr('التصنيف')),
      ReportField('unit', ReportFieldType.text, () => tr('الوحدة')),
      ReportField('safe', ReportFieldType.entity, () => tr('الصندوق')),
      ReportField(
          'safe_kind', ReportFieldType.choice, () => tr('نوع الصندوق')),

      // ── المبيعات ───────────────────────────────────────────────────────
      ReportField(
          'payment_method', ReportFieldType.choice, () => tr('طريقة الدفع')),
      ReportField('sale_type', ReportFieldType.choice, () => tr('نوع البيع')),
      ReportField('last_sale_date', ReportFieldType.date, () => tr('آخر بيع')),
      ReportField(
          'customer_segment', ReportFieldType.choice, () => tr('الشريحة')),
      ReportField('rfm_score', ReportFieldType.text,
          () => tr('الحداثة والتكرار والقيمة')),
      ReportField('courier', ReportFieldType.entity, () => tr('السائق')),
      ReportField('delivery_company', ReportFieldType.entity,
          () => tr('شركة التوصيل')),
      ReportField(
          'delivery_status', ReportFieldType.choice, () => tr('حالة التوصيل')),
      ReportField('table', ReportFieldType.entity, () => tr('الطاولة')),
      ReportField('table_section', ReportFieldType.entity, () => tr('قسم الطاولات')),

      // ── المخزون ────────────────────────────────────────────────────────
      ReportField(
          'movement_type', ReportFieldType.choice, () => tr('نوع الحركة')),
      ReportField('batch', ReportFieldType.text, () => tr('رقم الدفعة')),
      ReportField(
          'expiry_date', ReportFieldType.date, () => tr('تاريخ الانتهاء')),
      ReportField('last_movement_date', ReportFieldType.date,
          () => tr('آخر حركة')),
      ReportField('stocktake', ReportFieldType.document, () => tr('رقم الجرد')),
      ReportField('material', ReportFieldType.entity, () => tr('الخامة')),

      // ── المحاسبة والخزينة ──────────────────────────────────────────────
      ReportField('account_code', ReportFieldType.text, () => tr('رقم الحساب')),
      ReportField('account', ReportFieldType.entity, () => tr('الحساب')),
      ReportField('statement_section', ReportFieldType.choice,
          () => tr('بند القائمة')),
      ReportField('entry', ReportFieldType.document, () => tr('رقم القيد')),
      ReportField(
          'voucher_kind', ReportFieldType.choice, () => tr('نوع السند')),
      ReportField('expense_category', ReportFieldType.entity,
          () => tr('فئة المصروف')),
      ReportField('shift', ReportFieldType.document, () => tr('رقم الوردية')),
      ReportField('opened_at', ReportFieldType.dateTime, () => tr('وقت الفتح')),
      ReportField(
          'closed_at', ReportFieldType.dateTime, () => tr('وقت الإغلاق')),
      ReportField('tax_direction', ReportFieldType.choice,
          () => tr('مبيعات أو مشتريات')),
      ReportField('tax_rate', ReportFieldType.number, () => tr('نسبة الضريبة')),
      ReportField('reconciliation_item', ReportFieldType.text,
          () => tr('بند المطابقة')),
      ReportField('platform', ReportFieldType.text, () => tr('المنصة')),
      ReportField('error', ReportFieldType.text, () => tr('سبب الرفض')),

      // ── المندوبون ──────────────────────────────────────────────────────
      ReportField('route', ReportFieldType.entity, () => tr('المسار')),
      ReportField('area', ReportFieldType.text, () => tr('المنطقة')),
      ReportField('visit_order', ReportFieldType.number, () => tr('الترتيب')),
      ReportField(
          'last_visit_date', ReportFieldType.date, () => tr('آخر زيارة')),
      ReportField('location', ReportFieldType.text, () => tr('الموقع')),
      ReportField('match_group', ReportFieldType.text, () => tr('مجموعة التطابق')),

      // ── التصنيع والأصول والموارد البشرية ───────────────────────────────
      ReportField('asset', ReportFieldType.entity, () => tr('الأصل')),
      ReportField('asset_category', ReportFieldType.entity,
          () => tr('فئة الأصل')),
      ReportField(
          'purchase_date', ReportFieldType.date, () => tr('تاريخ الشراء')),
      ReportField('employee', ReportFieldType.entity, () => tr('الموظف')),
      ReportField('department', ReportFieldType.entity, () => tr('القسم')),
      ReportField('payroll_month', ReportFieldType.month, () => tr('شهر الراتب')),

      // ── الرقابة ────────────────────────────────────────────────────────
      ReportField('action', ReportFieldType.choice, () => tr('الإجراء')),
      ReportField('details', ReportFieldType.text, () => tr('التفاصيل')),
    ];
