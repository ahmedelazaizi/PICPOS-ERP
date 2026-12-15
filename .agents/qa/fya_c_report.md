# FYA-C: الدفعتان د5 ود6 من رمز تفعيل السنة المالية (الحوار + الملف المجمَّد)

المنفِّذ: Avalon. الشجرة `D:\PICPOS-lanes\fya-c`، الفرع `lane/fya-c` من `edfe6128`. لا commit ولا push.

**الخلاصة:** د5 ود6 منفَّذتان ومُختبَرتان، والطفرات ط18-ط20 كلها مقتولة بتطابق SHA-256. **يبقى اختبار بنيوي واحد فاشل بسبب هذا التغيير نفسه** (`assistant_kb_anchors_test`: بطاقة المساعد `proc.c_create_fiscal_year` ما زالت تصف حوار كلمة المرور). إصلاحه يحتاج تعديل بطاقة داخل `packages/**`، وهو خارج نطاقي. التفاصيل في القسم 5.

## 1) السلوك بعد التغيير (ما يراه المستخدم)

**من شاشة «السنوات المالية»:**
1. يضغط «سنة مالية جديدة». يظهر حوار «رمز تفعيل السنة المالية» لا حوار كلمة المرور.
2. يرى «رقم تعريف هذا الجهاز» مع زر نسخ، فيرسله إلى Avalon.
3. يلصق الرمز في حقل متعدد الأسطر **غير مخفي** ويضغط «تحقق من الرمز».
4. عند الرفض تظهر رسالة عربية لسببه (design §6) تحت الحقل، ويبقى الحوار مفتوحاً، ولا يُغلق بـ`true` أبداً عند الرفض.
5. عند القبول تظهر «الرمز صالح لسنة تبدأ في YYYY-MM-DD» وزر «متابعة».
6. «متابعة» تُغلق الحوار بـ`true` فيفتح حوار الإنشاء القائم (`_showCreateYearDialog`) دون تغيير. على المستخدم اختيار «من تاريخ» = بداية السنة المذكورة، وإلا رفضت طبقة البيانات برسالة `wrongYear` التي تظهر من خلال حوار الإنشاء كما هي.
7. «إلغاء» بعد القبول يمسح التصريح المعلَّق (لا يبقى رمز مقبول غير مستعمل).

**من بوابة الإقلاع (`FiscalYearGateDialog`، عند غياب سنة مفتوحة):**
- لا حقل كلمة مرور ولا نص «كلمة مرور المطور». الأزرار: «تخطي» (`false`)، «إدخال رمز التفعيل»، «الانتقال إلى السنوات المالية» (`true`، والتنقل القائم في `app_main_screen_lifecycle.dart:119-123` لم يتغير).
- «إدخال رمز التفعيل» يفتح الحوار الجديد بـ`createDirectly: true`. بعد قبول الرمز يظهر حقل الاسم (افتراضي «السنة المالية YYYY»، كما في `accounting_fiscal_dao.dart:298`) وحقل النهاية (افتراضي البداية + 12 شهراً − يوم، بصيغة `YYYY-MM-DD`)، وكلاهما قابل للتعديل. زر «إنشاء السنة المالية» ينفّذ `createFiscalYear` ثم `generatePeriodsForYear` عبر `accountingRepositoryProvider`، كما يفعل حوار الشاشة.
- بعد إنشاء السنة من البوابة تُغلق البوابة بـ`false`، إذ لا حاجة للتنقل. ملاحظة: هذا قراري، فالخطة لم تحدد قيمة العودة في هذه الحالة. «إلغاء» من حوار الرمز يُبقي البوابة مفتوحة.

## 2) الصلاحيات والقيود
- لا كلمة مرور مطوّر ولا علَم تجاوز في مسار السنة المالية. الرمز لا يُخزَّن ولا يُسجَّل. هذه الدفعة لا تضيف منطقاً أمنياً، فكل الإلزام في طبقة البيانات من FYA-B: المستودع يرفض بلا تصريح.
- لا رموز صلاحية جديدة. `permission_audit_invariants_test` أخضر (+6).
- لا Drift ولا مخطط ولا `database.dart` ولا `*.g.dart` ولا `pubspec` ولا `packages/**` ولا `server/**` ولا `mobile*/**`.
- `developer_auth_service.dart` وأدوات المطوّر ومعالج الإعداد لم تُمس.
- الحوار يقرأ المستخدم من `authProvider` ويرفض بـ«المستخدم غير مسجل الدخول» إن لم يوجد.
- أسباب الرفض الخاصة بجهاز العميل والويب وPG الاحتياطي تأتي من الخدمة كما هي (`clientDevice`/`webDevice`/`pgOffline`) وتُعرض بنصها.

