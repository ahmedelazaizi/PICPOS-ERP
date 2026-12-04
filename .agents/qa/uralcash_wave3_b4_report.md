# تقرير الدفعة B4 من الموجة ع-3 «حذف الكود الميت» (المحاسبة والمالية)

المنفِّذ: Avalon. الأساس: HEAD `c3540141`. لا commit ولا push. سكربتاتي ومخرجاتي خارج المستودع في `D:\qa\wave3_map\`: `b4_set.py` (المجموعة الأولية والنهائية)، `b4_names.py` (مراجع الأسماء)، `b4_codes.py` (الأكواد)، والمخرجات `out\b4_final.json` و`out\b4_names.txt` و`out\b4_gate_results.txt`.

**الخلاصة:** طبّقتُ توجيه المالك حرفياً («وإن وجدتَ وظيفة لا يغطيها الحيّ فأخرج الملف وأبلغ»). فتح التوائم كشف وظائف حقيقية بلا نظير حيّ في خمس مجموعات، فانكمشت المجموعة من **29 ملفاً (12,165 سطراً) إلى 6 ملفات (3,393 سطراً)** هي المحذوفة فعلاً. الباقي (23 ملفاً) أُبقي وسُجّلت عيوبه DEFECT-204..208 لقرار المالك.

## 1. المجموعة

بعد إعادة تشغيل الرسم على HEAD: `files 2583 reach 2315 strong 2307 legacy 544 dead 268 unresolved 0`.

- **الأولية:** 31 ملفاً مسمّاة في التكليف (مفتاح `screens:accounting` ناقص الموازنات الثلاث المجمَّدة + مجلد `commercial_papers/` كله). منها ملفان **حيّان** بالرسم الحديث فأُخرجا: `commercial_papers/paper_status_actions.dart` و`deposit_papers_action.dart` (يستعملهما `cheques_picpos_screen.dart`). فبقي 29 ملفاً (12,165 سطراً). لا ملف في `screens:accounting` خارج البنود سوى الموازنات الثلاث (مجمَّدة، لم تُلمس؛ وتبويب الموازنات في `opex_picpos_screen.dart:169` سليم).
- **أُخرج بسبب وظيفة بلا نظير حيّ (14 ملفاً):** القائمة في §2.
- **أُخرج بالإغلاق (نقطة ثابتة صارمة، 9 ملفات):**

| الملف المُخرَج | السبب |
|---|---|
| `commercial_papers/create_paper_action.dart` و`widgets/{create_paper,deposit_for_collection,endorse_paper,status_change}_dialog.dart` | يستوردها `commercial_papers_screen.dart` (باقٍ) |
| `journal_entry_create_dialog.dart` و`journal_entry_widgets.dart` | `part` من `journal_entries_screen.dart` (باقٍ) |
| `journal_templates_screen.dart` | يستورده `journal_entries_screen.dart` (باقٍ). ويبقى `create_journal_template_dialog.dart` الحيّ |
| `purchase_invoices/widgets/purchase_invoice_form_totals.dart` | يستورده `purchase_invoice_form.dart` (باقٍ) |

لم يُخرَج شيء بسبب `export`. ولم يُلمس أي ملف من `FROZEN_KEEP.txt`.

- **المجموعة النهائية المحذوفة (6 ملفات، 3,393 سطراً، `git rm`):**
  `screens/chart_of_accounts_screen.dart` (642)، `screens/cost_centers_screen.dart` (770)، `screens/general_ledger_screen.dart` (603)، `screens/purchase_invoices_screen.dart` (938)، `screens/purchase_invoices/purchase_invoice_crud.dart` (274، `part`)، `screens/purchase_invoices/purchase_invoice_details.dart` (166، `part`).

## 2. ما أُخرج بسبب وظيفة لا يغطيها الحيّ (والدليل)

فُتح كل ملف وتوأمه (قراءة مفصّلة لكل مجموعة)، ثم أعدتُ التحقق بنفسي بـgrep من كل ادعاء «بلا نظير» قبل الإخراج.

| الملفات المُبقاة | الوظيفة بلا نظير (ملف:سطر في القديم) | التحقق |
|---|---|---|
| `fixed_assets_screen.dart`، `fixed_assets_dialogs.dart` | إعادة تقييم الأصل `revalueAsset` (`fixed_assets_dialogs.dart:1021`)، طباعة سجل الأصول `printFixedAssetsRegister` (`:1382`)، ملخص الأصول `getAssetsSummary` (`:1336`)، تعديل القيمة الدنيا ومركز التكلفة (`:805-974`) | grep: لا مستدعٍ في `lib/presentation` غير الحوار. DEFECT-206 |
| `commercial_papers_screen.dart`، `commercial_papers_dialogs.dart`، `renew_paper_dialog`، `reissue_paper_dialog` (+ توابعها بالإغلاق) | التجديد `renewPaper` (`commercial_papers_dialogs.dart:127-144`)، إعادة الإصدار `reissuePaper` (`:232-249`)، ملخص الأوراق (`:405`)، إلغاء الصادرة، حالة الحافظة، طباعة السند (`commercial_papers_screen.dart:608`) | grep لكل واحدة؛ `cheques_picpos_screen.dart` لا يستدعيها. DEFECT-207 |
| `journal_entries_screen.dart` (+ `journal_entry_create_dialog` و`journal_entry_widgets` و`journal_templates_screen` بالإغلاق) | حارس `branchScopeProvider` (`:129-134,405-410`)، شارة الفرع بكل صف (`:508`)، فرع التصدير وسجل `logReportExport` (`:832-846`). الشاشة الحيّة `journal_entries_picpos_screen.dart` لها مرشّح فرع (`:245-251`) لا نطاق أمني | grep `branchScope` في `accounting_picpos`: لا شيء. DEFECT-205 |
| `operational_expenses_screen.dart`، `opex_categories_tab.dart`، `opex_expenses_tab.dart`، `opex_category_edit_dialog.dart`، `opex_record_edit_dialog.dart` | إنشاء/تعديل/حذف فئة المصروف (`opex_categories_tab.dart:13-18,150-207`، `opex_category_edit_dialog.dart:77-94`)، حذف المصروف (`opex_expenses_tab.dart:281`)، مدى التاريخ، نطاق الفرع | grep: `createExpenseCategory`/`deleteExpenseCategory` خارج الدفتر في الحوار القديم و`api_data_expenses.dart:438` فقط. DEFECT-204 |
| `purchase_invoice_form.dart`، `purchase_invoice_items_table.dart` (+ `form_totals` بالإغلاق) | اختيار الصندوق النقدي (`purchase_invoice_form.dart:563-586`؛ الحيّ `safeId: null` `purchases_picpos_crud.dart:385`)، اختيار وحدة الصنف (`purchase_invoice_items_table.dart:82-129`)، تعديل نسبة ضريبة السطر (`:203-224`)، زر «صنف جديد» (`purchase_invoice_form.dart:454`) | grep `getProductUnits`/`AddProductDialog` في `purchases_picpos` و`invoice_form_picpos`: لا شيء. DEFECT-208 |

**ملاحظة على المنهج:** كل هذه الشاشات القديمة غير قابلة للوصول (لا مسار إليها)، فالإبقاء لا يعني أن المستخدم يفقد وظيفة اليوم؛ بل أن الحذف يُنهي إمكانية استعادتها من الكود. والقرار للمالك.

## 3. التحقق لكل ملف محذوف (توأم / grep)

grep بالاسم المجرّد وأسماء الأصناف (من `b4_names.py`) في `lib` و`test` و`tool` و`assets` و`windows` و`.github` و`scripts` و`integration_test` و`packages` و`server` و`mobile`: لا `routeName` ولا خريطة ولا reflection ولا `export` ولا `part` خارج المجموعة. ما بقي بعد الحذف تعليقات تاريخية (§9).

| الملف المحذوف | التوأم الحيّ (ملف:سطر) | ملاحظة |
|---|---|---|
| `chart_of_accounts_screen.dart` | `accounting_picpos/chart_of_accounts_picpos_screen.dart`: إضافة حساب رئيسي `:501-504`، فرعي `:402,719`، تعديل `:726`، حذف `:731`، إخفاء `:732-742`، دفتر الأستاذ `:420`، تصدير/استيراد Excel `:561-566`، طباعة `:551`؛ `coa_dialogs.dart` تبقى (يستوردها `:21` و`financial_statements_picpos_screen.dart:16`) | مغطّاة |
| `cost_centers_screen.dart` | `cost_centers_picpos_screen.dart`: الرصيد `:314`، دفتر المركز `:338-368`، التعطيل `:261-265`، الفروع والمخازن `:511`، الفلتر والبحث `:88-130` | مغطّاة (فُحصت الأسطر بـgrep) |
| `general_ledger_screen.dart` | `general_ledger_picpos_screen.dart`: الطباعة `:127`، Excel `:307`، `getAccountLedger` مع `branchScopeProvider` `:283-291`، مركز التكلفة `:284,460`، الفرع `:170,481` | مغطّاة؛ الفرق الوحيد وسم «(%16)» على بطاقة حساب الضريبة (تجميلي) |
| `purchase_invoices_screen.dart` + `crud` + `details` | `purchases_picpos/screens/purchases_picpos_screen.dart` و`purchases_picpos_crud.dart` و`purchases_picpos_details.dart` و`purchases_invoices_table.dart` و`purchases_filter_bar.dart`: القائمة والفلاتر `F:276-449`، الإنشاء `S:184-223`، التعديل `S:135-181`، الطباعة (`purchasesPrint` `T:661`)، الحذف الجماعي `S:366-387`، الحفظ `C:441-590` | مغطّاة. الوظائف الأربع بلا نظير تخصّ **النموذج** (باقٍ) لا الشاشة |

## 4. جدول الاختبارات

| الاختبار | الإجراء | لماذا | النظير (ملف:سطر) |
|---|---|---|---|
| `structural/coa_panel_replaces_the_dialogs_test.dart` (حارس قاعدة: اللوح يحلّ محلّ الحوارات) | **أُعيد توجيهه** | حالة «`coa_dialogs` تبقى لفرع UralCash» كانت تقرأ الشاشة المحذوفة | صارت تقرأ `coa_dialogs.dart` (`void showAccountLedger(`) وتؤكد أن `chart_of_accounts_picpos_screen.dart` و`financial_statements_picpos_screen.dart` يستوردانها؛ بقية الحالات الثمانية كما هي على PicPos |
| `structural/picpos_permission_parity_test.dart` | **عُدِّل** | حُذفت 4 أزواج أصولها محذوفة: `PurchaseInvoicesScreen` و`ChartOfAccountsScreen` و`CostCentersScreen` و`GeneralLedgerScreen` | 29 ← **25 زوجاً**؛ الشرط `greaterThanOrEqualTo(29)` ← `25` (`:621`) بتعليق (`:614-618`) يشير إلى `picpos_permission_baseline_test`. أزواج `OperationalExpensesScreen` و`JournalEntriesScreen` و`CommercialPapersScreen` و`FixedAssetsScreen` **بقيت** لبقاء أصولها |
| `structural/file_size_baseline.txt` | **عُدِّل** | مدخلان بائتان (`cost_centers_screen` و`purchase_invoices_screen`) | لا سقف رُفع ولا مدخل أُضيف |
| `unit/presentation_db_import_guard_test.dart` | **عُدِّل** | حُذف مدخل `cost_centers_screen.dart` من الـallowlist | — |
| `widget/screens_picpos_theme_contrast_round3_test.dart` | **عُدِّل** | حُذف `cost_centers_screen.dart` من قائمة المسح | بقية القائمة |
| `widget/screens_theme_contrast_round5b_test.dart` | **عُدِّل** | حُذف `purchase_invoices_screen.dart` | بقية القائمة |
| `widget/screens_theme_contrast_round7a_test.dart` | **عُدِّل** | حُذف `chart_of_accounts_screen.dart` | بقية القائمة |
| `structural/journal_balance_single_rule_test`، `manual_journal_sources_test`، `partial_collection_disabled_in_ui_test`، `static/invoice_form_scope_parity_test` | **لم تُعدَّل** | أهدافها (`journal_entry_create_dialog` و`commercial_papers_screen` و`purchase_invoice_form`) **أُبقيت** بسبب الوظائف المفقودة، فالحراس المحاسبية تبقى فعّالة كما هي على ملفاتها | — (البوابة تثبت اخضرارها، §7) |
| `widget/purchase_invoice_branch_scope_test`، `purchase_invoice_form_displayed_total_matches_saved_test`، `purchase_invoice_form_edit_scope_test` | **لم تُعدَّل** | تحرس `PurchaseInvoiceForm` (باقٍ). **نقلها إلى `PicPosInvoiceForm` غير ممكن بالعيّنة نفسها**: الحيّ بلا مزوّد مطلوب، ومنتقي المخازن غير مضيَّق بفرع الجهاز (الحراسة عند الحفظ فقط: `purchases_picpos_crud.dart:475-483` `resolveAssignedWarehouseId`)، والإجمالي المحسوب `picpos_invoice_form.dart:695` ← `picpos_invoice_draft.dart:496`. لذلك لا أكتب نظيراً بنصف الدلالة؛ تُنقل حين يُقرَّر مصير النموذج (DEFECT-208) | — |
| `unit/create_commercial_paper_action_test`، `commercial_paper_p0_cheques_test`، `widget/task_6a_fixed_assets_permission_gates_test` | **لم تُعدَّل** | ملفاتها المستهدفة أُبقيت | — |
| `structural/picpos_permission_baseline_test.dart` | **لم يُعدَّل إطلاقاً** | — | يمرّ ضمن `test/structural` |
| `structural/screenconfig_builds_the_picpos_fork_test.dart:119,128` | لم يُعدَّل | نص اسم صنف في فحص سلبي ودالة نصية خالصة، لا قراءة ملف | — |

لا اختبار حُذف في هذه الدفعة (لا اختبار شاشة قديمة صرف يستورد ملفاً من المجموعة النهائية). `spec_151_e02_*` و`task_6a_distribution_*` ليست في المجموعة.

## 5. الحراس البنيوية وشروط الحجم

- `picpos_permission_parity_test`: شرط الحجم `29 ← 25` (العدد الفعلي) مع تعليق يشير إلى `picpos_permission_baseline_test.dart`؛ لا إضعاف صامت. «الفوركات الخمس» و`_twins` و`_absenceWitness`/`_witnessExempt` لم تتغير (لم يتيتّم كود).
- `file_size_baseline.txt`: مدخلان بائتان حُذفا فقط.
- `dark_mode_guard_test`: لا مدخل للملفات الستة، لم يُعدَّل. `file_size_ratchet`: لم يُرفع سقف.
- `permission_enforcement_registry.dart`: **لم يُلمس** (الحجم كما هو).
- `i18n_*`: لا أثر (الحذف لا يكسر اختبار الترجمة، انظر خريطة الاعتماد §7-ب).

## 6. الأكواد التي قد تتيتّم

`b4_codes.py` على الملفات الستة: كود واحد مذكور هو `purchases_edit`، وله إنفاذ في ملفات باقية (`purchases_picpos_crud.dart:111` و`purchases_picpos_screen.dart:181` و`purchase_update_dao.dart` و`attachment_policy.dart`). **تصحيح لثغرة في السكربت** وجدتها بالفحص اليدوي: تعبيره لا يمسك الشكل الملفوف على سطرين (`PermissionCodes\n.purchasesPrint`)؛ فأعدتُ الفحص بتعبير `PermissionCodes\s*\.\s*` على الملفات الستة: الكودان `purchasesEdit` و`purchasesPrint` وحدهما، وللثاني إنفاذ حيّ `purchases_invoices_table.dart:661` وللأول `purchases_picpos_crud.dart:111`. **لا كود تيتّم ⇒ لا تغيير في `knownUnenforced` ولا `permission_nontoggleable_registry_test`، ولا عيب أكواد.** (الملفات الباقية بعد الإخراج لم تُحذف، فلا أكواد من المصروفات/الأصول/الأوراق/القيود تتأثر.)

## 7. الأوامر ونتائجها

| الأمر | النتيجة |
|---|---|
| `python D:\qa\wave3_map\build_graph.py` (قبل الحذف) | `files 2583 reach 2315 strong 2307 legacy 544 dead 268 unresolved 0` |
| `dart analyze lib` | 0 أخطاء، 0 تحذيرات، 3 معلومات سابقة (`use_build_context_synchronously` ×2 و`use_null_aware_elements`) |
| `dart analyze test` | 0 أخطاء؛ 336 ملاحظة (العدد نفسه الذي سُجِّل في B3: `unused_import` سابقة) |
| `run_full_gate.ps1 -Target test/structural` | `+1017 ~6: All other tests passed` (الستة المتخطّاة `skip` مسمّى سابق) |
| بقية الأهداف (`test/static`، `api_handler_perm_gate_grep_test`، `unit/*permission*`، `presentation_db_import_guard_test`، واختبارات `purchase_invoice*` و`*journal*` و`*fixed_asset*` و`*commercial_paper*` و`*opex*` و`*cost_center*` و`*chart_of_accounts*` و`*general_ledger*` و`screens_*contrast*` و`dark_mode*` وما يتصل بالمشتريات) | **110 هدفاً (ملفاً أو مجلداً) كلها exit=0** (`test/static` `+125`، `api_handler_perm_gate_grep_test` `+12`، `presentation_db_import_guard_test` `+2`، و107 ملف اختبار آخر)؛ القائمة والنتيجة لكل هدف في `D:\qa\wave3_map\out\b4_gate_results.txt` |

## 8. نهايات الأسطر (مقيسة بعدّ البايت 13 على النسخة قبل التعديل ثم بعده)

الشجرة كانت نظيفة، فالقيم قبل التعديل = قيم HEAD، وهي نفسها بعد التعديل (كل التعديلات بأداة التحرير):
- `coa_panel_replaces_the_dialogs_test.dart`: قبل CR=135 LF=135 (CRLF خالص) ← بعد CR=141 LF=141 (CRLF خالص، أُضيفت 6 أسطر).
- `picpos_permission_parity_test.dart`: CR=0 ← CR=0 (LF).
- `file_size_baseline.txt` و`presentation_db_import_guard_test.dart` و`screens_picpos_theme_contrast_round3_test.dart` و`screens_theme_contrast_round5b_test.dart` و`screens_theme_contrast_round7a_test.dart`: CR=0 قبل وبعد (LF).
- `.agents/qa/defects_register.md`: قبل CR=1266 LF=1266 ← بعد CR=1291 LF=1291 (CRLF خالص؛ أُضيفت DEFECT-204..208 في آخره فقط).
- هذا التقرير ملف جديد LF.

## 9. البحث النهائي (إشارات إلى الملفات المحذوفة)

لا استعمال حيّ. المتبقي بعد الحذف:
- تعليقات تاريخية («نسخة من …»/«الأصل») في `lib/presentation/purchases_picpos/screens/{purchases_picpos_crud,purchases_picpos_details,purchases_picpos_screen}.dart` و`screens/sales_invoices_screen.dart:62`. لم ألمسها (ع-3/B7).
- تعليقات في اختبارات: `permission_enforcement_coverage_test.dart:118`، `client_issue_m1_purchase_posting_test.dart:6`، `purchase_edit_opens_the_redesigned_form_test.dart:50`، وتعليقات الاختبارين المعدَّلين (`coa_panel…:75`، `picpos_permission_parity_test.dart:286-287`).
- أسماء أصناف نصوصاً (لا مسارات): `picpos_permission_baseline_test.dart:299-300` (خريطة وصفية، **لم تُعدَّل بقرارك**)، و`screenconfig_builds_the_picpos_fork_test.dart:119,128`.

## 10. ما لم يتحقق

- لم أشغّل الجولة الكاملة `test/` (أشغّلها أنت).
- لم أقارن التوائم سطراً سطراً في الحالات «مغطّاة»؛ اعتمدتُ على قراءة الموجودات وأسطر الاستدعاء، وعدتُ بـgrep إلى ادعاءات «بلا نظير» فقط. فاحتمال وجود وظيفة صغيرة فاتتني في الملفات الستة المحذوفة قائم (التجميلي المعروف: وسم «(%16)»).
- لم أتحقق وقت التشغيل من ظهور التوائم في الشريط الجانبي.
- مدى قابلية وصول المستخدم المقيّد بفروع إلى شاشة القيود الحيّة (DEFECT-205) غير مفحوص.
- لم أفتح قاعدة المالك ولا PG 5432/5433 ولا هاتفاً، ولم أنهِ أي عملية dart.
- `coa_dialogs.dart` فيها الآن `showAddAccountDialog`/`showEditAccountDialog` بلا مستدعٍ (كود ميت جديد داخل ملف حيّ)؛ للتنظيف اللاحق (B7).

## الحالة

المنفَّذ: حذف 6 ملفات (3,393 سطراً) وتعديل 7 ملفات اختبار/خط أساس وتسجيل DEFECT-204..208. المتبقي لقرار المالك: هل تُنقل الوظائف الخمس المجموعات إلى PicPos (فتُحذف الـ23 ملفاً المُبقاة وتُنقل الحراس) أم تُقبل خسارتها (فتُحذف مع تحويل الحراس)، علماً أن حراس المشتريات المالية الثلاثة تستلزم قراراً بمنتقي المخازن في PicPos. لا commit ولا push.
