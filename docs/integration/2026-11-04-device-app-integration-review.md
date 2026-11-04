# مراجعة تكامل الأجهزة والتطبيقات مع PicPos ERP — 2026-11-04

> المرحلة الأولى (مراجعة + اختبارات + تقرير) لدليل المستخدم HTML. الشجرة: HEAD `aa065e3a`.
> كل حكم هنا مبنيّ على قراءة الكود المذكور بمرجعه، أو على اختبار شُغِّل فعلاً في هذه الجلسة (القسم 4).
> ما لم يُقرأ أو يُشغَّل مذكورٌ صراحةً بأنه «لم يُتحقَّق منه». لم يُعدَّل أي ملف تحت `lib/`.
>
> **تحديث — المرحلة الثانية (إصلاح، على HEAD `08768da9`):** أُصلحت INT-01…INT-05 وINT-07 وINT-11، وحُدِّث اختبار INT-06، وثبت أن INT-08 ليس عيباً. اختبارات `test/integration_devices/` كلها تعمل الآن بلا `skip` (45/45). الأحكام المتأثرة في الجدول 1 والبطاقات E1/E3/E9/E10/E11 مُحدَّثة. التفصيل والأوامر والمخرجات في **القسم 8**.

## 0. النطاق والمنهجية

- **المصدر:** قراءة `lib/services/api/**` و`lib/services/{cfd,lan_tls,cloud_sync,e_invoicing,web_read}` و`lib/presentation/**`، ومجلدات `mobile*` و`packages/picpos_*` و`web*`، والوثائق المطلوبة.
- **الاختبارات المضافة:** تحت `test/integration_devices/` (5 ملفات، 36 اختباراً).
  - تعتمد حزمة `test/helpers/lan_host_harness.dart` القائمة (`LanHost`/`LanDevice`/`HostFixture`)، وهي نمط المشروع لتشغيل خادم LAN الحقيقي داخل العملية فوق SQLite في الذاكرة.
  - السلسلة الحقيقية `ApiRateLimiter → ApiAuthMiddleware → ApiHandler`، ومقبس loopback عبر `shelf_io`.
  - لم يُستعمل `ScenarioWorld` لأنه عالم خدمات محاسبية بلا خادم (`test/scenarios/scenario_world.dart:23-68`). الحزمة أعلاه هي النمط الموجود للخادم.
- **العيوب:** كل عيب وُجد كُتب له اختبار بالسلوك الصحيح مع `skip: 'DEFECT INT-xx …'`، فلا تحمرّ المجموعة. ثم شُغِّل بـ`--run-skipped` لإثبات فشله، والمخرجات في القسم 4.3.
- **ما لم يُستعمل:** لا PostgreSQL، ولا أجهزة حقيقية، ولا build_runner، ولا تغيير schema.
- **إصدار schema الحالي:** `schemaVersion => 197` (`lib/data/database/database.dart:663`).
  - خطة المخازن ما زالت تذكر 196 (`docs/plans/2026-10-23-warehouse-app-plan.md:22`، `:552`)، وهذه قيمة قديمة.

---

## 1. جدول الملخص

| # | العنصر | نوع الربط | الحكم | الدليل الرئيسي |
|---|---|---|---|---|
| E1 | خادم LAN والـAPI (`NetworkService` + `ApiHandler`) | HTTPS ذاتي التوقيع مع تثبيت بصمة (افتراضي)، منفذ 8080، shelf | **جاهز للإنتاج** (بعد الإصلاح؛ كان «جاهز بشروط») | `network_service.dart:794-828`؛ INT-03 وINT-05 مُصلَحان (القسم 8) |
| E2 | الاقتران وأنواع الأجهزة وسياسة المسارات | `POST /api/pair` برمز 8 أحرف (10 دقائق، مرة واحدة)؛ bearer = HMAC؛ سياسة حسب النوع | **جاهز للإنتاج** | `lan_pairing_service.dart:30-32,169-202`؛ `lan_device_route_policy.dart:65-81`؛ اختبارات الاقتران والسياسة كلها ناجحة |
| E3 | سطح مكتب عميل فرع / مرآة (`ServerProxy`, `OfflineSyncWorker`, `DeltaPullService`) | REST + سحب `GET /api/sync/pull` بعلامة مائية + طابور كتابة غير متصل | **جاهز للإنتاج** للمزامنة بالدلتا (بعد الإصلاح؛ كان «جاهز بشروط»)، مع بقايا موثّقة في 8.2 | INT-03 وINT-05 مُصلَحان ومُثبَتان على SQLite وPostgreSQL (القسم 8) |
| E4 | تطبيق PicPos كاشير (`mobile_pos`) | LAN، HTTPS مثبّت البصمة، `deviceKind:'pos'` | **غير مكتمل** (الاقتران والدخول مكتملان، البيع هيكل) | `mobile_pos/lib/shell/pos_shell.dart:30-32`؛ `pairing_test` 14/14 |
| E5 | تطبيق PicPos مخازن (`mobile_warehouse`) | LAN، HTTPS مثبّت البصمة، `deviceKind:'warehouse'`، `/api/m1/wh/*` + صندوق صادر مشفّر | **جاهز بشروط** | `lan_device_route_policy.dart:32-36`؛ اختبارات التطبيق 47/47؛ مختبر الأجهزة 107/113 (`DEVICE-LAB-RESULTS.md:210-219`) |
| E6 | تطبيق PicPos إدارة (`mobile_admin`) | سحابة `/manage/*`، لقطات موقّعة | **تجريبي** (3 تبويبات PlaceholderPage) | `mobile_admin/lib/shell/admin_shell.dart:39-51`؛ 20/20 |
| E7 | تطبيق PicPos Van (`mobile`) | سحابة `/mobile/*`، SQLCipher، صندوق صادر | **جاهز بشروط** (يتطلب خادم السحابة) | `mobile/lib/state/app_controller.dart:277-336`؛ 36/36 |
| E8 | الويب (`web/` + `lib/services/web_read`) | `POST /api/web/session` + قناة WebSocket `/webdb` للقراءة فقط | **جاهز بشروط** (مطفأ افتراضاً) | `network_service.dart:170-179`؛ `web_read_policy_interceptor_test` 22/22 |
| E8b | `web_app/` (UralCash على Supabase) | Supabase مباشرة | **غير مكتمل / خارج النظام** | `web_app/lib/data/database/supabase_database.dart:612-627` |
| E9 | شاشة العميل CFD | SSE عبر `/cfd` + `/api/cfd/stream`؛ HDMI عبر خادم محلي 52847؛ تسلسلي VFD | نمط الشبكة **جاهز بشروط** (بعد الإصلاح؛ كان «غير مكتمل»): تحذير الشهادة الذاتية في المتصفح، وINT-09. نمطا HDMI/التسلسلي لم يُتحقَّق منهما | INT-01 وINT-02 مُصلَحان؛ اختبار عبر مقبس حقيقي (القسم 8) |
| E10 | شاشة المطبخ KDS | قاعدة البيانات نفسها (تدفّقات drift)؛ للأجهزة البعيدة عبر سحب `work_orders` | **جاهز بشروط** (INT-10 فقط: لا `served`/`cancelled` من الواجهة) | INT-04 وINT-03 مُصلَحان (القسم 8) |
| E11 | الميزان (باركود مدمج + ميزان حيّ + رفع PLU) | EAN-13 مدمج عبر قارئ؛ COM/TCP 4001؛ بروتوكولات 8 علامات | باركود الميزان **جاهز للإنتاج** (INT-07 مُصلَح)؛ الميزان الحيّ ورفع PLU لم يُتحقَّق منهما | `scale_barcode_sqlite_test` 6/6؛ `scale_barcode_encoder_test` 4/4 |
| E12 | الطابعات ودرج النقد | طابور طباعة Windows (PDF)؛ درج: ESC p عبر winspool | **جاهز بشروط** (لا طباعة TCP 9100 مباشرة) | `pdf_compute_helper.dart:69-84`؛ `cash_drawer_service_io.dart:14-17,71-137`؛ اختبارات الطباعة 35/35 |
| E13 | قارئات الباركود (لوحة مفاتيح) | Keyboard-wedge في `TextField` مركّز | **جاهز للإنتاج** (سطح المكتب)، بلا اختبار مباشر | `pos_barcode_input.dart:77-179` |
| E14 | الربط السحابي (`cloud_sync`) + Supabase | HTTP/JSON إلى `server/` الخاص، Bearer + `x-desktop-link`؛ مطفأ افتراضاً | **جاهز بشروط** | `cloud_sync_service.dart:52-97`؛ `cloud_sync_*` 10/10 (واحد متجاوز لغياب `CLOUD_URL`) |
| E15 | الفوترة الإلكترونية (ETA مصر، JoFotara الأردن) | REST/OAuth إلى بوابات حكومية | **تجريبي** | `eta_service.dart:27` (الإصدار '0.9'، بلا توقيع) |

---

## 2. بطاقات المراجعة

> القوالب: ما هو / كيف يرتبط / الإعداد (مختصر، والتفصيل في القسم 3) / الأهلية التقنية / الأهلية الهندسية / الأمنية / المخاطر / الحكم.

### E1 — خادم LAN والـAPI

- **ما هو:** خادم HTTP مضمَّن في تطبيق سطح المكتب. ليس صنفاً مستقلاً، بل خط shelf يُبنى في `NetworkService.startServer(AppDatabase db, {int? port})` (`lib/services/network_service.dart:749`).
- **كيف يرتبط:**
  - الربط على `InternetAddress.anyIPv4` بالمنفذ الافتراضي 8080 (`network_service.dart:61`، `:823-828`). يُحفظ المنفذ في `network_server_port` (`:89`).
  - ترتيب الخط: CORS → بوابة الويب → محدِّد المعدل → المصادقة → سجل → `ApiErrors` → الموجِّه (`:794-801`).
  - النقل HTTPS افتراضياً. `LanTransportMode` له ثلاث قيم: `secure`، `custom`، `legacy_http` (`lib/services/lan_tls/lan_tls_manager.dart:24-38`). بلا اختيار مخزَّن يكون `secureSelfSigned` (`:47-61`).
  - البصمة SHA-256 للشهادة تُحسب عند البدء (`network_service.dart:834`). إن فشلت الشهادة المُدارة يرفض الخادم البدء بدل النزول إلى HTTP (`lan_tls_manager.dart:211-214`).
  - مع HTTP صريح يُسجَّل `SEC-WARN` (`network_service.dart:836-841`).
- **التشغيل التلقائي:** `autoStartNetworkServer` لا يبدأ الخادم في الوضع المستقل (`lib/main_desktop.dart:86-89`)، ويبدأه في الأوضاع الأخرى (`:115-120`).
- **الأهلية التقنية:**
  - مكتمل؛ لا `TODO`/`UnimplementedError` في `lib/services/api` (بحث القارئ).
  - يعمل بلا إنترنت (LAN فقط).
  - العملاء يرسلون ترويسة schema؛ العميل الأقدم من `ClientSchemaGate.minSupported` يأخذ 426 (`routes/api_get_sync_pull.dart:45-60`).
- **الأهلية الهندسية:**
  - **التوسّع:** صفحة السحب محدودة (`limit` مقصوص، `hasMore` بصف إضافي: `api_get_sync_pull.dart:138-208`).
  - **العزل بين الفروع:** `_resolveBranchScope`؛ الطلب بفرع غريب يُقصّ إلى فرع المستخدم، وبلا هوية تُرجَع الجداول المعاملاتية فارغة بلا `serverTime` (`api_get_sync_pull.dart:71-74`). أثبته اختبار «expired or forged session token».
  - **التزامن والاتّساق:** INT-03 وINT-05 (القسم 5).
- **الأمنية:**
  - TLS افتراضي (SEC-007 مُغلق في الكود: `docs/security/lan-tls.md:3`).
  - المحدِّد يأخذ عنوان الاتصال الفعلي لا XFF (`api_rate_limiter.dart:269-271`)، ما يعالج بند 2.1 في `docs/security/part2b-api-auth.md`.
  - قائمة منع أعمدة الاعتماد في السحب (`api_get_sync_pull.dart:261-282`).
  - **ملاحظة:** «خطة 2026-10-31 §القسم الأمني» غير موجودة. لا عنوان ولا قسم أمني في `docs/plans/2026-10-31-master-audit-and-fix-plan.md` (بحث عن `أمن`/`Security`/`SEC-` بلا نتيجة). الأقرب: FS-12 (صلاحية إقفال الفترة)، مُصلَح وفق `docs/plans/2026-11-01-phase2-fiscal-and-statements.md:20-28`. المقارنة هنا إذن مع `docs/security/*`.
- **المخاطر:** INT-03، INT-05، INT-11؛ الإبطال في الذاكرة فقط (INT-13).
- **الحكم (الأصلي): جاهز بشروط.**
  - الشرط الأول: خادم PostgreSQL (مُشغِّل `BEFORE INSERT` يختم `last_modified_at`: `database_pg_sync_infra.dart:238-294`)، أو إصلاح INT-03 لخادم SQLite.
  - الشرط الثاني: إصلاح INT-05.
