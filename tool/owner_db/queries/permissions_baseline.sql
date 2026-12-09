-- Q1 cond_grants_detail: كل منح مشروط (grant_mode = 'conditional') لكل مستخدم/دور/فرع. القراءة فقط.
-- المصدر: role_permissions.grant_mode (v163) للدور العام users.role_id وللدور الخاص بالفرع user_branch_access.role_id.
-- effective_state يبيّن هل يبقى المنح مشروطاً أم رفعه منح فردي allow أم حجبه deny (كما في permission_grant_mode.dart).
-- is_critical_financial = أحد أكواد PermissionCodes.criticalFinancialOps السبعة (لا تصنيف حساسية آخر في الجدول).
WITH scopes AS (
  SELECT u.id AS user_id, u.username AS username, u.is_active AS user_active, 'global' AS scope,
         r.id AS role_id, r.name AS role_name, r.is_system_role AS role_is_system,
         NULL AS branch_id, NULL AS branch_name
  FROM users u JOIN roles r ON r.id = u.role_id
  WHERE u.deleted_at IS NULL
  UNION ALL
  SELECT u.id, u.username, u.is_active, 'branch',
         r.id, r.name, r.is_system_role,
         a.branch_id, b.name
  FROM users u
  JOIN user_branch_access a ON a.user_id = u.id
  JOIN roles r ON r.id = a.role_id
  LEFT JOIN branches b ON b.id = a.branch_id
  WHERE u.deleted_at IS NULL
)
SELECT s.user_id, s.username, s.user_active, s.scope, s.role_id, s.role_name,
       s.branch_id, s.branch_name,
       p.code AS permission_code, p.name AS permission_name_ar, p.category AS permission_category,
       rp.grant_mode,
       CASE WHEN p.code IN ('delete_posted_journal','void_paid_invoice','modify_locked_invoice','delete_fiscal_year',
                            'modify_closed_period','override_credit_limit','customer_refund') THEN 1 ELSE 0 END AS is_critical_financial,
       CASE WHEN s.role_is_system = 1 AND s.role_name = 'مدير النظام' THEN 1 ELSE 0 END AS role_is_system_admin,
       (SELECT COUNT(*) FROM user_branch_permissions g
         WHERE g.user_id = s.user_id AND g.permission_code = p.code AND g.effect = 'allow' AND g.deleted_at IS NULL
           AND (g.branch_id = 0 OR g.branch_id = COALESCE(s.branch_id, -1))) AS individual_allow_rows,
       (SELECT COUNT(*) FROM user_branch_permissions g
         WHERE g.user_id = s.user_id AND g.permission_code = p.code AND g.effect = 'deny' AND g.deleted_at IS NULL
           AND (g.branch_id = 0 OR g.branch_id = COALESCE(s.branch_id, -1))) AS individual_deny_rows,
       CASE
         WHEN (SELECT COUNT(*) FROM user_branch_permissions g
                WHERE g.user_id = s.user_id AND g.permission_code = p.code AND g.effect = 'deny' AND g.deleted_at IS NULL
                  AND (g.branch_id = 0 OR g.branch_id = COALESCE(s.branch_id, -1))) > 0 THEN 'denied_individually'
         WHEN (SELECT COUNT(*) FROM user_branch_permissions g
                WHERE g.user_id = s.user_id AND g.permission_code = p.code AND g.effect = 'allow' AND g.deleted_at IS NULL
                  AND (g.branch_id = 0 OR g.branch_id = COALESCE(s.branch_id, -1))) > 0 THEN 'lifted_by_individual_allow'
         ELSE 'conditional'
       END AS effective_state
FROM scopes s
JOIN role_permissions rp ON rp.role_id = s.role_id
JOIN permissions p ON p.id = rp.permission_id
WHERE rp.grant_mode = 'conditional'
ORDER BY s.user_id, s.scope, s.branch_id, p.code

-- Q2 cond_grants_summary: لكل رمز صلاحية فيه منح مشروط: كم دوراً وكم مستخدماً متأثراً (أعداد فقط).
-- users_affected = مستخدمون غير محذوفين يحملون الدور (عاماً أو لفرع)؛ users_active = منهم النشطون.
WITH scopes AS (
  SELECT u.id AS user_id, u.is_active AS user_active, r.id AS role_id
  FROM users u JOIN roles r ON r.id = u.role_id
  WHERE u.deleted_at IS NULL
  UNION ALL
  SELECT u.id, u.is_active, r.id
  FROM users u
  JOIN user_branch_access a ON a.user_id = u.id
  JOIN roles r ON r.id = a.role_id
  WHERE u.deleted_at IS NULL
)
SELECT p.code AS permission_code, p.name AS permission_name_ar, p.category AS permission_category,
       CASE WHEN p.code IN ('delete_posted_journal','void_paid_invoice','modify_locked_invoice','delete_fiscal_year',
                            'modify_closed_period','override_credit_limit','customer_refund') THEN 1 ELSE 0 END AS is_critical_financial,
       COUNT(DISTINCT rp.role_id) AS roles_with_conditional,
       COUNT(DISTINCT s.user_id) AS users_affected,
       COUNT(DISTINCT CASE WHEN s.user_active = 1 THEN s.user_id END) AS users_active
