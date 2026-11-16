\set ON_ERROR_STOP on
-- Real-phone ROUND 3 only: all seed products cost 6. No synthetic sales.
SELECT id, global_id, invoice_number, total, paid, payment_method FROM sales_invoices ORDER BY id;
SELECT invoice_id, product_id, quantity, cost_price FROM sales_invoice_items ORDER BY invoice_id;
SELECT e.reference_id, a.code, l.account_id, l.debit, l.credit
FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id
JOIN accounts a ON a.id=l.account_id WHERE e.reference_type='sale' ORDER BY e.reference_id,l.id;
SELECT id,name,safe_type,linked_account_id FROM safes ORDER BY id;
CREATE TEMP VIEW phone_round3_sales AS SELECT * FROM sales_invoices WHERE sale_type<>'return';
DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM phone_round3_sales;
  IF n=0 THEN RAISE EXCEPTION 'No phone sales'; END IF;
  IF EXISTS (SELECT global_id FROM sales_invoices GROUP BY global_id HAVING count(*)<>1) THEN
    RAISE EXCEPTION 'Duplicate invoice global_id'; END IF;
  IF EXISTS (SELECT 1 FROM phone_round3_sales WHERE invoice_number !~ '^B1-T1-POS-[0-9]+$') THEN
    RAISE EXCEPTION 'Wrong phone receipt number format'; END IF;
  IF EXISTS (SELECT 1 FROM sales_invoice_items WHERE abs(cost_price-6)>0.000001) THEN
    RAISE EXCEPTION 'Frozen sale cost is not 6'; END IF;
  IF EXISTS (SELECT 1 FROM journal_entries e LEFT JOIN journal_entry_lines l ON l.entry_id=e.id
    GROUP BY e.id HAVING count(l.id)=0 OR abs(sum(l.debit)-sum(l.credit))>0.000001) THEN
    RAISE EXCEPTION 'Missing or unbalanced journal lines'; END IF;
  IF EXISTS (SELECT 1 FROM phone_round3_sales s WHERE
    (SELECT count(*) FROM journal_entries e WHERE e.reference_type='sale' AND e.reference_id=s.id)<>1) THEN
    RAISE EXCEPTION 'Not exactly one sale journal per invoice'; END IF;
  IF EXISTS (SELECT 1 FROM phone_round3_sales s JOIN journal_entries e ON e.reference_id=s.id AND e.reference_type='sale'
    WHERE abs((SELECT coalesce(sum(l.debit),0) FROM journal_entry_lines l JOIN accounts a ON a.id=l.account_id
      WHERE l.entry_id=e.id AND a.code='5211')-(SELECT sum(quantity*6) FROM sales_invoice_items WHERE invoice_id=s.id))>0.000001
    OR abs((SELECT coalesce(sum(l.credit),0) FROM journal_entry_lines l JOIN accounts a ON a.id=l.account_id
      WHERE l.entry_id=e.id AND a.code='1136')-(SELECT sum(quantity*6) FROM sales_invoice_items WHERE invoice_id=s.id))>0.000001) THEN
    RAISE EXCEPTION 'Wrong COGS 5211 Dr / inventory 1136 Cr'; END IF;
  IF EXISTS (SELECT 1 FROM phone_round3_sales s JOIN journal_entries e ON e.reference_id=s.id AND e.reference_type='sale'
    WHERE abs(s.paid-(SELECT coalesce(sum(l.debit),0) FROM journal_entry_lines l WHERE l.entry_id=e.id
      AND l.account_id IN (SELECT linked_account_id FROM safes)))>0.000001) THEN
    RAISE EXCEPTION 'Payment debits do not sum to paid'; END IF;
  -- Deliberately chosen on the phone: cash drawer 1, Click 5, bank/card 6.
  IF EXISTS (SELECT 1 FROM phone_round3_sales s JOIN journal_entries e ON e.reference_id=s.id AND e.reference_type='sale'
    JOIN journal_entry_lines l ON l.entry_id=e.id WHERE l.debit>0 AND l.account_id IN (SELECT linked_account_id FROM safes)
    AND l.account_id NOT IN (SELECT linked_account_id FROM safes WHERE id=CASE s.payment_method
      WHEN 'cash' THEN 1 WHEN 'click' THEN 5 WHEN 'card' THEN 6 WHEN 'transfer' THEN 6 ELSE -1 END)
    AND s.payment_method<>'mixed') THEN
    RAISE EXCEPTION 'Payment posted to wrong receiving safe account'; END IF;
  IF EXISTS (SELECT 1 FROM phone_round3_sales s JOIN journal_entries e ON e.reference_id=s.id AND e.reference_type='sale'
    WHERE s.payment_method='mixed' AND (
      (SELECT coalesce(sum(debit),0) FROM journal_entry_lines WHERE entry_id=e.id AND account_id=(SELECT linked_account_id FROM safes WHERE id=1))<>4 OR
      (SELECT coalesce(sum(debit),0) FROM journal_entry_lines WHERE entry_id=e.id AND account_id=(SELECT linked_account_id FROM safes WHERE id=5))<>6)) THEN
    RAISE EXCEPTION 'Mixed split differs from phone cash=4 / Click=6'; END IF;
  IF (SELECT count(*) FROM sales_invoices WHERE sale_type='return')<>3 THEN
    RAISE EXCEPTION 'Expected exactly three accepted returns; repeated refund must not persist'; END IF;
  IF EXISTS (SELECT 1 FROM sales_invoices s WHERE sale_type='return' AND NOT EXISTS (
    SELECT 1 FROM journal_entries e WHERE e.reference_type='sales_return' AND e.reference_id=s.id
      AND (SELECT coalesce(sum(l.debit),0) FROM journal_entry_lines l JOIN accounts a ON a.id=l.account_id
        WHERE l.entry_id=e.id AND a.code='1136')=(SELECT sum(quantity*6) FROM sales_invoice_items WHERE invoice_id=s.id)
      AND (SELECT coalesce(sum(l.credit),0) FROM journal_entry_lines l JOIN accounts a ON a.id=l.account_id
        WHERE l.entry_id=e.id AND a.code='5211')=(SELECT sum(quantity*6) FROM sales_invoice_items WHERE invoice_id=s.id))) THEN
    RAISE EXCEPTION 'Return journal must reverse frozen cost 6'; END IF;
  RAISE NOTICE 'ROUND3 SALE ASSERT PASS: % real-phone invoices and three returns',n;
END $$;