- **الحكم بعد المرحلة الثانية: جاهز للإنتاج.** الشرطان استوفيا (القسم 8). البقايا المعروفة (INT-11 تصنيف المحدِّد، INT-13) منخفضة.

### E2 — الاقتران وأنواع الأجهزة وسياسة المسارات

- **ما هو:** `LanPairingService` (`lib/services/api/lan_pairing_service.dart`) و`LanPairingApiHandler` و`LanDeviceRoutePolicy`.
- **كيف يرتبط:**
  - **المسار:** `POST /api/pair`، يعترضه الوسيط قبل الموجِّه (`api_auth_middleware.dart:246-248`). الجسم: `pairingCode|code`، `deviceId`، `deviceName`، `deviceKind?`، `branchId?` (`lan_pairing_api_handler.dart:29-46`).
  - **الرمز:** 8 أحرف من `ABCDEFGHJKLMNPQRSTUVWXYZ23456789` (`lan_pairing_service.dart:78-85`).
    - صلاحيته 10 دقائق (`:30`)، وعرض واحد معلَّق في كل مرة؛ إصدار رمز جديد يستبدل السابق (`:165`).
    - يُستهلك عند النجاح فقط (`:186-189`)، ويُطابَق بلا حساسية لحالة الأحرف (`:199`).
    - 5 محاولات لكل IP في 10 دقائق متدحرجة (`:31-32`، `:456-464`).
  - **الأنواع:** `client`، `mirror`، `warehouse`، `admin`، `pos` (`lan_pairing_authz.dart:16`).
    - قواعد الشكل: `client` و`warehouse` يحتاجان فرعاً؛ `mirror` بلا فرع؛ `warehouse` يحتاج بصمة TLS (`lan_pairing_kinds.dart:20-34`).
    - قواعد المطالبة: انظر `:39-45`.
  - **رمز الجهاز:** `base64Url(HMAC-SHA256(installSecret, deviceId))` بلا انتهاء، يُبطَل بـ`revoke` (`lan_pairing_service.dart:466-484`).
  - **الترويسات:** `Authorization: Bearer`، `x-device-id`، و`x-session-token` لجلسة المستخدم (HMAC، 12 ساعة: `api_session_token.dart:29,39,114-155`).
  - **سياسة المسارات** (`lan_device_route_policy.dart`):

    | النوع | نوع القائمة | المسارات |
    |---|---|---|
    | `warehouse` | سماح فقط | `/api/m1/info`، `/api/auth/session`، `/api/m1/wh/*` (`:32-36`) |
    | `mirror` | منع | `/api/pos*`، `/api/pos-terminals`، `/api/sales/held*`، `/api/table-requests`، `/api/m1/wh`؛ مسموح `/api/m1/wh/desk` و`GET /api/pos-terminals` (`:39-72`) |
    | `pos` | منع | `/api/m1/wh`، `/api/mirror`؛ مسموح `/api/m1/wh/desk` (`:26-29`، `:73-78`) |
    | `client` / `admin` / بلا نوع | — | بلا قيد (`:79`) |

    المخالفة تُرجع `403 {"error":"device_scope"}` (`api_auth_middleware.dart:319-322`).
- **الإعداد:** القسم 3.2.
- **الأهلية التقنية:** مكتمل، ويعمل بلا إنترنت.
- **الأهلية الهندسية:**
  - العرض المعلَّق واحد فقط، فلا يمكن اقتران جهازين في وقت واحد (`docs/testing/DEVICE-LAB.md:46`).
  - العدّاد لكل IP في الذاكرة؛ إعادة تشغيل الخادم تصفّره.
- **الأمنية:**
  - الرمز سرّ وحيد قصير العمر، والمقارنة ثابتة الزمن (`:199-200`).
  - المفتاح المشترك القديم مطفأ على الخوادم الجديدة: `401 legacy_token_disabled` (`api_auth_middleware.dart:333-336`، `docs/audits/2026-10-24-mirror-and-admin-login/PAIRING-AND-TOKEN-GATES.md:32-44`). الخوادم القائمة تبقيه مفعَّلاً عن قصد (`:44`).
  - الجهاز المُبطَل يأخذ `401 device_revoked`.
- **المخاطر:** INT-11 (`/api/pair` غير مصنَّف في المحدِّد، ويأخذ IP الاتصال الخام)؛ INT-12 (سباق فرع جهاز المخازن).
- **الدليل الاختباري:** `lan_device_pairing_and_scope_test.dart` 18/18 ناجحة (القسم 4.2). تغطي: رمز صحيح ثم إعادة استعماله (401)، رمز خاطئ لا يحرق الصحيح، رمز منتهٍ بعد 10 دقائق و1 ثانية (401)، نوع غير مطابق (401 «رمز الإقران لا يخصّ هذا النوع من الأجهزة»)، المحاولة السادسة 429 ثم تعافٍ بعد النافذة، ومصفوفة 10 حالات للسياسة.
- **الحكم: جاهز للإنتاج.**

### E3 — سطح المكتب: عميل فرع ومرآة

- **ما هو:**
  - جهاز سطح مكتب ثانٍ في وضع «عميل» أو «مرآة».
  - يكتب عبر `ClientWriteInterceptor` → `ServerProxy`، ويطابِر الكتابات إلى `SyncOutbox` عند انقطاع الخادم (`lib/services/client_write_interceptor.dart:20-26`).
  - يقرأ عبر `DeltaPullService` بعلامة مائية لكل جدول.
- **كيف يرتبط:**
  - الاقتران برمز من نوع `client` (فرع) أو `mirror`.
  - السحب `GET /api/sync/pull?table=&since=<epoch s>` (`server_proxy_reads.dart:82-109`).
  - العلامة المائية = `serverTime` لأول صفحة، تُحفظ في `_watermark__<table>` (`delta_pull_service.dart:705,773,1357-1368`).
  - `OfflineSyncWorker`: إعادة محاولة أُسّية من 3 إلى 60 ثانية، 10 محاولات ثم dead-letter (`offline_sync_worker.dart:160,188-195`).
- **الأهلية التقنية:** مكتمل. العميل يعمل بلا الخادم (طابور)، ويحتاج الخادم للمزامنة.
- **الأهلية الهندسية:**
  - **التكرار:** الكتابة المكرّرة بنفس `globalId` متطابقة النتيجة (idempotent). أثبته اختبار «stored once … idempotent» (`api_product_handler.dart:67-78`).
  - **التسليم بالسحب الكامل:** الصف المكتوب من جهاز آخر يصل بالسحب الكامل (`since` محذوف)، وأثبته الاختبار.
  - **التسليم بالدلتا:** لا يصل على خادم SQLite (INT-03، أعيد إنتاجه: `last_modified_at on the host = null`).
  - **سباق العلامة المائية:** الصف المختوم في نفس الثانية يُفقد (INT-05، أعيد إنتاجه).
- **الأمنية:**
  - بوابة الدخول: `POST /api/auth/session` يرفض `forcePasswordChange` (`api_auth_handler.dart:170-240`).
  - نتائج تدقيق المرآة MIR-001…025 (`docs/audits/2026-10-24-mirror-and-admin-login/MIRROR-AUDIT.md:204-530`). أُعلن إصلاح بقايا الدخول في `LOGIN-LEFTOVERS-FIXES.md:6-32`. لم أتحقّق من كل بند MIR في الكود.
- **الحكم (الأصلي): جاهز بشروط** (INT-03 على خوادم SQLite، وINT-05).
- **الحكم بعد المرحلة الثانية: جاهز للإنتاج للمزامنة بالدلتا.** الصف الجديد يصل بالدلتا على SQLite وPostgreSQL، وصفّ ثانية العلامة يصل. البقايا: الإدراج بـSQL خامّ أو `batch.insert` على SQLite لا يُختم (8.2).

### E4 — PicPos كاشير (`mobile_pos`)

- **ما هو:**
  - `picpos_pos` 0.1.0+1، وصفه «Phase M-0: app shell only» (`mobile_pos/pubspec.yaml:1-9`)، 11 ملف dart.
  - الشبكة من الحزمة `packages/picpos_api_client`.
- **كيف يرتبط:**
  - يفحص `GET /api/m1/info` ويرفض إن `tls:false` (`mobile_pos/lib/session/pos_session.dart:124-152`).
  - ثم `POST /api/pair` بـ`deviceKind:'pos'`، والرد يجب أن يحمل `token` و`branchId` (`packages/picpos_api_client/lib/src/device_lan_client.dart:58-92`).
  - ثم `POST /api/auth/session`.
  - HTTPS مثبّت البصمة (`lan_pinning.dart:41-61`).
  - المنفذ الافتراضي 443 إن لم يُكتب منفذ (`mobile_pos/lib/screens/onboarding_screen.dart:75`)، بينما الخادم يعمل افتراضياً على 8080 (INT-14).
- **الأهلية التقنية:**
  - الاقتران والدخول والإبطال مكتملة.
  - البيع والمعلّقات والوردية والمرتجعات `PlaceholderPage` (`pos_shell.dart:30-32`؛ `DEVICE-LAB-RESULTS.md:281`).
  - مسارات `/api/m1/pos/*` معلَنة فقط (`contracts.dart:37-46`).
- **الأمنية:**
  - التثبيت إلزامي، والحمولة بلا بصمة تُرفض (`pairing_payload.dart:58-78`).
  - الأسرار في Keystore.
  - السياسة تمنعه من `/api/m1/wh` و`/api/mirror` (اختبار ناجح).
- **الدليل:** `mobile_pos/test/pairing_test.dart` 14/14.
- **الحكم: غير مكتمل** (لا يمكن البيع منه بعد).

### E5 — PicPos مخازن (`mobile_warehouse`)

- **ما هو:** 29 ملف dart: مستندات، استلام، جرد، تحويلات، موافقات، ملصقات، صندوق صادر.
- **كيف يرتبط:**
  - كالكاشير، لكن بـ`deviceKind:'warehouse'` (`packages/picpos_api_client/lib/src/wh_client.dart:49-66`).
  - الرمز يُصدر من بطاقة «PicPos مخازن» بزر «إقران هاتف مخازن» (`lib/presentation/settings_picpos/widgets/warehouse_devices_body.dart:141`)، ويشترط TLS (`:75`).
  - صندوق صادر SQLCipher بترتيب صارم و`x-idempotency-key`، و5 محاولات ثم `dead_letter` (`mobile_warehouse/lib/sync/wh_outbox.dart:74-97`).
- **الأهلية التقنية:**
  - مكتمل للمراحل W2–W5، وجداول `wh_mobile_*` خام بلا هجرة (`warehouse-app-plan.md:550-555`).
  - لم يُنفَّذ بعد: صندوق محاسب على سطح المكتب، FEFO، إنشاء جرد من الهاتف، `ScanIntentPlugin` (`:575`، `:593`، `:603`، `:614`).
- **الأهلية الهندسية:**
  - يعمل دون اتصال بالمكتب عبر الصندوق الصادر.
  - تسجيل الخروج يُبقي الصندوق، فتخرج العمليات تحت المستخدم التالي (`DEVICE-LAB-RESULTS.md:103`). أما الكود الحالي فيرسل عمليات المالك المسجَّل فقط وفق قراءة `wh_outbox.dart` من القارئ، ولم أتحقّق منه.
- **الأمنية:**
  - قائمة سماح فقط. أثبت الاختبار أن `/api/products` و`/api/sync/pull` يأخذان `403 device_scope` لجهاز مخازن.
  - البند مفتوح: «Session tokens are not invalidated on logout» (`warehouse-app-plan.md:540`).
- **الدليل:**
  - `mobile_warehouse` session/outbox_drain/domain_errors: 47/47.
  - مختبر الأجهزة (ليس من هذه الجلسة): 107 PASS / 4 FAIL / 2 N/A (`DEVICE-LAB-RESULTS.md:210-219`)، وفشل واحد باقٍ W14.4b (`:299-316`).
- **الحكم: جاهز بشروط** (إعادة المختبر على commit مسجَّل: `warehouse-app-plan.md:657`؛ إغلاق W14.4b).

### E6 — PicPos إدارة (`mobile_admin`)

- **كيف يرتبط:**
  - سحابي، لا LAN: `POST /manage/pair` ثم `/manage/login`، و`GET /manage/snapshots` (`packages/picpos_api_client/lib/src/manage_client.dart:226-262`).
  - الثقة عبر توقيع اللقطات بمفتاح سطح المكتب المثبّت (`:155-162`)، مع تأكيد البصمة يدوياً (`mobile_admin/lib/admin_session.dart:109-165`).
- **الأهلية:**
  - 3 تبويبات `PlaceholderPage` (`admin_shell.dart:39-51`).
  - أوامر step-up والاستعلام ترمي `not_available_in_m1` (`manage_client.dart:320-334`).
- **الدليل:** 20/20 (admin_flow + security_and_lock).
- **الحكم: تجريبي.**

### E7 — PicPos Van (`mobile`)

