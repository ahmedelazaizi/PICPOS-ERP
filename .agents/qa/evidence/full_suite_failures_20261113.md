# الاختبارات الفاشلة في آخر تشغيل كامل (`D:\qa\full_suite_20261113b.log`)

استُخرجت آلياً (سكربت `failures_extract.py`) من سجل التشغيل: ما انتهى به التشغيل «+16649 ~244 -47» (ناجح 16,649 / متخطى 244 / فاشل 47) خلال 64:54 دقيقة. عدد الفشل المستخرج بالسكربت = 47. السطر المذكور هو سطر التقدم عند أول ظهور لكل فشل. التصنيف (عيب / اختبار متقادم / بيئة) في known_failures_register.md.

## حسب المجلد

| المجلد | عدد |
|---|---|
| `test/unit` | 21 |
| `test/integration` | 10 |
| `test/structural` | 7 |
| `test/e2e_fleet` | 5 |
| `test/e2e` | 2 |
| `loading test/unit` | 1 |
| `test/widget` | 1 |

## حسب الملف

| الملف | عدد |
|---|---|
| `test/integration/sales_void_blocked_by_return_api_test.dart` | 7 |
| `test/e2e_fleet/f02_data_flow_test.dart` | 3 |
| `test/integration/idempotency_delete_test.dart` | 3 |
| `test/unit/go_blockers_printed_totals_sum_test.dart` | 3 |
| `test/e2e/desktop_cloud_e2e_test.dart` | 2 |
| `test/unit/api_handler_perm_gate_grep_test.dart` | 2 |
| `test/unit/numbering_seed_max_and_terminal_collision_test.dart` | 2 |
| `test/unit/picpos_search_controller_fork_test.dart` | 2 |
| `test/unit/print_font_test.dart` | 2 |
| `test/unit/shift_report_print_matches_screen_test.dart` | 2 |
| `test/unit/spec_084b_self_heal_startup_test.dart` | 2 |
| `test/e2e_fleet/f06_mirror_test.dart` | 1 |
| `test/e2e_fleet/f03_offline_test.dart` | 1 |
| `test/structural/dark_mode_guard_test.dart` | 1 |
| `test/structural/no_bare_client_write_submit_test.dart` | 1 |
| `test/structural/i18n_runtime_safety_test.dart` | 1 |
| `test/structural/receipt_no_dangling_labels_test.dart` | 1 |
| `test/structural/report_screens_resolve_branch_scope_test.dart` | 1 |
| `test/structural/sync_coverage_guard_test.dart` | 1 |
| `test/structural/web_entry_scope_test.dart` | 1 |
| `loading test/unit/audit_safe_fixes_test.dart [E]` | 1 |
| `test/unit/cli/admin_flags_test.dart` | 1 |
| `test/unit/go_blockers_tax_rate_unit_mismatch_test.dart` | 1 |
| `test/unit/label_template_page_and_preview_test.dart` | 1 |
| `test/unit/permission_audit_invariants_test.dart` | 1 |
| `test/unit/picpos_pos_money_path_defects_test.dart` | 1 |
| `test/unit/print_pdf_test.dart` | 1 |
| `test/widget/screens_contrast_audit_test.dart` | 1 |

## الأسطر

