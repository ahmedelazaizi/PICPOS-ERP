# M1 POS cash tender contract

Endpoint: `POST /api/m1/pos/sales` (paired phone POS device).

For a cash sale, send optional numeric `tendered` in JOD (three decimal places). For `mixed`, it represents the amount physically tendered for the cash portion; the due amount is the amount of the `cash` payment part. The legacy behavior is unchanged when omitted. `change` may be sent by older/newer clients but is stripped from the body before `postSale` and never trusted or used by the server.

The cash due is computed on the server (`resolveM1Tender` in `lib/services/api/m1_cash_tender_guard.dart`):

- `cash` ⇒ due = `paid`. If `cashAmount` is sent and differs from `paid` (±0.005) with `tendered` present ⇒ `invalid_cash_tender` (e.g. `cashAmount: 0`).
- `mixed` ⇒ requires a `cash` part with amount > 0, otherwise `invalid_cash_tender` (card+click mixed with `tendered` is rejected).
- Any other method with `tendered` ⇒ `invalid_cash_tender`.

The server rejects an invalid/negative/absurd tender (`tendered > 10×due + 100`, or > 1e9) with `422 {"error":"invalid_cash_tender","field":"tendered"}` and rejects tender below the cash due with `422 {"error":"cash_tender_below_due","field":"tendered"}`. Arithmetic is done in integer fils, so `change` is never `-0.001`. On success, `receipt.tendered` / `receipt.change` come from the **stored** tag (see Retry below), or — for an exact payment, where no tag is stored — from this (new) request as `tendered = due`, `change = 0`. These keys are omitted when `tendered` was omitted.

**Paid cap (م-٦).** `createSalesInvoice` does not clamp `paid`, so M1 now rejects a non-return sale with `paid > canonical total + 0.005` as `422 {"error":"validation_failed","field":"paid","code":"paid_exceeds_total"}`. A client that mistakenly sends `paid = tendered` can no longer push the tender into the ledger/safe/shift.

**Retry / idempotency (م-٥).** If an invoice with the same `globalId` already exists, `tendered` of the new request is ignored (not validated, not written) and `receipt.tendered/change` are read back from the stored tag. (An idempotency-key cache hit without a matching `globalId` is not detected separately.)

**Tag anti-forgery (ح-١).** The tag is written only by the server/controller. Every client-supplied text that can reach `notes` is scrubbed of anything resembling the tag (`CashTenderTag.scrub`: case-insensitive, unclosed forms, and re-assembled forms, repeated to a fixed point): `notes`, `adhocCustomerName/Phone/Note`, `orderNote`, `adhocNote`, `paymentParts[].reference` — in the M1 route (`scrubClientTenderText`) and again in `_composeSaleNotes` (covers the generic `postSale`). The real tag is carried from the M1 route to `postSale` through `request.context` (`kTrustedCashTenderContextKey`), not through the body, and is appended **last**. `CashTenderTag.parse` accepts exactly one tag located at the end of `notes`, or immediately before the recognized void/exchange suffix; two tags, a tag in the middle, arbitrary text after a tag, or a bare `picpos_cash_tender` token ⇒ `null` and `forReceipt` prints no “received/change” line.

**No tag at zero change (م-٤).** An exact payment (`change == 0`) writes no tag, on both desktop and M1. Raw tags are hidden in `paymentReferences` (stripped) and in the sales report notes block.

`GET /api/m1/pos/invoices/lookup` now also returns `tendered`/`change` from the stored tag (ب-٧).

Example request fragment:

```json
{
  "paymentMethod": "cash",
  "paid": 12.500,
  "cashAmount": 12.500,
  "tendered": 20.000,
  "change": 999.000
}
```

Example response fragment:

```json
{
  "receipt": {
    "paid": 12.5,
    "tendered": 20.0,
    "change": 7.5,
    "remaining": 0.0
  }
}
```

`paid`, `cashAmount`, safe movements, accounting postings, and shift totals remain the amount due (`12.500`), never the tendered amount. The calculated settlement is persisted in the existing invoice `notes` field as `[[picpos_cash_tender:v1:<tendered>:<change>]]`; no database schema change is required. Phone receipt rendering should show “المستلَم” (`tendered`) and “الباقي” (`change`) using three decimal places when those response fields are present.

