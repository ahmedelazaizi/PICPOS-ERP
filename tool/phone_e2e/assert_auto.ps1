param([string[]]$Journeys=@('cash','card','click','transfer','mixed','return','arabic'),
  [long]$AfterInvoiceId=0, [string]$OutputPath,
  [string]$Psql='C:\Program Files\PostgreSQL\18\bin\psql.exe')
$ErrorActionPreference='Stop'
. "$PSScriptRoot\ui.ps1"
$selected=@($Journeys | ForEach-Object { $_.Split(',') })
$methods=@('cash','card','click','transfer','mixed' | Where-Object { $_ -in $selected })
Assert-Sql -Name 'qa-database' -Query 'SELECT current_database()' -Expected $(if ($env:PHONE_QA_DB) { $env:PHONE_QA_DB } else { 'picpos_qa_phoneauto' }) -OutputPath $OutputPath -Psql $Psql
if ($methods.Count) {
  $scope="id > $AfterInvoiceId AND sale_type <> 'return'"
  Assert-Sql -Name 'sale-count' -Query "SELECT count(*) FROM sales_invoices WHERE $scope" -Expected "$($methods.Count)" -OutputPath $OutputPath -Psql $Psql
  foreach ($method in $methods) {
    Assert-Sql -Name "payment-$method" -Query "SELECT count(*) FROM sales_invoices WHERE $scope AND payment_method='$method' AND abs(total-10)<0.000001 AND abs(paid-10)<0.000001" -Expected '1' -OutputPath $OutputPath -Psql $Psql
  }
  foreach ($method in @('click','transfer','mixed' | Where-Object { $_ -in $methods })) {
    Assert-Sql -Name "reference-$method" -Query "SELECT count(*) FROM sales_invoices WHERE $scope AND payment_method='$method' AND notes LIKE '%AUTO-$method%'" -Expected '1' -OutputPath $OutputPath -Psql $Psql
  }
  Assert-Sql -Name 'receipt-format' -Query "SELECT count(*) FROM sales_invoices WHERE $scope AND invoice_number !~ '^B1-T[1-9][0-9]*-POS-[1-9][0-9]*$'" -Expected '0' -OutputPath $OutputPath -Psql $Psql
  Assert-Sql -Name 'unique-receipts' -Query "SELECT count(*) FROM (SELECT invoice_number FROM sales_invoices WHERE $scope GROUP BY invoice_number HAVING count(*)<>1) duplicates" -Expected '0' -OutputPath $OutputPath -Psql $Psql
  foreach ($method in @('card','transfer','click' | Where-Object { $_ -in $methods })) {
    $safeName=$(if ($method -eq 'click') { 'Phone QA CLICK' } else { 'Phone QA BANK' })
    Assert-Sql -Name "receiving-safe-$method" -Query "SELECT count(*) FROM sales_invoices s WHERE s.id>$AfterInvoiceId AND s.sale_type<>'return' AND s.payment_method='$method' AND EXISTS (SELECT 1 FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id=e.id JOIN safes f ON f.linked_account_id=l.account_id WHERE e.reference_type='sale' AND e.reference_id=s.id AND f.name='$safeName' AND abs(l.debit-10)<0.000001)" -Expected '1' -OutputPath $OutputPath -Psql $Psql
  }
  Assert-Sql -Name 'frozen-cost-and-quantity' -Query "SELECT count(*) FROM sales_invoice_items i JOIN sales_invoices s ON s.id=i.invoice_id WHERE s.id>$AfterInvoiceId AND s.sale_type<>'return' AND (abs(i.quantity-1)>0.000001 OR abs(i.cost_price-6)>0.000001)" -Expected '0' -OutputPath $OutputPath -Psql $Psql
  Assert-Sql -Name 'one-journal-per-sale' -Query "SELECT count(*) FROM sales_invoices s WHERE s.id>$AfterInvoiceId AND s.sale_type<>'return' AND (SELECT count(*) FROM journal_entries e WHERE e.reference_type='sale' AND e.reference_id=s.id)<>1" -Expected '0' -OutputPath $OutputPath -Psql $Psql
  Assert-Sql -Name 'sale-cogs-6' -Query "SELECT count(*) FROM sales_invoices s WHERE s.id>$AfterInvoiceId AND s.sale_type<>'return' AND NOT EXISTS (SELECT 1 FROM journal_entries e WHERE e.reference_type='sale' AND e.reference_id=s.id AND (SELECT coalesce(sum(l.debit),0) FROM journal_entry_lines l JOIN accounts a ON a.id=l.account_id WHERE l.entry_id=e.id AND a.code='5211')=6 AND (SELECT coalesce(sum(l.credit),0) FROM journal_entry_lines l JOIN accounts a ON a.id=l.account_id WHERE l.entry_id=e.id AND a.code='1136')=6)" -Expected '0' -OutputPath $OutputPath -Psql $Psql
  Assert-Sql -Name 'balanced-journals' -Query "SELECT count(*) FROM (SELECT e.id FROM journal_entries e LEFT JOIN journal_entry_lines l ON l.entry_id=e.id WHERE e.reference_id IN (SELECT id FROM sales_invoices WHERE id>$AfterInvoiceId) AND e.reference_type IN ('sale','sales_return') GROUP BY e.id HAVING count(l.id)=0 OR abs(sum(l.debit)-sum(l.credit))>0.000001) bad" -Expected '0' -OutputPath $OutputPath -Psql $Psql
  if ('mixed' -in $methods) {
    Assert-Sql -Name 'mixed-4-cash-6-click' -Query "SELECT count(*) FROM sales_invoices WHERE $scope AND payment_method='mixed' AND abs(cash_paid-4)<0.000001 AND abs(click_paid-6)<0.000001 AND abs(bank_paid)<0.000001" -Expected '1' -OutputPath $OutputPath -Psql $Psql
  }
}
if ('trial' -in $selected) {
  Assert-Sql -Name 'trial-exactly-50-invoices' -Query "SELECT count(*) FROM sales_invoices WHERE id>$AfterInvoiceId AND sale_type<>'return'" -Expected '50' -OutputPath $OutputPath -Psql $Psql
  Assert-Sql -Name 'trial-no-51st-journal' -Query "SELECT count(*) FROM journal_entries e WHERE e.reference_type='sale' AND e.reference_id>$AfterInvoiceId AND e.reference_id NOT IN (SELECT id FROM sales_invoices)" -Expected '0' -OutputPath $OutputPath -Psql $Psql
}
if ('credit' -in $selected) {
  # The refused credit sale (and its cancelled approval) must store nothing.
  Assert-Sql -Name 'credit-refused-nothing-stored' -Query "SELECT count(*) FROM sales_invoices WHERE id>$AfterInvoiceId AND payment_method='credit'" -Expected '0' -OutputPath $OutputPath -Psql $Psql
}
if ('return' -in $selected) {
  Assert-Sql -Name 'one-return' -Query "SELECT count(*) FROM sales_invoices WHERE id>$AfterInvoiceId AND sale_type='return' AND abs(total-10)<0.000001" -Expected '1' -OutputPath $OutputPath -Psql $Psql
  Assert-Sql -Name 'return-reverses-cogs' -Query "SELECT count(*) FROM sales_invoices s WHERE s.id>$AfterInvoiceId AND s.sale_type='return' AND EXISTS (SELECT 1 FROM journal_entries e WHERE e.reference_type='sales_return' AND e.reference_id=s.id AND (SELECT coalesce(sum(l.debit),0) FROM journal_entry_lines l JOIN accounts a ON a.id=l.account_id WHERE l.entry_id=e.id AND a.code='1136')=6 AND (SELECT coalesce(sum(l.credit),0) FROM journal_entry_lines l JOIN accounts a ON a.id=l.account_id WHERE l.entry_id=e.id AND a.code='5211')=6)" -Expected '1' -OutputPath $OutputPath -Psql $Psql
}
