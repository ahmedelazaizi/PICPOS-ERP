-- جرد الحجوزات والعرابين المحتجزة — نسخة PostgreSQL (قراءةٌ فقط).
--
-- يُشغَّل عبر run_bookings_inventory.ps1 -Mode Pg (يمرّر out_dir ويُضيف BOM لكل CSV):
--   psql -X -q -h <host> -p <port> -U <user> -d <db> -v ON_ERROR_STOP=1 -v out_dir=<مجلد> -f bookings_inventory_pg.sql
-- كل شيء داخل BEGIN READ ONLY: أي INSERT/UPDATE/DDL (حتى CREATE TEMP TABLE AS) يفشل.
-- الكتابة الوحيدة ملفات الإخراج عبر \o على جهاز المشغّل.
-- التواريخ UTC. الأعمدة والجداول نفسها كما في lib/data/database/tables.
\set ON_ERROR_STOP on
\encoding UTF8
\pset pager off

BEGIN READ ONLY;
SET LOCAL TIME ZONE 'UTC';

SELECT (current_setting('transaction_read_only') = 'on') AS ro \gset
\if :ro
\else
  \echo 'رُفض التشغيل: المعاملة ليست للقراءة فقط'
  \quit 3
\endif

-- ── الملفات الخام (كل أعمدة الجدول + أسماء العميل/الخدمة/المورد/الطاولة) ──
\set f :out_dir '/bookings.csv'
\o :f
COPY (SELECT t.*, p.name AS party_name, p.phone AS party_phone, s.name AS service_name, r.name AS resource_name
      FROM bookings t
      LEFT JOIN parties p ON p.id = t.party_id
      LEFT JOIN booking_services s ON s.id = t.service_id
      LEFT JOIN booking_resources r ON r.id = t.resource_id
      ORDER BY t.id) TO STDOUT WITH (FORMAT csv, HEADER true);
\o

\set f :out_dir '/booking_services.csv'
\o :f
COPY (SELECT t.*, pr.name AS product_name FROM booking_services t
      LEFT JOIN products pr ON pr.id = t.product_id ORDER BY t.id) TO STDOUT WITH (FORMAT csv, HEADER true);
\o

\set f :out_dir '/booking_resources.csv'
\o :f
COPY (SELECT t.* FROM booking_resources t ORDER BY t.id) TO STDOUT WITH (FORMAT csv, HEADER true);
\o

\set f :out_dir '/booking_reminders.csv'
\o :f
COPY (SELECT t.*, b.customer_name, b.customer_phone, sv.name AS service_name
      FROM booking_reminders t
      LEFT JOIN bookings b ON b.id = t.booking_id
      LEFT JOIN booking_services sv ON sv.id = b.service_id
      ORDER BY t.id) TO STDOUT WITH (FORMAT csv, HEADER true);
\o

\set f :out_dir '/table_reservations.csv'
\o :f
COPY (SELECT t.*, rt.name AS table_name, pp.name AS party_name
      FROM table_reservations t
      LEFT JOIN restaurant_tables rt ON rt.id = t.table_id
      LEFT JOIN parties pp ON pp.id = t.party_id
      ORDER BY t.id) TO STDOUT WITH (FORMAT csv, HEADER true);
\o

