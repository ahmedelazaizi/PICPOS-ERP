-- Q1 reps_flags: كل موظف له جهاز مقترن (مندوب) مع علم can_override_price وحالته. PostgreSQL، SELECT فقط.
-- يُشغَّل على نسخة قراءة فقط من قاعدة السحابة (psql -X -A -F, --csv -f cloud_rep_baseline.sql). الأسماء من server/lib/src/db/migrations.dart.
-- لا أعمدة سرية: لا token_hash ولا previous_token_hash ولا pin_hash ولا كلمات مرور ولا هواتف. id واسم الموظف فقط.
-- can_override_price = TRUE يفتح السعر المخالف والخصم معاً في السحابة (القيمة الافتراضية FALSE، ولا يكتبها سطح المكتب).
SELECT e.id AS employee_id,
       e.name AS employee_name,
       e.is_active AS employee_active,
       e.can_override_price AS can_override_price,
       (e.deleted_at IS NOT NULL) AS employee_deleted
FROM employees e
WHERE EXISTS (SELECT 1 FROM devices d WHERE d.employee_id = e.id)
ORDER BY e.id;

-- Q2 reps_flag_summary: عدد المندوبين حسب علم can_override_price (أعداد فقط، آمنة للإرسال للشركة).
SELECT e.can_override_price AS can_override_price,
       e.is_active AS employee_active,
       COUNT(*) AS reps
FROM employees e
WHERE EXISTS (SELECT 1 FROM devices d WHERE d.employee_id = e.id)
GROUP BY e.can_override_price, e.is_active
ORDER BY e.can_override_price DESC, e.is_active DESC;

-- Q3 reps_devices: حالة أجهزة كل مندوب: فعّال (revoked_at فارغ) أو ملغى، وآخر ظهور. بلا device_id ولا token.
SELECT d.employee_id,
       COUNT(*) AS devices_total,
       COUNT(*) FILTER (WHERE d.revoked_at IS NULL) AS devices_active,
       COUNT(*) FILTER (WHERE d.revoked_at IS NOT NULL) AS devices_revoked,
       MAX(d.last_seen_at) AS last_seen_at_ms,
       MAX(d.paired_at) AS last_paired_at_ms
FROM devices d
GROUP BY d.employee_id
ORDER BY d.employee_id;

-- Q4 reps_resources: موارد المندوب المسندة (مخزن السيارة، خزينة العهدة، خطوط السير النشطة، دفاتر السندات الفعالة).
SELECT rr.employee_id,
       rr.van_warehouse_id,
       rr.custody_safe_id,
       (SELECT COUNT(*) FROM sales_routes sr
         WHERE sr.sales_rep_id = rr.employee_id AND sr.is_active AND sr.deleted_at IS NULL) AS active_routes,
       (SELECT COUNT(*) FROM voucher_books vb
         WHERE vb.holder_employee_id = rr.employee_id AND vb.book_type = 'receipt'
           AND vb.status = 'active' AND vb.deleted_at IS NULL) AS active_receipt_books,
       (SELECT COUNT(*) FROM voucher_books vb
         WHERE vb.holder_employee_id = rr.employee_id AND vb.book_type = 'payment'
           AND vb.status = 'active' AND vb.deleted_at IS NULL) AS active_payment_books
FROM rep_resources rr
WHERE rr.deleted_at IS NULL
ORDER BY rr.employee_id;

-- Q5 reps_accepted_docs_90d: عدّادات المستندات المقبولة لكل مندوب ونوع آخر 90 يوماً (created_at بالمللي ثانية). أعداد فقط.
WITH cutoff AS (SELECT (EXTRACT(EPOCH FROM NOW() - INTERVAL '90 days') * 1000)::BIGINT AS ms)
SELECT 'sales_invoice' AS doc_type, si.rep_employee_id, COUNT(*) AS docs_90d
FROM sales_invoices si, cutoff c
WHERE si.status = 'accepted' AND si.deleted_at IS NULL AND si.created_at >= c.ms
GROUP BY si.rep_employee_id
UNION ALL
SELECT 'sales_return', sr.rep_employee_id, COUNT(*)
FROM sales_returns sr, cutoff c
WHERE sr.status = 'accepted' AND sr.deleted_at IS NULL AND sr.created_at >= c.ms
GROUP BY sr.rep_employee_id
UNION ALL
SELECT 'collection', st.rep_employee_id, COUNT(*)
FROM safe_transactions st, cutoff c
WHERE st.category = 'customer_collection' AND st.rep_employee_id IS NOT NULL
  AND st.deleted_at IS NULL AND st.created_at >= c.ms
GROUP BY st.rep_employee_id
UNION ALL
SELECT 'expense', st.rep_employee_id, COUNT(*)
FROM safe_transactions st, cutoff c
WHERE st.category = 'rep_expense' AND st.rep_employee_id IS NOT NULL
  AND st.deleted_at IS NULL AND st.created_at >= c.ms
GROUP BY st.rep_employee_id
UNION ALL
SELECT 'visit', v.rep_employee_id, COUNT(*)
FROM customer_visits v, cutoff c
WHERE v.deleted_at IS NULL AND v.created_at >= c.ms
GROUP BY v.rep_employee_id
UNION ALL
SELECT 'field_customer', fc.rep_employee_id, COUNT(*)
FROM field_customers fc, cutoff c
WHERE fc.deleted_at IS NULL AND fc.created_at >= c.ms
GROUP BY fc.rep_employee_id
ORDER BY 2, 1;