1. test/e2e/desktop_cloud_e2e_test.dart: (setUpAll) [E]
2. test/e2e/desktop_cloud_e2e_test.dart: (tearDownAll) [E]
3. test/e2e_fleet/f02_data_flow_test.dart: F2.1 the cashier sells: the main stores the invoice once, authored by the cashier, with the device's global id; the accountant collects the rest (additive, deduped) [E]
4. test/e2e_fleet/f02_data_flow_test.dart: F2.2 the accountant (same branch) sees the cashier's invoice after a sync, with the payment applied [E]
5. test/e2e_fleet/f02_data_flow_test.dart: F2.3 the mirror reads ALL branches; a branch device only its own [E]
6. test/e2e_fleet/f06_mirror_test.dart: F6.4 mirror writes: refused honestly without the permission, pushed to the main with it, never kept locally, never queued; offline they are refused [E]
7. test/e2e_fleet/f03_offline_test.dart: F3.4 the main restarts: the outbox replays, idempotently (one invoice, the same global id, no duplicate on a second replay) [E]
8. test/integration/idempotency_delete_test.dart: Fix 3.4 — DELETE Idempotency Double DELETE with same idempotency key (server-side) returns cached response [E]
9. test/integration/idempotency_delete_test.dart: Fix 3.4 — DELETE Idempotency Two distinct invoices deleted with distinct keys each succeed [E]
10. test/integration/idempotency_delete_test.dart: Fix 3.4 — DELETE Idempotency DELETE without idempotency key still succeeds (key is optional) [E]
11. test/integration/sales_void_blocked_by_return_api_test.dart: فاتورة لها مرتجع (الحالة partial_return) → 409 POST /api/sales/void [E]
12. test/integration/sales_void_blocked_by_return_api_test.dart: فاتورة لها مرتجع (الحالة partial_return) → 409 DELETE /api/sales/<id> [E]
13. test/integration/sales_void_blocked_by_return_api_test.dart: فاتورة لها مرتجع (الحالة partial_return) → 409 صف مرتجع مربوط حيّ بالملاحظة والحالة completed → 409 على المسارين [E]
14. test/integration/sales_void_blocked_by_return_api_test.dart: فاتورة لها مرتجع (الحالة partial_return) → 409 إلغاء مستند مرتجع مباشرة → 409 برسالة المستند [E]
15. test/integration/sales_void_blocked_by_return_api_test.dart: بلا مرتجع: السلوك كما كان POST /api/sales/void → 200 والفاتورة ملغاة [E]
16. test/integration/sales_void_blocked_by_return_api_test.dart: بلا مرتجع: السلوك كما كان DELETE /api/sales/<id> → 200 والفاتورة ملغاة [E]
17. test/integration/sales_void_blocked_by_return_api_test.dart: الصندوق الصادر: رد 409 فشل دائم رد الخادم الفعلي (409) يُصنَّف terminal بنصه المُرسَل [E]
18. test/structural/dark_mode_guard_test.dart: presentation surfaces and text use theme-aware colors [E]
19. test/structural/no_bare_client_write_submit_test.dart: مفيش نداء عارٍ جديد لـClientWriteInterceptor في presentation/ و data/ [E]
20. test/structural/i18n_runtime_safety_test.dart: non-UI strings and locale-sensitive finals remain runtime-safe [E]
21. test/structural/receipt_no_dangling_labels_test.dart: دقّةُ المستند مصدرٌ واحدٌ يقرؤه الجدولُ والإجمالياتُ معاً [E]
22. test/structural/report_screens_resolve_branch_scope_test.dart: كل شاشة تقرير بتحلّ branchScopeProvider (عدا خط الأساس الموثَّق) [E]
23. test/structural/sync_coverage_guard_test.dart: لا جدولَ جديدٌ خارجَ المزامنة بلا قرارٍ مكتوب [E]
24. test/structural/web_entry_scope_test.dart: مسار الويب لا يصل إلى شاشات POS/مطبخ/طاولات/ميزان/وردية/طباعة [E]
25. test/unit/api_handler_perm_gate_grep_test.dart: grep-guard: every mutation handler has a per-user gate lib/services/api/api_data_handler.dart [E]
26. test/unit/api_handler_perm_gate_grep_test.dart: grep-guard: every mutation handler has a per-user gate lib/services/api/api_handler.dart [E]
27. loading test/unit/audit_safe_fixes_test.dart [E]
28. test/unit/cli/admin_flags_test.dart: RESET_SETUP_WIZARD env is parsed like the CLI flag [E]
29. test/unit/go_blockers_printed_totals_sum_test.dart: رسمُ التوصيل يبلغ الورقة 🔴 الإيصالُ الحراريُّ يطبع 5.00 — وكان لا يطبعه [E]
30. test/unit/go_blockers_printed_totals_sum_test.dart: رسمُ التوصيل يبلغ الورقة 🔴 فاتورةُ A4 تطبع 5.00 — وكانت لا تطبعه [E]
31. test/unit/go_blockers_printed_totals_sum_test.dart: الرسمُ الصفريُّ لا يلوّث الفاتورةَ العاديّة بلا توصيلٍ لا يظهر سطرُ «رسوم التوصيل» [E]
32. test/unit/go_blockers_tax_rate_unit_mismatch_test.dart: نموذجا PicPos يقرآن المزوّدَ المئويّ المبيعات [E]
33. test/unit/label_template_page_and_preview_test.dart: خطّةُ المعاينة = الخرج: الاسم والسعر والباركود في صناديقها [E]
34. test/unit/numbering_seed_max_and_terminal_collision_test.dart: R4 — two terminals in one branch (server side) R4 fixed: terminals A and B both sending POS-1 get two distinct consecutive server numbers; resend of the 
35. test/unit/numbering_seed_max_and_terminal_collision_test.dart: R4 — two terminals in one branch (server side) a third collision continues from MAX+1 [E]
36. test/unit/permission_audit_invariants_test.dart: UI-only mutating codes never grow beyond the audited baseline [E]
37. test/unit/picpos_search_controller_fork_test.dart: فوركُ متحكّم بحث الباركود ولا تستورد `data/database` — حارسُ الطبقات [E]
38. test/unit/picpos_search_controller_fork_test.dart: فوركُ متحكّم بحث الباركود والخطّافُ موصولٌ: المسحُ يستشير الكميةَ قبل الإضافة [E]
39. test/unit/picpos_pos_money_path_defects_test.dart: SC-1 — ملصق ميزان بنمط السعر لصنف سعره صفر ضابط: بسعر ٧٫٥ الكمية بتطلع صح وإجمالي السطر = المبلغ [E]
40. test/unit/print_font_test.dart: لا Courier في القوالب المبذورة القالبُ (a4/invoice/ar): لا Courier [E]
41. test/unit/print_font_test.dart: لا Courier في القوالب المبذورة القالبُ (a4/invoice/en): لا Courier [E]
42. test/unit/print_pdf_test.dart: حقولُ الفاتورة تصل الورقة الإجماليُّ يصل الورقة عبر قالب الإيصال الحراريّ [E]
43. test/unit/shift_report_print_matches_screen_test.dart: كلُّ بندِ حركةٍ على الشاشة له مفتاحٌ يحلّه القالب [E]
44. test/unit/shift_report_print_matches_screen_test.dart: الآجلُ **خارج** تسوية الخزائن — وإلا فعجزٌ وهميّ [E]
45. test/unit/spec_084b_self_heal_startup_test.dart: Spec 084b — startup hook source pins startup calls RoleGrantPreflightService.grantMissingDefaultsOnce [E]
46. test/unit/spec_084b_self_heal_startup_test.dart: Spec 084b — startup hook source pins self-heal is non-fatal (wrapped in try/catch) [E]
47. test/widget/screens_contrast_audit_test.dart: إعدادات العرض (حوار) — بلا مخالفات تباين (light) [E]