-- ── العرابين المحتجزة: الشرط نفسه أياً كانت حالة الحجز (الملغى قد يحمل عربوناً) ──
-- المقطعان held وvouchers يتكرران في الاستعلامين التاليين عمداً: لا جداول مؤقتة لأن
-- CREATE TABLE AS مرفوض داخل BEGIN READ ONLY حتى للمؤقتة. سند القبض لا عمود يربطه بالحجز،
-- فيُطابَق بالوصف «عربون حجز #<id>» + party_id.
\set f :out_dir '/held_deposits.csv'
\o :f
COPY (
  WITH held AS (
    SELECT b.id AS booking_id, b.global_id, b.party_id,
           COALESCE(p.name, b.customer_name) AS customer_name,
           COALESCE(p.phone, b.customer_phone) AS customer_phone,
           b.deposit_amount AS amount, b.status AS booking_status,
           to_char(b.starts_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') AS starts_at,
           b.deposit_status
    FROM bookings b LEFT JOIN parties p ON p.id = b.party_id
    WHERE b.deposit_amount > 0 AND b.deposit_status = 'held' AND b.invoice_id IS NULL AND b.deleted_at IS NULL
  ), vouchers AS (
    SELECT s.id, s.voucher_number, s.party_id, s.amount,
           ((regexp_match(s.description, '^عربون حجز #(\d+)(?:\s|$)'))[1])::int AS booking_id
    FROM safe_transactions s WHERE s.category = 'booking_deposit' AND s.deleted_at IS NULL
  ), strict AS (
    SELECT h.booking_id, count(v.id) AS n, min(v.id) AS vid
    FROM held h LEFT JOIN vouchers v ON v.booking_id = h.booking_id
         AND v.party_id IS NOT DISTINCT FROM h.party_id AND abs(v.amount - h.amount) < 0.005
    GROUP BY h.booking_id
  )
  SELECT h.booking_id, h.global_id, h.party_id, h.customer_name, h.customer_phone, h.amount,
         h.booking_status, h.starts_at, h.deposit_status,
         ex.voucher_number, ex.id AS voucher_id, ex.amount AS voucher_amount,
         CASE WHEN s.n = 1 THEN 'دقيقة' ELSE 'ملتبسة' END AS match,
         CASE WHEN s.n = 1 THEN ''
              WHEN NOT EXISTS (SELECT 1 FROM vouchers v WHERE v.booking_id = h.booking_id)
              THEN 'لا سند وصفه «عربون حجز #' || h.booking_id || '»'
                   || COALESCE((SELECT '؛ مرشَّح بالعميل والمبلغ: ' || string_agg(v.voucher_number, ' | ')
                                FROM vouchers v WHERE h.party_id IS NOT NULL AND v.party_id = h.party_id
                                AND abs(v.amount - h.amount) < 0.005), '')
              ELSE 'أكثر من سند أو العميل/المبلغ يختلف: '
                   || (SELECT string_agg(v.voucher_number, ' | ') FROM vouchers v WHERE v.booking_id = h.booking_id)
         END AS match_note
  FROM held h
  JOIN strict s ON s.booking_id = h.booking_id
  LEFT JOIN vouchers ex ON s.n = 1 AND ex.id = s.vid
  ORDER BY h.booking_id
) TO STDOUT WITH (FORMAT csv, HEADER true);
\o

-- ── كل سطور الحساب 2134 بترتيب التاريخ (لتفسير أي فرق سطراً سطراً) ──
\set f :out_dir '/reconciliation_2134.csv'
\o :f
COPY (
  SELECT e.entry_number, to_char(e.entry_date AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') AS entry_date,
         e.description, e.reference_type, e.reference_id, l.debit, l.credit,
         round((sum(l.credit - l.debit) OVER (ORDER BY e.entry_date, e.id, l.id))::numeric, 2) AS running_credit_balance
  FROM journal_entry_lines l
  JOIN journal_entries e ON e.id = l.entry_id
  JOIN accounts a ON a.id = l.account_id
  WHERE a.code = '2134' AND a.deleted_at IS NULL AND e.is_posted AND NOT e.is_deleted AND e.deleted_at IS NULL
  ORDER BY e.entry_date, e.id, l.id
) TO STDOUT WITH (FORMAT csv, HEADER true);
\o

-- ── summary.md: استعلام واحد مرتّب بـ(o, s) ──
\set f :out_dir '/summary.md'
\o :f
\pset tuples_only on
\pset format unaligned
WITH held AS (
  SELECT b.id AS booking_id, b.party_id, b.deposit_amount AS amount
  FROM bookings b
  WHERE b.deposit_amount > 0 AND b.deposit_status = 'held' AND b.invoice_id IS NULL AND b.deleted_at IS NULL
), vouchers AS (
  SELECT s.id, s.voucher_number, s.party_id, s.amount,
         ((regexp_match(s.description, '^عربون حجز #(\d+)(?:\s|$)'))[1])::int AS booking_id
  FROM safe_transactions s WHERE s.category = 'booking_deposit' AND s.deleted_at IS NULL
), strict AS (
  SELECT h.booking_id, count(v.id) AS n
  FROM held h LEFT JOIN vouchers v ON v.booking_id = h.booking_id
       AND v.party_id IS NOT DISTINCT FROM h.party_id AND abs(v.amount - h.amount) < 0.005
  GROUP BY h.booking_id
), l2134 AS (
  SELECT coalesce(sum(l.credit - l.debit), 0) AS bal, count(DISTINCT a.id) AS accounts
  FROM accounts a
  LEFT JOIN journal_entry_lines l ON l.account_id = a.id
  LEFT JOIN journal_entries e ON e.id = l.entry_id AND e.is_posted AND NOT e.is_deleted AND e.deleted_at IS NULL
  WHERE a.code = '2134' AND a.deleted_at IS NULL AND (l.id IS NULL OR e.id IS NOT NULL)
), lines(o, s, line) AS (
  SELECT 1, 0, '# جرد الحجوزات والعرابين المحتجزة (PostgreSQL)'
  UNION ALL SELECT 1, 1, ''
  UNION ALL SELECT 1, 2, '- القاعدة: ' || current_database() || ' — الخادم ' || current_setting('server_version')
  UNION ALL SELECT 1, 3, '- وقت الجرد (UTC): ' || to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
  UNION ALL SELECT 1, 4, '- المعاملة للقراءة فقط (transaction_read_only): ' || current_setting('transaction_read_only')
  UNION ALL SELECT 1, 5, '- لا بصمة ملف في PostgreSQL: احفظ نسخة `pg_dump` قبل الترقية (scripts/backup_postgres.ps1).'
  UNION ALL SELECT 1, 6, ''
  UNION ALL SELECT 2, 0, '## أعداد الصفوف'
  UNION ALL SELECT 2, 1, ''
  UNION ALL SELECT 2, 2, '| الجدول | كل الصفوف | غير المحذوفة |'
  UNION ALL SELECT 2, 3, '|---|---|---|'
  UNION ALL SELECT 2, 4, '| bookings | ' || count(*) || ' | ' || count(*) FILTER (WHERE deleted_at IS NULL) || ' |' FROM bookings
  UNION ALL SELECT 2, 5, '| booking_services | ' || count(*) || ' | ' || count(*) FILTER (WHERE deleted_at IS NULL) || ' |' FROM booking_services
  UNION ALL SELECT 2, 6, '| booking_resources | ' || count(*) || ' | ' || count(*) FILTER (WHERE deleted_at IS NULL) || ' |' FROM booking_resources
  UNION ALL SELECT 2, 7, '| booking_reminders | ' || count(*) || ' | ' || count(*) FILTER (WHERE deleted_at IS NULL) || ' |' FROM booking_reminders
  UNION ALL SELECT 2, 8, '| table_reservations | ' || count(*) || ' | ' || count(*) FILTER (WHERE deleted_at IS NULL) || ' |' FROM table_reservations
  UNION ALL SELECT 2, 9, '| restaurant_tables | ' || count(*) || ' | ' || count(*) FILTER (WHERE deleted_at IS NULL) || ' |' FROM restaurant_tables
  UNION ALL SELECT 3, 0, ''
  UNION ALL SELECT 3, 1, '## العرابين المحتجزة مقابل الحساب 2134'
  UNION ALL SELECT 3, 2, ''
  UNION ALL SELECT 3, 3, '- العرابين المحتجزة (عدد): ' || count(*) FROM held
  UNION ALL SELECT 3, 4, '- مجموع العرابين المحتجزة: ' || to_char(coalesce(sum(amount), 0), 'FM999999999990.00') FROM held
  UNION ALL SELECT 3, 5, CASE WHEN accounts = 0 THEN '- رصيد الحساب 2134 من القيود: غير متاح (الحساب 2134 غير موجود)'
                              ELSE '- رصيد الحساب 2134 من القيود: ' || to_char(bal, 'FM999999999990.00') END FROM l2134
  UNION ALL SELECT 3, 6, '- الفرق (2134 − المحتجزة): ' || to_char((SELECT bal FROM l2134) - coalesce((SELECT sum(amount) FROM held), 0), 'FM999999999990.00')
  UNION ALL SELECT 3, 7, '- مطابقة السند: دقيقة ' || count(*) FILTER (WHERE n = 1) || '، ملتبسة ' || count(*) FILTER (WHERE n <> 1) FROM strict
  UNION ALL SELECT 3, 8, '- عند فرق غير صفر راجع `reconciliation_2134.csv` و`held_deposits.csv`؛ الحساب 2134 قد يحمل دفعات مقدمة غير عرابين.'
  UNION ALL SELECT 4, 0, ''
  UNION ALL SELECT 4, 1, '## فرق كشف العميل و`parties.balance`'
  UNION ALL SELECT 4, 2, ''
  UNION ALL SELECT 4, 3, 'سند العربون يُنشأ بـ`skipPartyBalance: true`: الكشف يُظهر الدائن مبكراً و`parties.balance` لا يتحرك حتى تطبيق العربون. المتوقع لكل عميل (الكشف − الرصيد) = −(المحتجز). الأداة لا تُعيد حساب الكشف.'
  UNION ALL SELECT 4, 4, ''
  UNION ALL SELECT 4, 5, '| party_id | العميل | parties.balance | مجموع سندات العربون | المطبَّق على فواتير | المحتجز | الفرق المتوقع (الكشف − الرصيد) |'
  UNION ALL SELECT 4, 6, '|---|---|---|---|---|---|---|'
  UNION ALL SELECT 4, 10 + p.id::int,
         '| ' || p.id || ' | ' || replace(p.name, '|', '\|') || ' | ' || to_char(p.balance, 'FM999999999990.00')
         || ' | ' || to_char(coalesce((SELECT sum(v.amount) FROM vouchers v WHERE v.party_id = p.id), 0), 'FM999999999990.00')
         || ' | ' || to_char(coalesce((SELECT sum(b.deposit_amount) FROM bookings b WHERE b.party_id = p.id AND b.deposit_amount > 0
                                        AND b.invoice_id IS NOT NULL AND b.deleted_at IS NULL), 0), 'FM999999999990.00')
         || ' | ' || to_char(h.s, 'FM999999999990.00') || ' | ' || to_char(-h.s, 'FM999999999990.00') || ' |'
    FROM (SELECT party_id, sum(amount) AS s FROM held WHERE party_id IS NOT NULL GROUP BY party_id) h
    JOIN parties p ON p.id = h.party_id
  UNION ALL SELECT 5, 0, ''
  UNION ALL SELECT 5, 1, '## حجوزات المواعيد'
  UNION ALL SELECT 5, 2, ''
  UNION ALL SELECT 5, 3, '- الحجوزات المستقبلية غير الملغاة: ' || count(*) FROM bookings
    WHERE starts_at > now() AND status <> 'cancelled' AND deleted_at IS NULL
  UNION ALL SELECT 5, 10 + (row_number() OVER (ORDER BY starts_at))::int,
         '  - #' || id || ' ' || replace(customer_name, '|', '\|') || ' — '
         || to_char(starts_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') || ' — ' || status
         || ' — عربون ' || to_char(deposit_amount, 'FM999999999990.00')
    FROM bookings WHERE starts_at > now() AND status <> 'cancelled' AND deleted_at IS NULL
  UNION ALL SELECT 6, 0, ''
  UNION ALL SELECT 6, 1, '## الطاولات والفواتير'
  UNION ALL SELECT 6, 2, ''
  UNION ALL SELECT 6, 3, '- الطاولات بحالة reserved: ' || count(*) FROM restaurant_tables WHERE status = 'reserved' AND deleted_at IS NULL
  UNION ALL SELECT 6, 10 + id::int, '  - #' || id || ' ' || name FROM restaurant_tables WHERE status = 'reserved' AND deleted_at IS NULL
  UNION ALL SELECT 7, 0, '- حجوزات الطاولات المعلّقة أو المؤكدة (pending/confirmed): ' || count(*)
    FROM table_reservations WHERE status IN ('pending', 'confirmed') AND deleted_at IS NULL
  UNION ALL SELECT 7, 1, '- فواتير status=''booked'': ' || count(*) FROM sales_invoices WHERE status = 'booked' AND NOT is_deleted AND deleted_at IS NULL
  UNION ALL SELECT 7, 10 + id::int, '  - #' || id || ' ' || invoice_number || ' — عميل ' || coalesce(customer_id::text, '—')
         || ' — الإجمالي ' || to_char(total, 'FM999999999990.00') || ' — المدفوع ' || to_char(paid, 'FM999999999990.00')
    FROM sales_invoices WHERE status = 'booked' AND NOT is_deleted AND deleted_at IS NULL
)
SELECT line FROM lines ORDER BY o, s;
\o
\pset tuples_only off
\pset format aligned

ROLLBACK;
