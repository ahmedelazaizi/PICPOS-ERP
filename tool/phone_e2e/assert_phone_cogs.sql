\set ON_ERROR_STOP on
-- DEFECT-063: correct expectation; this must fail on the observed phone sales.
DO $$
DECLARE missing_cost_count integer;
BEGIN
  SELECT count(*) INTO missing_cost_count
  FROM sales_invoice_items i JOIN products p ON p.id=i.product_id
  WHERE p.code='PHONE-A' AND abs(i.cost_price-p.cost_price) > 0.000001;
  IF missing_cost_count > 0 THEN
    RAISE EXCEPTION 'DEFECT-063: % phone sale lines have wrong cost; expected server product cost 6', missing_cost_count;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM sales_invoice_items i JOIN products p ON p.id=i.product_id WHERE p.code='PHONE-A') THEN
    RAISE EXCEPTION 'No phone sales: COGS regression cannot pass without its fixture';
  END IF;
END $$;