FROM role_permissions rp
JOIN permissions p ON p.id = rp.permission_id
LEFT JOIN scopes s ON s.role_id = rp.role_id
WHERE rp.grant_mode = 'conditional'
GROUP BY p.code, p.name, p.category
ORDER BY is_critical_financial DESC, users_affected DESC, p.code

-- Q3 individual_grants_vs_role: المنح الفردية (allow/deny) غير المحذوفة التي تخالف الدور أو ترفع شرطاً مشروطاً.
-- deviation: allow_beyond_role (منح لا يعطيه الدور) | allow_lifts_conditional (يرفع مشروط الدور إلى كامل)
--            | deny_of_role_grant (يمنع ما يمنحه الدور) | deny_redundant / allow_redundant (لا أثر).
-- reason (نص حر) و granted_by غير مختارين عمداً. branch_id = 0 يعني كل الفروع.
WITH g AS (
  SELECT x.id AS grant_id, x.user_id, x.branch_id, x.permission_code, x.effect,
         COALESCE((SELECT a.role_id FROM user_branch_access a
                    WHERE a.user_id = x.user_id AND a.branch_id = x.branch_id AND a.role_id IS NOT NULL), u.role_id) AS role_id
  FROM user_branch_permissions x
  JOIN users u ON u.id = x.user_id
  WHERE x.deleted_at IS NULL AND u.deleted_at IS NULL
)
SELECT g.grant_id, g.user_id, u.username, u.is_active AS user_active, g.branch_id, b.name AS branch_name,
       g.permission_code, g.effect, r.name AS role_name,
       CASE WHEN g.permission_code IN ('delete_posted_journal','void_paid_invoice','modify_locked_invoice','delete_fiscal_year',
                            'modify_closed_period','override_credit_limit','customer_refund') THEN 1 ELSE 0 END AS is_critical_financial,
       (SELECT rp.grant_mode FROM role_permissions rp JOIN permissions p ON p.id = rp.permission_id
         WHERE rp.role_id = g.role_id AND p.code = g.permission_code) AS role_grant_mode,
       CASE
         WHEN g.effect = 'allow' AND (SELECT rp.grant_mode FROM role_permissions rp JOIN permissions p ON p.id = rp.permission_id
                                       WHERE rp.role_id = g.role_id AND p.code = g.permission_code) = 'conditional' THEN 'allow_lifts_conditional'
         WHEN g.effect = 'allow' AND EXISTS (SELECT 1 FROM role_permissions rp JOIN permissions p ON p.id = rp.permission_id
                                              WHERE rp.role_id = g.role_id AND p.code = g.permission_code) THEN 'allow_redundant'
         WHEN g.effect = 'allow' AND r.is_system_role = 1 AND r.name = 'مدير النظام'
              AND g.permission_code NOT IN ('delete_posted_journal','void_paid_invoice','modify_locked_invoice','delete_fiscal_year',
                            'modify_closed_period','override_credit_limit','customer_refund') THEN 'allow_redundant'
         WHEN g.effect = 'allow' THEN 'allow_beyond_role'
         WHEN g.effect = 'deny' AND (EXISTS (SELECT 1 FROM role_permissions rp JOIN permissions p ON p.id = rp.permission_id
                                              WHERE rp.role_id = g.role_id AND p.code = g.permission_code)
              OR (r.is_system_role = 1 AND r.name = 'مدير النظام'
                  AND g.permission_code NOT IN ('delete_posted_journal','void_paid_invoice','modify_locked_invoice','delete_fiscal_year',
                            'modify_closed_period','override_credit_limit','customer_refund'))) THEN 'deny_of_role_grant'
         ELSE 'deny_redundant'
       END AS deviation
FROM g
JOIN users u ON u.id = g.user_id
LEFT JOIN roles r ON r.id = g.role_id
LEFT JOIN branches b ON b.id = g.branch_id
ORDER BY g.user_id, g.branch_id, g.permission_code