- **كيف يرتبط:**
  - سحابي: `/mobile/pair` و`/mobile/login` (PIN) و`/mobile/sync/push|pull` و`/mobile/bootstrap` (`mobile/lib/state/app_controller.dart:156-336`).
  - العنوان الافتراضي `http://10.0.2.2:18080` (`mobile/lib/screens/pairing_screen.dart:13`)، وهو عنوان المحاكي.
  - مجدول كل 5 دقائق مع backoff من 5 ثوانٍ إلى 15 دقيقة (`mobile/lib/sync/sync_scheduler.dart:27-57`).
- **الأمنية:**
  - لا تثبيت شهادة.
  - M-1 (High) في `docs/security/part1-cloud-mobile.md`: HTTP مقبول في الإصدار. الكود الحالي يفرض `UrlPolicy.release` بـHTTPS فقط في الإصدار (`mobile/lib/data/cloud_api.dart:38-56`، قراءة القارئ)، و`cloud_api_policy_test` ناجح.
- **الدليل:** 36/36. مختبر الأجهزة يغطّيه بفحص دخان فقط (`DEVICE-LAB.md:172`).
- **الحكم: جاهز بشروط** (خادم سحابي `server/` منشور بـHTTPS؛ لم يُتحقَّق منه هنا).

### E8 — الويب

- **ما هو:**
  - `web/` هو هدف الويب لتطبيق Flutter الجذري (`lib/main_web_entry.dart`).
  - الدخول `POST /api/web/session`، ثم تذكرة `POST /api/web/ws-ticket` (30 ثانية)، ثم `wss://…/webdb` للقراءة (`lib/web/web_session.dart:62-234`).
  - جهة الخادم `lib/services/web_read`: SELECT واحد على جداول مسموحة، والأعمدة الحساسة مُفرَّغة.
- **الإعداد:** مطفأ افتراضاً. البوابة تُرجع 404 (`network_service.dart:170-179`). المفتاح «تفعيل الوصول من المتصفح» (`lib/presentation/settings_picpos/widgets/web_access_settings_panel.dart:79`) يحتاج إعادة تشغيل الخادم (`:56`).
- **الأمنية:** W-1 وW-2 (`docs/security/part2a-webdb.md`) معالَجان في الكود وفق القارئ (`web_read_policy_interceptor.dart:68,236-238,361`).
- **الدليل:** `web_read_policy_interceptor_test` 22/22، و`api_web_session_test` 25/25.
- **الحكم: جاهز بشروط** (قراءة فقط؛ الكتابة تحتاج `enableWebSessionWrites`: `api_auth_middleware.dart:136-137`).
- **E8b `web_app/`:** تطبيق UralCash قديم على Supabase. يقرأ `password_hash` إلى العميل (`web_app/lib/data/database/supabase_database.dart:612-627`). **غير مكتمل وخارج النظام**، ولا يُوثَّق في الدليل.

### E9 — شاشة العميل CFD

- **ما هو:** `CfdService` (singleton) بأربعة أنماط نقل `network|serial|usb|hdmi` (`lib/services/cfd_service.dart`، `lib/services/cfd/*`). `CfdController` يستمع للسلة ويبثّ (`lib/presentation/pos/providers/cfd_controller.dart:7-25`).
- **كيف يرتبط:**
  - **الشبكة:** صفحة `GET /cfd` تفتح `EventSource('/api/cfd/stream')` (`api_html_templates.dart:338`). الحدث `data: <json>\n\n` (`cfd_network_transport.dart:39-66`).
  - **HDMI:** خادم مستقل على `127.0.0.1:52847` (`cfd_hdmi_transport.dart:31,69`)، يفتح Chrome/Edge بـ`--app` (`:176-179`).
  - **تسلسلي:** ESC/POS لشاشة VFD 2×20.
- **الأهلية التقنية:**
  - المسار داخل العملية من السلة إلى الحدث يعمل (اختباران ناجحان).
  - **نمط الشبكة مكسور مرتين:**
    - INT-01: `/api/cfd/stream` و`/api/menu` غير معفيين من المصادقة، والمتصفح لا يرسل bearer، فيرجع **401**.
    - INT-02: `Response.ok(Stream<String>)` يفشل بـ`type 'String' is not a subtype of type 'List<int>'` حتى مع bearer صحيح.
  - الإعدادات لا تُحمَّل عند الإقلاع إلا بفتح بطاقة الإعدادات (`CfdService.loadSettings` يُستدعى من بطاقتي الإعداد فقط، قراءة القارئ)، فنمطا HDMI/التسلسلي لا يعودان بعد إعادة التشغيل (INT-09).
- **الأمنية:** `/cfd` بلا مصادقة عمداً، ولا يحمل بيانات. XSS في `/cfd` و`/menu` بند متوسط في `part2b-api-auth.md`؛ لم أتحقّق من حالته.
- **الدليل:** `cfd_customer_display_flow_test` 3 ناجحة، و2 متجاوزة لعيبين أعيد إنتاجهما.
- **الحكم (الأصلي):** نمط الشبكة **غير مكتمل**. HDMI والتسلسلي لم يُشغَّلا (يحتاجان شاشة/منفذ).
- **الحكم بعد المرحلة الثانية:** نمط الشبكة **جاهز بشروط**. متصفّح بلا اعتماد يفتح `/cfd` ويستقبل حدث السلة عبر مقبس حقيقي (اختبار ناجح). الشروط: قبول تحذير الشهادة الذاتية مرة لكل جهاز عرض (`DEPLOYMENT.md`)، وINT-09. ملاحظة: رأس الاستجابة يخرج مع أول حدث، فشاشة تُفتح والسلة فارغة تبقى «تتصل» حتى أول تغيير في السلة (لا حالة أولية تُرسل عند الاتصال؛ تصميم قائم لم يُغيَّر).

### E10 — شاشة المطبخ KDS

- **ما هو:**
  - `KitchenDisplayScreen` (`lib/presentation/kitchen/screens/kitchen_display_screen.dart:85`) فوق `watchPendingOrders()`/`watchOrdersByStation()` (`:119-120`).
  - الطلبات تُنشأ من الطاولات فقط في `_sendToKitchen` (`table_pos_operations.dart:491-541`)، وهذا مثبَّت بـ`kitchen_work_orders_from_tables_only_test`.
- **كيف يرتبط:**
  - لا نوع جهاز KDS ولا مسار شبكي خاص؛ الشاشة تقرأ القاعدة المحلية.
  - على جهاز آخر تصل `work_orders` بالسحب، وهي جدول معاملاتي يحتاج جلسة (`api_sync_pull_tables.dart:192-233`).
- **الأهلية التقنية:**
  - الإنشاء والعرض حسب المحطة والأولوية وانتقالات الحالة pending → preparing → ready، وقائمة الجاهز: كلها تعمل (اختباران ناجحان).
  - **ربط التصنيف بمحطة ينهار على SQLite** (INT-04)، فكل الطلبات تذهب للمحطة الافتراضية 'kitchen'.
  - الواجهة لا تضبط `served` ولا `cancelled` أبداً؛ المستدعون الوحيدون للحالة عند `kitchen_display_screen.dart:640,644,651`. لذلك `getAveragePrepTime` يبقى 0 (`kitchen_dao.dart:194-216`) (INT-10).
- **الأهلية الهندسية:** على جهاز بعيد يصل الطلب بالسحب الكامل فقط على خادم SQLite (INT-03).
- **الحكم (الأصلي): جاهز بشروط** (KDS على نفس جهاز الخادم أو خادم PG؛ إصلاح INT-04 لتوجيه المحطات).
- **بعد المرحلة الثانية: جاهز بشروط** بشرط واحد هو INT-10. ربط التصنيف بالمحطة يعمل على SQLite وPostgreSQL، والطلب الجديد يصل KDS بعيداً بالدلتا.

### E11 — الميزان

- **باركود الميزان (EAN-13 مدمج):**
  - `ScaleBarcodeHandler.tryParse` (`lib/presentation/pos/services/scale_barcode_handler.dart:105`) بصيغة `[بادئة][PLU][قيمة][تحقق]`.
  - الافتراضي: وزن 21، سعر 20، وزن بديل 22، PLU 5 خانات، قاسم 1000 للوزن و100 للسعر (`scale_barcode_config.dart:100-112`).
  - الوضعان **مطفآن افتراضاً** منذ commit `538ff0ec` (2026-11-04). المفتاح المفقود يعني مفعَّلاً فقط إن حُفظت بادئة (`:137-147`).
  - البحث بالترتيب: PLU، ثم الكود، ثم الكود بلا أصفار، ثم الباركود (`:247-286`).
  - السعر صفر في وضع السعر مرفوض (`:321-328`).
- **الميزان الحيّ:** `ScaleService` عبر COM أو TCP، المنفذ 4001 افتراضاً (قراءة القارئ لـ`scale_service_io.dart:145-165`؛ لم أفتحه بنفسي).
- **رفع PLU:** `ScaleProtocolHandler.upload` لثماني علامات (`scale_protocols.dart:58`؛ قراءة القارئ).
- **الدليل:**
  - `scale_barcode_sqlite_test` 4/4 على SQLite حقيقي عبر `RepositoryBarcodeAdapter`: وزن، سعر، ملف مخصّص بادئة 27 و4 خانات، ورفض (رقم تحقق خاطئ، PLU مجهول، طول خاطئ، وضع مطفأ).
  - INT-07: مفاتيح الإعداد القديمة تُتجاهل في طول PLU.
  - INT-06: اختبار قائم فاشل على HEAD.
- **الحكم:** باركود الميزان **جاهز للإنتاج** (مع ملاحظة INT-07 للتنصيبات القديمة). الميزان الحيّ ورفع PLU **لم يُتحقَّق منهما** (يحتاجان جهازاً). اختباراتهما الوحدوية القائمة لم تدخل هذا التشغيل؛ القائمة في القسم 6.

### E12 — الطابعات ودرج النقد

- **الطباعة:** كل مستند يتحوّل PDF ويُرسل بـ`Printing.directPrintPdf` إلى طابور Windows (`lib/services/printing/pdf_compute_helper.dart:69-84`).
  - نوع «شبكة» في الواجهة (IP ومنفذ 9100) يُستعمل فقط لمطابقة طابعة نظام (`printer_resolver.dart:80-91`)؛ لا اتصال TCP 9100 مباشر.
  - لا طباعة Bluetooth على سطح المكتب. تطبيق المخازن يطبع ملصقات SPP/9100 (`warehouse-app-plan.md:611`)، ولم يُتحقَّق منه.
- **الدرج:** البايتات `1B 70 00 19 FA` ثم `1B 70 01 19 FA` (`cash_drawer_service_io.dart:14-17`) عبر `winspool.drv`، ثم بدائل `copy /b` و`print /d:` مع حارس أسماء الطابعات SEC-015 (`:41-42,152-179`).
  - يفتح تلقائياً بعد الدفع، أو يدوياً بصلاحية `pos_open_drawer` (`picpos_pos_drawer.dart:22-60`).
- **عيوب صغيرة:**
  - رسالة اختبار الدرج تُعرض بنوع خطأ دائماً، حتى عند النجاح (`hardware_settings_widget.dart:307`؛ قراءة القارئ).
  - عنوان شاشة الطابعات غير مترجم (`printers_picpos_screen.dart:35,43`).
- **الدليل:** `print_escpos_test` 23/23 (يختبر PDF الإيصال، لا ESC/POS خاماً)، و`print_kitchen_label_test` 12/12. لا اختبار لفتح الدرج غير حارس الاسم.
- **الحكم: جاهز بشروط** (طابعة مثبَّتة في Windows باسم مطابق؛ الدرج موصول بطابعة الإيصال).

### E13 — قارئات الباركود

- **كيف يعمل:** `PosBarcodeInput` حقل نص مركّز.
  - الإرسال بـEnter أو بوصول CR/LF/Tab (`lib/presentation/pos/widgets/pos_barcode_input.dart:123,274`).
  - تنظيف المحارف وتحويل الأرقام العربية (`:77-110`).
  - debounce 150 مللي ثانية (`:162-179`).
- **المخاطر:**
  - مسحة ثانية حقيقية خلال 150 مللي ثانية تُسقط.
  - التعليق في `:278` يذكر دعم «no Enter suffix» وقد أُزيل (`:116-122`).
  - على الهواتف: `packages/picpos_device` يميّز الانفجار السريع + Enter عن الكتابة البطيئة (`device_test` ناجح).
- **الحكم: جاهز للإنتاج** لسطح المكتب (قارئ مضبوط على لاحقة Enter)، بلا اختبار مباشر.

### E14 — الربط السحابي وSupabase

- **الربط السحابي:**
  - HTTP/JSON إلى `server/` الخاص بالمشروع: `Authorization: Bearer <secret>` و`x-desktop-link` (`lib/services/cloud_sync/cloud_link_api.dart:41-85`).
  - مطفأ افتراضاً، ولا يعمل على عملاء LAN (`cloud_sync_service.dart:52-53,311`). الدورة كل 5 دقائق (`:81-82`).
  - التعارض: المستند الفاشل يصبح تعارضاً محلياً يُعاد بطلب المشغّل (`:189-241`). لا backoff.
