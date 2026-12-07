# تقرير الدفعة 3ب من توحيد الصلاحيات — إنهاء الحرفيات المتبقية (صفر تغيير سلوك)

المنفِّذ: Avalon · القاعدة: HEAD `e2e723e5` · لا commit ولا push. لم يُلمس Drift/`database.dart`/`*.g.dart`/`schemaVersion`/`build_runner`/`tool/pg`/`lib/presentation`/`server`/`mobile*` ولا `lib/services/e_invoicing` ولا `lib/core/config` ولا `lib/core/tax` ولا `test/integration_pg`، ولا `file_size_baseline.txt`، ولا قيمة رمز/اسم/رتبة/منحة/فئة/أيقونة، ولا بصمة المصفوفة.

## 1. الخلاصة
- **حُوِّل 719 حرفياً في 7 ملفات** من `lib/core/permissions` إلى مراجع ثوابت، والسلوك مطابق للقطة ما قبل التعديل بايتاً بسطر (§3).
- **بقي بقرار موثّق:** 8 حرفيات تعريف ثوابت، و`role_grant_matrix_v201` (43 تاريخي)، والبذرتان (399 + 70)، وهجرات/بذرة v77 التاريخية (20 + 12) — §5. **البذرتان لم تُشتقّا**: القاعدة الذهبية (§5-ب) مع قياس يثبت أن الاشتقاق يغيّر السلوك.
- DEFECT-254 أُصلح في اختبار التغطية؛ السقف خُفّض من **1297 فعلياً إلى 578** (§6-7).

## 2. جرد الحرفيات قبل/بعد (محلل Dart نفسه المستعمل في الحارس؛ نصوص كاملة غير تعليقية)
| الملف | قبل | بعد | ما فعلت |
|---|---|---|---|
| `role_grant_matrix.dart` | 282 | 0 | `Perm.x` (سبب الحجم أدناه) |
| `permission_categories.dart` | 218 | 0 | `PermissionCodes.x` (+ `WarehousePermissionCodes`/`MirrorPermissionCodes` لـ4 رموز) |
| `web_table_policy.dart` | 96 | 0 | `PermissionCodes.x` |
| `screen_access_resolver.dart` | 72 | 0 | `PermissionCodes.x` |
| `financial_figures_access.dart` | 31 | 0 | `PermissionCodes.x` |
| `permission_enforcement_registry.dart` | 12 | 0 | `PermissionCodes.x` (تقرير الدفعة 3 ذكر 93 خطأً؛ المقيس 12) |
| `permission_master_entries_v201.dart` | 7 | 0 | `PermissionCodes.x` |
| `role_grant_matrix_v201.dart` | 43 | 43 | تاريخي (§5-أ) |
| `warehouse/fiscal/mirror_permission_codes.dart` | 5+2+1 | 5+2+1 | تعرّف الثوابت نفسها |
| `permission_master_entries_mid.dart` | 1 | 1 | مولَّد (لا يُعدّ) |
| المجموع (12 ملفاً) | **770** | **51** | −719 |
| `database_seeder_permissions.dart` | 399 | 399 | بقرار (§5-ب) |
| `database_seeder_postgres.dart` | 70 | 70 | بقرار (§5-ب) |

**لماذا `Perm.x` في `role_grant_matrix`:** الملف 29953 بايت (LF) والسقف 30720 (`file_size_ratchet`، ولا يُسجَّل في الأساس). المقيس بنسخة مؤقتة: `PermissionCodes.x` يوصله إلى 33746 (يفشل)، و`Perm.x` إلى 30445 (ينجح). `Perm` مولَّد من السجل بالمولِّد نفسه وله سابقة في `lib/` (`permission_guard`). **التعليلات (نصف الملف) بقيت تعليقات في مكانها بلا نقل.**
أداة التحويل: `D:\qa\coord\scripts\permunif3b\convert.dart` (محلل Dart بمواضع؛ يستبدل الحرفي الكامل فقط ويضيف الاستيراد).

