import '../../../core/constants/payment_methods.dart';
import '../../../core/i18n/tr.dart';
import '../report_contract.dart';

/// يفحصه المسجّل على نطاق فروع المستخدم.
const String kBranchFilterId = 'branch';

ReportFilter _entity(String id, ReportLabel label, {String? dependsOn}) =>
    ReportFilter(id, ReportFilterKind.entity, label, dependsOn: dependsOn);

ReportFilter _choice(String id, ReportLabel label, Map<String, ReportLabel> o) =>
    ReportFilter(id, ReportFilterKind.choice, label, options: [
      for (final e in o.entries) ReportOption(e.key, e.value),
    ]);

/// الفلاتر. قيم الخيارات هي المخزَّنة في القاعدة، فلا تُترجم ولا تُغيَّر.
List<ReportFilter> reportFilters() => [
      _entity(kBranchFilterId, () => tr('الفرع')),
      _entity('warehouse', () => tr('المستودع'), dependsOn: kBranchFilterId),
      _entity('user', () => tr('المستخدم')),
      _entity('cost_center', () => tr('مركز التكلفة')),
      _entity('customer', () => tr('العميل')),
      _entity('supplier', () => tr('المورد')),
      _entity('rep', () => tr('المندوب')),
      _entity('category', () => tr('التصنيف')),
      _entity('product', () => tr('الصنف'), dependsOn: 'category'),
      _entity('currency', () => tr('العملة')),
      // لا عمود وردية على الفاتورة: تُشتق من مستخدم الوردية ووقتي فتحها وإغلاقها.
      _entity('shift', () => tr('الوردية'), dependsOn: 'user'),
      _entity('safe', () => tr('الصندوق'), dependsOn: kBranchFilterId),
      _entity('expense_category', () => tr('فئة المصروف')),
      _entity('account', () => tr('الحساب')),
      _entity('delivery_company', () => tr('شركة التوصيل')),
      _entity('courier', () => tr('السائق'), dependsOn: 'delivery_company'),
      _entity('table_section', () => tr('قسم الطاولات')),
      _entity('table', () => tr('الطاولة'), dependsOn: 'table_section'),
      _entity('route', () => tr('المسار'), dependsOn: 'rep'),
      _entity('asset_category', () => tr('فئة الأصل')),
      _entity('department', () => tr('القسم')),
      _entity('employee', () => tr('الموظف'), dependsOn: 'department'),

      // نوع البيع مستوى سعر يضيفه المستخدم أحياناً، فخياراته من البيانات.
      ReportFilter('sale_type', ReportFilterKind.text, () => tr('نوع البيع')),
      ReportFilter(
          'delivery_status', ReportFilterKind.text, () => tr('حالة التوصيل')),
      ReportFilter('action', ReportFilterKind.text, () => tr('الإجراء')),
      ReportFilter('movement_type', ReportFilterKind.text,
          () => tr('نوع الحركة')),

      ReportFilter('days_without_sale', ReportFilterKind.number,
          () => tr('أيام بلا بيع')),
      ReportFilter('days_to_expiry', ReportFilterKind.number,
          () => tr('أيام حتى الانتهاء')),

      _choice('document_kind', () => tr('نوع المستند'), {
        'invoice': () => tr('فاتورة'),
        'return': () => tr('مرتجع'),
      }),
      _choice('sale_channel', () => tr('قناة البيع'), {
        'local': () => tr('محلي'),
        'delivery': () => tr('توصيل'),
      }),
      _choice('payment_method', () => tr('طريقة الدفع'), {
        // `mixed` مرادف قديم لـ`multiple`: يوحّده المحرك بـPaymentMethods.canonical.
        for (final m in PaymentMethods.all)
          if (PaymentMethods.canonical(m) == m) m: () => PaymentMethods.label(m),
      }),
      // الملغاة ليست خياراً هنا: لا تدخل أي رقم مبيعات، وتقريرها في الرقابة.
      _choice('sales_status', () => tr('حالة المستند'), {
        'completed': () => tr('مكتملة'),
        'pending': () => tr('معلقة'),
        'booked': () => tr('محجوزة'),
        'partial_return': () => tr('مرتجعة جزئياً'),
        'returned': () => tr('مرتجعة'),
      }),
      _choice('purchase_status', () => tr('حالة المستند'), {
        'paid': () => tr('مدفوعة'),
        'partial': () => tr('مدفوعة جزئياً'),
        'pending': () => tr('معلقة'),
        'partial_return': () => tr('مرتجعة جزئياً'),
        'returned': () => tr('مرتجعة'),
      }),
      _choice('order_status', () => tr('حالة المستند'), {
        'draft': () => tr('مسودة'),
        'sent': () => tr('مرسلة'),
        'confirmed': () => tr('مؤكدة'),
        'received': () => tr('مستلمة'),
        'cancelled': () => tr('ملغاة'),
      }),
      _choice('production_status', () => tr('حالة المستند'), {
        'draft': () => tr('مسودة'),
        'in_progress': () => tr('قيد التنفيذ'),
        'completed': () => tr('مكتملة'),
        'cancelled': () => tr('ملغاة'),
      }),
      _choice('expiry_state', () => tr('حالة الصلاحية'), {
        'expired': () => tr('منتهية'),
        'expiring': () => tr('قاربت على الانتهاء'),
      }),
      _choice('stock_state', () => tr('حالة الرصيد'), {
        'below_minimum': () => tr('عند حد الطلب أو دونه'),
        // له رصيد ولم يُبع خلال `days_without_sale`؛ والرصيد الصفري ليس راكداً.
        'stagnant': () => tr('راكد'),
      }),
      _choice('party_role', () => tr('الصفة'), {
        'customer': () => tr('عميل'),
        'supplier': () => tr('مورد'),
      }),
      _choice('party_check', () => tr('نوع الفحص'), {
        'duplicate_names': () => tr('أسماء متطابقة'),
        'both_roles': () => tr('عميل ومورد معاً'),
      }),
      _choice('tax_direction', () => tr('مبيعات أو مشتريات'), {
        'sales': () => tr('مبيعات'),
        'purchases': () => tr('مشتريات'),
      }),
      _choice('statement', () => tr('القائمة المالية'), {
        'trial_balance': () => tr('ميزان المراجعة'),
        'income': () => tr('قائمة الدخل'),
        'position': () => tr('المركز المالي'),
        'cash_flow': () => tr('التدفقات النقدية'),
      }),
      _choice('reconciliation', () => tr('المطابقة'), {
        'stock': () => tr('المخزون'),
        'receivables': () => tr('ذمم العملاء'),
        'vat': () => tr('ضريبة القيمة المضافة'),
        'posting': () => tr('ترحيل المستندات'),
      }),
      _choice('activity_kind', () => tr('نوع العملية'), {
        'login': () => tr('دخول وخروج'),
        'edit': () => tr('تعديل مستند'),
        'print': () => tr('طباعة'),
        'void': () => tr('إلغاء أو حذف'),
      }),
      _choice('submission_status', () => tr('حالة الإرسال'), {
        'pending': () => tr('معلقة'),
        'submitted': () => tr('مرسلة'),
        'valid': () => tr('مقبولة'),
        'invalid': () => tr('غير صالحة'),
        'rejected': () => tr('مرفوضة'),
        'cancelled': () => tr('ملغاة'),
      }),
    ];