- **Supabase:** خلفية ويب `web_app` فقط، ومفاتيحها `--dart-define` فارغة افتراضاً (`lib/core/config/supabase_config.dart:12-34`).
- **الدليل:** `cloud_sync_i3_test` 7 (منها 1 متجاوز لغياب `CLOUD_URL`)، `cloud_sync_mobile_k_test` 3، شاشة التعارضات 2. اختبارات العميل في `picpos_api_client` 90 ناجحة و1 متجاوز (`CLOUD_URL`).
- **الحكم: جاهز بشروط** (خادم سحابي منشور؛ الاختبار الحيّ لم يُشغَّل).

### E15 — الفوترة الإلكترونية

- **ETA مصر:** OAuth client-credentials، وإرسال ثم استطلاع (`lib/services/e_invoicing/eta_service.dart:34-40,286-346`).
  - الإصدار الافتراضي `'0.9'` (`:27`)، ولا حقل `signatures` وفق القارئ.
  - `Content-Length` بعدد المحارف لا البايتات (`:203`)، وقد يفشل مع العربية.
- **JoFotara:** نقاط النهاية لم تُطابَق مع المواصفة الرسمية (قراءة القارئ).
- **الحكم: تجريبي** (الإنتاج الحكومي يتطلب توقيعاً؛ لم يُتحقَّق منه).

---

## 3. الإعداد خطوة بخطوة (مادة الدليل)

> النصوص بين «» هي نصوص الواجهة كما في الكود. المرجع لكل خطوة بين قوسين.

### 3.1 تشغيل الجهاز الرئيسي خادماً (E1)

1. الإعدادات ← «ربط التطبيقات والأجهزة» (`linked_devices_section.dart:39`) ← كتلة «الشبكة المحلية» (`:137`) ← «وضع هذا الجهاز» (`:273`).
2. في نافذة «وضع التشغيل» اختر «سيرفر» (`network_mode_settings_picpos.dart:70,80`).
3. اضغط «تشغيل» (`:348`). يجب أن ترى «🔒 السيرفر يعمل عبر HTTPS (TLS مفعَّل)» (`:364`).
   - إن ظهر «السيرفر قيد التشغيل (HTTP — غير مشفَّر)» (`:365`)، فخيار «السماح بـ HTTP غير مشفَّر (خيار قديم — غير موصى به)» مفعَّل (`lan_transport_section.dart:54`). أطفئه.
4. البصمة تظهر تحت «بصمة شهادة الخادم (SHA-256)» (`lan_transport_section.dart:48`). المنفذ الافتراضي 8080 (`network_service.dart:61`).
   - لا حقل منفذ في شاشة الوضع (قراءة القارئ)، والمنفذ يظهر في «السيرفر متوقف — المنفذ {port}» (`linked_devices_section.dart:259`).
5. اسمح بالمنفذ في جدار حماية Windows (لم يُتحقَّق منه في المثبّت).

### 3.2 إصدار رمز اقتران لجهاز (E2)

1. على الخادم وهو يعمل: «اقتران جهاز جديد» (`linked_devices_section.dart:329`؛ معطَّل إن لم يكن الوضع سيرفر يعمل).
2. «نوع الجهاز المراد إقرانه» (`lan_pairing_kind_dialog.dart:53`). اختر:
   - «جهاز فرع (محاسب / مخزني / إداري)» ← `client`
   - «نقطة بيع (كاشير / مندوب)» ← `pos`
   - «كونسول مدير الفروع (المرآة)» ← `mirror`
   - «تطبيق الإدارة على الهاتف» ← `admin`
   
   (`:17-20`). لـ`client` و`pos` اختر «الفرع» (`:82-83`).
3. تظهر نافذة «إقران جهاز» بالرمز و«صالح لمدة {p0} دقائق ولمرة واحدة» (`lan_pairing_dialog.dart:73,89`). زر «نسخ بيانات QR» ينسخ النص فقط؛ لا صورة QR (`:101`).
4. لهاتف المخازن: بطاقة «PicPos مخازن» ← «إقران هاتف مخازن» ← «اختر فرع الهاتف» (`warehouse_devices_body.dart:141,47`). يتطلب TLS (`:75`).
5. الإلغاء: «إلغاء الربط» (`linked_devices_section.dart:221`)، فيأخذ الجهاز `401 device_revoked`.
6. **قيود للدليل:**
   - رمز واحد معلَّق في كل مرة؛ إصدار رمز جديد يُبطل السابق.
   - 5 محاولات خاطئة من نفس العنوان توقف الاقتران 10 دقائق برسالة «تم تجاوز محاولات الإقران؛ أعد المحاولة بعد 10 دقائق» (`lan_pairing_api_handler.dart:107-110`).

### 3.3 ربط سطح مكتب فرع بالخادم (E3)

1. معالج التشغيل الأول: «فرع تابع للسيرفر الرئيسي» (`first_run_texts.dart:115`). المرآة تحت «خيارات متقدمة» (`step_mode.dart:104`).
2. خطوة الربط: «عنوان السيرفر الرئيسي»، «المنفذ»، «اسم هذا الجهاز»، «رمز الإقران (8 أحرف من السيرفر الرئيسي)»، ثم «إقران واعتماد الربط» (`step_link.dart:77,90,105,113,136`). النتيجة «تم الربط» (`:142`).
3. سجّل الدخول بمستخدم الخادم. أول دخول يُتحقَّق منه على الخادم.
4. بديل من الإعدادات (عميل قائم): «عنوان السيرفر: » ← «رمز إقران الجهاز» ← «إقران الجهاز بالرمز» ← «اختبار الاتصال» ← «حفظ وربط» (`network_mode_settings_picpos.dart:577,616,637,673,743`).
5. ~~**تنبيه للدليل** (إلى أن يُصلَح INT-03 وINT-05): التعديلات الجديدة قد لا تظهر على الجهاز الآخر إلا بمزامنة كاملة.~~ أُصلحا في المرحلة الثانية؛ لا حاجة للتنبيه.

### 3.4 PicPos مخازن على الهاتف (E5)

1. أصدِر الرمز (3.2 الخطوة 4).
2. في التطبيق: «Scan QR code»، أو يدوياً «Office address (e.g. 192.168.1.10:8080)» + «Pairing code» + البصمة (`mobile_warehouse/lib/screens/onboarding_page.dart:118-154`، `strings.dart:274`).
3. سجّل الدخول بمستخدم يملك `warehouse_mobile_access` (`wh_read_handlers.dart:82`)، ثم PIN محلي.
4. العمليات دون اتصال تُطابَر وتُرسل عند فتح التطبيق أو من صفحة الصادر (`warehouse_shell.dart:49`).

### 3.5 PicPos كاشير (E4، عرض المرحلة M-0 فقط)

1. أصدِر رمز «نقطة بيع» مع فرع له رمز. فرع بلا رمز يرجع 409 «لا يمكن إقران جهاز POS بفرع دون رمز» (`lan_pairing_api_handler.dart:127-130`).
2. في التطبيق «Scan QR code»، أو يدوياً: العنوان **مع المنفذ صراحةً** (مثل `192.168.1.10:8080`؛ بدونه يُفترض 443، INT-14)، والرمز، والبصمة، ثم «Pair».
3. «Sign in» بمستخدم يملك `pos_access`.

### 3.6 PicPos Van وPicPos إدارة (E6، E7)

1. فعّل الربط السحابي (3.11).
2. Van: «إصدار رمز اقتران لمندوب» (`linked_devices_section.dart:429`). في التطبيق «Server address» + «Pairing code» + «Pair» (`mobile/lib/l10n/strings.dart:16-19`)، ثم دخول PIN.
3. إدارة: «تفعيل تطبيق الإدارة» (`linked_devices_section.dart:895`). في التطبيق الصق نص العرض أو أدخل الرمز ذا الأحرف الثمانية، ثم أكّد بصمة مفتاح التوقيع (`admin_session.dart:109-165`).

### 3.7 الوصول من المتصفح (E8)

1. في شاشة وضع التشغيل (أسفلها) فعّل «تفعيل الوصول من المتصفح» (`web_access_settings_panel.dart:79`)، وحدّد «مجلد ملفات الويب (build/web)» (`:107`)، ثم «حفظ إعدادات الويب» (`:123`).
2. أعد تشغيل الخادم، وافتح `https://<عنوان الخادم>:<المنفذ>/` من المتصفح.

### 3.8 شاشة العميل (E9)

- ~~لا يُوثَّق نمط «شبكة» للمستخدم قبل إصلاح INT-01 وINT-02.~~ أُصلحا. نمط «شبكة»: شغّل السيرفر، ثم افتح `https://<عنوان الخادم>:<المنفذ>/cfd` من متصفح التابلت واقبل تحذير الشهادة مرة واحدة. الشاشة تتحدّث مع أول تغيير في السلة.
- HDMI/تسلسلي (لم يُتحقَّق منهما بجهاز): الإعدادات ← «التكاملات والخدمات» ← «شاشة العميل والمنيو» (`cfd_settings_card.dart:72`):
  1. «تفعيل شاشة العميل» (`:86`).
  2. «نوع الاتصال» (`:115`).
  3. «تحديث المنافذ» للتسلسلي (`:620`).
  4. «اختبار الاتصال» (`:179`).
  5. «حفظ وتطبيق» (`:191`).
- افتح الإعدادات مرة بعد كل إعادة تشغيل (INT-09).

### 3.9 شاشة المطبخ (E10)

1. القائمة الرئيسية ← «المطبخ» (`app_main_screen_catalog.dart:152`).
2. الإعدادات ← «التكاملات والخدمات» ← «شاشة المطبخ»، بصلاحية `kdsSettings` (`settings_picpos_sections_services.dart:138`): «إضافة محطة» ← «اسم المحطة»، «رمز المحطة» (`kds_settings_widget.dart:62,246,254`).
3. «ربط التصنيف بالمحطة» (`:113`): أُصلح INT-04 في المرحلة الثانية، فيمكن توثيقه.
4. الطلب يُرسَل من شاشة الطاولات، ويظهر فوراً على شاشة المطبخ على الجهاز نفسه (اختبار ناجح).

### 3.10 الميزان (E11)

1. الإعدادات ← «الأجهزة والطباعة» ← «باركود الميزان» (`settings_picpos_sections_core.dart:143`).
2. فعّل «تفعيل باركود الوزن» و/أو «تفعيل باركود السعر (المجموع)» (`scale_barcode_settings_panel.dart:198,220`). **الوضعان مطفآن افتراضاً.**
3. اضبط «البادئة (Prefix)» و«خانات PLU» و«معامل القسمة» (`:325,333,339`) لتطابق الميزان، ثم «حفظ» (`:270`).
4. أدخل رقم PLU في بطاقة الصنف؛ البحث يبدأ به.
5. الميزان الحيّ: «إعدادات الأجهزة» ← «الميزان الرقمي» ← «طريقة الاتصال»: «COM Port (USB/RS232)» أو «شبكة (TCP/IP)» ← «اتصال» ← «اختبار» (`hardware_scale.dart:167,200-203,342,346`). لم يُتحقَّق منه بجهاز.

### 3.11 الطابعات والدرج (E12)

1. ثبّت الطابعة في Windows أولاً.
2. الإعدادات ← «الأجهزة والطباعة» ← «إدارة الطابعات» (`settings_picpos_tiles.dart:114`) ← «إضافة طابعة» (`printers_screen.dart:158`).
3. اختر الغرض («إيصال البيع السريع»، «طابعة المطبخ»…) والنوع («USB»، «COM»، «شبكة»)، و«اسم الطابعة في النظام» (`:513-600`).
4. الدرج: «إعدادات الأجهزة» ← «درج النقد» ← «اسم الطابعة (للدرج)» ← «اختبار فتح الدرج» (`hardware_settings_widget.dart:285-296`). زر الدرج في نقطة البيع: «زر الدرج» (`pos_settings_widget_main_section.dart:230`).

### 3.12 الربط السحابي (E14)

«ربط التطبيقات والأجهزة» ← «الاتصال بالسحابة» ← «إعدادات الربط السحابي» (`cloud_link_settings_block.dart:90,129`):

1. «تفعيل الربط».
2. «عنوان السيرفر السحابي».
3. «معرّف الربط».
4. «مفتاح الربط».
5. «الفاصل الزمني للمزامنة (دقائق)».
6. «حفظ» ثم «اختبار الاتصال» (`cloud_link_settings_screen.dart:133-166`).

### 3.13 قارئ الباركود (E13)

اضبط القارئ على لاحقة Enter (CR). الحقل في نقطة البيع يستقبل المسح مباشرة (`pos_barcode_input.dart:274`).

---

## 4. نتائج الاختبارات

كل الأوامر من `D:\PICPOS-ERP` بعد `. D:\qa\luna_tools.ps1; Clear-SqliteLock`. السجلات الكاملة في `D:\qa\integ_review\*.log`.

### 4.1 الاختبارات القائمة (46 ملفاً)

```
flutter test --concurrency=1 --dart-define=APP_BRAND=picpos --reporter expanded <46 files>
10:53 +362 ~1 -1: Some tests failed.
```

