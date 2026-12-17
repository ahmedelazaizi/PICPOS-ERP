/// Strings of the «المكتب» tab inside «النشاط» (CON-Y): the latest operations
/// done at the office or on the cashier apps, from the signed `ops.recent`
/// snapshot.
const Map<String, (String, String)> officeOpsStrings = {
  'ofTab': ('المكتب', 'Office'),
  'ofHeading': ('آخر العمليات في المكتب', 'Latest office operations'),
  'ofFilterAll': ('الكل', 'All'),
  'ofFilterSales': ('مبيعات', 'Sales'),
  'ofFilterReturns': ('مرتجعات', 'Returns'),
  'ofFilterShifts': ('ورديات', 'Shifts'),
  'ofFilterOther': ('أخرى', 'Other'),
  'ofNotYet': (
    'لم يرسل المكتب بعد آخر العمليات (يتطلب تحديث المكتب)',
    'The office has not sent the latest operations yet (the office needs an update)',
  ),
  'ofUnverified': (
    'تعذّر التحقق من بيانات المكتب',
    'The office data could not be verified',
  ),
  'ofEmpty': ('لا توجد عمليات لهذا الفلتر', 'No operations for this filter'),
  'ofSkipped': ('{n} صفوف لم تُعرض', '{n} rows are not shown'),
  'ofAfterTax': ('بعد الضريبة', 'After tax'),
  'ofUser': ('المستخدم: {u}', 'User: {u}'),
  'ofRef': ('المرجع: {r}', 'Reference: {r}'),
  'ofNote': ('السبب: {n}', 'Reason: {n}'),
  // Titles of the operation types the contract defines.
  'ofTy_sale': ('فاتورة بيع', 'Sales invoice'),
  'ofTy_sale_return': ('مرتجع بيع', 'Sales return'),
  'ofTy_shift_open': ('فتح وردية', 'Shift opened'),
  'ofTy_shift_close': ('إغلاق وردية', 'Shift closed'),
  'ofTy_shift_force_close': ('إغلاق قسري', 'Forced close'),
  'ofTy_invoice_void': ('إلغاء فاتورة', 'Invoice voided'),
  'ofTy_expense': ('مصروف', 'Expense'),
  // A type a newer office added: one generic title, never a crash.
  'ofTyUnknown': ('عملية', 'Operation'),
  // Status badges.
  'ofSt_completed': ('مكتملة', 'Completed'),
  'ofSt_posted': ('مرحَّلة', 'Posted'),
  'ofSt_cancelled': ('ملغاة', 'Cancelled'),
  'ofSt_closed': ('مغلقة', 'Closed'),
  'ofSt_open': ('مفتوحة', 'Open'),
};
