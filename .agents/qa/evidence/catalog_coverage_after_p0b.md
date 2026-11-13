# تغطية السيناريوهات P0 — قبل/بعد P0-B (محسوبة: tool/qa/coverage_p0.py)

القاعدة: **قبل** = عمود «الآلي» في scenario_catalog.md كما هو (coverage_calc.py). **بعد** = القاعدة نفسها + طبقة `qa_e2e`: معرّف يظهر `[XXX-000]` في اسم test/group داخل `test/qa_e2e/*.dart` ولو في حالة واحدة غير متخطّاة = «مغطى (qa_e2e)»؛ وإن كانت كل حالاته `skip: DEFECT-…` = «محجوب بعيب». «مغطى» تعني وجود اختبار يؤكد أثراً حقيقياً — لا تعني أنه يغطي كل الأوضاع.

| القسم | سيناريوهات | P0 | P0 مغطى (قبل) | P0 جزئي (قبل) | P0 GAP (قبل) | P0 مغطى بعد (كتالوج+qa_e2e) | منها qa_e2e | P0 محجوب بعيب | P0 جزئي بعد | P0 GAP بعد |
|---|---|---|---|---|---|---|---|---|---|---|
| INT | 15 | 9 | 1 | 7 | 1 | 6 | 6 | 0 | 3 | 0 |
| SAL | 20 | 12 | 7 | 5 | 0 | 11 | 4 | 0 | 1 | 0 |
| SIV | 10 | 5 | 5 | 0 | 0 | 5 | 0 | 0 | 0 | 0 |
| QUO | 12 | 5 | 0 | 3 | 2 | 4 | 4 | 0 | 0 | 1 |
| RET | 18 | 10 | 7 | 3 | 0 | 10 | 3 | 0 | 0 | 0 |
| TBL | 10 | 4 | 4 | 0 | 0 | 4 | 0 | 0 | 0 | 0 |
| PUR | 12 | 5 | 3 | 1 | 1 | 5 | 2 | 0 | 0 | 0 |
| PRR | 9 | 6 | 5 | 1 | 0 | 6 | 1 | 0 | 0 | 0 |
| PTY | 12 | 7 | 3 | 2 | 2 | 6 | 3 | 0 | 0 | 1 |
| INV | 10 | 4 | 2 | 2 | 0 | 4 | 2 | 0 | 0 | 0 |
| TRF | 11 | 7 | 3 | 3 | 1 | 6 | 3 | 0 | 0 | 1 |
| CNT | 8 | 2 | 2 | 0 | 0 | 2 | 0 | 0 | 0 | 0 |
| PRD | 12 | 4 | 3 | 0 | 1 | 4 | 1 | 0 | 0 | 0 |
| TRS | 10 | 6 | 4 | 1 | 1 | 6 | 2 | 0 | 0 | 0 |
| SHF | 11 | 6 | 5 | 0 | 1 | 6 | 2 | 0 | 0 | 0 |
| ACC | 12 | 7 | 5 | 2 | 0 | 7 | 2 | 0 | 0 | 0 |
| AST | 3 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| RPT | 12 | 5 | 1 | 1 | 3 | 5 | 4 | 0 | 0 | 0 |
| HR | 8 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| MFG | 11 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| LOY | 8 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| BKG | 8 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| DLV | 8 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| EIN | 8 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| PRN | 10 | 4 | 0 | 3 | 1 | 0 | 0 | 0 | 3 | 1 |
| SEC | 12 | 5 | 3 | 1 | 1 | 4 | 1 | 0 | 0 | 1 |
| SYN | 12 | 4 | 2 | 2 | 0 | 2 | 0 | 0 | 2 | 0 |
| MOB | 13 | 8 | 8 | 0 | 0 | 8 | 0 | 0 | 0 | 0 |
| INS | 10 | 4 | 2 | 2 | 0 | 2 | 0 | 0 | 2 | 0 |
| **المجموع** | **315** | **129** | **75** | **39** | **15** | **113** | **40** | **0** | **11** | **5** |

**ملخص P0 (أقسام بلا INT — مطابق لأرقام coverage_calc.py)**: قبل مغطى 74 / جزئي 32 / GAP 14 من 120؛ بعد مغطى 107 / جزئي 8 / GAP 5.

**مع INT**: قبل مغطى 75 / جزئي 39 / GAP 15 من 129؛ بعد مغطى 113 / جزئي 11 / GAP 5.

## P0 غير المغطّى بعد (partial/GAP)

| المعرّف | الحالة | الآلي (من الكتالوج) |
|---|---|---|
| INT-005 | partial | جزئي: `test/integration/table_merge_checkout_flow_test.dart`، `table_bill_split_persons_flow_test.dart`، `test/unit/table_merge_discount_test.dart` |
| INT-009 | partial | جزئي (غير ملتزم): `test/scenarios/qa_quotation_conversion_test.dart` |
| INT-012 | partial | جزئي: `test/scenarios/sc_n_api_sale_test.dart` (تكرار globalId)، `test/integration/websocket_outbox_drain_test.dart`، `mobile_pos/test/pos_offline_sal |
| SAL-014 | partial | جزئي: اختبارات `task_*_permission_gate`؛ الخادم **GAP** |
| QUO-005 | GAP | GAP |
| PTY-006 | GAP | GAP |
| TRF-009 | GAP | GAP — يدوي |
| PRN-001 | partial | جزئي: `test/helpers/pdf_probe.dart` + اختبارات الإيصال |
| PRN-002 | partial | جزئي |
| PRN-003 | partial | جزئي |
| PRN-004 | GAP | GAP — يدوي على جهاز |
| SEC-004 | GAP | GAP |
| SYN-001 | partial | جزئي: `test/integration/mirror_pair_by_code_client_test.dart` |
| SYN-004 | partial | جزئي: `test/unit/client_issue_m4_outbox_conflict_test.dart` |
| INS-001 | partial | جزئي: `test/widget/first_run/*` — المثبّت GAP (يدوي) |
| INS-003 | partial | جزئي: `test/unit/migration_v173_upgrade_path_test.dart` — **ترقية من قاعدة المختبِر الفعلية GAP** |

## P0 فيها حالة محجوبة بعيب مفتوح (skip: DEFECT-…) — الحالات الأخرى للمعرّف فعّالة

- SAL-004
- QUO-001
- RET-011
- PUR-005
- TRS-008

## معرّفات qa_e2e الفعّالة

ACC-002, ACC-003, INT-001, INT-002, INT-003, INT-004, INT-008, INT-010, INV-003, INV-004, LOY-001, LOY-002, LOY-003, LOY-004, LOY-005, LOY-006, LOY-007, LOY-008, LOY-009, LOY-010, LOY-011, MST-001, MST-002, MST-003, MST-004, MST-005, MST-006, MST-007, MST-008, MST-009, MST-010, MST-011, MST-012, MST-013, MST-014, MST-015, MST-016, PRD-004, PRR-006, PTY-001, PTY-002, PTY-003, PUR-004, PUR-005, QUO-001, QUO-002, QUO-003, QUO-004, RET-004, RET-006, RET-011, RPT-001, RPT-003, RPT-004, RPT-005, SAL-004, SAL-006, SAL-007, SAL-020, SEC-002, SHF-005, SHF-006, TRF-001, TRF-004, TRF-007, TRS-004, TRS-008