| الملف | عدد | الملف | عدد |
|---|---|---|---|
| integration/first_run_pairing_to_login_real_host_test | 5 | unit/api_rate_limiter_test | 18 |
| integration/lan_device_credentials_flow_test | 13 | unit/api_session_token_test | 12 |
| integration/legacy_token_console_compat_test | 2 | unit/api_web_session_test | 25 |
| integration/mirror_pair_by_code_client_test | 4 | unit/auth/offline_login_branch_device_test | 20 |
| integration/sync_client_server_test | 5 | unit/device_pairing_permission_test | 6 |
| integration/wh_lan_transfer_route_test | 8 | unit/go_blockers_tls_pinning_test | 9 |
| integration/cloud_sync_i3_test | 7 (1 متجاوز: CLOUD_URL) | unit/lan_pairing_security_test | 2 |
| integration/cloud_sync_mobile_k_test | 3 | unit/lan_pairing_test | 12 |
| scenarios/sc_n_api_sale_test | 2 | unit/lan_pairing_warehouse_kind_test | 7 |
| security/lan_pairing_tls_pin_test | 7 | unit/legacy_device_seed_test | 2 |
| security/lan_tls_test | 13 | unit/offline_sync_sales_rejection_test | 2 |
| security/legacy_token_gate_test | 5 | unit/offline_sync_worker_journal_dispatch_test | 6 |
| security/pos_device_pairing_test | 7 | unit/picpos_lite_kitchen_policy_test | 5 |
| services/login_rate_limiter_test | 10 | unit/print_escpos_test | 23 |
| services/network_service_tls_test | 7 | unit/print_kitchen_label_test | 12 |
| services/scale_barcode_handler_test | 14 | unit/scale_barcode_config_test | 8 |
| services/web_read/web_read_policy_interceptor_test | 22 | **unit/scale_barcode_encoder_test** | **3 (1 فاشل)** |
| structural/kitchen_work_orders_from_tables_only_test | 5 | unit/scale_barcode_oversell_test | 6 |
| unit/api/lan_pos_route_policy_test | 3 | widget/lan_pairing_dialog_test | 1 |
| unit/api/mirror_device_pairing_test | 12 | widget/lan_pairing_kind_dialog_test | 3 |
| widget/legacy_token_section_test | 1 | widget/scale_barcode_settings_panel_test | 3 |
| widget/settings_devices_section_test | 15 | widget/settings_picpos/cloud_sync_conflicts_screen_test | 2 |
| widget/settings_picpos/linked_devices_collapsible_test | 2 | widget/task_6b_kitchen_manage_permission_gate_test | 7 |

**الفشل الوحيد** (موجود قبل أي تغيير مني، INT-06):

```
test/unit/scale_barcode_encoder_test.dart: round-trips scale payloads through the production parser [E]
  Expected: <1>
    Actual: <null>
  test\unit\scale_barcode_encoder_test.dart 46:7
```

### 4.2 الاختبارات الجديدة (`test/integration_devices/`)

```
flutter test --concurrency=1 --dart-define=APP_BRAND=picpos --reporter expanded test/integration_devices
02:10 +29 ~7: All tests passed!
```

| الملف | ناجح | متجاوز (عيب) | ما يثبته |
|---|---|---|---|
| `lan_device_pairing_and_scope_test.dart` | 18 | 0 | رمز صحيح / خاطئ / منتهٍ / مُعاد استعماله؛ نوع غير مطابق؛ حد محاولات الاقتران (429)؛ مصفوفة `device_scope` لعشر حالات؛ جلسة منتهية أو مزوّرة = مجهول؛ بلا bearer 401؛ مُبطَل `401 device_revoked`؛ محدِّد المعدل 429 + `retry-after: 60` وعزل الفئات |
| `device_to_device_sync_test.dart` | 2 | 3 (INT-03 ×2، INT-05) | منتج من الجهاز أ يُخزَّن مرة واحدة (إعادة الإرسال متطابقة) ويصل الجهاز ب بالسحب الكامل؛ طلب مطبخ يصل جهازاً بعيداً بالسحب الكامل |
| `scale_barcode_sqlite_test.dart` | 4 | 1 (INT-07) | وزن، سعر، ملف مخصّص، حالات رفض، على SQLite وبالمستودعات الإنتاجية |
| `cfd_customer_display_flow_test.dart` | 3 | 2 (INT-01، INT-02) | السلة تصل كل شاشة كحدث SSE ثم شاشة الترحيب؛ الحقول المخفية لا تخرج؛ `/cfd` بلا اعتماد |
| `kds_kitchen_order_flow_test.dart` | 2 | 1 (INT-04) | الطلب يظهر على محطته وعلى «كل المحطات» لا على غيرها؛ الترتيب بالأولوية؛ الجاهز يخرج من الطابور إلى قائمة نقطة البيع |

### 4.3 إثبات العيوب (`--run-skipped`)

```
flutter test --concurrency=1 --dart-define=APP_BRAND=picpos --reporter expanded --run-skipped test/integration_devices
02:33 +29 -7: Some tests failed.
cfd …the display page can open its event stream without a device bearer [E]   Expected: <200>  Actual: <401>          (INT-01)
cfd …a client that holds the stream receives the cart event as bytes [E]      type 'String' is not a subtype of type 'List<int>' in type cast   (INT-02)
sync …a product created on device A arrives in device B's next delta pull [E] Actual: [] … last_modified_at on the host = null   (INT-03)
sync …a row stamped in the same second as the reader's watermark … [E]       Actual: []  (الشرط المسبق nowSec == w0 تحقّق)  (INT-05)
sync …kitchen … a new order reaches the remote device through the watermark delta [E]  rows=[]   (INT-03)
kds …mapping a category to a station in KDS settings routes that category [E] Invalid argument (params[1]): Allowed parameters must either be null or bool, int, num, String or List<int>.: Instance of 'Variable<int>'   (INT-04)
scale …an install that only has the legacy keys … [E]                         Expected: <1>  Actual: <null>   (INT-07)
```

### 4.4 الحراس الستة (بعد إضافة الاختبارات)

```
flutter test --concurrency=1 --dart-define=APP_BRAND=picpos --reporter expanded test/structural/file_size_ratchet_test.dart test/structural/i18n_coverage_test.dart test/structural/i18n_runtime_safety_test.dart test/structural/dark_mode_guard_test.dart test/structural/analytics_parity_test.dart test/unit/presentation_db_import_guard_test.dart
00:33 +14: All tests passed!
```

### 4.5 تطبيقات الجوال والحزم (كل مشروع من مجلده)

| المشروع | الأمر | النتيجة |
|---|---|---|
| `packages/picpos_api_client` | `dart test` لثمانية ملفات: api_client, device_lan_client, fingerprint, lan_pinning, manage_client, pairing_payload, wh_client, wh_doc_client | `+90 ~1: All tests passed!` (1 متجاوز: CLOUD_URL) |
| `packages/picpos_device` | `flutter test test/scan_event_test.dart test/device_test.dart` | `+26: All tests passed!` |
| `mobile` | `flutter test` cloud_api_policy, sync, controller, scanner_pricing | `+36: All tests passed!` |
| `mobile_admin` | `flutter test` admin_flow, security_and_lock | `+20: All tests passed!` |
| `mobile_pos` | `flutter test test/pairing_test.dart` | `+14: All tests passed!` |
| `mobile_warehouse` | `flutter test` session, outbox_drain, domain_errors | `+47: All tests passed!` |

لم تُشغَّل: اختبارات golden، وملفات `e2e/`، و`live_cloud_test` (تحتاج محاكياً أو خادماً سحابياً).

---

## 5. العيوب والمخاطر

> الجدول أدناه هو حالة المرحلة الأولى. الحالة بعد الإصلاح (قبل/بعد، الاختبار) في **القسم 8.1**.

| المعرّف | الشدة | الوصف | السبب الجذري المرجَّح | المرجع | الدليل |
|---|---|---|---|---|---|
| INT-01 | عالية | صفحة CFD الشبكية والقائمة الرقمية لا تستقبلان البيانات من المتصفح: `/api/cfd/stream` و`/api/menu` يرجعان 401 | الإعفاء `'/cfd'` و`'/menu'` لا يطابق `/api/cfd/stream` و`/api/menu` (مطابقة بحدّ فاصل)؛ الصفحتان تستدعيانهما بلا bearer | `api_auth_middleware.dart:52-60,295`؛ `path_prefix_match.dart:7-11`؛ `api_html_templates.dart:122,338`؛ `table_bill_html.dart:304` | 4.3 (401) |
| INT-02 | عالية | تدفّق SSE ينكسر عند أول حدث حتى مع مصادقة صحيحة | `Response.ok(Stream<String>)`؛ shelf 1.4.2 يحوّل `Stream` إلى `Stream<List<int>>` بـ`cast` | `api_display_handler.dart:66-76`؛ `shelf-1.4.2/lib/src/body.dart:65-66` | 4.3 (TypeError) |
| INT-03 | عالية (على خوادم SQLite) | الصفوف **الجديدة** على خادم SQLite لا تصل الأجهزة الأخرى بسحب الدلتا، بل بالسحب الكامل فقط | لا شيء يختم `last_modified_at` عند الإدراج على SQLite (`insertProduct`، `createWorkOrder`)، والكود يعترف: «SQLite لا مُشغِّلَ إدراجٍ فيه أصلاً». الفلتر `IS NOT NULL AND > since`. على PG يختمه مُشغِّل `BEFORE INSERT`، وهذا لم يُشغَّل هنا | `database_pg_sync_infra.dart:11-16,238-294`؛ `product_crud_dao.dart:479-524`؛ `kitchen_dao.dart:26-37`؛ `api_get_sync_pull.dart:159-161` | 4.3 (`last_modified_at = null`) |
| INT-04 | متوسطة | «ربط التصنيف بالمحطة» في إعدادات KDS يرمي استثناءً على SQLite، فكل الطلبات تذهب لمحطة 'kitchen' | تمرير `Variable.withInt` إلى `customStatement` (يقبل قيماً خاماً)؛ على PG تمرّ عبر `fixArgs` (لم يُتحقَّق منه) | `kitchen_dao.dart:385-404`؛ `kds_settings_widget.dart:192-194`؛ `database_pg_source_sql.dart:22-28` | 4.3 |
| INT-05 | متوسطة | صف يُختم في نفس ثانية العلامة المائية للقارئ يُتخطّى للأبد (حتى مزامنة كاملة) | العلامة بالثواني تؤخذ بعد الاستعلام، والفلتر `>` صارم؛ ختم PG أيضاً بالثواني و`NOW()` هو وقت بدء المعاملة | `api_get_sync_pull.dart:160,375-376`؛ `delta_pull_service.dart:705,773`؛ `database_pg_sync_infra.dart:243,251` | 4.3 (الشرط المسبق تحقّق ثم الصف مفقود) |
| INT-06 | منخفضة (صحة المجموعة) | `scale_barcode_encoder_test` فاشل على HEAD | الـcommit `538ff0ec` (2026-11-04) جعل وضعي الميزان اختياريين؛ مصدر الاختبار يُرجع `null` لكل إعداد (كُتب في `a43cace1`) | `scale_barcode_config.dart:137-147`؛ `test/unit/scale_barcode_encoder_test.dart:11,46` | 4.1 |
| INT-07 | منخفضة/متوسطة | تنصيبات لها مفاتيح الميزان القديمة فقط تُحلَّل بطول PLU=5 والقاسم الافتراضي مهما كانت إعداداتها | `_extractScaleProduct` يعيد قراءة المفاتيح الأساسية فقط ويتجاهل fallback الذي يحلّه `readConfig` | `scale_barcode_handler.dart:222-226`؛ `scale_barcode_config.dart:67-75` | 4.3 |
| INT-08 | منخفضة | عملاء SSE المغلقون لا يُزالون من `_clients` (تسرّب ذاكرة) | `controller.done` يكتمل بإغلاق المتحكّم فقط، والإلغاء لا يغلقه | `cfd_network_transport.dart:81-95` | قراءة كود؛ لم يُختبر |
| INT-09 | متوسطة | إعدادات CFD لا تُحمَّل ولا يتّصل النقل عند الإقلاع | `loadSettings`/`connectTransport` يُستدعيان من بطاقة الإعدادات فقط | `cfd_service.dart:66-89,140-154` (قراءة القارئ للمستدعين) | قراءة كود |
| INT-10 | منخفضة | لا حالة `served`/`cancelled` من الواجهة؛ إحصاء متوسط التحضير صفر دائماً، والجاهز يبقى حتى نهاية اليوم | المستدعون للحالة: preparing/ready فقط | `kitchen_display_screen.dart:640-651`؛ `kitchen_dao.dart:194-216` | قراءة كود |
| INT-11 | منخفضة | `/api/pair` و`/api/m1/info` خارج تصنيف المحدِّد (فئة افتراضية 120/دقيقة)؛ `/api/pair` يأخذ IP الاتصال الخام | — | `api_rate_limiter.dart:118-199,294-307`؛ `lan_pairing_api_handler.dart:163-167`؛ `DEVICE-LAB-RESULTS.md:46` | قراءة كود |
| INT-12 | منخفضة | اقتران المخازن يأخذ الفرع من `_pendingOffer` الحالي لا من العرض المطابَق؛ إصدار رمز آخر أثناء المطالبة قد يعطي فرعاً خاطئاً | — | `lan_pairing_warehouse.dart:8` | قراءة كود |
| INT-13 | منخفضة | إبطال جلسات المستخدم والويب في الذاكرة فقط؛ إعادة تشغيل الخادم تعيد صلاحية الرموز غير المنتهية (≤12 ساعة) | — | `api_session_token.dart:157-198` | قراءة كود (معترَف به في التعليق) |
| INT-14 | منخفضة (تجربة) | الكاشير يفترض المنفذ 443 إن لم يُكتب، والخادم على 8080 افتراضاً | — | `mobile_pos/lib/screens/onboarding_screen.dart:75`؛ `network_service.dart:61` | قراءة كود |
| INT-15 | منخفضة | debounce القارئ 150 مللي ثانية يُسقط مسحاً ثانياً سريعاً | — | `pos_barcode_input.dart:162-179` | قراءة كود |

