/// Messages for the refusals the office host can answer on /api/m1/wh/* that
/// are not part of the older document set (kept apart: strings.dart has a 30 KB
/// ceiling). Keys are `err_<code>`; see `kDomainCodes` in wh_session.dart.
const Map<String, (String, String)> kHostErrorStrings = {
    // WH-014: overlapping count tasks (refused at approval).
    'err_overlapping_count_task': (
      'لا يمكن اعتماد هذا الجرد الآن: يوجد جرد أقدم لنفس المخزن ونفس الصنف ما زال قيد التنفيذ. اعتمد الجرد الأقدم أولاً (أو أغلقه) ثم أعد المحاولة.',
      'This count cannot be approved yet: an older count of the same warehouse and item is still in progress. Approve (or close) the older count first, then try again.'
    ),
    'err_stale_overlap_count': (
      'تغيّر رصيد صنف في هذا الجرد منذ عدّه: اعتُمد جرد آخر لنفس المخزن والصنف بعد إرسال هذا العدّ. يلزم إعادة العدّ؛ اطلب من المسؤول إرجاع الجرد للعدّ من جديد.',
      'An item in this count changed since it was counted: another count of the same warehouse and item was approved after this one was submitted. A recount is needed; ask for the count to be sent back for another pass.'
    ),
    // Storage locations (v200): refusals of transfers/vouchers with locations.
    'err_location_mismatch': ('الموقع لا يتبع المخزن المحدد.', 'The location does not belong to the selected warehouse.'),
    'err_insufficient_stock': ('الرصيد لا يكفي للكمية المطلوبة.', 'There is not enough stock for the requested quantity.'),
    'err_location_stock_insufficient': ('رصيد هذا الموقع لا يكفي للكمية المطلوبة.', 'This location does not hold enough stock for the requested quantity.'),
    // T3: purchase invoice from the phone.
    'err_supplier_not_found': ('المورد غير موجود أو ليس مورداً.', 'Supplier not found, or not a supplier.'),
    'err_safe_not_found': ('الصندوق غير متاح لفرع هذا الهاتف.', 'That safe is not available for this phone\'s branch.'),
    'err_safe_required': ('لا يوجد صندوق نقدي افتراضي؛ اختر صندوقاً أو اجعلها آجلة.', 'There is no default cash safe; pick a safe or make it a credit invoice.'),
    'err_invalid_payment_type': ('طريقة الدفع غير صالحة.', 'Invalid payment type.'),
    'err_invalid_discount': ('الخصم أكبر من قيمة الفاتورة أو السطر.', 'The discount is larger than the invoice or line value.'),
    'err_po_supplier_mismatch': ('أمر الشراء لمورد آخر.', 'The purchase order belongs to another supplier.'),
    'err_po_over_invoiced': ('الكمية تتجاوز المطلوب في أمر الشراء.', 'The quantity exceeds what the purchase order asked for.'),
    'err_po_already_converted': ('أمر الشراء مرتبط بفاتورة بالفعل.', 'The purchase order is already invoiced.'),
    'err_po_cancelled': ('أمر الشراء ملغي.', 'The purchase order is cancelled.'),
    'err_po_has_receipts': ('لأمر الشراء استلامات من الهاتف؛ يُفوتَر من المكتب بالكميات المستلمة.', 'This order has phone receipts; invoice it at the office from the received quantities.'),
    'err_idempotency_key_required': ('الطلب بلا معرّف تكرار صالح؛ حدّث التطبيق وأعد المحاولة.', 'The request has no valid retry id; update the app and try again.'),
    'err_bad_request': ('بيانات الطلب غير مكتملة أو غير صالحة.', 'The request data is incomplete or invalid.'),
    'err_internal': ('تعذّر على المكتب تنفيذ الطلب؛ ستُعاد المحاولة.', 'The office could not process the request; it will be retried.'),
    'err_not_ready': ('خدمة الاعتماد غير جاهزة في المكتب؛ حاول بعد قليل.', 'Approvals are not ready at the office; try again shortly.'),
    'err_locked_out': ('الحساب مقفل مؤقتاً بسبب محاولات خاطئة كثيرة؛ انتظر ثم أعد المحاولة.', 'The account is temporarily locked after too many wrong attempts; wait and try again.'),
    'err_password_change_required': ('يجب تغيير كلمة المرور من المكتب قبل المتابعة.', 'The password must be changed at the office before you continue.'),
    'err_query_too_short': ('اكتب حرفين على الأقل للبحث.', 'Type at least 2 characters to search.'),
    'err_host_unreachable': ('تعذّر على المكتب الوصول إلى خادمه الرئيسي.', 'The office could not reach its main server.'),
    'err_mirror_console_denied': ('هذا الإجراء غير متاح من نسخة المرآة.', 'This action is not available from a mirror console.'),
    'err_warehouse_scope': ('هذا المخزن خارج نطاق صلاحياتك.', 'This warehouse is outside your scope.'),
    'err_branch_access_denied': ('هذا الفرع خارج نطاق صلاحياتك.', 'This branch is outside your access.'),
    'err_edition_not_enabled': ('هذه الميزة ليست ضمن باقتك الحالية', 'This feature is not part of your current plan'),
};