## 3. لقطة السلوك (الشرط (أ))
- `test/structural/perm_behavior_snapshot_test.dart` + المرجع الملتزَم `test/structural/perm_behavior_snapshot.txt` (2403 سطراً، LF). يلتقط: بصمة المصفوفة (`f5a4e9ae…8c2b`) و`defaultGrants` لكل دور بالترتيب، مجموعات v201، فئات العرض (اسم/أيقونة codePoint+family/لون/تسمية كل رمز بالترتيب)، `knownUnenforced` و`picposParityGaps` و`kV201UnenforcedPermissionCodes`، `WebTablePolicy.rules`، `screenActionCodes` و`strictPermissionScreens` و`screenFigure*Codes`، وما تزرعه **البذرة SQLite فعلاً** (279 صف `permissions` بالمعرّف/الاسم/الفئة، 11 دوراً، 526 منحة بترتيب الإدراج) وما يزرعه **مسار بذرة PG** (`seedInitialDataPostgresAtomic` على محرك SQLite بالذاكرة فوق `role_permissions` فارغ: 372 منحة بالترتيب). لا PG حقيقية ولا 5432/5433.
- أُعيد توليدها بـ`PERM_SNAPSHOT_WRITE=1` **مرة واحدة على الشجرة قبل أي تعديل**، ثم نجحت بلا كتابة مرتين (ثبات). بعد كل التحويلات: **تنجح** (ضمن دفعات §8).
- **mutation:** تبديل مؤقت في `role_grant_matrix.dart` (`Perm.assetsManage` → `Perm.assetsView`) ⇒ فشل اختبارا اللقطة (`fingerprint` صار `3ff793e6…` بدل `f5a4e9ae…`) ثم أُعيد بالبايت: SHA-256 قبل = بعد = `2BDD23797FD8EBD6F6379432D1EDC5A1F8562E79F368C92B4BADA07036802751`.

## 4. تعديلات الأدوات والاختبارات (كل تعديل بسطر)
- `tool/permission_audit.dart` (أضيق ما يلزم): (1) `codesIn` يتعرف على `Perm.x` عبر خريطة اسم←رمز من `perm.dart`؛ (2) `keysOf` يقرأ سطر `Owner.name,` إضافة إلى الحرفي لـ`knownUnenforced`/`picposParityGaps`. **ناتج التدقيق (`renderReport`) قبل/بعد: `fc` بلا فروق** (491 سطراً).
- `test/structural/hr_payroll_nav_wiring_test.dart`: كان يقرأ نص `permission_categories.dart` ويطلب `'code'`؛ صار يقبل الحرفي أو `PermissionCodes.<name>` (الأسماء الستة صريحة). لا تضعيف: يبقى يفشل إن غاب الرمز.
- `test/unit/permission_enforcement_coverage_test.dart` (د): §6.
- `test/structural/permission_literal_guard_test.dart` (و): §7.
- **لم تتغير** الحراس: `pre_gen_permission_codes_freeze` و`picpos_permission_baseline` و`permission_nontoggleable_registry` و`picpos_permission_parity` و`perm_registry_*`. الحارسان `baseline`/`parity` يعدّان الملفات المحوَّلة تعريفاً (مستثناة) أو يقبلان `PermissionCodes.x`، فمرّا بلا تعديل.

## 5. ما بقي بقرار ولماذا
أ) **تاريخي:** `role_grant_matrix_v201` (43)، بذرة v77 (12)، `epoch_3_v119_v133` (20): تعمل على بيانات قبل التوحيد؛ الدفعة 4 تغيّر القيم فيجب أن تبقى بالقديم.
ب) **البذرتان (قاعدة ذهبية)، مقيس:**
  1. ترتيب صفوف `permissions` في بذرة SQLite يخالف `masterList` في **267 موضعاً من 279** (الاشتقاق يغيّر المعرّفات)، و**9 أسماء** و**فئتين** تختلف (`D:\qa\tmp3b\cmp_seed.dart`).
  2. `masterList` يمرّ بـ`tr()` (يتبع اللغة) بينما أسماء البذرة عربية ثابتة.
  3. قوائم أدوار البذرة يقرؤها نصّاً `spec_084_cashier_essential_perms_test`.
  4. الملفان `part of database.dart`: لا يستوردان `Perm` ولا يُعدَّل `database.dart`؛ و`PermissionCodes.x` يضخّم الملفين فوق سقف الحجم (62492 و32662).
  5. بذور `seedV35..V41` مرتبطة بإصدارات الهجرة (تاريخية).
  ⇒ بقيتا حرفيتين (399 و70) كما هما؛ ناتجهما مطابق للقطة بداهةً. **لا اشتقاق، ولا تغيير منطق الإدراج/الفحص/الشفاء الذاتي/PG.**
ج) **تعريف الثوابت:** الملفات الثلاثة (8) تحوي القيمة نفسها.
د) `knownUnenforced` (هـ): بقي يدوياً، لم يُنقل إلى السجل. توصية: نقله إلى `PermissionEntry` (حقل `unenforcedReason`) مع المولِّد في الدفعة 4 ثم توليد الملف.

