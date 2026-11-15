\set ON_ERROR_STOP on
-- ROUND 2 (DEFECT-063 retest on the real phone). Pass = every PHONE-A sale line
-- carries cost 6, each sale journal has COGS Dr (qty*6) / inventory Cr and is balanced.
DO $$
DECLARE n integer; bad integer;
BEGIN
  SELECT count(*) INTO n FROM sales_invoices;
  IF n < 1 THEN RAISE EXCEPTION 'no sales to assert'; END IF;
  SELECT count(*) INTO bad FROM sales_invoice_items i JOIN products p ON p.id=i.product_id
   WHERE p.code='PHONE-A' AND abs(i.cost_price-6) > 0.000001;
  IF bad > 0 THEN RAISE EXCEPTION 'DEFECT-063 still present: % lines cost<>6', bad; END IF;
  SELECT count(*) INTO bad FROM sales_invoices s
   WHERE NOT EXISTS (
     SELECT 1 FROM journal_entries e
     WHERE e.reference_type='sale' AND e.reference_id=s.id
       AND (SELECT coalesce(sum(l.debit),0) FROM journal_entry_lines l JOIN accounts a ON a.id=l.account_id
             WHERE l.entry_id=e.id AND a.code='5211')
           = (SELECT coalesce(sum(i.quantity*6),0) FROM sales_invoice_items i WHERE i.invoice_id=s.id)
       AND (SELECT coalesce(sum(l.credit),0) FROM journal_entry_lines l JOIN accounts a ON a.id=l.account_id
             WHERE l.entry_id=e.id AND a.code='1136')
           = (SELECT coalesce(sum(i.quantity*6),0) FROM sales_invoice_items i WHERE i.invoice_id=s.id));
  IF bad > 0 THEN RAISE EXCEPTION '% sales lack COGS Dr / inventory Cr = qty*6', bad; END IF;
  IF EXISTS (SELECT 1 FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id
      GROUP BY e.id HAVING abs(sum(l.debit)-sum(l.credit)) > 0.000001) THEN
    RAISE EXCEPTION 'unbalanced journal entry';
  END IF;
  -- stock == sum of ledger movements, and every sold unit has one 'sale' movement
  IF EXISTS (SELECT 1 FROM inventory_balances b WHERE b.quantity <>
      (SELECT coalesce(sum(m.quantity),0) FROM stock_movements m WHERE m.product_id=b.product_id AND m.warehouse_id=b.warehouse_id)) THEN
    RAISE EXCEPTION 'inventory_balances differs from stock_movements';
  END IF;
  IF (SELECT coalesce(-sum(quantity),0) FROM stock_movements WHERE movement_type='sale')
     <> (SELECT coalesce(sum(i.quantity),0) FROM sales_invoice_items i) THEN
    RAISE EXCEPTION 'sale movements differ from invoiced quantity';
  END IF;
  RAISE NOTICE 'ROUND2 COGS ASSERT PASS: % sales', n;
END $$;