**مخاطر موروثة من الوثائق** (حالتها كما في مصادرها، ولم أعِد التحقق منها):

- `part2b-api-auth.md` (`docs/security/part2b-api-auth.md:200-206`):
  - 3.1 (حرج): `GET /api/users` يكشف التجزئات. السحب الحالي يمنع أعمدة الاعتماد بلا جلسة (`api_get_sync_pull.dart:261-282`)، لكن `GET /api/users` نفسه لم أفحصه.
  - 3.2: GET بلا فحص صلاحية.
  - `/ws` بلا مصادقة.
  - XSS في `/menu` و`/cfd`.
- `part3-secrets-supplychain.md`:
  - E-01/E-02 (مفتاح SQLCipher مشتقّ). التصميم في `db-key-design.md`، وأسرار الخادم صارت مستقلة (`network_service.dart:758-762`).
  - S-04 (`admin/admin`).
  - B-01 (شهادة Root في المثبّت).
- تدقيق المرآة: الشكاوى الأصلية P0 MIR-001/002/005/006/007/016/023/024.
- مختبر الأجهزة: W14.4b ما زال FAIL (`DEVICE-LAB-RESULTS.md:299-316`).

---

## 6. ما لا يمكن التحقق منه بدون جهاز حقيقي

- **الشبكة الحقيقية:** TLS على شبكة Wi-Fi حقيقية، وجدار حماية Windows، وتعدّد بطاقات الشبكة. اختباراتي على loopback بلا TLS؛ اختبار TLS المثبّت قائم في `test/security/lan_pairing_tls_pin_test.dart` (7/7).
- **الكاميرا ومسح QR** على الهواتف (`DEVICE-LAB.md:171`). لا صورة QR في واجهة سطح المكتب أصلاً.
- **الطباعة الفعلية:** حجم الورق ومحاذاة العربية، وفتح الدرج كهربائياً، وطابعات Bluetooth/9100 لتطبيق المخازن.
- **الميزان الحيّ** عبر COM/TCP، ووضع ADC، ورفع PLU لأي علامة من الثماني، وترميز CP1256. اختباراتها الوحدوية القائمة (`test/services/scale_protocols_test.dart`، `scale_transport_test.dart`، `label_scale_service_test.dart`، `scale_reconnect_policy_test.dart`…) لم تدخل هذا التشغيل.
- **CFD:** نافذة HDMI (Chrome/Edge `--app`، و`monitorIndex` غير مستعمل) وشاشة VFD التسلسلية (ترميز العربية).
- **قارئ الباركود** الفعلي (لاحقة Enter، وسرعة الانفجار، وقارئات Zebra/Honeywell على الهاتف؛ `ScanIntentPlugin` غير منفَّذ).
- **خادم PostgreSQL:** هل مُشغِّل `fn_bump_row_version` يحلّ INT-03 فعلاً، وسلوك INT-04 على PG. لم أشغّل حاوية PG.
- **الخادم السحابي `server/`** وبوابات ETA/JoFotara الحكومية.
- **التشغيل الطويل:** انقطاع الكهرباء أثناء المزامنة، والعودة بعد أيام دون اتصال، ومئات العملاء المتزامنين (لا معيار أداء في المستودع).

---

## 7. الملفات المضافة في هذه المرحلة

- `test/integration_devices/lan_device_pairing_and_scope_test.dart`
- `test/integration_devices/device_to_device_sync_test.dart`
- `test/integration_devices/scale_barcode_sqlite_test.dart`
- `test/integration_devices/cfd_customer_display_flow_test.dart`
- `test/integration_devices/kds_kitchen_order_flow_test.dart`
- `docs/integration/2026-11-04-device-app-integration-review.md` (هذا الملف)

لم يُعدَّل أي ملف قائم. ظهر أثناء العمل مجلد غير متعقَّب `design-mockups/` ليس من عملي، ولم يُلمس.

---

## 8. المرحلة الثانية — الإصلاحات (HEAD `08768da9`، بلا commit)

كل الأوامر من `D:\PICPOS-ERP` بعد `. D:\qa\luna_tools.ps1; Clear-SqliteLock`. السجلات في `D:\qa\int_fix\*.log`.
لا build_runner، ولا تغيير schema، ولا هجرة، ولا رفع لسقف `file_size_baseline.txt`.

### 8.1 حالة كل عيب

| المعرّف | قبل | بعد | السبب الجذري والإصلاح | الملفات | الاختبار |
|---|---|---|---|---|---|
| INT-01 | `401` لـ`GET /api/cfd/stream` و`/api/menu` | **مُصلَح**: `200` | **القاعدة من التصميم:** `/cfd` و`/menu` شاشتا عرض عامّتان عمداً (`table_bill_routes_are_gated_test.dart:6-7`، `api_rate_limiter.dart:193-195`)، ومتصفّحهما لا يحمل bearer، ولا يوجد في النظام رمز عرض أو اقتران لشاشة العميل. لذلك أُعفي **مساران بعينهما فقط**: مطابقة تامّة، وبـGET وحده، ولطلب **بلا** ترويسة Authorization (`_publicDisplayReads` في `api_auth_middleware.dart`). يبقى محمياً: `/api/cfd/*` و`/api/menu/*` والكتابة. والطلب الذي يحمل bearer يمرّ بالمصادقة وبـ`LanDeviceRoutePolicy` كما كان، فجهاز المخازن ما زال يأخذ 403. المساران يبقيان تحت المحدِّد. ما يخرج منهما هو ما تعرضه الشاشتان أصلاً: السلة بعد ترشيح إعدادات العرض، والأصناف النشطة بأسعار البيع | `lib/services/api/api_auth_middleware.dart` | `cfd_customer_display_flow_test` («without a device bearer»، «INT-01 boundary»: 7 مسارات/أفعال مجاورة تبقى 401، وbearer مزوّر 403)؛ `lan_device_pairing_and_scope_test`: `warehouse GET /api/menu` و`/api/cfd/stream` ⇒ `device_scope` |
| INT-02 | `type 'String' is not a subtype of type 'List<int>'` | **مُصلَح** | shelf يقبل جسماً من نوع `Stream<List<int>>` فقط. الإصلاح: `stream.transform(utf8.encoder)`، و`Content-Type: text/event-stream; charset=utf-8`، و`Cache-Control: no-cache`، و`X-Accel-Buffering: no`، و`context: {'shelf.io.buffer_output': false}`. **ثبت بالقياس أن الأخير لازم:** حين أُزيل مؤقتاً فشل اختبار المقبس بـ`TimeoutException`، لأن الحدث بقي في مخزن الاستجابة | `lib/services/api/api_display_handler.dart` | «receives the cart event as bytes»؛ «INT-02 over a real socket» (HttpClient بلا اعتماد عبر `shelf_io`) |
| INT-03 | `last_modified_at on the host = null`، والدلتا `[]` | **مُصلَح** على SQLite | `AppDatabase.into()` صار يُرجع، على SQLite فقط وللجداول في `_syncHardenedTables` (القائمة نفسها التي يختمها مُشغِّل PG) التي فيها العمود، `InsertStatement` يضيف `last_modified_at = now` إلى قيم الإدراج نفسها إن لم يحمله الصفّ. فلا UPDATE لاحق، و`row_version` يبقى 0 كما على PG. والقيمة الصريحة تُحترم. هذا مسار الـDAOs والمستودعات والاستراتيجيات والـAPI معاً، **بلا مُشغِّل ولا هجرة ولا تغيير schema**. على PG لا تغيير (المُشغِّل يختم) | `lib/data/database/sync_insert_stamp.dart` (جديد، `part`)؛ `database.dart` (+سطر `part` + override من 3 أسطر؛ 40391 ≤ 40457) | `device_to_device_sync_test`: منتج عبر الـAPI وطلب مطبخ يصلان بالدلتا، وعقد الختم (`row_version = 0`، والقيمة الصريحة محفوظة)؛ PG: `sync_delta_watermark_pg_test` («INT-03 on PostgreSQL» ×2) |
| INT-04 | `Invalid argument (params[1]) … Instance of 'Variable<int>'` | **مُصلَح** | `customStatement` يربط القيم خاماً، فصار يُمرَّر `int` بدل `Variable.withInt` | `lib/data/database/daos/kitchen_dao.dart` | `kds_kitchen_order_flow_test` (مع إعادة الربط إلى محطة ثانية بصف واحد)؛ PG: «INT-04 on PostgreSQL» |
| INT-05 | الشرط المسبق `nowSec == w0` تحقّق، والدلتا `[]` | **مُصلَح** (SQLite وPG) | (1) الفلتر صار `last_modified_at >= since`. (2) `serverTime` يُقرأ **قبل** الاستعلام لا بعده، فصفّ يُكتب بين الاستعلام والساعة لا يسقط تحت العلامة التالية. التكرار: صفوف ثانية الحدّ قد تصل مرتين، والتطبيق على العميل upsert متساوي النتيجة (idempotent) بالمعرّف أو `global_id` | `lib/services/api/routes/api_get_sync_pull.dart` | «same second as the reader's watermark»؛ «INT-05 inclusive watermark» (سحبان متتاليان يعيدان الصف، وتطبيقه مرتين عبر `DeltaPullService` يترك نسخة واحدة)؛ PG: «INT-05 on PostgreSQL»، **وأُعيد إنتاج فشله على PG بإرجاع `>` مؤقتاً** (`Actual: []`) |
| INT-06 | `scale_barcode_encoder_test` فاشل (`Expected <1> Actual <null>`) | **الاختبار حُدِّث، الكود لم يُغيَّر** | تطبيقاً لقرار المالك 2026-11-04: مصدر الاختبار يمثّل كاشيراً فعّل الوضعين، مع تعليق شارح. أُضيف اختبار للقرار نفسه: بلا إعداد ⇒ مطفأ؛ بادئة محفوظة بلا مؤشر ⇒ مفعّل؛ `false` صريح ⇒ مطفأ | `test/unit/scale_barcode_encoder_test.dart` | 4/4 |
| INT-07 | `Expected <1> Actual <null>` | **مُصلَح** | `_extractScaleProduct` يأخذ طول PLU والقاسم من `ScaleBarcodeConfig` الذي حلّ المفاتيح القديمة، بدل إعادة قراءة المفاتيح الأساسية فقط. القيمة غير القابلة للتحليل ما زالت تنزل إلى الافتراضي | `lib/presentation/pos/services/scale_barcode_handler.dart` | `scale_barcode_sqlite_test`: الاختبار القديم (وزن) + جديد (سعر بـ`scale_qty_*`، PLU 4، قاسم 10) |
| INT-08 | «تسرّب ذاكرة» (قراءة كود) | **ليس عيباً** (لم يُغيَّر الكود) | قيس: `StreamController` أحادي الاشتراك يُكمِل `done` عند إلغاء المستمع، فالعميل يُزال. حكم المراجعة كان خاطئاً | — | «INT-08: a display that disconnects…» (نجح على الكود الأصلي، ويبقى حارساً) |
| INT-09 | — | **لم يُصلَح** | يتطلّب تحميل إعدادات CFD والاتصال بالنقل عند الإقلاع، وقد يفتح ذلك نافذة متصفح أو منفذ COM تلقائياً عند كل تشغيل. هذا قرار سلوك يخصّ المالك وليس إصلاحاً صغيراً | — | — |
| INT-10 | — | **لم يُصلَح** | ميزة واجهة (أزرار «قُدِّم» و«أُلغي» في KDS)، لا إصلاح صغير | — | — |
| INT-11 | `/api/pair` يأخذ عنوان الاتصال الخام | **مُصلَح جزئياً** | حدّ محاولات الاقتران صار ينسب الطلب بـ`ClientAddress.of`، كالمحدِّد والوسيط. بلا وكيل موثوق (الافتراضي) لا يتغيّر السلوك؛ ومع وكيل مضبوط لم يعد جهاز مخطئ واحد يوقف الاقتران للجميع. **أُثبت الفشل قبل الإصلاح** (`Expected 200 Actual 429`). **لم يُغيَّر:** تصنيف `/api/pair` و`/api/m1/info` في المحدِّد، فهما يبقيان على الفئة الافتراضية (120/دقيقة) مع تحذير «غير مصنَّف». لا أثر وظيفي لذلك، والتصنيف قرار سياسة | `lib/services/api/lan_pairing_api_handler.dart` | `lan_device_pairing_and_scope_test` «INT-11: behind a configured trusted proxy…» |
| INT-12 | — | **غير قابل للحدوث حالياً، لم يُغيَّر** | `pair()` يبلغ قراءة `_pendingOffer?.branchId` في `_pairWarehouseDevice` **متزامناً** (بلا `await` قبله)، فهي هي العرض المطابَق. تقوية مقترحة: استعمال `request.branchId` المربوط من العرض (`_bindRequest`). لا اختبار يستطيع أن يُفشل الوضع الحالي | — | — |
| INT-13 | — | **لم يُصلَح** | حفظ الإبطال يحتاج تخزيناً دائماً (جدول أو schema)، وهذا ممنوع هنا | — | — |
| INT-14 | — | **لم يُصلَح** | 443 هو الافتراضي القياسي لـ`https` بلا منفذ، ومشترك في `mobile_pos` و`mobile_warehouse` و`picpos_api_client/pairing_payload.dart:72`. تغييره قرار عبر التطبيقات. التوصية: تلميح «العنوان مع المنفذ» في الكاشير كما في تطبيق المخازن | — | — |
| INT-15 | — | **لم يُصلَح** | مفاضلة مقصودة ضد المسح المزدوج؛ تغيير المهلة يحتاج قراراً وقياساً بقارئ حقيقي | — | — |