## 3) الحالات الطبيعية والاستثنائية (كلها باختبار)
- 16 سبب رفض في `FyActivationFailure`، لكل منها نص متوقع مكتوب حرفياً في الاختبار من design §6 (مستقل عن دالة الرسائل). واختبار يضمن أن الجدول يغطي كل قيم التعداد.
- حقل فارغ: «الصق رمز التفعيل الذي أرسلته Avalon.» ولا استدعاء للخدمة. استثناء من الخدمة: يظهر نصه والحوار مفتوح.
- `createDirectly`: الافتراضيات؛ سنة تبدأ 07-01 تنتهي 2042-06-30؛ التعديل اليدوي؛ نهاية غير صالحة؛ نهاية ليست بعد البداية؛ رفض طبقة البيانات (مثل `alreadyUsed`) يظهر ويبقى الحوار، ولا تُنشأ فترات بلا سنة.
- نسخ رقم الجهاز يضع القيمة في الحافظة.
- الشاشة: الرفض والإلغاء (قبل القبول وبعده) لا يفتحان حوار الإنشاء.

## 4) نتائج الاختبار الفعلية
كل الأوامر عبر `D:\qa\tools\flutter_serial.ps1` في `D:\PICPOS-lanes\fya-c`.

| الأمر | النتيجة |
|---|---|
| `flutter test test/widget/fiscal_year_activation_dialog_test.dart` | +29 All tests passed |
| `flutter test test/widget/fiscal_year_gate_dialog_test.dart` | +6 All tests passed |
| `flutter test test/widget/fiscal_year_screen_activation_test.dart` | +7 All tests passed |
| الثلاثة معاً بعد آخر تعديل | +42 All tests passed |
| اختبارات مرتبطة بالسنة المالية (104 ملفاً من `unit/phase2/phase4/integration/...` خارج widget/structural وخارج PG/e2e)، القائمة في `build/fya_c_related.txt` | +746 ~15 All tests passed (exit 0) |
| `flutter test test/widget` كاملاً (452 ملفاً) | **+4097 All tests passed** |
| `flutter test test/structural` كاملاً، المرة الأولى | +1216 ~7 **-3** |
| الثلاثة: (أ) `fiscal_year_create_single_path_test` لأن الحوار الجديد يستدعي `repo.createFiscalYear` (أضفته إلى قائمة المستقبِلات غير القاعدية في الاختبار، 3 أسطر)؛ (ب) `no_unbundled_google_fonts_test` لأنني استعملت `GoogleFonts.robotoMono` غير المحزومة (استبدلتها بـ`cairo`)؛ (ج) `assistant_kb_anchors_test` | (أ) و(ب) أُصلحا |
| `flutter test test/structural` كاملاً، المرة الأخيرة | **+1218 ~7 -1**: الفاشل الوحيد `assistant_kb_anchors_test` (انظر 5) |
| `flutter test test/accounting` | +22 All tests passed |
| `flutter test test/unit/permission_audit_invariants_test.dart` وحده | +6 All tests passed |
| `dart analyze lib` | 4 info كلها في ملفات ليست لي، 0 أخطاء. ملفاتي الثلاثة: No issues found |
| `dart analyze test` | 351 info/warning، **0 أخطاء** (لم تظهر أخطاء `phone_e2e`). ملفاتي: No issues found |
| `dart run tool/gen_assistant_kb.dart --check` | exit 0 |
| `verify_delivery.ps1 -Repo ... -Base edfe6128 -FrozenFile ...` بلا `-Fix` | **FAIL=0 WARN=1**. التحذير: عملية `flutter_tester` PID 6276 بدأت 14-12 00:25 قبل جلستي، ليست لي ولم أُنهها. |

لم يظهر الملف المجمَّد المأذون في مخرجات `verify_delivery` (لم أجد `fiscal_year_screen` في `FROZEN_KEEP.txt` بالبحث النصي). التعديل مذكور هنا صراحة.