## Desktop quick-sale receipt (`lib/presentation/pos_picpos`)

Same tag, same format (`CashTenderTag` in `lib/domain/printing/cash_tender_tag.dart` is the single encoder/parser on the desktop side).

- **Capture**: `PosCashTenderingDialog.showTendered` returns the amount typed in the cash dialog (the legacy `show` still returns `true`/`null`). `picpos_pos_checkout.dart` passes it as `processPayment(tendered:)` for pure `cash` sales only.
- **Persist**: `CheckoutController.processCheckout` appends `[[picpos_cash_tender:v1:<tendered>:<change>]]` to the invoice `notes` (` | ` separator, after any cashier/customer note — those notes are first scrubbed with `CashTenderTag.scrub`). `change = tendered − amount due` computed in integer fils (never negative). If `tendered < due`, absurdly large, or not finite, no tag is written; **if `change == 0` no tag is written either**. Return documents (`isReturnDoc`) never get a tag.
- **Print / reprint**: `PrintingServiceImpl.printReceiptOnPrinter` (used by the first print, the reprint buttons and the last-invoice dialog) parses the tag from the saved notes, removes the raw tag, and appends a readable line `المستلَم: 250.000 | الباقي: 50.000` (`Received: … | Change: …` for English invoices) to the notes passed to both the template path and the built-in thermal fallback. When the tag exists, the fallback no longer derives “change” from `paid − total`. Invoices without a tag print exactly as before.
- **Accounting is unchanged**: `paid`, `cashPaid`, journal entries, safe balance and shift closing use the amount due only (covered by `test/integration/pos_desk_cash_tender_test.dart`).
- **Custom templates (م-٢, fixed)**: the template path now receives the *raw* notes and `print_values.dart` resolves from the one tag: `change` ⇒ `tag.change` (fallback `paid − total` when no tag), new `tendered` ⇒ `tag.tendered`, `notes` ⇒ `CashTenderTag.forReceipt(...)` (also the legacy `template_element_content` notes element via `pv.receiptNotesText`), `kitchen_notes` ⇒ tag stripped. So a template with both a `change` element and a notes element prints the **same** number twice, never two different ones. The seeder's built-in `change` element was mapped to `remaining`; it now maps to `change` (stored templates already seeded keep their old mapping until reseeded — no migration written). `tendered` is available as a variable key but is not added to the designer palette.
- **Edit dialogs (م-٣, fixed)**: `PosEditInvoiceDialog` and the sales-invoice edit screen show `CashTenderTag.strip(notes)` in the editable field and keep the tag aside; on save `CashTenderTag.keepAfterEdit` re-appends it only when the financial side is unchanged (payment method and cash/bank amounts, or paid/total/method), otherwise it is dropped; the edited text is scrubbed.
- **Other displays**: the sales-report notes block and M1 `paymentReferences` show the tag-stripped notes.
- **Known limits**: other screens that show raw `notes` still show the tag text if they were not listed above; invoice-creation entry points other than POS checkout / M1 / generic `postSale` (e.g. the sales-invoice screen's create path, sync push of invoices) do not scrub free text — the parse rule (single tag at the end, with only the recognized void/exchange suffix exception) limits the damage but does not remove it. The durable fix remains a dedicated column/table.

## ثغرات أُغلقت

- `CashTenderTag.parse` now recognizes a single valid tag followed by the known void suffix (`[ملغي]`) or exchange-link suffix (`|exch:…|exsale:…` / `|exret:…`). Reprint can therefore restore the received/change line after void or exchange metadata is appended. The suffix is constrained; arbitrary text after a tag remains invalid.
- Invoice-details displays, invoice search, kitchen ticket notes/customer-note derivation, and the sales-invoice GET response strip the raw tag without changing stored notes. The sales-report invoice-print action preserves raw tag data only into the template resolver (which renders the receipt line); the non-template PDF fallback receives readable notes, never the marker.
- The legacy sales-invoice edit field is initialized with stripped notes and uses `keepAfterEdit` on save; the original tag is retained only when paid, total, and payment method remain unchanged.
- Custom-template `change` resolves to the stored tag's change amount, while `notes` resolves through `forReceipt`; when both elements exist they show the same amount, not a stale `paid − total` amount.