### 8.2 بقايا وحدود معروفة

- **INT-03:** الختم يشمل الإدراج عبر `into()`/`table.insert()` فقط. لا يشمل `batch.insert` (3 مواضع في `lib`) ولا الإدراج بـSQL خامّ في جداول المزامنة. عدد مواضع الأخير 23، ومنها:
  - `modifiers_dao.dart:151-352`، وهي تختم بنفسها (قراءة القارئ).
  - `kitchen_dao.dart:399` (`category_station_mappings`).
  - `manufacturing_v180_dao.dart:126-246`.
  - `voucher_books_schema.dart`، `return_drafts_schema.dart`، `e_invoicing_dao.dart:860`، والبذور.
  
  لم تُفحص كلها واحداً واحداً. على PG يختمها المُشغِّل.
- **INT-03، ملاحظة غير مُصلحة:** قاعدة SQLite **جديدة** (`onCreate`) لا تحمل مُشغِّل `AFTER UPDATE` الخاص بـv129. هذا المُشغِّل يُنشأ في `onUpgrade` فقط. فعلى خادم SQLite مُنصَّب حديثاً، **التعديل** (لا الإدراج) بلا ختم صريح لا يصل بالدلتا. حلّه يحتاج مُشغِّلاً أو هجرة، وهما ممنوعان، فلم يُنفَّذ.
- **INT-05 على PG:** `NOW()` هو وقت بدء المعاملة. معاملة طويلة بدأت قبل قراءة الساعة وأُقرَّت بعد الاستعلام تختم قيمة أقدم من العلامة، ولا يغطيها `>=`.
- **`cloud_master_exporter.dart:81,200`** ما زال يستعمل `> ?` الصارم في التصدير السحابي. خارج نطاق INT-05، ولم يُغيَّر.

### 8.3 أوامر التحقق ومخرجاتها

```
flutter test --concurrency=1 --dart-define=APP_BRAND=picpos --run-skipped test/integration_devices   # قبل الإصلاح
02:12 +29 -7: Some tests failed.

flutter test --concurrency=1 --dart-define=APP_BRAND=picpos test/integration_devices                 # بعد: لا skip
02:40 +45: All tests passed!

# الحراس الستة
flutter test --concurrency=1 --dart-define=APP_BRAND=picpos test/structural/file_size_ratchet_test.dart test/structural/i18n_coverage_test.dart test/structural/i18n_runtime_safety_test.dart test/structural/dark_mode_guard_test.dart test/structural/analytics_parity_test.dart test/unit/presentation_db_import_guard_test.dart
00:23 +14: All tests passed!

# الاختبارات القائمة المتعلقة: sync, pair, lan, kitchen, scale, cfd, api, delta, mirror, migration_v166/167/173, cloud_sync …
# 195 ملفاً (كل test/**/*_test.dart المطابقة عدا integration_pg وintegration_devices وe2e*)، على 6 دفعات (سطر الأوامر يضيق عن 195)
chunk 1: 10:28 +245 ~7: All tests passed!   chunk 2: 03:16 +321 ~1: All tests passed!
chunk 3: 04:50 +351: All tests passed!      chunk 4: 03:47 +402: All tests passed!
chunk 5: 03:48 +266: All tests passed!      chunk 6: 02:37 +151: All tests passed!
# (يشمل scale_barcode_encoder_test الذي كان الفشل الوحيد في 4.1)

# PostgreSQL: حاوية خاصة postgres:16-alpine على 127.0.0.1:58432 (أُنشئت ثم أُزيلت؛ لم يُمَسّ localhost:5432)
PG_TEST_DSN=postgres://postgres:postgres@127.0.0.1:58432/postgres
flutter test --concurrency=1 --dart-define=APP_BRAND=picpos --tags pg --run-skipped test/integration_pg/sync_delta_watermark_pg_test.dart
00:41 +4: All tests passed!
flutter test … --tags pg --run-skipped sync_pull_master_scope_pg_test pg_phase4_sync_columns_pg_test fixes_2026_10_30_pg_test users_endpoint_pg_test
05:16 +45: All tests passed!

flutter analyze lib
2 issues found  (use_build_context_synchronously القديمتان فقط: purchase_returns_picpos_logic.dart:48، sales_returns_picpos_logic.dart:84)
```

لم يُشغَّل: `test/e2e*` (تحتاج بيئتها)، والمجموعة الكاملة لـ`test/integration_pg/`، والمجموعة الكاملة للمشروع.

### 8.4 الملفات

- **معدَّلة (`lib`):** `api_auth_middleware.dart`، `api_display_handler.dart`، `routes/api_get_sync_pull.dart`، `lan_pairing_api_handler.dart`، `database.dart`، `daos/kitchen_dao.dart`، `pos/services/scale_barcode_handler.dart`.
- **جديدة:** `lib/data/database/sync_insert_stamp.dart`، `test/integration_pg/sync_delta_watermark_pg_test.dart`.
- **اختبارات معدَّلة:** الملفات الخمسة تحت `test/integration_devices/`، و`test/unit/scale_barcode_encoder_test.dart`.
  - في اختبار INT-01 صار الطلب يُقرأ من استجابة shelf ثم يُلغى، بدل `host.direct`، لأن `host.direct` يقرأ الجسم حتى نهايته، والتدفّق الصحيح لا ينتهي.
- **أثر جانبي:** `docs/plans/scale_label_2026-11-03/scale_label_preview.pdf` ظهر معدَّلاً بعد تشغيل اختبارات الميزان، لأن `test/unit/scale_barcode_label_pdf_test.dart:118` يعيد كتابته. لم أُعِده إلى أصله لأن ذلك يحتاج `git checkout`.

---

## 9. الجولة الثانية من الإصلاحات (HEAD `d814cbc0`، بلا commit)

بإذن المالك بالهجرة وتغيير schema. **schema صار 198** (`database.dart`، `schema_version_limit.dart`، `database_schema_history.dart`، خطوة `v198` في `migrations/epoch_3_v196_v205.dart`). الهجرة DDL مُشغِّلات فقط: لا جدول ولا عمود جديد، ولا build_runner، ولا رفع لأي سقف في `file_size_baseline.txt`.

**منهج «فشل قبل / نجاح بعد»:** الاختبارات الجديدة لا تستعمل رموزاً أضافها الإصلاح، إلا اختبار CFD الوحدوي. نُسخت إلى worktree نظيف من HEAD في `D:\qa\wt_head` وشُغِّلت هناك ففشلت، ثم أُزيل الـworktree. السجلات في `D:\qa\int_fix\round2_*.log`.

### 9.1 حالة كل عيب

