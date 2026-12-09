# تقرير: أداة تقرير الصلاحيات للقراءة فقط (أساس قبل/بعد)

الشجرة: `D:\PICPOS-lanes\perm-report` (فرع `lane/perm-report`، الأساس `15ccff71`). لم يُلمس `lib/**` ولا `server/lib/**` ولا `pubspec.yaml` ولا Drift ولا `*.g.dart`. لا commit ولا push.

## ما أُنجز (ملفات جديدة فقط)

- `tool/owner_db/queries/permissions_baseline.sql`: سبعة استعلامات SELECT/WITH، سطر فارغ بينها، أعمدة صريحة بلا `SELECT *`:
  Q1 تفصيل المنح المشروط (مستخدم/دور/فرع/رمز/اسم عربي/`grant_mode`/حالة فعلية: مشروط، مرفوع بـallow فردي، محجوب بـdeny)، Q2 ملخص لكل رمز (أدوار ومستخدمون متأثرون وهل حرج)، Q3 المنح الفردية المخالفة للدور، Q4 المستخدمون النشطون وعدد صلاحياتهم الفعلية، Q5 المندوبون (`rep_resources`: مخزن/خزينة/خطوط/دفاتر/مستخدم الترحيل وحالته)، Q6 عدّادات `cloud_rep` آخر 90 يوماً، Q7 حاملو الصلاحيات المالية الحرجة.
