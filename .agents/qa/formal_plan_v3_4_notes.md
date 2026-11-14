# Formal plan v3.4 — change log (14/11/2026)

Built by editing a copy of v3.3 in place (python-docx); the owner's company stamp and edits were kept. v3.0–v3.3 and the owner-edited backup were not touched.
Output: `D:\qa\delivery-formal\PicPos_Formal_Plan_v3_4.docx` + `.pdf` (31 pages). Script: `D:\qa\delivery-formal\edit_v3_3_to_v3_4.py` (before/after log: `D:\qa\logs\v34_changes.txt`).

## Content applied
- Decision 3 (loyalty redemption at POS) — accountant reply 14/11/2026: points follow the discount system, discount on sales before sales tax. Decision/reason/consequence rewritten; status «معتمد من المحاسب القانوني المحلي — نُفِّذ (بانتظار إعادة اختباركم)»; consequence states 12 automated redemption scenarios and that it is not tested on real devices.
- Removed decision 3 from every "pending tax advisor" sentence (owner-decisions risk bullet, dependency table rows, 6.12). 6.12 now: no section-6 decision pending the accountant; future tax-treatment changes re-confirmed. Credit/debit-note e-invoicing conditions kept as an open information request (not blocking). Auditor sign-off and booking-program commercial decisions kept.
- Item 4 status: added partial-implementation sentence. Items 22, 27, 28 updated per the brief (27 states the set-off limitation honestly).
- Defects: 35 registered, 31 fixed awaiting retest (2 of them partial), 4 open (S3 warehouse costing on issue vouchers; S2 purchase invoice internal number; S2 two-device invoice numbering; S3 payment voucher number). Severity split 6 S1 / 18 S2 / 10 S3 / 1 S4. Counted from the register's table rows 001–031 plus detail sections 032–035.
- Latest full run 14/11/2026: 17,130 passed, 0 failed, 246 skipped (desktop only); history items kept, new item 6 added; sources table and gates G1/G3/G4/G7 updated; report run 266 passed / 0 failed; P0 coverage 119 of 129 (matrix table left as the catalogue baseline, with an explicit update paragraph).
- Version 3.4, date 14/11/2026. M1 (30/11/2026) and RC1 (17/12/2026) unchanged. Risk note added: loyalty remaining items by 25/11, purchase invoice internal number by 26/11 (owner decision: visible number changes), two-device numbering by 30/11; two new rows in the remaining-work table.

## Checks
- Owner-rules regex scan over paragraphs, tables, headers, footers: 0 hits. Same regex over PDF text: 0 hits.
- All changed pages rendered and inspected.
- No secrets in this file.