| المعرّف | قبل (على HEAD) | بعد | السبب الجذري والإصلاح | الملفات | الاختبار |
|---|---|---|---|---|---|
| INT-03 (بقايا 8.2) | `Actual: <null>` لـ`last_modified_at` بعد إدراج SQL خامّ أو `batch.insert`. قاعدة `onCreate` بلا أيّ مُشغِّل (`Expected: empty`)، والتعديل لا يصل بالدلتا (`Actual: Set:[]`). ترقية ملف v196 تبقى 197 بلا مُشغِّلات | **مُصلَح** | **السبب:** ختم الجولة الأولى داخل `into()` فقط، ومُشغِّل التعديل v129 يُنشأ في `onUpgrade` فقط. **الإصلاح** (`sqlite_sync_triggers.dart`): لكل جدول في `_syncHardenedTables` (القائمة نفسها التي يختمها مُشغِّل PG) فيه `id` و`last_modified_at` مُشغِّلان: (1) `{t}_bump_version` AFTER UPDATE بالـSQL نفسه لـv129/v166/v167/v173، فيبقى مُشغِّل القاعدة المُرقّاة كما هو (`IF NOT EXISTS`)، والشرط `NEW.row_version = OLD.row_version` يقابل فرع UPDATE في `fn_bump_row_version`. (2) `{t}_sync_stamp_insert` AFTER INSERT `WHEN NEW.last_modified_at IS NULL`: يختم بثواني "الآن" (ما يقارنه السحب و`serverTime`). فيه تعديلان: الأول يختم ويغيّر النسخة فلا يُطلق `_bump_version`، والثاني يعيد `row_version` إلى قيمة الإدراج (0، أو `COALESCE` لـNULL كما في PG). **لا تكرار لانهائي:** كل تعديل داخلي يغيّر `row_version` فيبطل شرط `_bump_version`. **أماكن الإنشاء:** نهاية `onCreate`، وترقية v198، وكل إقلاع بعد `runBeforeOpen` (شفاء ذاتي بمسار سريع: استعلام عدّ واحد)، وبعد `ensureModifierTables` لأن جداول المعدِّلات تُنشأ متأخرة. الجدول الغائب أو الناقص الأعمدة يُتخطّى، لأن مُشغِّلاً يذكر عموداً غائباً يُسقط كل إدراج في الجدول. **إزالة ختم `into()`:** صار مكرَّراً، لأن المُشغِّل يعطي القيمة نفسها ويحترم القيمة الصريحة مثله ويغطي المسارات الأخرى، فحُذف `sync_insert_stamp.dart` والـoverride، مع تعليق شارح في الملف الجديد. شُغّلت الاختبارات بعد الإزالة | `sqlite_sync_triggers.dart` (جديد)، `database.dart` (40296 ≤ 40457)، `database_misc_dao_methods.dart`، `epoch_3_v196_v205.dart`، `schema_version_limit.dart`، `database_schema_history.dart`؛ حُذف `sync_insert_stamp.dart` | `sqlite_sync_stamp_triggers_test` (6): قاعدة جديدة تحمل المُشغِّلين على كل جدول مزامَن. إدراج خامّ وbatch وDAO يُختم و`row_version = 0`. القيمة الصريحة محفوظة. التعديل الخامّ وتعديل drift يرفعان النسخة. الكاتب الذي يرفع النسخة بنفسه يُحترم. `runOnUpgrade(197→198)` على قاعدة بلا مُشغِّلات. **ملف بـ`user_version = 196`** يُفتح فيُرقّى إلى 198، وصفّه القديم غير المختوم يُختم بأول تعديل. جداول المعدِّلات. من طرف إلى طرف عبر `/api/sync/pull`: إدراج خامّ وbatch، ثم تعديل خامّ وتعديل drift على خادم SQLite حديث، كلها تصل جهازاً آخر بالدلتا |
| (مكتشَف أثناء INT-03) تكرار التسليم يرفع نسخة القارئ | `delivery #2 bumped the reader copy` (`Expected 4 Actual 5`). في `parties` (newerWins): `Actual: 'عميل مكرر'`، أي رُفض صف الخادم الحقيقي | **مُصلَح** | العلامة الشاملة تعيد تسليم صفوف الحدّ عمداً. لكن `ON CONFLICT DO UPDATE` بقيم مطابقة يُطلق `_bump_version` على القارئ (كل عميل SQLite مُرقّى يحمله، ومنذ v198 كل عميل جديد)، فتصير النسخة خادم+1 بختم محلي. بعد تسليمين يرفض `ConflictResolutionService` صف الخادم الحقيقي التالي لـ`parties`/`shifts`. **الإصلاح:** `deltaUpsertSql` يضيف `WHERE t.c IS DISTINCT FROM excluded.c OR …`، فالتطبيق المطابق حرفاً لا يكتب شيئاً، والصف المختلف في أي عمود يُكتب كما كان. `IS DISTINCT FROM` صالح على SQLite (3.39+) وPG، وثبت على PG في `fixes_2026_10_30_pg_test` | `lib/services/delta_upsert_sql.dart` | `delta_replay_idempotent_test` (3) |
| INT-05 على PG (معاملة طويلة) | `stamp=1793793694 (start of T) vs next since=1793793695`، الدلتا `[]` | **مُصلَح** | `NOW()` في `fn_bump_row_version` هو بداية المعاملة الكاتبة. **الإصلاح** (`_syncPullWatermarkSec`): على PG يصير `serverTime = FLOOR(EPOCH(LEAST(clock_timestamp(), MIN(xact_start) لمعاملات client backend المفتوحة في القاعدة عدا هذه الجلسة))))`. كل صف لا يراه هذا السحب ينتمي لمعاملة مفتوحة أو لاحقة، فختمه `>=` القيمة المُرجَعة. الطرفان من ساعة PG، فلا فجوة من انحراف ساعة المضيف عن القاعدة. على SQLite لا تغيير: drift يُسلسل المعاملة مع بقية العبارات، فالـSELECT ينتظر الكاتب. عند فشل الاستعلام يُستعمل الرجوع إلى ساعة المضيف | `routes/api_get_sync_pull.dart` | PG: «INT-05 on PostgreSQL, long transaction» (معاملتان حقيقيتان عبر `openExtraPgConnection`)، و«with no open transaction the watermark is the database clock» |
| تصدير السحابة (`cloud_master_exporter.dart`) | `{'products': false, 'routeCustomers': false, 'priceLists': false}` لصفوف مختومة في ثانية العلامة | **مُصلَح** | ثلاث مقارنات صارمة: `> ?` و`isBiggerThanValue` و`isAfter`، مع ختم بالثواني. صارت شاملة على حدّ الثانية: `>= ?` و`isBiggerOrEqualValue(sinceFloor)` و`!isBefore(sinceFloor)`. **عدم تكرار الأثر قُرئ في المستهلك:** `POST /desktop/master` في `server/lib/src/service/desktop_service.dart` يحدّث كل كيان بـ`ON CONFLICT (global_id) DO UPDATE` (عبر `_write`)، وأوراق الدفاتر الملغاة بـ`DO NOTHING`، ومخزون الفان بـ`ON CONFLICT (product_id, warehouse_id)`. فإعادة إرسال صف الحدّ لا تكرّر شيئاً | `lib/services/cloud_sync/cloud_master_exporter.dart` | `cloud_master_exporter_watermark_test` (2) |
| INT-13 | `Expected: null Actual: WebSessionClaims` بعد إعادة التشغيل، و`[]` لا تخزين | **مُصلَح** | الإبطال كان في ذاكرة العملية فقط. **الإصلاح بجدول `settings` القائم** (لا جدول ولا عمود، ولا build_runner)، على نمط `ServerLoginThrottle` (FLEET-6): `ApiSessionRevocationStore` يكتب القائمتين خلف الذاكرة في المفتاح `api_session_revocations_v1`، ويدمجهما عند بدء الخادم (`ApiHandler`). المفتاح محلي للمضيف: في `kDeviceLocalSettingKeys`، ومستبعَد من `GET /api/settings`. التنظيف: sid بعد `exp`، والمستخدم بعد `revokedAt + 30` يوماً (أطول عمر رمز، أي القديم بلا `iat`). القراءة ما زالت متزامنة من الذاكرة | `api_session_revocation_store.dart` (جديد)، `api_session_token.dart`، `api_handler.dart`، `routes/api_get_system.dart`، `setting_sync_strategy.dart` | `session_revocation_restart_test` (2) |
| INT-09 | `main_desktop.dart calls … restoreAtStartup()`: `Expected true Actual false` | **مُصلَح، والسلوك الظاهر اختياري** | **(أ)** تحميل الإعدادات بلا أثر جانبي فصار دائماً عند الإقلاع: `CfdService.restoreAtStartup()` من `initPlatform` بلا `await`. قبله كانت شاشة الشبكة `/cfd` تعرض بالإعداد الافتراضي بعد كل إعادة تشغيل، أي تعود الحقول التي أخفاها المالك، حتى تُفتح الإعدادات. هذا اكتشاف جديد من الجولة. **(ب)** إعادة وصل النقل المحفوظ تفتح منفذ COM أو نافذة متصفح (HDMI)، فصارت خلف إعداد صريح `cfd_auto_connect_on_startup`، **معطَّل افتراضياً**. مفتاح الإعداد في بطاقة PicPos: «إعادة الاتصال بشاشة العميل تلقائياً عند التشغيل» (`tr()` داخل `build`، ألوان السمة، بلا استيراد قاعدة البيانات) | `cfd_service.dart`، `main_desktop.dart`، `widgets/cfd_auto_connect_switch.dart` (جديد)، `cfd_settings_card_picpos.dart`، `settings_picpos_screen.dart`، `assets/i18n/en.json` (+2 مفتاح) | `cfd_startup_restore_test` (4)؛ `cfd_startup_restore_wired_test` |
| INT-10 | — | **لم يُنفَّذ، موثَّق** | ليست ميزة صغيرة واضحة المواصفات: (1) الطلب `ready` **لا يُعرض في KDS أصلاً**: `watchPendingOrders`/`watchOrdersByStation` ترشّح `pending/preparing` (`kitchen_dao.dart:78-125`)، ففرع `ready` وزر «استرجاع» في البطاقة (`kitchen_display_screen.dart:561-571`) غير قابلين للوصول، وعدّاد «جاهز» صفر دائماً. فمكان زر «قُدِّم» قرار تصميم: عمود جاهز في KDS، أو قائمة نقطة البيع (`kdsReadyOrdersProvider` يُستعمل للتنبيه فقط)، أو تقديم تلقائي عند دفع الطاولة. (2) «إلغاء» من المطبخ يمسّ فاتورة الطاولة (`table_orders`)، ولا مواصفة للربط بينهما. الـDAO يدعم الحالتين (`updateWorkOrderStatus` يضبط `servedAt`)، فالمطلوب قرار المالك في الموضعين | — | — |
| INT-12 / INT-14 / INT-15 | — | **كما هي** (بطلب المالك) | انظر 8.1 | — | — |

### 9.2 الأوامر والمخرجات

```
# قبل (worktree نظيف من d814cbc0؛ الاختبارات الجديدة منسوخة إليه)
sqlite_sync_stamp_triggers_test + delta_replay_idempotent_test   00:45 +2 -6: Some tests failed.
delta_replay_idempotent_test (بعد تثبيت فحص كل تسليم)            00:18 +1 -2: Some tests failed.
cloud_master_exporter_watermark_test                             00:02 +0 -2: Some tests failed.
session_revocation_restart_test + cfd_startup_restore_wired_test 00:23 +0 -3: Some tests failed.
PG: sync_delta_watermark_pg_test                                 00:51 +5 -1: Some tests failed.

# بعد
test/integration_devices + الحراس الستة + migration_numbering + startup_repairs_wired + cfd_startup_restore_wired
                                                                 04:06 +81: All tests passed!
cfd_startup_restore_test + session_revocation_restart_test …     00:09/00:07 All tests passed!
cloud_master_exporter_watermark_test                             00:03 +2: All tests passed!

# انحدار: 190 ملفاً (كل test/** المطابق لـ migration|schema|db_conn|startup|sync|delta|pull|pair|lan_|kitchen|kds|cloud|cfd|session|revoc|conflict|offline|mirror|watermark|seed… عدا integration_pg/e2e/integration_devices، + audit_b_backup_restore، auth_change_password_handler، settings_devices_section، legacy_token_console_compat، i18n_catalog_quality)، 6 دفعات
chunk 1: 09:23 +202 ~5 passed   chunk 2: 03:31 +257 passed   chunk 3: 02:28 +410 passed
chunk 4: 03:11 +293 -1          chunk 5: 06:02 +387 passed   chunk 6: 06:32 +268 passed
# الفشل الوحيد: test/unit/migration_keeps_the_paper_test.dart «لا نصَّ يسقط من الورقة بالهجرة»
#   Expected: length <16>  Which: has length of <22>   — **سابق**: يفشل بالرسالة نفسها على worktree نظيف من HEAD
#   (D:\qa\int_fix\round2_head_paper_test.log)؛ يعدّ ملفات قوالب الطباعة، ولا علاقة له بهذه الجولة.

# PostgreSQL: حاوية خاصة postgres:16-alpine على 127.0.0.1:58434 (أُنشئت ثم أُزيلت؛ لم يُمَسّ localhost:5432)
flutter test --concurrency=1 --dart-define=APP_BRAND=picpos --tags pg --run-skipped \
  sync_delta_watermark_pg_test pg_schema_parity_integration_test pg_schema_parity_bug_repro_test \
  pg_modifier_groups_schema_pg_test pg_phase4_sync_columns_pg_test fixes_2026_10_30_pg_test \
  sync_pull_master_scope_pg_test users_endpoint_pg_test auth_password_flow_pg_test
10:00 +63: All tests passed!

flutter analyze lib
2 issues found  (use_build_context_synchronously القديمتان فقط)
```

`db_connection_strategy_test` و`audit_b_backup_restore_test` (يطابق `kMaxSupportedSchemaVersion` مع schema) ضمن الانحدار، وكلاهما ناجح.

### 9.3 تحفظات

- **لم يُجرَّب على قاعدة PG الحية للمالك** ولا على قاعدة SQLite إنتاجية حقيقية. الترقية أُثبتت على ملف مُشكَّل بـ`user_version = 196`، لا على نسخة من قاعدة ميدانية.
- **SQLite مقابل PG عند الإدراج:** PG يكتب ختم الخادم فوق أي قيمة صريحة، وSQLite يحترم القيمة الصريحة (عقد الجولة الأولى نفسه). هذا لأن العميل نفسه SQLite ويجب أن يحفظ ختم الخادم المسحوب. خادم SQLite لا يستقبل أختاماً من العملاء: معالجات الـAPI تختم بساعته.
- **كلفة:** كل إدراج في جدول مزامَن على SQLite صار يحمل تعديلين داخليين، ومثلهما يُطلق مُشغِّلات أخرى على الجدول (مثل FTS للأصناف). لم يُقَس الأداء تحت حِمل.
- **INT-05/PG:** معاملة مفتوحة طويلاً (حتى قراءة فقط داخل معاملة) تُبقي العلامة عند بدايتها، فتُعاد الصفوف منذ ذلك الحين في كل سحب حتى تنتهي. هذا ثمن السلامة، وتطبيقها لا يكرّر أثراً بعد حارس `deltaUpsertSql`. و`pg_stat_activity` يخفي `xact_start` لجلسات **أدوار أخرى** ما لم يملك دور التطبيق `pg_read_all_stats`، والتطبيق يكتب بدور واحد.
- **حارس التكرار** يغطي مسار upsert العادي فقط. مسار «المعرّف المحلي ≠ معرّف الخادم» (`delta_pull_service.dart:1137`) ما زال `UPDATE` بلا شرط، فالتسليم المكرّر هناك يرفع النسخة كما كان.
- **INT-13:** الكتابة خلف الذاكرة غير متزامنة. إبطال يقع قبل لحظة من انقطاع الكهرباء قد لا يُحفظ، كحال `ServerLoginThrottle`.
- **INT-09:** المفتاح أُضيف لبطاقة PicPos فقط. البطاقة القديمة `lib/presentation/screens/settings/cfd_settings_card.dart` (علامة URAL) لم يُضَف إليها، لأن مكتبتها `settings_screen.dart` على بُعد 30 بايتاً من سقفها ولا يتسع سطر استيراد. لكن السلوك الافتراضي فيها هو نفسه (معطَّل)، وتحميل الإعدادات عند الإقلاع يشملها.
- `catalog_ar.json` (خريطة المفاتيح للمصادر، لا تُشحن) لم يُحدَّث بالمفتاحين الجديدين، ولا حارس يطلبه.

### 9.4 الملفات

- **جديدة (`lib`):** `data/database/sqlite_sync_triggers.dart`، `services/api/api_session_revocation_store.dart`، `presentation/settings_picpos/widgets/cfd_auto_connect_switch.dart`.
- **محذوفة:** `lib/data/database/sync_insert_stamp.dart`، وقد حلّ محلها المُشغِّل كما شُرح في رأس الملف الجديد.
- **معدَّلة (`lib`):** `database.dart`، `database_misc_dao_methods.dart`، `database_schema_history.dart`، `schema_version_limit.dart`، `migrations/epoch_3_v196_v205.dart`، `main_desktop.dart`، `services/cfd_service.dart`، `services/delta_upsert_sql.dart`، `services/cloud_sync/cloud_master_exporter.dart`، `services/api/{api_handler,api_session_token}.dart`، `services/api/routes/{api_get_sync_pull,api_get_system}.dart`، `services/sync/strategies/setting_sync_strategy.dart`، `presentation/settings_picpos/screens/{cfd_settings_card_picpos,settings_picpos_screen}.dart`؛ و`assets/i18n/en.json`.
- **اختبارات جديدة:** `test/integration_devices/{sqlite_sync_stamp_triggers,delta_replay_idempotent,session_revocation_restart}_test.dart`، `test/integration/cloud_master_exporter_watermark_test.dart`، `test/unit/cfd_startup_restore_test.dart`، `test/structural/cfd_startup_restore_wired_test.dart`. **معدَّل:** `test/integration_pg/sync_delta_watermark_pg_test.dart` (+2).
- **ظهرت أثناء العمل وليست من عملي ولم تُلمس:** `docs/integration/device-integration-guide.html` و`docs/integration/guide_shots/`.