- `tool/owner_db/queries/cloud_rep_baseline.sql`: PostgreSQL، خمس عبارات SELECT: علم `can_override_price` لكل مندوب (id واسم)، ملخصه، حالة الأجهزة، موارد المندوب، عدّادات المستندات المقبولة آخر 90 يوماً (`created_at` بالمللي ثانية كما في `sync_service.dart`). بلا `token_hash` ولا `pin_hash` ولا هاتف ولا `device_id`.
- `tool/owner_db/permissions_report.dart`: المُشغِّل. نفس مسار `measure_baseline.dart` بالضبط: `requireLabPath`، `resolveKeyCandidates`، SHA-256 قبل/بعد، نسخة مؤقتة شقيقة لمجلد work، `openOwnerDb` (`query_only`)، حذف المؤقت. يمرّر كل استعلام على `isAllowedInspectQuery` قبل فتح القاعدة، ويحذف أي عمود اسمه سري، ويلتقط خطأ كل قسم على حدة (جدول غائب = «غير متاح»). يرفض مجلد مخرجات داخل مجلد القاعدة أو `original`، ويرفض الكتابة فوق تقرير موجود دون `--force`. السطر المطبوع أعداد فقط.
- `tool/owner_db/permissions_report.ps1`: المُشغِّل للمالك (يغلّف `with_sqlcipher.ps1` ثم `dart run`)، المفتاح من `QA_SQLCIPHER_KEY` أو إدخال مخفي، مخرجات افتراضية `D:\qa\owner_reports\<yyyy-MM-dd>\`.
- `docs/owner_permissions_report.md`: دليل المالك بالعربية.
- `test/tool/permissions_report_test.dart`: 10 اختبارات.

## ما استخرجته من القراءة (يهم الاستعمال)

- لا يوجد `inspect_readonly.ps1` ولا `measure_baseline.ps1` في الشجرة ولا تحت `D:\qa`، رغم أن تعليقات الأدوات تشير إليهما: `.gitignore` السطر 51 يتجاهل كل `*.ps1` ما عدا `scripts/` و`tool/*.ps1` و`tool/qa/*.ps1`. لذلك المسار الموثَّق الوحيد هو `with_sqlcipher.ps1` + `dart run`، وهو ما اتبعته.
- المسار الآمن «لقاعدة المالك» في الأدوات القائمة هو **نسخة عمل تحت `D:\qa\owner_db_copy\<stamp>\work\`** (`requireLabPath` يرفض غيرها)، لا فتح القاعدة الحية. الأداة لا تفتح `instance.lock` أبداً (ينشئه التطبيق فقط: `lib/core/config/db_instance_guard.dart`).
- مشكلة وُجدت وعولجت: PowerShell يلتهم `--db` المنفردة كاختصار `-Debug`، فيصل `dart` بلا `--db`. صيغة `--db=<v>` تُقبل الآن في أداتي، و`permissions_report.ps1` يستعملها. (`inspect_readonly.dart` و`measure_baseline.dart` القائمتان لم أعدّلهما؛ تمريرهما بالشكل `--db <v>` عبر `with_sqlcipher.ps1` قد يتأثر بالسبب نفسه: لم أختبره.)
- لا تصنيف «حساسية» في `permission_master_entries*.dart` (فيها `code/name/category` فقط) فاعتمدت التصنيف الوحيد الموجود: `PermissionCodes.criticalFinancialOps` (7 أكواد) حرفياً في الاستعلامات، وأعرض `category` كما هو.
- `can_override_price` لا يوجد في قاعدة سطح المكتب (بحث `lib/` يؤكده في `rep_role_design.md`): موجود في السحابة فقط، ولهذا الملف الثاني. وحقل `source` يوجد في `sales_invoices` فقط؛ المرتجعات والتحصيل والمصروف تُعدّ من `safe_transactions.rep_employee_id` حسب `category` (لا `source` لها).
- مستخدم الترحيل = إعداد `cloud_link_posting_user_id` (بقية إعدادات الربط، ومنها الرابط، لا تُقرأ).

## الأوامر ونتائجها

| الأمر | النتيجة |
|---|---|
| `run_full_gate.ps1 -Target test/tool/permissions_report_test.dart` مع `PERM_REPORT_FIXTURE_OUT=D:\qa\perm_report_fixture` | exit 0، `+10: All tests passed` (الجزء المشفَّر شُغِّل فعلاً على SQLCipher الحقيقي، لا تخطّي) |
| `-Target test/tool/owner_db_tools_test.dart` | exit 0، `+1 ~1` (التخطّي هو اختبار الـfixture الخاص بتلك الأداة: متغيّرها غير مضبوط، كما قبل) |
| `-Target test/structural` | exit 0، `+1143 ~7: All other tests passed` |
| `dart analyze lib` | 0 أخطاء، 0 تحذيرات (4 info قائمة سابقاً) |
| `dart analyze test` | 0 أخطاء؛ 42 تحذيراً قائماً في ملفات أخرى، وملفاي بلا ملاحظات |
| `dart analyze tool/owner_db/permissions_report.dart test/tool/permissions_report_test.dart` | No issues found |
| `verify_delivery.ps1` بلا `-Fix` | FAIL=0 WARN=0 (كل ملفاتي LF بلا BOM) |
| تشغيل `permissions_report.ps1` فعلياً على القاعدة المشفَّرة التجريبية `D:\qa\perm_report_fixture\seeded\work\` | exit 0، سطر أعداد فقط، هاش القاعدة قبل=بعد |

ما يثبته الاختبار: (أ) المشروط يظهر كما زُرع (6 صفوف، 5 منها مشروط فعلاً، واحد مرفوع بـallow فردي، دور فرع، مدير نظام بصف مشروط، حرج)، والمنح الفردية الثلاثة وأعداد الصلاحيات الفعلية والمندوبان وعدّادات `cloud_rep` (يُستبعد الأقدم من 90 يوماً وغير `cloud_rep`) والحرجة؛ (ب) لا قيمة سرية مزروعة (hash/salt/PIN/بطاقة/اسم ظاهر/هاتف/رابط سحابي) ولا المفتاح ولا `raw:` في md ولا csv ولا السطر المطبوع، وعمود سري يختاره استعلام بالخطأ يُحذف؛ (ج) كل الاستعلامات تمر `isAllowedInspectQuery` وبلا كلمات كتابة ولا `SELECT *`، ومثله ملف PostgreSQL؛ (د) مجلد الحالة (القاعدة وكل ملف فيه: الحجم + SHA-256 + وقت التعديل) متطابق قبل/بعد وبلا بقايا `.permreport_tmp_*`، وأن المخرجات ملفان فقط؛ (هـ) قاعدة فارغة (ذاكرة ومشفَّرة) كل الأعداد صفر. **mutation**: إلحاق `UPDATE`/`DELETE`/`PRAGMA` بملف الاستعلامات يُرفض بـ`OwnerDbException` (رمز 3) قبل أي تنفيذ وعلى المُشغِّل الكامل (لا مجلد مخرجات، القاعدة بلا تغيّر)، ثم أُزيل. وكذلك: مفتاح خاطئ ⇒ 2، مجلد مخرجات داخل مجلد القاعدة ⇒ 3، مسار خارج `D:\qa\` ⇒ 3، الكتابة فوق تقرير دون `--force` ⇒ 3.

كل القواعد التجريبية تحت `D:\qa\perm_report_fixture\` (مفتاح تجريبي مشتق ثابت داخل الاختبار، ليس لأي قاعدة حقيقية). لم تُفتح أي قاعدة للمالك ولا أي نسخة منها تحت `D:\qa\owner_db_copy`.

## ما لم يتحقق / تنبيهات

1. **لم يُشغَّل شيء على قاعدة مالك حقيقية** (ممنوع في المهمة). مخطط القاعدة الحقيقية قد يختلف عن مخطط الاختبار (إصدارات أقدم): الأقسام ذات الجداول الغائبة ستظهر «غير متاح» ويُحسب عددها في `unavailable_sections`، لكن لم أجرّب ذلك إلا بمحاكاة خطأ.
2. **`cloud_rep_baseline.sql` لم يُنفَّذ على PostgreSQL** (لا شبكة ولا قاعدة سحابة): اختبرته بنيوياً فقط (SELECT/WITH، بلا أعمدة سرية). الأسماء من `migrations.dart` (قرأتها حتى سطر 565؛ لم أتحقق من أن هجرات لاحقة لم تغيّر `created_at` أو `status` في الجداول المعنية).
3. **`permissions_report.ps1` مُتجاهَل في git** بسبب `.gitignore:51` (`*.ps1`)، فلن يظهر في `git status` ولا في أي commit حتى يُضاف سطر `!tool/owner_db/*.ps1` في `.gitignore` (لم أعدّله: خارج «ملفات جديدة فقط»). القرار لك. نفس سبب غياب `inspect_readonly.ps1`/`measure_baseline.ps1`.
4. الصلاحيات الفعلية (Q4) تُحسب للنطاق العام (الدور العام + `allow/deny` فردي بـ`branch_id=0`)؛ الأدوار الخاصة بالفرع تُعدّ في عمود `branch_role_overrides` وتُفصَّل في Q1/Q7. هذا تقريب لـ`getUserPermissionCodes` بلا فرع؛ لم أقارنه آلياً بالدالة نفسها على أكثر من مجموعة الحالات المزروعة.
5. `reason` (نص حر) و`granted_by` في المنح الفردية لم تُختر عمداً. أسماء المخزن/الخزينة تظهر؛ اسم الموظف/هاتفه لا.
6. حادثة أثناء العمل: تعديل ملف الاختبار بـ`Set-Content` في Windows PowerShell 5.1 أفسد ترميزه (ازدواج UTF-8)؛ أصلحتُه بإعادة الترميز وتحققت من خلو الملف من آثار الفساد، ثم اقتصرت التعديلات على أداة Edit.
7. مفتاح الـfixture في الاختبار مشتق من صيغة ثابتة ويُنتج ملف قاعدة تحت `D:\qa\perm_report_fixture` لا قيمة له خارج الاختبار؛ لا أسرار حقيقية في أي ملف مُسلَّم.