-- Q4 active_users_effective: المستخدمون النشطون وأدوارهم وعدد صلاحياتهم الفعلية على النطاق العام (كل الفروع).
-- المعرّف = id + username فقط. الفعلي = صلاحيات الدور (مدير النظام: كل غير الحرج + ما أُسند له صراحة)
-- + allow فردي عام (branch_id = 0) - deny فردي عام. صفوف الفروع الخاصة تُعدّ في branch_scoped_individual_rows.
WITH act AS (
  SELECT u.id AS user_id, u.username AS username, u.role_id AS role_id, u.is_locked AS is_locked,
         r.name AS role_name,
         CASE WHEN r.is_system_role = 1 AND r.name = 'مدير النظام' THEN 1 ELSE 0 END AS is_admin
  FROM users u LEFT JOIN roles r ON r.id = u.role_id
  WHERE u.deleted_at IS NULL AND u.is_active = 1
),
base AS (
  SELECT a.user_id, p.code AS code
  FROM act a JOIN role_permissions rp ON rp.role_id = a.role_id JOIN permissions p ON p.id = rp.permission_id
  UNION
  SELECT a.user_id, p.code
  FROM act a JOIN permissions p ON a.is_admin = 1
  WHERE p.code NOT IN ('delete_posted_journal','void_paid_invoice','modify_locked_invoice','delete_fiscal_year',
                       'modify_closed_period','override_credit_limit','customer_refund')
  UNION
  SELECT g.user_id, g.permission_code
  FROM user_branch_permissions g JOIN act a ON a.user_id = g.user_id
  WHERE g.deleted_at IS NULL AND g.branch_id = 0 AND g.effect = 'allow'
),
eff AS (
  SELECT b.user_id, b.code FROM base b
  WHERE NOT EXISTS (SELECT 1 FROM user_branch_permissions d
                     WHERE d.user_id = b.user_id AND d.permission_code = b.code AND d.effect = 'deny'
                       AND d.deleted_at IS NULL AND d.branch_id = 0)
)
SELECT a.user_id, a.username, a.role_id, a.role_name, a.is_admin AS role_is_system_admin, a.is_locked,
       (SELECT COUNT(*) FROM eff e WHERE e.user_id = a.user_id) AS effective_permission_count,
       (SELECT COUNT(*) FROM role_permissions rp WHERE rp.role_id = a.role_id) AS role_permission_rows,
       (SELECT COUNT(*) FROM role_permissions rp WHERE rp.role_id = a.role_id AND rp.grant_mode = 'conditional') AS role_conditional_rows,
       (SELECT COUNT(*) FROM user_branch_permissions g WHERE g.user_id = a.user_id AND g.deleted_at IS NULL AND g.effect = 'allow') AS individual_allow_rows,
       (SELECT COUNT(*) FROM user_branch_permissions g WHERE g.user_id = a.user_id AND g.deleted_at IS NULL AND g.effect = 'deny') AS individual_deny_rows,
       (SELECT COUNT(*) FROM user_branch_permissions g WHERE g.user_id = a.user_id AND g.deleted_at IS NULL AND g.branch_id <> 0) AS branch_scoped_individual_rows,
       (SELECT COUNT(*) FROM user_branch_access x WHERE x.user_id = a.user_id AND x.role_id IS NOT NULL) AS branch_role_overrides
FROM act a
ORDER BY a.user_id

-- Q5 reps_resources: كل مندوب في rep_resources: المخزن/الخزينة/خطوط السير النشطة/دفاتر السندات وحالة الموظف،
-- ومستخدم الترحيل المرتبط (إعداد cloud_link_posting_user_id: id وحالته فقط، لا بقية إعدادات الربط).
-- بلا أسماء أو هواتف موظفين: rep_employee_id فقط.
SELECT rr.employee_id AS rep_employee_id,
       e.is_active AS employee_active,
       rr.van_warehouse_id, w.name AS van_warehouse_name,
       rr.custody_safe_id, sf.name AS custody_safe_name,
       (SELECT COUNT(*) FROM sales_routes sr
         WHERE sr.sales_rep_id = rr.employee_id AND sr.is_active = 1 AND sr.deleted_at IS NULL) AS active_routes,
       (SELECT GROUP_CONCAT(sr.id) FROM sales_routes sr
         WHERE sr.sales_rep_id = rr.employee_id AND sr.is_active = 1 AND sr.deleted_at IS NULL) AS active_route_ids,
       (SELECT COUNT(*) FROM voucher_books vb
         WHERE vb.holder_employee_id = rr.employee_id AND vb.book_type = 'receipt'
           AND vb.status = 'active' AND vb.deleted_at IS NULL) AS active_receipt_books,
       (SELECT COUNT(*) FROM voucher_books vb
         WHERE vb.holder_employee_id = rr.employee_id AND vb.book_type = 'payment'
           AND vb.status = 'active' AND vb.deleted_at IS NULL) AS active_payment_books,
       pu.id AS posting_user_id,
       CASE WHEN pu.id IS NULL THEN NULL WHEN pu.is_active = 1 AND pu.deleted_at IS NULL THEN 'active' ELSE 'suspended' END AS posting_user_state
