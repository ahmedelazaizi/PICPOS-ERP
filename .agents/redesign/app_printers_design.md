# Phone apps ↔ desktop printers ↔ POS terminal binding (design)

Owner request: phone printing must use (a) a printer defined on the desktop system, or (b) a Bluetooth printer paired with the phone; and a paired app must be bound to ONE point of sale (terminal) so printing goes through that terminal's printer setup.

## 1. Findings (HEAD 6bcce982)

**Apps**
- `mobile_pos` (Cashier, kind `pos`): NO printing. Receipt page has a PDF `Printing.layoutPdf` share; Settings «الطابعة» block is a placeholder text. Already depends on `picpos_device`, which exports the whole Bluetooth stack (`PrintService`, `BluetoothThermalTransport`, `Receipt`, `rasterizeReceipt`, `BluetoothPermissionGate`) → `print_bluetooth_thermal` is reachable without a new dependency (it is a *transitive* entry in `mobile_pos/pubspec.lock`). Manifest already has `BLUETOOTH_CONNECT`.
- `mobile` (Van/Rep): own `printing/printer_transport.dart` + `print_service.dart` (ESC/POS over Bluetooth SPP, remembered printer, retry queue). It does not use the LAN pairing (no `deviceKind` anywhere in `mobile/lib`), so it has no scope on `/api/m1/*`.
- `mobile_warehouse` (kind `warehouse`): `printing/label_printer.dart` (`ServiceLabelPrinter` over `picpos_device` Bluetooth) + `printer_settings_page.dart`; Bluetooth only.
- `mobile_admin`: no printing.

**Desktop printers**: table `printers` (`lib/data/database/tables/treasury_settings_tables.dart`): `name, port, ipAddress, portNumber, printerType (thermal=COM | usb | network), purpose (pos_receipt | kitchen | tables | …), isActive, paperWidthMm`. There is NO terminal/branch column. Receipts are sent to `getActivePrinterByPurpose('pos_receipt')` (first active one) in `PrintingServiceImpl.printReceipt`; documents with a template binding go through `resolveDocumentPrinterId` (`template_bindings.printer_id`, branch/locale specific) → `TemplatedInvoiceService.printWithTemplate(printerId:)` → `_TemplatedOutputRoute.resolve` → `PrinterResolver.resolveByPrinter` (system printer by name/port/ip; `null` ⇒ native dialog).

**Terminals**: two unrelated notions exist today.
1. `pos_terminals` (id, name, deviceId, branchId, isActive) — registry of desktop client instances (`ApiTerminalsHandler`, synced to clients).
2. `lan_branch_terminal_codes` (branch_id, `T01`.., device_id) — slot code auto-allocated to a paired `pos` device in `LanPairingService._pairPosDevice` → `_allocateTerminalCode`; stored in `lan_paired_devices.terminal_code`, returned as `terminalCode` in the `/api/pair` answer. It is NOT linked to `pos_terminals`.
`LanPairingService.issuePairingCode(deviceKind, branchId)` has no terminal choice. The auth middleware puts `lanDeviceId/Kind/BranchId` (no terminal) in the request context.

**Today a phone can print**: only a PDF through the phone's own print dialog. Nothing reaches a desktop printer.

## 2. Design (least invasive)

- **Binding** = new nullable column `lan_paired_devices.terminal_id` (raw schema, `ensureLanPairingSchema`, no drift codegen) → `pos_terminals.id`. The picker offers the branch's active `pos_terminals`; «تلقائي» keeps today's behaviour (only `T0x` auto-allocation, `terminal_id` NULL). `terminalCode` allocation is unchanged in both cases.
- **Issuance**: `NetworkService.issueLanPairingCode(..., terminalId)` validates the terminal (active, same branch, kind `pos`) and records the choice for that code in a new part file `lan_pairing_terminal.dart` (an `Expando`-held map, no new field in the service). One line in `_persistAndBuildPosResult` writes `terminal_id` when the phone claims the code. `LanPairingApiHandler` adds `terminalId`/`terminalName` to the `/api/pair` answer.
- **Terminal → printer**: no schema change; setting key `terminal_receipt_printer.<terminalId>` = printer id (`TerminalPrinterAssignment`). Resolution for a device: assigned printer of its terminal (if active) → else the branch default receipt printer (`getActivePrinterByPurpose('pos_receipt')`).
- **Routes** (`routes/api_routes_m1_printing.dart`, part of `ApiHandler`), guarded by `_m1PosScope` (kind `pos`, `pos_access`, branch access): `GET /api/m1/printers`, `POST /api/m1/print/receipt`. `LanDeviceRoutePolicy`: `pos` is a deny-list so it already reaches them; `warehouse` (allow-list) and `mirror` get no new path.
- **Printing on the desktop**: `PrintingServiceImpl.printReceiptOnPrinter(invoiceId, printerId:)` is the former `printReceipt` body (which now delegates), so templates/bindings/QR/logging stay identical. The API handler reaches it through `RemotePrintBridge` (static hook installed by a tiny widget in the desktop app root, which owns the Riverpod container); a headless server (no hook) answers `503 print_unavailable`. The hook refuses a printer that does not resolve to a system printer (`printer_unreachable`) instead of opening a dialog on the desktop.
- **Phone (Cashier)**: `PrintDestination` stored in the Keystore `SecretStore` (`desktop` + printer id/name | `bluetooth` + address/name | `pdf`), Settings «الطباعة» section, receipt page uses it. Bluetooth reuses `picpos_device` `PrintService`.

## 3. Not covered here (see final report)
Van app (no LAN scope), warehouse labels (Bluetooth only), desktop UI to assign a printer to a terminal (setting + helper exist), showing terminal name in the paired-devices list.

## 4. Endpoints (kind `pos`, `pos_access`, branch scope — `_m1PosScope`)

`GET /api/m1/printers` → `{terminal:{id,name}|null, defaultPrinterId, defaultSource:'terminal'|'branch'|null, printers:[{id,name,role:'receipt|kitchen|label|a4|<purpose>',purpose,connectionType:'usb|com|network',paperWidthMm,terminalId,terminalName,isTerminalDefault}]}`. Active printers only; a printer assigned to a terminal of ANOTHER branch is hidden.

`POST /api/m1/print/receipt` body `{documentType:'sales_receipt', invoiceNumber|globalId|invoiceId, printerId?, requestId?}` → `200 {status:'accepted', duplicate, invoiceNumber, printer:{id,name}, printerSource:'terminal|branch|selected'}`; failures `{status:'failed', error, message}`: `404 invoice_not_found | printer_not_found`, `409 no_printer`, `422 unsupported_document`, `502 printer_unreachable | print_failed`, `503 print_unavailable` (headless server). Invoice must belong to the signed-in user and the device's branch (same rule as `/pos/invoices/lookup`). Idempotent per `(device, invoice, requestId)` for 10 min; without `requestId`, a repeat on the same printer within 15 s is a duplicate.

`POST /api/pair` (pos): adds `terminalId`, `terminalName` when the operator bound a terminal.
