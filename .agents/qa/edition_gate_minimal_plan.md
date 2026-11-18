# بوابة الإصدار الدنيا لـRC1 — الحالة والتصميم (قراءة فقط، 18/11/2026)

> **المنهج:** هذه الوثيقة قراءة للكود والوثائق فقط. لم يُعدَّل أي كود، ولم يُشغَّل flutter ولا PostgreSQL ولا أي اختبار. كل حكم «يفشل الآن» أو «ينجح الآن» استنتاج من قراءة الكود، ولم يُرَ بالتشغيل.
> **الشجرة عند القراءة:** آخر التزام `64bcdcf9` (18/11 15:51). أظهر `git status --short` أن كل الملفات التي تمسّها الخطة **نظيفة**، وهي: `license_service.dart` و`host_owned_setting_keys.dart` و`api_data_system.dart` و`setting_sync_strategy.dart` و`lib/core/trial` و`tool/license` و`activation_dialog.dart` واختبارات الترخيص والحجب.

## 0) الخلاصة

- **«الجلسات الثلاث» هي بندان** بحسب [admin_app_and_editions_study.md:286-298](<admin_app_and_editions_study.md#L286-L298>):
  - **B-1** (جلستان): حقلا `edition` و`modules` في المفتاح الموقَّع، مع المُصدِر والتحقق و`EditionState`.
  - **B-2** (جلسة): حجب `business_profile` و`feature.*` عن `POST /api/settings`.
  - **لا توجد جلسة ثالثة مستقلة.** الجلسة الثالثة هي النصف الثاني من B-1.
- **الحالة الآن: 0 من 3، ولم يبدأ أي شيء.** والأدلة في §1.
- **اكتشاف يغيّر تصميم B-2:** لا يجوز إضافة `business_profile` و`feature.*` إلى `kHostOwnedSettingKeys`، رغم أن الدراسة اقترحت ذلك في [B.2 بند 10](<admin_app_and_editions_study.md#L206>). السبب أن تلك القائمة تحجب **المزامنة الهابطة** أيضاً ([setting_sync_strategy.dart:22-26](<../../lib/services/sync/strategies/setting_sync_strategy.dart#L22-L26>)). والفرع والمرآة يتلقّيان الباقة من الخادم بالمزامنة، كما هو منصوص في [first_run_finish_server.dart:84-86](<../../lib/presentation/screens/first_run/first_run_finish_server.dart#L84-L86>). فالمطلوب محور حجب ثالث يُطبَّق على الكتابة الصاعدة إلى الخادم فقط (§3).
- **الترتيب الموصى به:** B-2 أولاً (جلسة)، ثم B-1أ (جلسة)، ثم B-1ب (جلسة). التقدير 3 جلسات، وهامش نصف جلسة.
- **لا قرار مالك يمنع البدء.** القرار الوحيد ذو الطابع التجاري هو ق1 في §5، وتوصيته منسجمة مع قرار «RC1 = full» القائم.

---

## 1) الحالة الفعلية الآن (بالأدلة)

### 1.1 مفتاح الترخيص

| البند | الحقيقة | الدليل |
|---|---|---|
| صيغة المفتاح | `PP2-<b64url(JSON)>.<b64url(sig 64B)>`. التوقيع Ed25519 على **بايتات الحمولة كما هي**، فترتيب الحقول لا يهم. | [license_service.dart:24-31,47-50](<../../lib/services/license_service.dart#L24-L50>) |
| ما يفحصه المتحقق | `v==2` و`machineId` المطابق و`issuedAt` نصاً قابلاً للتحليل. **كل حقل آخر يُتجاهل.** والحمولة تُحلَّل **قبل** التحقق من التوقيع (السطر 32)، وهذا لا يضر اليوم لأن النتيجة `bool` فقط. | [license_service.dart:32-39](<../../lib/services/license_service.dart#L32-L39>) |
| واجهة المتحقق | تُرجع `Future<bool> verify(key, machineId)` ولا تُعيد أي ادعاءات (claims). | [license_service.dart:22](<../../lib/services/license_service.dart#L22>) |
| المُصدِر | يأخذ وسيطين موضعيين، ويكتب `{v, machineId, issuedAt}` فقط. لا اختبار له. | [issue_license.dart:8-12,24-28](<../../tool/license/issue_license.dart#L8-L28>) |
| أداة HTML القديمة | تولّد مفتاح `XXXX-XXXX-…` من `sha256(machineId+salt)`. المتحقق يرفض هذه المفاتيح، والأداة غير متعقَّبة (تحجبها `.gitignore:193`). | [picpos-key-generator.html:173-176](<../../tools/picpos-activation/picpos-key-generator.html#L173-L176>)؛ [license_verifier_test.dart:27-33](<../../test/unit/license_verifier_test.dart#L27-L33>) |
| التفعيل | تحقق ناجح يؤدي إلى تخزين المفتاح (تخزين آمن وقاعدة البيانات)، ثم `isActivatedCached=true` و`fullVersion`. **التفعيل يعني كل شيء.** | [license_service.dart:280-302](<../../lib/services/license_service.dart#L280-L302>) |
| الإقلاع | يُبحث عن `license.txt` و`activation.key` و`license.key` بجانب الملف التنفيذي، ثم في التخزين الآمن، ثم في القاعدة (هجرة). | [license_service.dart:139-200](<../../lib/services/license_service.dart#L139-L200>) |
| استدعاءات خارجية | `activate`: [activation_dialog.dart:58](<../../lib/presentation/widgets/settings/activation_dialog.dart#L58>). `isActivated`: [add_product_dialog.dart:902](<../../lib/presentation/widgets/dialogs/add_product_dialog.dart#L902>) و`activationStatusProvider` ([license_service.dart:308-310](<../../lib/services/license_service.dart#L308-L310>)). `refreshActivationStatus`: [trial_bootstrap.dart:27](<../../lib/services/trial_bootstrap.dart#L27>) و[app_main_screen_lifecycle.dart:29](<../../lib/app_main_screen_lifecycle.dart#L29>). | grep |
| `edition` / `modules` / `EditionState` / `FeatureGate` / `lib/core/edition/` | **غير موجودة** | grep على `lib` |
| اختبارات المتحقق | 6 اختبارات: صالح، وجهاز آخر، وتلاعب، ومفتاح قديم، وترميز بلا حشو، ومفتاح عام نائب. المثبّت (fixture) يوقّع `{v,machineId,issuedAt}` فقط، أي **مفتاح بلا edition**. | [license_verifier_test.dart:9-74](<../../test/unit/license_verifier_test.dart#L9-L74>) |
| مفاتيح اختبار مخزّنة | **لا توجد.** لا تطابق لـ`PP2-eyJ` في المستودع، ولا ملف `license.txt` تحت `build\windows` ولا `D:\qa`. «مفاتيح الاختبار/التجريبية الحالية» إذن هي: مفاتيح المثبّت في الاختبار، وأي مفتاح أصدره المالك بالأداة، وكلها بلا `edition`. | grep وفحص الملفات |

### 1.2 الإعدادات وقوائم الحجب

| البند | الحقيقة | الدليل |
|---|---|---|
| المسار الوحيد لكتابة إعداد عشوائي عبر الـAPI | `POST /api/settings` يمرّ إلى `postSettings` | [api_routes_write.dart:97](<../../lib/services/api/routes/api_routes_write.dart#L97>)؛ [api_data_system.dart:10-80](<../../lib/services/api/data/api_data_system.dart#L10-L80>) |
| البوابة | تشترط `settings_edit`، والبوابة غير مشروطة اليوم | [api_data_system.dart:13-15](<../../lib/services/api/data/api_data_system.dart#L13-L15>)؛ [api_user_context.dart:53-63](<../../lib/services/api/api_user_context.dart#L53-L63>) |
| محاور الحجب الثلاثة | مفاتيح الجهاز، ومفاتيح الأسرار، والمفاتيح التي يملكها الخادم. السلوك: **قبول جزئي**، فتُحفظ المفاتيح المسموحة ويُعاد `blocked` مع رمز 200. التدقيق `critical` للمفاتيح المملوكة للخادم فقط. | [api_data_system.dart:40-75](<../../lib/services/api/data/api_data_system.dart#L40-L75>) |
| قائمة المفاتيح المملوكة للخادم | `lan_legacy_*` و`trial_policy` و`trial_manual_*` و`install_date` و`license_key` و`admin_password_customized` و`table_bill_legacy_accepted`، ومعها مفاتيح أمان الإدارة: مفتاح الإيقاف الشامل و`mobile_admin_user_*` (أُضيفت في `64bcdcf9`، مراجعة I3). **لا تشمل `business_profile` ولا `feature.*` ولا `industry_mode`.** | [host_owned_setting_keys.dart:9-31](<../../lib/services/sync/host_owned_setting_keys.dart#L9-L31>) |
| القائمة نفسها تحجب المزامنة الهابطة | `syncFromJson` يتخطى `isDeviceLocalSettingKey` و`isHostOwnedSettingKey` | [setting_sync_strategy.dart:22-26](<../../lib/services/sync/strategies/setting_sync_strategy.dart#L22-L26>) |
| الباقة **يجب** أن تهبط إلى العملاء | «لا تُكتب في الفرع/المرآة: تُزامَن من الخادم» | [first_run_finish_server.dart:84-86](<../../lib/presentation/screens/first_run/first_run_finish_server.dart#L84-L86>) |
| مدى أثر الثغرة | `postSettings` يبثّ `settings` بعد الحفظ (السطر 70)، فتسحب **كل** الأجهزة القيمة الجديدة. والتعليق في [settings_dao.dart:46-47](<../../lib/data/database/daos/settings_dao.dart#L46-L47>) يصف هذا البث نفسه. | [api_data_system.dart:69-70](<../../lib/services/api/data/api_data_system.dart#L69-L70>) |
| قارئو الباقة | `BusinessProfileNotifier` يقرأ `business_profile`، و`FeatureOverridesNotifier` يقرأ كل `feature.*` من الكاش. والقيمتان محمّلتان مسبقاً في الإقلاع. | [business_profile_provider.dart:57-98](<../../lib/core/config/business_profile_provider.dart#L57-L98>)؛ [main.dart:801-833](<../../lib/main.dart#L801-L833>) |
| `industry_mode` يحقن `feature.pos.tables` | يحدث ذلك في PicPos، وهو مكافئ وظيفياً لكتابة `feature.pos.tables` | [business_profile_provider.dart:154-158](<../../lib/core/config/business_profile_provider.dart#L154-L158>)؛ [industry_tables_policy.dart:60-70](<../../lib/core/config/industry_tables_policy.dart#L60-L70>) |
| من يكتب هذه المفاتيح شرعياً | كلها **كتابات محلية** (`db.setSetting` أو `SettingsRepositoryCached.save` الذي يكتب في القاعدة المحلية، [settings_repository_cached.dart:71-85](<../../lib/data/repositories/settings_repository_cached.dart#L71-L85>)). الكتّاب هم: `ConfigService` ([business_profile_provider.dart:239-277](<../../lib/core/config/business_profile_provider.dart#L239-L277>))، و`ServerSetupWriter` ([server_setup_writer.dart:237,256-261](<../../lib/services/setup/server_setup_writer.dart#L237-L261>))، والمعالج ([first_run_finish_server.dart:93-100,146](<../../lib/presentation/screens/first_run/first_run_finish_server.dart#L93-L146>)، [first_run_finish.dart:76-84](<../../lib/presentation/screens/first_run/first_run_finish.dart#L76-L84>)، [setup_finish_runner.dart:265](<../../lib/presentation/screens/setup_wizard/setup_finish_runner.dart#L265>))، و`IndustryModeNotifier.setMode` ([settings_providers.dart:427-443](<../../lib/data/providers/settings_providers.dart#L427-L443>)). **لم أجد أي مسار شرعي يرسلها عبر `POST /api/settings`.** وتطابقات `'feature\.` في `lib` محصورة في [feature_key.dart:67-91](<../../lib/core/config/feature_key.dart#L67-L91>) وفي `server_setup_writer`. | grep |
| مسارات العميل الصاعدة | `ClientWriteInterceptor.saveSettings` وإعادة تشغيل الطابور، وكلاهما يصل إلى `POST /api/settings`. فالحجب في `postSettings` وحده يغطي العميل والمرآة والطابور. | [cwi_catalog_operations.dart:276-287](<../../lib/services/interceptor/cwi_catalog_operations.dart#L276-L287>)؛ [offline_sync_worker_replay.dart:412-416](<../../lib/services/offline_sync_worker/offline_sync_worker_replay.dart#L412-L416>)؛ [server_proxy_admin.dart:10-21](<../../lib/services/server_proxy/server_proxy_admin.dart#L10-L21>) |
| أوامر الإدارة الموقَّعة | لا تكتب إعدادات، باستثناء مفتاح الإيقاف محلياً | [admin_command_envelope_verifier.dart:15](<../../lib/services/admin_commands/admin_command_envelope_verifier.dart#L15>) |
| `GET /api/settings` | يستثني الأسرار والعدّادات و`mobile_admin_user_*`، لكنه **يعرض `license_key`** | [api_get_system.dart:60-83](<../../lib/services/api/routes/api_get_system.dart#L60-L83>) |
| اختبارات الحجب الحالية | [host_owned_setting_keys_test.dart](<../../test/unit/host_owned_setting_keys_test.dart>) و[admin_kill_switch_not_writable_test.dart](<../../test/security/admin_kill_switch_not_writable_test.dart>)، وكلاهما على `ApiDataHandler(db, {})` و`AppDatabase.forTesting()` | — |

### 1.3 الترخيص التجريبي (حدود 50/50/50)

- **السياسة:** السياسة الافتراضية مترجمة في الكود (50 قيداً و50 فاتورة و50 صنفاً). لا تُقرأ من الإعداد `trial_policy`: [trial_policy.dart:88-93](<../../lib/core/trial/trial_policy.dart#L88-L93>) و[license_service.dart:222-233](<../../lib/services/license_service.dart#L222-L233>).
- **التفعيل في الإقلاع:** يُشغَّل الفرض أولاً ثم يُتحقق من المفتاح، فإن فشل التحقق تبقى النسخة تجريبية: [trial_bootstrap.dart:17-35](<../../lib/services/trial_bootstrap.dart#L17-L35>).
- **`FULL_BUILD=true`:** يُطفئ الفرض ولا يتحقق من المفتاح في الإقلاع.
- **شرط الفرض:** `limitsActive = enforcementEnabled && activePolicy.hasLimits && !isActivatedCached`: [trial_state.dart:17-26](<../../lib/core/trial/trial_state.dart#L17-L26>).
- **أماكن الفرض على الخادم والـDAO** (من الأمثلة): [server_journal_source.dart:24](<../../lib/services/api/server_journal_source.dart#L24>) و[product_crud_dao.dart:491](<../../lib/data/database/daos/product_crud_dao.dart#L491>) و[trial_limits.dart:118](<../../lib/core/trial/trial_limits.dart#L118>) و`trial_journal_*`.
- **سطر السجل:** يُختبر بنصه الحرفي `'[TRIAL] mode=trial limits=50/50/50'` في [trial_limits_test.dart:178](<../../test/unit/trial_limits_test.dart#L178>)، ويطبعه السكربت أيضاً في [build_picpos.bat:76-82](<../../build_picpos.bat#L76-L82>).

### 1.4 تطبيقات الهاتف

[phone_apps_rc1_requirements.md](<phone_apps_rc1_requirements.md>) لا يذكر الإصدارات ولا الوحدات ولا الترخيص (بحثت عن `edition|modules|license|إصدار|وحدات|ترخيص` فلم أجد تطابقاً). وعرض `edition/modules` في `/api/m1/info` مؤجَّل إلى B-7 بعد RC1 ([الدراسة:205,292](<admin_app_and_editions_study.md#L292>)). **لا تغيير على عقد الهاتف في RC1.**

### 1.5 تصحيح لما في وثيقة البوابة

يقول [rc1_gate_status.md:189](<rc1_gate_status.md#L189>) إن `business_profile` و`feature.pos.*` «تُكتبان فقط في `server_setup_writer.dart:237-260`». الصحيح أن لهما كتّاباً محليين آخرين (انظر الجدول أعلاه)، وأن كلهم محليون. الخلاصة نفسها صحيحة: المفتاحان قابلان للكتابة من الـAPI.

---

## 2) العقد المشترك (يُثبَّت قبل الجلسات)

**حمولة المفتاح في RC1:** الغلاف `PP2` نفسه، و`v` يبقى 2.
```json
{"v":2,"machineId":"…","issuedAt":"…","edition":"full","modules":[],"licenseId":"L-…"}
```

**قواعد التحقق في RC1** (القاعدة العامة: يفشل مغلقاً):

| الحقل | القاعدة | سبب الرفض |
|---|---|---|
| `edition` غائب | يُعامل `full`. هذا هو التوافق مع مفاتيح الاختبار والمفاتيح الصادرة اليوم. | — |
| `edition == "full"` | يُقبل | — |
| `edition` ∈ {`lite`,`restaurant`,`trade`} | **يُرفض**، لأن RC1 لا تستطيع فرض إصدار مقيَّد (ق1) | `edition_unsupported` |
| `edition` أي نص آخر أو غير نص، بما فيه `null` | يُرفض | `edition_invalid` |
| `modules` غائب | يُعامل `[]` | — |
| `modules` | يُقبل فقط إن كان `List` نصوص كل منها يطابق `^[a-z][a-z0-9_]{0,31}$`، بلا تكرار، و≤ 64 عنصراً. يُحفظ ولا يُفسَّر في RC1، لأنه لا سجل وحدات قبل B-3. | `modules_invalid` |
| حقول **تقيِّد** الحق (`expiresAt` غير null، أو `limits`، أو `type` ≠ `perpetual`) | **تُرفض**، لأن قبولها مع تجاهلها يمنح حقاً أوسع مما وُقِّع (ق2) | `restriction_unsupported` |
| `licenseId` | اختياري، ونص ≤ 64 حرفاً إن وُجد | `license_id_invalid` |
| أي حقل آخر | يُتجاهل كما يحدث اليوم | — |

**ترتيب التحقق:** الصيغة، ثم **التوقيع**، ثم تحليل الادعاءات. لا يُبنى أي قرار على بيانات لم يُتحقق من توقيعها، أي أن ترتيب السطرين 32 و47 الحاليين يُعكس داخل الدالة الجديدة.

**الاستحقاق (`EditionState`):**
- يُحسب **من المفتاح المتحقَّق منه وحده** في كل إقلاع وكل تفعيل، ويُحفظ في الذاكرة فقط بنمط `TrialState` الساكن، لأن الـDAO تقرؤه بلا `Ref`.
- **لا يُكتب في `settings` أبداً.** إعداد العرض يصير ثغرة جديدة، والمفتاح نفسه مخزَّن أصلاً.
- قيمته: `(edition, modules, source)`، و`source` إحدى ثلاث: `trial` و`license` و`fullBuild`.
- في RC1 **كل** الحالات تساوي `full`: غير مفعَّل يعني تجربة Full بحدود 50/50/50 ([الدراسة B.7:260](<admin_app_and_editions_study.md#L260>))، ومفعَّل يعني `full`، و`FULL_BUILD` يعني `full`.

---

## 3) الجلسة 1 — B-2: حجب `business_profile` و`feature.*` عن `POST /api/settings`

**لماذا أولاً:** تسدّ ثغرة قائمة اليوم ([الدراسة B.8-1:265](<admin_app_and_editions_study.md#L265>)). وهي مستقلة عن B-1، وأصغر الجلسات، وتُكمل نمطاً اختُبر حديثاً (حجب مفتاح الإيقاف).

### الملفات

1. [host_owned_setting_keys.dart](<../../lib/services/sync/host_owned_setting_keys.dart>): دالة **جديدة منفصلة**، وليست إضافة إلى `kHostOwnedSettingKeys`.
   ```dart
   const String kBusinessProfileSettingKey = 'business_profile';
   const String kFeatureSettingPrefix = 'feature.';
   /// إعدادات الباقة: يكتبها الخادم محلياً وتهبط بالمزامنة، ولا تصعد من API.
   bool isEditionConfigSettingKey(String key) =>
       key == kBusinessProfileSettingKey ||
       key.startsWith(kFeatureSettingPrefix) ||
       key == industryModeSettingKey; // ق3
   ```
   - **البادئة** `feature.` أوسع من `FeatureKeyX.tryFromSettingKey` ([feature_key.dart:98-103](<../../lib/core/config/feature_key.dart#L98-L103>)) عن قصد: المفتاح المجهول يُحجب أيضاً، وهذا هو الفشل المغلق.
   - **لا يُمسّ** `isHostOwnedSettingKey`.
2. [api_data_system.dart:42-61](<../../lib/services/api/data/api_data_system.dart#L42-L61>):
   - يُضاف شرط رابع `|| isEditionConfigSettingKey(k)` إلى الحجب.
   - يُضاف تدقيق `critical` مستقل باسم `settings_edition_write_blocked` يحمل `{keys, userId}`، ويُترك تدقيق `settings_host_owned_write_blocked` كما هو.
   - نص السجل التشخيصي في السطر 64 يقول «يخصُّ الجهاز» للكل. يُصحَّح إلى «محجوب» إن لزم، وهذا تجميلي.
3. **لا تغيير** في [setting_sync_strategy.dart](<../../lib/services/sync/strategies/setting_sync_strategy.dart>). المزامنة الهابطة يجب أن تبقى تحمل الباقة، والجلسة تضيف اختباراً **يحرس** ذلك.

### العقد

`POST /api/settings {"business_profile":"unified","feature.pos.tables":"true","company_name":"X"}` يُعيد:
- الرمز `200`.
- الجسم `{"success":true,"saved":1,"blocked":["business_profile","feature.pos.tables"]}`.
- لا تغيير في القاعدة للمفتاحين المحجوبين.
- سجل تدقيق `critical`.

القبول الجزئي يطابق النمط القائم، فلا يتعطل طابور العميل ولا تتكرر إعادة المحاولة.

### الاختبارات (تفشل أولاً)

ملف جديد `test/security/edition_config_not_writable_test.dart` على نمط [admin_kill_switch_not_writable_test.dart:16-36](<../../test/security/admin_kill_switch_not_writable_test.dart#L16-L36>):

| # | الاختبار | الآن |
|---|---|---|
| 1 | تُضبط القاعدة على `business_profile='lite'`. يُرسَل POST فيه `business_profile` و`feature.pos.tables` و`feature.enterprise.hr` و`feature.x.unknown` و`company_name`. المتوقع `saved==1`، وأن تحوي `blocked` المفاتيح الأربعة، وأن تبقى القيمة `lite` وتبقى `feature.*` بلا قيمة، وأن يُحفظ `company_name`. | **يفشل**: `saved==5` |
| 2 | POST فيه `industry_mode='restaurant'` يُحجب (إن أُقرّ ق3) | **يفشل** |
| 3 | **حارس:** `SettingSyncStrategy.syncFromJson` مع `business_profile` و`feature.pos.tables` **يكتبهما**. هذا يمنع «إصلاحاً» لاحقاً بإضافتهما إلى `kHostOwnedSettingKeys`. | ينجح الآن، ويجب أن يبقى ناجحاً |
| 4 | الكتابة المحلية `db.setSetting('business_profile', …)` ما زالت تعمل | ينجح |
| 5 | دالة التمييز: `feature.pos.tables` و`business_profile` تُرجعان `true`، و`featured_x` و`business_profile_v2` و`company_name` تُرجع `false` | **يفشل** (لا يُترجَم) |
| 6 | التدقيق: `AuditLog.configure` بمسجّل وهمي، ثم `resetForTest` ([audit_log.dart:62,86](<../../lib/services/audit_log.dart#L62-L86>))، وتأكيد حدث `settings_edition_write_blocked`. اختياري إن كان المسجّل الوهمي سهل البناء. | **يفشل** |

**فحوص بعد التنفيذ** (لم أشغّل أياً منها):
- `flutter test test/security/edition_config_not_writable_test.dart test/unit/host_owned_setting_keys_test.dart test/security/admin_kill_switch_not_writable_test.dart`.
- اختبارات المزامنة التي تستعمل `SettingSyncStrategy`.
- `flutter analyze lib`.
- إن أمكن، `run_http_e2e.ps1` كاملاً، لأن الرحلات تكتب إعدادات عبر `POST /api/settings`.

### المخاطر

1. **كسر الفرع والمرآة** إن حُجبت المزامنة الهابطة بالخطأ. يغلقه الاختبار 3.
2. **مسار شرعي مجهول** يرسل `feature.*` عبر الـAPI، كواجهة ويب أو أداة. البحث لم يجد شيئاً، والأثر إن وُجد رفض جزئي ظاهر في `blocked` لا فقد صامت. يُطمئن عليه تشغيل HTTP E2E.
3. **تداخل مع أمان الإدارة:** الملف نفسه عُدِّل في `64bcdcf9` (I3). التعديل إضافة دالة فقط. يجب أن يبقى `admin_kill_switch_not_writable_test` أخضر، وألا تتغير `isAdminSecuritySettingKey`.
4. ما يبقى خارج الجلسة: `show_jofotara_einvoice` و`show_eta_einvoice` و`business_type` قد تفتح شاشات الفوترة الإلكترونية، وهي وحدة إضافية في المصفوفة. يُحسم أمرها في سجل الوحدات B-3 بعد RC1، وليست مطلوبة لـRC1.

**التقدير:** جلسة واحدة (≈1–1.5 ساعة).

---

## 4) الجلستان 2 و3 — B-1: `edition` و`modules` في المفتاح الموقَّع

### الجلسة 2 (B-1أ): نموذج الادعاءات والمتحقق

**الملفات:**
1. جديد `lib/core/edition/license_claims.dart` (Dart خالص، بلا Flutter):
   - `kEditionFull`، و`kKnownEditions = {lite, restaurant, trade, full}`، و`kSupportedEditionsRc1 = {full}`.
   - `class LicenseClaims {int v; String machineId; DateTime issuedAt; String edition; List<String> modules; String? licenseId;}`.
   - `enum LicenseRejection {format, signature, version, machine, issuedAt, editionUnsupported, editionInvalid, modulesInvalid, restrictionUnsupported, licenseIdInvalid}`.
   - `static ({LicenseClaims? claims, LicenseRejection? reason}) parse(Map payload, String machineId)`، وتطبّق جدول §2.
2. [license_service.dart:15-72](<../../lib/services/license_service.dart#L15-L72>) (`LicenseVerifier`):
   - يُضاف `Future<LicenseVerification> verifyDetailed(String key, String machineId)`، ويتحقق من التوقيع أولاً ثم يستدعي `LicenseClaims.parse`.
   - تبقى `verify()` بتوقيعها الحالي غلافاً يُرجع `verifyDetailed(...).isValid`، فلا تتغير الاختبارات الستة ولا المستدعون.
3. جديد `lib/core/edition/license_payload.dart` (خالص): `Map<String,Object?> buildLicensePayload({machineId, issuedAt, edition='full', modules=const [], licenseId})`.
   - يُستعمل في المُصدِر وفي الاختبارات.
   - **التوقيع يبقى في `tool/` وحده.** المبدأ في [license_service.dart:14](<../../lib/services/license_service.dart#L14>) هو «بلا قدرة توقيع في التطبيق».

**الاختبارات (تفشل أولاً)** في `test/unit/license_claims_test.dart`. كلها تفشل الآن لأن الأنواع غير موجودة:

| # | الحالة | المتوقع |
|---|---|---|
| T1 | مفتاح بلا `edition` (المثبّت الحالي) | صالح، و`edition=='full'`، و`modules` فارغة |
| T2 | `edition:"full"` و`modules:[]` و`licenseId` | صالح، والقيم كما أُصدرت |
| T3 | `edition:"lite"` أو `restaurant` أو `trade` | `editionUnsupported`، و`verify()==false` |
| T4 | `edition:"gold"` أو `123` أو `null` | `editionInvalid` |
| T5 | `modules:"restaurant"` أو `[1]` أو `["a","a"]` أو 65 عنصراً أو `["Bad-Id"]` | `modulesInvalid` |
| T6 | **تلاعب:** مفتاح `full` موقَّع تُغيَّر حمولته إلى `edition:"lite"` (أو العكس) ويُعاد ترميزها مع التوقيع القديم | `signature` |
| T7 | `edition:"full"` موقَّع بمفتاح خاص آخر | `signature` |
| T8 | `expiresAt` غير null، أو `limits:{…}`، أو `type:"trial"` | `restrictionUnsupported` |
| T9 | حقل مجهول غير مقيِّد مثل `note` | صالح، فالتجاهل كما اليوم |
| T10 | حمولة تالفة التوقيع **و**`edition` غير صالح معاً | السبب `signature` لا `edition*`، دليلاً على أن التوقيع يُفحص أولاً |
| T11 | `buildLicensePayload` الافتراضية | `v==2` و`edition=='full'` و`modules==[]`، ثم توقيع بزوج مفاتيح اختبار والتحقق منه: صالح |

`license_verifier_test.dart` يبقى **بلا تعديل**، فهو حارس التوافق الخلفي.

**المخاطر:**
- تحليل الحمولة قبل التوقيع يُغري بإرجاع سبب `edition*` لمفتاح مزوَّر، وT10 يغلق هذا.
- مقارنة `v == 2`: في JSON قد تصل `2.0` فلا تساوي `int` في Dart. السلوك الحالي يرفضها (السطر 34)، ويُترك كما هو.

**التقدير:** جلسة واحدة.

### الجلسة 3 (B-1ب): الاستحقاق والتوصيل والمُصدِر

**الملفات:**
1. جديد `lib/core/edition/edition_state.dart`:
   - `enum EntitlementSource {trial, license, fullBuild}`.
   - `class LicenseEntitlement {edition; modules; source; licenseId}`.
   - `class EditionState { static LicenseEntitlement current = LicenseEntitlement.trialFull; }`.
   - `static LicenseEntitlement resolve({LicenseClaims? claims, required bool fullBuild})` دالة خالصة. والقاعدة: `fullBuild` يعني `full/fullBuild`، ووجود claims يعني `claims.edition/license`، وغير ذلك `full/trial`.
2. [license_service.dart](<../../lib/services/license_service.dart>) يستعمل `verifyDetailed` في المواضع التالية:
   - `isActivated()` في فرع الملف (152-160) وفرع المخزَّن (197-199).
   - `activate()` (283-298).
   - كل موضع يضبط `TrialState.isActivatedCached` يضبط `EditionState.current` **في الموضع نفسه ومن النتيجة نفسها**، فلا تختلف الحالتان.
   - يُضاف `LicenseRejection? lastRejection` (أو `activateDetailed`) ليعرض الحوار سبباً عربياً. هذا اختياري (ق4).
3. [trial_bootstrap.dart:18-22](<../../lib/services/trial_bootstrap.dart#L18-L22>): في فرع `FULL_BUILD` يُضبط `EditionState.current = resolve(fullBuild: true)`، ويُطبع **سطر منفصل** `[EDITION] edition=full source=…`.
   - **لا يُعدَّل** `TrialBuild.logLine()`، لأن نصّه مثبَّت حرفياً في [trial_limits_test.dart:178](<../../test/unit/trial_limits_test.dart#L178>).
4. [issue_license.dart](<../../tool/license/issue_license.dart>):
   - يبقى الاستعمال الموضعي `<private-key-path> <machine-id>` يعمل كما هو موثّق في [GO-NO-GO-2026-09-29.md:57](<../../docs/audit/GO-NO-GO-2026-09-29.md#L57>)، ويُصدر `edition:"full"` و`modules:[]` افتراضياً.
   - تُضاف أعلام `--edition=<v>` و`--modules=a,b` و`--license-id=<id>`.
   - المُصدِر **يرفض** محلياً كل `edition` ليس في `kSupportedEditionsRc1`، فلا يُصدَر مفتاح ترفضه النسخة.
   - يطبع الحمولة المقروءة على `stderr` للمراجعة.
5. [activation_dialog.dart:66-76](<../../lib/presentation/widgets/settings/activation_dialog.dart#L66-L76>): اختياري. رسالة «هذا المفتاح لإصدار لا تدعمه هذه النسخة» عند `editionUnsupported`، مع إضافة النص إلى فهرس `tr` إن كان له اختبار تغطية. يجب ألا يمسّ هذا القيود الساكنة في [settings_panels_test.dart:141-170](<../../test/static/settings_panels_test.dart#L141-L170>)، فلا «تفعيل بملف ترخيص» ولا «فك التفعيل».

**الاختبارات (تفشل أولاً):**
- `test/unit/edition_state_test.dart`، ويفشل الآن لأن النوع غير موجود:
  - E1: `resolve(claims:null, fullBuild:false)` يُرجع `full/trial`.
  - E2: `resolve(claims:full)` يُرجع `full/license`.
  - E3: `resolve(fullBuild:true)` يُرجع `full/fullBuild`.
  - E4: القيمة الافتراضية للحالة الساكنة `full/trial`.
- **حارس بنيوي** `test/structural/edition_state_writers_test.dart`: بحث نصي في `lib` يثبت أن `EditionState.current =` لا يظهر إلا في `license_service.dart` و`trial_bootstrap.dart`، وأن `'edition'` أو `license_edition` لا يُقرأ من `settings`. هذا يمنع تحوّل الاستحقاق إلى إعداد قابل للكتابة.
- **اختبار المُصدِر:** `buildLicensePayload(edition:'lite')` مرفوض في المُصدِر، أو يُختبر منطق تحليل الأعلام إن فُصل إلى دالة خالصة.
- **انحدار التجربة** (يجب أن يبقى أخضر):
  - [trial_limits_test.dart](<../../test/unit/trial_limits_test.dart>) (رفض العنصر الحادي والخمسين، ورفع الحد بالتفعيل، وسطر السجل).
  - [trial_usage_ui_test.dart](<../../test/widget/trial_usage_ui_test.dart>) و`test/qa_e2e/trial_*`.
  - [j14_trial_limits_http_test.dart](<../../test/http_e2e/j14_trial_limits_http_test.dart>) على PG، ويُشغَّل عبر `run_http_e2e.ps1`.
  - [settings_nav_rail_test.dart](<../../test/widget/settings_nav_rail_test.dart>) لأنه يستعمل `activationStatusProvider`.
- **فحوص عامة:** `flutter analyze lib`، و`test/structural/file_size_ratchet_test.dart` (الحد 30KB، وأكبر ملف ممسوس `api_data_system.dart` بحجم 20,709 بايت)، و[no_tracked_credential_tools_test.dart](<../../test/security/no_tracked_credential_tools_test.dart>)، فلا يُضاف ملف اسمه يحوي `keygen`.

**المخاطر:**
1. **انفصال الحالتين:** قد يصير `isActivatedCached=true` بينما يبقى `EditionState` على trial أو العكس، وذلك إن ضُبطت إحداهما في فرع دون الآخر. العلاج: قرار واحد من `LicenseVerification` واحدة في كل موضع، مع الحارس البنيوي.
2. **فقد التفعيل بعد الترقية:** يحدث إن رفض المتحقق الجديد مفتاحاً قديماً صالحاً. يغلقه T1 والاختبارات الستة الحالية دون تعديل.
3. **المفتاح الخاص للإنتاج:** `generate_keypair.dart` لا يكتب إلا تحت `tools/picpos-activation/` ([generate_keypair.dart:14-19](<../../tool/license/generate_keypair.dart#L14-L19>))، وهو مكان المفتاح الحقيقي `license_private_key.txt`. **أي تشغيل له للاختبار باسم الملف نفسه يطمس مفتاح الإنتاج ويُبطل كل المفاتيح الصادرة.** الاختبارات تولّد أزواج مفاتيح في الذاكرة كما في [license_verifier_test.dart:58-73](<../../test/unit/license_verifier_test.dart#L58-L73>)، ولا تُشغّل الأداة.
4. **`isActivated()` تُستدعى من الواجهة** ([add_product_dialog.dart:902](<../../lib/presentation/widgets/dialogs/add_product_dialog.dart#L902>)) وتعيد ضبط الحالة في كل مرة. هذا مقبول ما دام الضبط من النتيجة نفسها.
5. **عملاء الشبكة المحلية:** لا مفتاح عليهم، فيكون `EditionState` عندهم `full/trial`. هذا صحيح في RC1. أما بعد RC1 فيجب أن يأتي الاستحقاق من الخادم (B-7)، ولا يُعتمد على حالة العميل.

**التقدير:** جلسة واحدة.

---

## 5) قرارات

**قرار المالك الوحيد الحقيقي:**
- **ق1 — مفتاح بإصدار مقيَّد على نسخة RC1:** يُرفض (موصى به)، أم يُقبل ويُعامل `full`؟ القبول يعني أن عميل Lite لاحقاً يأخذ كل شيء على نسخة RC1، والرفض يُلزمه بنسخة تدعم الإصدار. التوصية الرفض، وهي منسجمة مع «RC1 = full».

**قرارات فنية للقائد** (أوصي بها، ولا تحتاج المالك):
- **ق2 — الحقول المقيِّدة** (`expiresAt` و`limits` و`type`): رفضها في RC1 (موصى به). البديل تجاهلها، وفيه منح حق أوسع من الموقَّع.
- **ق3 — ضم `industry_mode` إلى حجب B-2:** موصى به، لأنه يحقن `feature.pos.tables` في PicPos. البحث لم يجد مساراً شرعياً يرسله عبر الـAPI، فكاتبه محلي فقط.
- **ق4 — رسالة سبب الرفض في حوار التفعيل:** اختيارية في B-1ب. البديل إبقاء الرسالة العامة الحالية.
- **ق5 — `licenseId` وسجل المفاتيح الصادرة:** إدراج الحقل اختيارياً في المُصدِر رخيص. أما مسك سجل المفاتيح فإجراء تشغيلي يقرره المالك، ولا يمنع الكود.
- **ق6 — حجب `license_key` من `GET /api/settings`:** منخفض الخطورة، لأن المفتاح مربوط بالجهاز والعملاء يتجاهلونه في المزامنة الهابطة. بعد B-1 سيكشف `edition` و`licenseId` لكل حامل توكن LAN. **خارج الجلسات الثلاث**، ويُسجَّل ملاحظة.

---

## 6) التداخلات

**مع أمان الإدارة:**
- B-2 يمسّ [host_owned_setting_keys.dart](<../../lib/services/sync/host_owned_setting_keys.dart>) الذي حمل إصلاح I3 (مفتاح الإيقاف و`mobile_admin_user_*`).
- مفاتيح الإدارة **مملوكة للجهاز في الاتجاهين**، فلا تصعد ولا تهبط. أما الباقة فهي **سلطة الخادم، تهبط ولا تصعد**. محوران مختلفان، فلا تُدمج القائمتان.
- إصلاحات المراجعة الثانية §6 صارت ملتزمة في `64bcdcf9`، لكنها «ادّعاء عامل» لم يراجعه القائد ([rc1_gate_status.md:139-140](<rc1_gate_status.md#L139-L140>)). B-2 لا يغيّر سلوكها، ويُشترط بقاء `admin_kill_switch_not_writable_test` أخضر.

**مع الترخيص التجريبي (50/50/50):**
- B-1 **لا يغيّر** شرط الفرض في [trial_state.dart:23-26](<../../lib/core/trial/trial_state.dart#L23-L26>) ولا مواضعه على الخادم.
- مفتاح يُرفض لسبب `edition*` أو `restriction*` يُبقي النسخة **تجريبية بحدودها**، وهذا فشل مغلق صحيح.
- التجربة غير المفعَّلة تساوي إصدار `full` بحدود 50/50/50، فيرى المجرّب كل الوحدات بسقف التعامل ([الدراسة B.7](<admin_app_and_editions_study.md#L259-L262>)).
- `trial_policy` و`install_date` و`license_key` محجوبة أصلاً عن الـAPI والمزامنة ([host_owned_setting_keys.dart:14-17](<../../lib/services/sync/host_owned_setting_keys.dart#L14-L17>)). و`EditionState` لا يُخزَّن في `settings`، فلا يضيف مفتاحاً جديداً يُحجب.
- إغلاق DEFECT-081/082/083 ينتظر القائد ([rc1_gate_status.md:223](<rc1_gate_status.md#L223>)) ويمسّ `trial_journal_*` و`server_journal_source`، لا `license_service.dart`. فلا تعارض ملفات، لكن يُشغَّل انحدار التجربة بعد B-1ب.

**مع تطبيقات الهاتف:** لا تغيير في العقد في RC1 (§1.4).

---

## 7) الترتيب والتقدير

| الترتيب | الجلسة | المحتوى | التقدير | يعتمد على |
|---|---|---|---|---|
| 1 | B-2 | دالة `isEditionConfigSettingKey` + حجب `postSettings` + تدقيق + 5–6 اختبارات (أحدها حارس المزامنة الهابطة) | 1 جلسة | لا شيء (ق3 اختياري) |
| 2 | B-1أ | `LicenseClaims` + `verifyDetailed` (التوقيع أولاً) + `buildLicensePayload` + T1–T11 | 1 جلسة | ق1 وق2 (التوصية تكفي للبدء) |
| 3 | B-1ب | `EditionState` + التوصيل في `LicenseService`/`trial_bootstrap` + أعلام المُصدِر + حارس بنيوي + انحدار التجربة وj14 | 1 جلسة | B-1أ |

- **المجموع 3 جلسات، وهامش نصف جلسة** لتشغيل HTTP E2E وانحدار التجربة على PG.
- **الموضع في خطة البوابة:** المرحلة ب (20–27/11) في [rc1_gate_status.md:274-275](<rc1_gate_status.md#L274-L275>)، والترتيب هناك B-2 ثم B-1، وهو مطابق لهذه التوصية.
- **قيد التنفيذ:** أي عامل يبدأ يتحقق أولاً بـ`git status` من أن الملفات المذكورة ما زالت نظيفة، لأن جلسات أخرى تعمل في الشجرة.
