# permui — «الفروع والصلاحيات»: المنح الفردي لا يتحدث

الشجرة `D:\PICPOS-lanes\permui` (فرع `lane/permui`، من `8011c3dc`). لم يُنفَّذ commit.

## الخلاصة (بصدق)

**لم أستطع إعادة إنتاج عدم الكتابة/عدم التحديث على أي طبقة بيانات.** كل مسار جرّبته بقاعدة SQLite في الذاكرة ببنية الإنتاج (`AppDatabase.forTesting()`) يعمل: الصف يُكتب، و`load` يعيده، والشاشة تعرضه «مسموح فردياً»، و`userHasPermission(stock_view, branchId)` يصير true، وسطر التدقيق يُكتب. فالسبب الجذري للبلاغ الحيّ **غير مثبت بالدليل**. وجدتُ بدلاً منه عيباً مؤكداً في الشاشة يفسّر «لا تحديث ولا رسالة» إن حصل أي فشل، وأصلحتُه. ما بقي مجهولاً مذكور في «ما لم يتحقق».

## ما فُحص وما أظهره

| الفرضية | الدليل | النتيجة |
|---|---|---|
| (أ) `writeGrant` يرمي لـ`stock_view` | `test/unit/user_branch_grant_stock_view_flow_test.dart`: `knownCodes` يحوي `stock_view`، والمنح لمدير نظام ينجح | مستبعدة |
| (د) أثر دمج SEC-1/SEC-3 على `knownCodes`/الكتالوج | `knownCodes` والكتالوج كلاهما من `PermissionCodes.masterList`؛ `stock_view` فيهما | مستبعدة |
| (ج) الكتابة تنجح و`load`/المرشِّح/`invalidate` لا يعرضه | `test/widget/user_branch_permissions_real_repo_test.dart`: الشاشة بالمستودع الحقيقي، مستخدم بلا دور عام ودور «موظف مخزن» على مستوى الفرع، ومنفِّذ مدير نظام بمعرّف ≠ 1: المنح فالمنع فالإرجاع يحدّث الشارة فوراً ويظهر «تم حفظ التغيير» | مستبعدة على المستودع المحلي |
| (هـ) المضيف عبر HTTP/الحراس | `test/unit/user_branch_grant_stock_view_host_test.dart` (shelf حقيقي + `ApiHandler.buildRouter` + جهاز مقترن بالفرع الرئيسي): PUT منح/منع/إلغاء كلها 200 والتدقيق يُكتب | مستبعدة على المضيف المحلي |
| (ب) استثناء غير `UserPermissionsFailure` يضيع | `user_branch_permissions_screen.dart` الأصلي: `_guard` يلتقط `UserPermissionsFailure` وحده؛ أي استثناء آخر (مثلاً `SqliteException` من القاعدة الحيّة) يخرج من `onTap` بلا رسالة، ولا `_refresh`، ولا toast | **مؤكدة (عيب حقيقي)**، لكن لم أثبت أنه ما حدث للمالك |

سجل التدقيق عند النجاح: `field_audit_logs` بـ`entity_type=user_branch_permission`، `field_key=effect`، الحقل «صلاحية فردية <code> — <الفرع>»، قيمتا قبل/بعد (`allow`/`deny`/`ملغى`)، `changed_by` و`changed_by_name` للمنفِّذ، و`change_reason` السبب؛ والمستخدم المستهدف عبر `entity_id` (صف المنح). (الشاشة تقرأ `field_audit_logs` ولا سجل نشاط منفصل؛ لم أضف كتابة ثانية.)

## ما غُيّر

- `lib/presentation/user_branch_permissions/screens/user_branch_permissions_screen.dart` (+51/−3):
  - `_guard` يلتقط **كل** استثناء: `UserPermissionsFailure` برسالته، وغيره بـ`debugPrint` ورسالة «خطأ غير متوقع أثناء الحفظ: …»؛ ويعرضه في **حوار لا يزول وحده** (`ubp-error-dialog`، زر `ubp-error-dialog-ok`) بدل toast عابر.
  - `_verifyReflected`: بعد كل منح/منع/إرجاع يُعاد تحميل المنح ويُتحقق أن الصف المعروض يطابق المحفوظ؛ وإلا يظهر حوار «لم يظهر أثر التغيير…» ولا يُعلَن نجاح. فأي حفظ لا يظهر أثره (كاش/نطاق/مرشِّح) صار مرئياً لا صامتاً.
  - `_refresh()` يُستدعى في `finally` (بشرط `mounted`).
- `assets/i18n/en.json` (+4/−1، في آخره): ثلاثة مفاتيح («تعذّر حفظ التغيير»، «خطأ غير متوقع أثناء الحفظ»، «لم يظهر أثر التغيير…»).
- لم يُمَسّ: Drift/المخطط/`database.dart`/`*.g.dart`/`packages/**`/`pubspec.yaml`/الشاشات المجمَّدة/رموز الصلاحيات. لا ملف عند سقف `file_size_ratchet` تغيّر حجمه صعوداً (الشاشة 423→~470 سطراً ولا تظهر في الحارس).
- حوّلتُ الملفين المعدَّلين إلى LF ليطابقا الأساس (النسخة العاملة كانت CRLF بسبب `autocrlf`).

## قبل / بعد