**الطفرات** (`build/fya_c_mut.ps1`: تعديل نصي، تشغيل الاختبارات المعنية، إرجاع، مقارنة SHA-256 قبل وبعد):

| الطفرة | التغيير | النتيجة | أول فاشل |
|---|---|---|---|
| ط18 | الحوار يغلق بـ`true` عند الرفض | KILLED exit 1، الأصل مطابق | اختبارات أسباب الرفض (`clientDevice` وما بعده)، والشاشة |
| ط19 | البوابة تستعمل `developerAuthServiceProvider` | KILLED exit 1، الأصل مطابق | «the source never reaches the developer password»: `Expected: not contains 'developerAuthServiceProvider'` |
| ط20 | فتح `_showCreateYearDialog` دون شرط النجاح | KILLED exit 1، الأصل مطابق | «a refused code never opens the create-year dialog» |

SHA-256 للأصل المُرجَع:
- الحوار `73A0767BB6A4DBC4E27F38CD52351ED4E2219B6A8AE36A87930E31EAE50B4884` وقت الطفرات (قبل استبدال الخط `robotoMono` بـ`cairo`). الحوار الحالي بعد الاستبدال `472F301FAF338DDD63EA796091A4C9B429175F2A92F46A8FB3AC962C950FD157`، ولم تُعد الطفرات عليه؛ الفرق سطر الخط وحده.
- البوابة `98ECD2B157172B810FFD797F5E43D5EEF819848F6D6091CE9C470954A6332848`.
- الشاشة `03C106F7BB241E1ECE8DA2223355834957E7E4DC42CD33721ADD2A294F5F1883`.

ط19 أُعيد تشغيلها يدوياً لتسمية الاختبار الفاشل؛ والأصل عاد مطابقاً.

## 5) الأثر على بقية النظام، والملف المجمَّد، وما لم يتحقق

### الملف المجمَّد `lib/presentation/screens/fiscal_year_screen.dart` (بإذن المالك 14-12-2026)
`git diff --numstat`: **3 إضافات / 97 حذفاً**. الأسطر بأرقام الملف الأصلي (تطابقت مع الخطة؛ لم تنزح):
- `:8` حُذف `import '../../core/config/business_profile_provider.dart';`. المحلّل بعد الحذف: No issues found، فلا استعمال آخر له في الملف ولا في `fiscal_year_screen_periods.dart`.
- بعد `:15` أُضيف `import '../widgets/fiscal_year_activation_dialog.dart';`
- `:465-562` (`_guardedCreateYear` و`_verifyAndConfirm`، 98 سطراً) استُبدلت بأربعة أسطر: تعليق `م-ح-19`، وترويسة `_guardedCreateYear`، وسطر `if (await FiscalYearActivationDialog.show(context) && context.mounted) _showCreateYearDialog(context);`، وقوس الإغلاق.

لم يتغير: مستدعيا `_guardedCreateYear` (`:111`، `:139`)، وحوار الإنشاء (`:347-463`)، وعرض الأخطاء (`:446-453`)، ولا سطر في `fiscal_year_screen_periods.dart`. لا ملف مجمَّد آخر لُمس.

### الملفات
- جديد: `lib/presentation/widgets/fiscal_year_activation_dialog.dart` (د5).
- معدَّل: `lib/presentation/widgets/fiscal_year_gate_dialog.dart` (32/96): حُذفت حالة كلمة المرور والتحقق والحقل والنص، وصار الصنف `StatelessWidget`، والتعليق محدَّث.
- معدَّل: `assets/i18n/en.json` (18/1، 17 مفتاحاً في آخره يدوياً بـLF؛ `i18n_coverage_test` و`i18n_runtime_safety_test` أخضران).
- معدَّل: `test/structural/fiscal_year_create_single_path_test.dart` (+3: إضافة الحوار الجديد إلى قائمة المستقبِلات غير القاعدية، مع سبب).
- جديد: ثلاثة اختبارات `test/widget/fiscal_year_{activation_dialog,gate_dialog,screen_activation}_test.dart` وملف مساعد `test/widget/fy_activation_widget_kit.dart` (خدمة وترخيص ومستودع وهميّة؛ ليس اختباراً).
- الاختبارات القائمة التي تفتح حوار البوابة: لم يلزم تعديل أي منها. `screens_theme_contrast_round7b_test.dart:103` مجرد اسم الملف في قائمة تباين الألوان، وهو أخضر دون تعديل. لا اختبار قائم يعتمد على كلمة المرور في البوابة.
- ملفات أخرى كانت CRLF في شجرة العمل (من الـcheckout) حوّلتُ المعدَّل منها إلى LF ليطابق الـblob، وأعدتُ ملفاً لم أغيّره (`screens_theme_contrast_round7b_test.dart`) إلى CRLF الأصلي. لا `pubspec.lock` جديد ولا `pub get` من طرفي (`flutter test` يطبع «Got dependencies!» ولم يغيّر شيئاً في `git status`).

