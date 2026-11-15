\set ON_ERROR_STOP on
-- Read-only assertions for the observed 20261115_0947 phone journeys.
SELECT id, invoice_number, global_id, payment_method, total, paid, cash_paid
FROM sales_invoices ORDER BY id;
SELECT id, user_id, status, opening_balance, expected_cash, actual_cash FROM shifts;
SELECT product_id, warehouse_id, quantity FROM inventory_balances;
SELECT e.id, e.reference_type, e.reference_id, sum(l.debit) debit, sum(l.credit) credit
FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id
GROUP BY e.id,e.reference_type,e.reference_id ORDER BY e.id;
DO $$
BEGIN
  IF (SELECT count(*) FROM sales_invoices) <> 3 THEN
    RAISE EXCEPTION 'Expected exactly three observed phone cash sales';
  END IF;
  IF (SELECT count(DISTINCT global_id) FROM sales_invoices) <> 3 THEN
    RAISE EXCEPTION 'Repeated phone sale global ID';
  END IF;
  IF (SELECT sum(total) FROM sales_invoices) <> 30 THEN
    RAISE EXCEPTION 'Expected phone cash sales total 30';
  END IF;
  IF (SELECT quantity FROM inventory_balances WHERE product_id=1 AND warehouse_id=1) <> 97 THEN
    RAISE EXCEPTION 'Expected stock 100 minus three sales';
  END IF;
  IF EXISTS (SELECT e.id FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id
      GROUP BY e.id HAVING abs(sum(l.debit)-sum(l.credit)) > 0.000001) THEN
    RAISE EXCEPTION 'Unbalanced journal entry';
  END IF;
  IF (SELECT count(*) FROM journal_entries WHERE reference_type='sale') <> 3 THEN
    RAISE EXCEPTION 'Expected one journal entry per sale';
  END IF;
END $$;