## 6. DEFECT-254 (د)
`permission_enforcement_coverage_test`: التقاط `Perm\s*\.\s*(\w+)` (يتحمل التفاف السطر، و`\b` يمنع `xPerm.`) مع خريطة اسم←رمز من `packages/picpos_permissions/lib/src/perm.dart`؛ `_isEnforced` يأخذ معاملاً اختيارياً رابعاً (لا يكسر النداءات القديمة). اختباران جديدان: يرى الشكلين، ورمز بلا مرجع (`pos_open_drawer`) ما زال يُكتشف، والأعمى القديم يضيع `Perm` وحده، وكل رمز masterList له عضو في `Perm`. **كل الأحكام الحالية بلا تغيير** (اختبارا «بلا إنفاذ» و«السجل ما فيهوش منفَّذ» أخضران كما كانا). **لم أُضف** `permission_master_entries_mid.dart` إلى `_definitionFiles` (اقتراح التقرير السابق): ذلك قد يقلب أحكاماً لرموز مدخلاتها هناك فقط، فتركته للدفعة 4 بقياس.

## 7. السقف
`kMaxLiteralHits`: 26 (كان لا يعدّ الاستثناءات؛ الإجمالي الفعلي 1297 = 26 + 1271) ⇒ **578 = 26 متجانسة + 552 مستثناة بقرار** (20+12+43+399+70+5+2+1). صار كل مدخل استثناء **بعدد مضبوط** (أقل أو أكثر يفشل) بدل «غير معدود»، فحرفي جديد في ملف مستثنى صار يُكشف. الاختبار يفرض أن السقف = المجموع.

## 8. الاختبارات
- `dart analyze lib`: 3 info سابقة (نفسها، لا أخطاء). `dart analyze test`: 0 أخطاء/تحذيرات (336 info سابقة).
- 249 ملفاً (بدون `test/integration_pg`) يذكر أياً من `RoleGrantMatrix`/`kRoleGrantMatrixFingerprint`/`seedPermissions`/`syncAllPermissions`/`database_seeder_permissions`/`permission_categories`/`knownUnenforced`/`PermissionCodes`/`permission_audit`، بخمس دفعات عبر SQLCipher وPG QA 55432: **+2401 ~36 (+ دفعتان بلا سطر ملخّص مقروء في السجل لكن «All other tests passed»)، 0 فاشلة** (`D:\qa\logs\b3b_all[1-5]_*.log`). القائمة `D:\qa\tmp3b\all_files.txt`.
- `run_full_gate -Target test/structural` و`-Target test/core/permissions`: انظر §10.

## 9. عيوب
- **DEFECT-255** (S4، مفتوح): حارسا `picpos_permission_baseline_test` و`picpos_permission_parity_test` يلتقطان `PermissionCodes.x` والحرفي فقط (أعميان عن `Perm.x`)؛ لم أعدّلهما (محظور). أثر حالي صفر (`Perm` في `lib/` لرمز واحد `approve_high_value_return`).

## 10. لم يُتحقق / ملاحظات
- لا PG حقيقية (مسار بذرة PG مقيس على SQLite بالذاكرة فقط)، ولا `integration_pg` (جلسة أخرى).
- النتيجة النهائية للبوابتين و`verify_delivery`: تُلحق أدناه.

## 11. توصية الدفعة 4
1. السجل مصدر القيم الآن لكل ملفات `lib/core/permissions` عدا v201 التاريخي وملفات التعريف الثلاثة؛ تغيير `legacyCode` + إعادة التوليد يكفي لها. 
2. اشتقاق البذرة يحتاج قراراً: إما جدول ترتيب/تجاوزات صريح (`seedOrder`) في السجل، أو قبول تغيّر معرّفات `permissions` على القواعد الجديدة، وإخراج أسماء البذرة من `tr()`.
3. نقل `knownUnenforced` إلى السجل؛ وتعليم حارسَي baseline/parity بـ`Perm.x` (DEFECT-255) قبل أن يُستعمل `Perm` في `lib/` أوسع.
4. ثلاثة ملفات تعريف (`warehouse/fiscal/mirror`) يمكن نقل قيمها إلى السجل (ولّد منها الثوابت) لإنهاء آخر 8.

## 12. الملفات
جديد: `test/structural/perm_behavior_snapshot_test.dart`, `perm_behavior_snapshot.txt`, هذا التقرير. معدَّل: 7 ملفات `lib/core/permissions` (§2)، `tool/permission_audit.dart`، `hr_payroll_nav_wiring_test`, `permission_enforcement_coverage_test`, `permission_literal_guard_test`, `.agents/qa/defects_register.md` (255 + ملاحظة 254)، `docs/permissions/ADDING_A_PERMISSION.md` إن لزم.
