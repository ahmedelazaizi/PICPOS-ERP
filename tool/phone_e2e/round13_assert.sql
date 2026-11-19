\set ON_ERROR_STOP on
-- Round 13 READ-ONLY evidence queries. Run (per DB) with:
--   $env:PGPASSWORD='picpos_test_only'
--   psql -h 127.0.0.1 -p 55432 -U picpos_test -d picpos_qa_phone13 -f tool\phone_e2e\round13_assert.sql
-- Payments / shifts / 093 are in picpos_qa_phone13; the 091 journal rows are in
-- picpos_qa_phone13_admin (use the last section there).
\echo === invoices (payment methods, line discount) ===
SELECT id, invoice_number, sale_type, payment_method, total, paid, cash_paid, discount
FROM sales_invoices ORDER BY id;
\echo === invoice items (093: line discount columns) ===
SELECT * FROM sales_invoice_items ORDER BY id;
\echo === sale journals (debit side by account) ===
SELECT e.reference_id, a.code, a.name, l.debit, l.credit
FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id
JOIN accounts a ON a.id=l.account_id WHERE e.reference_type='sale' ORDER BY e.reference_id, l.id;
\echo === unbalanced journals (must be 0 rows) ===
SELECT e.id FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id
GROUP BY e.id HAVING abs(sum(l.debit)-sum(l.credit))>0.000001;
\echo === shifts (086) ===
SELECT id, user_id, status, closing_method, opening_balance, expected_cash, actual_cash, variance, global_id FROM shifts ORDER BY id;
\echo === lan_paired_devices (086: old device revoked after force close) ===
SELECT * FROM lan_paired_devices ORDER BY 1;
\echo === journal drafts / status (091; meaningful in picpos_qa_phone13_admin) ===
SELECT id, description, status, is_posted, created_by, approved_by, rejected_by, rejection_reason
FROM journal_entries WHERE description LIKE 'PHONE13 %' ORDER BY id;