- قبل: رفض غير متوقع أو كتابة بلا أثر ⇒ لا حوار، لا toast، لا تحديث؛ ورفض معروف ⇒ SnackBar عابر.
- بعد: كل فشل (رفض، استثناء، عدم ظهور الأثر) ⇒ حوار عربي باقٍ حتى يضغط المستخدم «حسناً»؛ النجاح ⇒ تحديث فوري ثم «تم حفظ التغيير». سلوك النجاح لم يتغير (اختبار 004 يمر على الأصل والمعدَّل).

## الاختبارات والطفرة

اختبارات جديدة:
- `test/widget/user_branch_permissions_failure_visible_test.dart` (4): رفض معروف يبقى في حوار؛ استثناء غير متوقع (`StateError`) يظهر؛ كتابة بلا أثر تُبلَّغ ولا يُعلَن نجاح؛ النجاح يحدّث الصف بلا حوار خطأ.
- `test/widget/user_branch_permissions_real_repo_test.dart` (1): الشاشة بالمستودع الحقيقي، منح/منع/إرجاع + التدقيق.
- `test/unit/user_branch_grant_stock_view_flow_test.dart` (2) و`..._host_test.dart` (1): الطبقتان المحلية والمضيف. (هذه الثلاثة تمرّ على الأصل أيضاً: هي أدلة استبعاد لا اختبارات fail-first.)

الطفرة (إرجاع ملف الشاشة إلى `HEAD` حرفياً، ثم الاستعادة):
- الملف المُصلَح SHA-256 قبل الطفرة (CRLF): `9BC83B47156665DF19E77586C824CFE89938AA123CF9ACE1FC0912899D392158`؛ الطفرة (نسخة HEAD): `3D1B50C5A21A190C84489E027A2450A1EC72140064BB34391AD0D7C8DB94F5AF`؛ بعد الاستعادة تطابق الأول (`match: True`).
- على الطفرة: 3 من 4 اختبارات الفشل-المرئي تفشل (رفض/استثناء/بلا أثر) والرابع (النجاح) يمر. على المُصلَح: 4/4 تمر.
- SHA-256 النهائي للملف بعد تحويل LF: `9D607AD5A2EB6183EEE3200304858C86F3A0A39701FFDA993FF4B57575339E24`.

الأوامر المنفَّذة (عبر `D:\qa\tools\flutter_serial.ps1`، من `D:\PICPOS-lanes\permui`):
- دفعة المرتبطة (18 ملفاً: `permissions_branch_dao`، `sec1_host_enforcement`، `p2_delivery_note_grant_sync`، `api_branch_permission`، `conditional_grant_server_enforcement`، `permission_branch_provider_bridge`، `permission_nontoggleable_registry`، ملفات `user_branch_permissions*` و`user_permissions_routes`، `older_client_200_compat`، `client_schema_handshake`، `permissions_report`): 180 نجاح، 2 فشل، كلاهما في `sec1_host_enforcement_test.dart` تحت حمل الدفعة؛ أعدتُ الملف وحده فمرّ 24/24 (فشل متقطع تحت الحمل، لم أحقق في سببه).
- `test/structural` كاملاً (164 ملفاً في 3 دفعات): الدفعات الثلاث exit 0 (365 و394 و408 اختباراً؛ 1 و6 متخطّاة بحكم الاختبارات نفسها).
- `dart analyze lib`: 4 info، 0 أخطاء/تحذيرات. `dart analyze test`: 0 أخطاء، 42 تحذيراً سابقاً ولا واحد في ملفاتي (info `prefer_const_constructors` سابقة في `user_branch_permissions_screen_test.dart`).
- بعد التحويل إلى LF أعدتُ اختبارات الشاشة الثلاثة: 31 نجاحاً.
- `verify_delivery.ps1` بلا `-Fix`: `FAIL=0 WARN=1` (التحذير: عمليات dart/flutter لمسارات أخرى تعمل). `git diff --ignore-cr-at-eol --numstat HEAD` = الملفان فقط (+4/−1 و+51/−3) + 4 ملفات اختبار جديدة (غير متتبَّعة).

## ما لم يتحقق / ما يلزم من القائد

1. **السبب الجذري الفعلي للمالك غير معروف.** لم أرَ التطبيق الحيّ ولا قاعدته ولا سجله. بعد هذا الإصلاح، إعادة المحاولة على الجهاز الحيّ ستُظهر حواراً بنص الخطأ الفعلي (أو «لم يظهر أثر التغيير»)، فيحسم السبب. طلب مني تحديد الفرضيات التي بقيت: قاعدة حيّة بمخطط/فهرس/قيد يختلف عن `forTesting()` (أستبعد الفهرس الجزئي `ux_ubp_user_branch_code` لأنه مشروط بـ`deleted_at IS NULL`)، أو عميل شبكة (`viaHost`) يتكلم مع مضيف ببناء أقدم/PostgreSQL، أو بناء المالك لا يضم دمج اليوم.
2. لم أختبر وضع `viaHost` من الواجهة إلى مضيف حقيقي (اختبرتُ المضيف عبر HTTP مباشرة، والمستودع المحلي من الواجهة، لا الاثنين معاً).
3. لا فحص بصري للحوار الجديد (`AlertDialog` عادي، لا لقطات).
4. عيب متقطع محتمل في `sec1_host_enforcement_test.dart` تحت الحمل (لم يتكرر منفرداً).