FROM rep_resources rr
LEFT JOIN employees e ON e.id = rr.employee_id
LEFT JOIN warehouses w ON w.id = rr.van_warehouse_id
LEFT JOIN safes sf ON sf.id = rr.custody_safe_id
LEFT JOIN users pu ON pu.id = CAST((SELECT s.value FROM settings s WHERE s.key = 'cloud_link_posting_user_id') AS INTEGER)
WHERE rr.deleted_at IS NULL
ORDER BY rr.employee_id

-- Q6 reps_cloud_docs_90d: عدّادات المستندات المرحَّلة من مندوبي السحابة آخر 90 يوماً (أعداد فقط، بلا مبالغ).
-- sales_invoices: source = 'cloud_rep' مجمّعة بـsale_type (مبيعات/مرتجع). safe_transactions: لا عمود source،
-- فتُعدّ الحركات الموسومة بـrep_employee_id حسب category (التحصيل/مصروف المندوب).
WITH cutoff AS (SELECT CAST(strftime('%s', 'now', '-90 days') AS INTEGER) AS ts)
SELECT 'sales_invoices' AS doc_table, si.rep_employee_id, COALESCE(si.sale_type, '') AS doc_type, COUNT(*) AS docs_90d
FROM sales_invoices si, cutoff c
WHERE si.source = 'cloud_rep' AND si.is_deleted = 0
  AND (CASE WHEN typeof(si.created_at) = 'integer' THEN si.created_at ELSE CAST(strftime('%s', si.created_at) AS INTEGER) END) >= c.ts
GROUP BY si.rep_employee_id, si.sale_type
UNION ALL
SELECT 'safe_transactions', st.rep_employee_id, COALESCE(st.category, ''), COUNT(*)
FROM safe_transactions st, cutoff c
WHERE st.rep_employee_id IS NOT NULL AND st.deleted_at IS NULL
  AND (CASE WHEN typeof(st.created_at) = 'integer' THEN st.created_at ELSE CAST(strftime('%s', st.created_at) AS INTEGER) END) >= c.ts
GROUP BY st.rep_employee_id, st.category
ORDER BY 2, 1, 3

-- Q7 critical_financial_holders: من يملك كل كود مالي حرج (criticalFinancialOps). هذه الأكواد لا تُمنح تلقائياً
-- لمدير النظام: وجودها يعني إسناداً صريحاً (صف دور أو allow فردي). source: role | individual_allow.
-- grant_mode للدور؛ لـallow الفردي = 'allow'. denied = 1 إن حجبها deny فردي نافذ.
WITH crit(code) AS (
  VALUES ('delete_posted_journal'),('void_paid_invoice'),('modify_locked_invoice'),('delete_fiscal_year'),
         ('modify_closed_period'),('override_credit_limit'),('customer_refund')
),
scopes AS (
  SELECT u.id AS user_id, u.username AS username, u.is_active AS user_active, 'global' AS scope,
         r.id AS role_id, r.name AS role_name, NULL AS branch_id
  FROM users u JOIN roles r ON r.id = u.role_id
  WHERE u.deleted_at IS NULL
  UNION ALL
  SELECT u.id, u.username, u.is_active, 'branch', r.id, r.name, a.branch_id
  FROM users u
  JOIN user_branch_access a ON a.user_id = u.id
  JOIN roles r ON r.id = a.role_id
  WHERE u.deleted_at IS NULL
),
holders AS (
  SELECT s.user_id, s.username, s.user_active, s.scope, s.role_name, s.branch_id, p.code AS permission_code,
         'role' AS source, rp.grant_mode AS grant_mode
  FROM scopes s
  JOIN role_permissions rp ON rp.role_id = s.role_id
  JOIN permissions p ON p.id = rp.permission_id
  WHERE p.code IN (SELECT code FROM crit)
  UNION ALL
  SELECT u.id, u.username, u.is_active, CASE WHEN g.branch_id = 0 THEN 'global' ELSE 'branch' END,
         NULL, NULLIF(g.branch_id, 0), g.permission_code, 'individual_allow', 'allow'
  FROM user_branch_permissions g JOIN users u ON u.id = g.user_id
  WHERE g.deleted_at IS NULL AND g.effect = 'allow' AND u.deleted_at IS NULL
    AND g.permission_code IN (SELECT code FROM crit)
)
SELECT h.user_id, h.username, h.user_active, h.scope, h.role_name, h.branch_id, h.permission_code, h.source, h.grant_mode,
       (SELECT COUNT(*) FROM user_branch_permissions d
         WHERE d.user_id = h.user_id AND d.permission_code = h.permission_code AND d.effect = 'deny'
           AND d.deleted_at IS NULL AND (d.branch_id = 0 OR d.branch_id = COALESCE(h.branch_id, -1))) AS denied
FROM holders h
ORDER BY h.permission_code, h.user_id, h.scope