### كود آخر في `lib/` يفتح حوار كلمة مرور المطوّر لفتح سنة (بند 3)
**لا يوجد غير الملفين المعدَّلين.** بحثت عن `developerAuthServiceProvider|DeveloperAuth|devAuth|developerPassword` في `lib/**` كله:
- `fiscal_year_screen.dart:552` و`fiscal_year_gate_dialog.dart:111`: كانا الاستعمالين الوحيدين لفتح السنة، وقد أُزيلا.
- الباقي لأدوات المطوّر (`developer_tools_screen.dart:100,140,163,820`) والمعالج (`setup_persistence_riverpod.dart:43-44`، `setup_finish_runner.dart:134,267`، `step_users_local.dart:101-115`، `server_setup_writer.dart:73,115,167-169`) والتعريف (`business_profile_provider.dart:236`) و`main.dart:696,723` و`admin_flags.dart:121`. لا علاقة لها بفتح السنة، ولم تُمس (إلغاؤها هناك ع58).
- `app_main_screen_lifecycle.dart:113-123` يستدعي `FiscalYearGateDialog.check` فقط، ولم يتغير.

### ما يجب أن يعرفه القائد
- **اختبار بنيوي فاشل متبقٍّ:** `test/structural/assistant_kb_anchors_test.dart` («anchors exist in the code»). البطاقة `packages/picpos_assistant/cards/proc.c_create_fiscal_year.json` (وتظهر في `assets/assistant/kb.json:376`) تثبّت نصَّي «تأكيد صلاحية المطور» و«كلمة مرور المطور» في `fiscal_year_screen.dart` وتصف الحوار القديم (في الأسطر 5 و8 و23 و37). هذا هو الوصف القديم المقصود بـع17/ع58 في طلبك. لم أعدّل أي بطاقة ولا `signoffs.json` كما أُمرت، ولا `packages/**`. تحتاج البطاقة تحديثاً وإعادة اعتماد قبل الدمج؛ فهذه الدفعة وحدها تترك التشغيل البنيوي غير أخضر. لم أتحقق مما إذا كانت البطاقتان ع17 وع58 تحويان الشيء نفسه أم هي بطاقة أخرى؛ ما ذكرته هو ما أعطاه الاختبار.
- مفتاح الاعتماد: `gen_assistant_kb.dart --check` خرج 0، أي أن `kb.json` متزامن مع البطاقات الحالية، وفشل الاختبار البنيوي هو في فحص المراسي مقابل الكود.
- المفاتيح العامة ما زالت قيماً نائبة (دفعة سابقة): كل رمز يُرفض بـ`notConfigured` في الإنتاج حتى تُضبط. لا يُشحن قبل ذلك.
- المسارات التلقائية (د7) لم تُمس.

### ما لم يتحقق
- لم أجرّب التطبيق الحقيقي (تشغيل Windows) ولا شاشة بصرياً؛ الواجهة مختبَرة بأدوات الويدجت مع خدمة ومستودع وهميَّين. رحلة «رمز حقيقي موقَّع ← الحوار ← المستودع الحقيقي ← قاعدة SQLite» من طرف إلى طرف لم تُختبر معاً في اختبار ويدجت؛ أجزاؤها مغطاة منفصلة (FYA-B للطبقة الأدنى، وهذه الدفعة للواجهة).
- اختبارات PG والـe2e وبقية `test/` خارج المجلدات المذكورة لم تُشغَّل (خارج النطاق المطلوب).
- نص الأسطر الإنجليزية في `en.json` ترجمتي ولم يراجعها أحد.
- لم أتحقق من مظهر الحوار على شاشات ضيقة جداً (الحوار بعرض 440 داخل `SingleChildScrollView`).
