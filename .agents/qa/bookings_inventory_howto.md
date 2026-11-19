# دليل تشغيل أداة جرد وتصدير الحجوزات (S1)

أداة **قراءة فقط** تصدّر الحجوزات والعرابين المحتجزة إلى CSV (UTF-8 مع BOM) و`summary.md` قبل أي ترقية عند الشركة. لا تعدّل أي بيانات في القاعدة. المرجع: [الخارطة، القسم 3 / S1](<company_requests_roadmap.md>)، وقرار المالك (ب) في [owner_decisions_company_requests.md](<owner_decisions_company_requests.md>).

## الملفات

| الملف | الدور |
|---|---|
| [bookings_inventory.dart](<../../tool/bookings_inventory/bookings_inventory.dart>) | الأداة (SQLite/SQLCipher) |
| [run_bookings_inventory.ps1](<../../tool/bookings_inventory/run_bookings_inventory.ps1>) | المغلِّف: وضع `Sqlite` (عبر `tool/qa/with_sqlcipher.ps1`) ووضع `Pg` |
| [bookings_inventory_pg.sql](<../../tool/bookings_inventory/bookings_inventory_pg.sql>) | نسخة PostgreSQL داخل `BEGIN READ ONLY` |
| [bookings_inventory_test.dart](<../../test/tool/bookings_inventory_test.dart>) و[الـfixture](<../../test/helpers/bookings_inventory_fixture.dart>) | الاختبارات |

## ما تفعله الأداة (ولا تفعله)

1. ترفض العمل إن غاب `QA_SQLCIPHER_KEY` أو كانت صيغته غير `raw:<64 hex>` / `pass:<عبارة>`، **قبل** لمس أي ملف (رمز الخروج 2).
2. تحسب SHA-256 للملف الأصل (ومعه `-wal` إن وُجد)، وتنسخه إلى مجلد مؤقت، وتفتح **النسخة** فقط (لا الأصل أبداً).
3. تضبط `PRAGMA key`، وتتأكد من أن `PRAGMA cipher_version` غير فارغ (وإلا فالمحرّك sqlite عادية و`PRAGMA key` كانت ستُتجاهل بصمت)، وتقرأ `sqlite_master` (يفشل بمفتاح خاطئ أو بملف غير مشفَّر)، ثم `PRAGMA query_only = ON`.
4. تقرأ فقط، وتحذف النسخة المؤقتة، وتعيد حساب البصمة وتكتبها قبل/بعد في `summary.md`.
5. تكتب في `<OutDir>\bookings_archive_<yyyyMMdd>\` (إن وُجد المجلد تُضيف `_2`… ولا تكتب فوق أرشيف قائم).

## التشغيل (SQLite)

```powershell
# المفتاح من متغيّر البيئة فقط. لا تكتبه في سطر أوامر ولا ملف ولا سجل.
$env:QA_SQLCIPHER_KEY = 'pass:<كلمة مرور التصدير المحمول>'   # أو raw:<64 hex>

& D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\bookings_inventory\run_bookings_inventory.ps1 `
    -DbFile D:\copy\picpos_erp.db -OutDir D:\backups
```

- شغّله على **نسخة** مجمَّدة من الملف لا على الملف الحي (التطبيق مغلق). المغلِّف يخرج برمز 2 إن غاب المفتاح، قبل استدعاء `with_sqlcipher.ps1` (الذي كان سيولّد مفتاحاً عشوائياً).
- أسماء المعاملات `-DbFile` و`-OutDir` مقصودة: `-Db` و`-Out` تتعارضان مع معاملات PowerShell المشتركة أو مع `flutter_serial.ps1`.
- **متطلب:** شجرة المشروع مبنية مرة واحدة (`build\windows\x64\plugins\sqlcipher_flutter_libs\Release\sqlite3.dll` موجودة، ونُفّذ `flutter test` مرة ليتكوّن `.dart_tool\hooks_runner`) لأن `with_sqlcipher.ps1` يبدّل الـDLL داخلها. التشغيل **من جهاز تطوير** على نسخة من القاعدة، لا من داخل تنصيبة العميل. `PICPOS_SQLCIPHER_DLL` يستبدل مسار الـDLL (التنصيبة الفعلية تحوي `sqlite3.dll` بحجم SQLCipher بجانب الـexe، مثل `build\windows\x64\runner\Release\sqlite3.dll`؛ استعمالها بديلاً **لم يُجرَّب**).
- رموز الخروج: 0 نجاح، 1 معاملات خاطئة، 2 مفتاح غائب/مرفوض أو المحرّك ليس SQLCipher، 3 الملف غير موجود (1 للمعاملات الناقصة؛ وأي استثناء غير متوقع ينهي dart برمز غير صفري).

### كيف يُستخرج المفتاح في التنصيبة الفعلية

قراءة `lib/services/db_key_portable_export.dart` (والملفات التي يعتمد عليها) تبيّن:

- `PortableExport.export` **دالة فقط**: تصدّر نسخة من القاعدة مشفَّرة بعبارة مرور يختارها المستخدم (12 حرفاً على الأقل، PBKDF2 داخل SQLCipher)، وتتحقق أن العبارة تفتحها وأن المحتوى يطابق الأصل، وتكتب `<db>.keyinfo.json` بجانبها بلا أي أثر للعبارة. لا تكشف المفتاح الخام.
- لها واجهة فعلية: إعدادات PicPos ← كتلة «تشفير قاعدة البيانات» ← **تصدير نسخة محمولة** (`database_encryption_block.dart: _export`، ثم `DbEncryptionActions.exportPortable`)، فتنتج `<اسم القاعدة>_portable_<تاريخ>.db` في مجلد يختاره المدير.
- **الطريق الموصى به عند الشركة:** يصدّر المدير النسخة المحمولة بعبارة يعرفها، وتُشغَّل الأداة على ذلك الملف بـ`QA_SQLCIPHER_KEY='pass:<العبارة>'`. صيغة الحرفية في الأداة (`'<العبارة>'` مع تكرار `'`) هي نفسها `DbKey.pragmaLiteral` للنوع `passphrase`.
- المفتاح الخام (`rawV2`، 64 hex) يُحفظ في التخزين الآمن بالاسمين `db_key_v2__<اسم الملف منقّى>` و`db_key_v2_shadow__…` (`db_key_names.dart`)، وعلى ويندوز يُكتب `flutter_secure_storage` ملفاً `<المفتاح>.secure` محمياً بحساب ويندوز نفسه (حسب تعليق `db_key_names.dart`). **لا أداة في المستودع تستخرجه** خارج التطبيق، ولا يُنصح بمحاولة ذلك؛ استعمل التصدير المحمول.
- القواعد القديمة غير المرحَّلة تُفتح بمفتاح مشتق من معرّف الجهاز (`legacyDerived`) أو احتياطي قديم؛ هذه عبارات مرور لا تُعاد عند الشركة خارج جهازها، ويفتحها التطبيق نفسه فقط. التصدير المحمول يتطلب أن يكون التطبيق قادراً على فتح القاعدة (`findOpeningKey`).
- ضبط التشفير في الإنتاج هو `PRAGMA key` بلا أي `cipher_*` إضافية (`connection_io.dart`، `backup_verify.dart`)، وهو ما تفعله الأداة، فلا اختلاف في معاملات SQLCipher.

**ما تعذّر:** لم يتوفر لي تنصيبة حقيقية ولا ملف قاعدة للشركة، فلم أجرّب الأداة على قاعدة حقيقية ولا على ملف نسخة محمولة ناتج من التطبيق، ولم أتحقق عملياً من مسار «تصدير نسخة محمولة» في الواجهة. هذا شرط معيار القبول (التشغيل على نسخة حقيقية بإذن المالك وفرق 2134 صفر أو مفسَّر).

## التشغيل (PostgreSQL)

```powershell
$env:PGPASSWORD = '<كلمة المرور>'   # أو pgpass.conf؛ لا تُمرَّر في سطر الأوامر
powershell -NoProfile -File tool\bookings_inventory\run_bookings_inventory.ps1 -Mode Pg `
    -Database picpos -DbHost <المضيف> -Port 5432 -User postgres -OutDir D:\backups
```

- معاملات `-Database/-DbHost/-Port/-User/-PgBin` هي نفسها في [scripts/backup_postgres.ps1](<../../scripts/backup_postgres.ps1>) (بحث `psql.exe` كما يبحث عن `pg_dump`). رمز 4 = `psql` غير موجود، 5 = فشله.
- الملف `bookings_inventory_pg.sql` كله داخل `BEGIN READ ONLY` ثم `ROLLBACK`. لا جداول مؤقتة: `CREATE TABLE AS` مرفوض فيها (ثبت ذلك أثناء التطوير). الكتابة الوحيدة ملفات الإخراج على جهاز المشغّل.
- المغلِّف يضيف BOM لكل CSV (psql لا يكتبه). `summary.md` في PG بلا بصمة ملف (لا ملف)، ويسجّل `transaction_read_only = on`؛ احفظ `pg_dump` قبل الترقية.
- للاختبار على هذا الجهاز استعمل `127.0.0.1:55432` وقاعدة `picpos_qa_*` فقط؛ 5432/5433 محظوران.

## المخرجات

كلها CSV UTF-8 **مع BOM** (التواريخ UTC بصيغة `2026-11-23T12:00:00Z`):

- ملفات خام: `bookings.csv`، `booking_services.csv`، `booking_resources.csv`، `booking_reminders.csv`، `table_reservations.csv`؛ كل أعمدة الجدول (بما فيها المحذوف ناعماً: راجع `deleted_at`) + أسماء مربوطة: `party_name/party_phone/service_name/resource_name` (حجوزات)، `product_name` (خدمات)، `customer_name/customer_phone/service_name` (تذكيرات)، `table_name/party_name` (حجوزات الطاولات). القيم الفارغة = NULL.
- `held_deposits.csv`: الشرط `deposit_amount>0 AND deposit_status='held' AND invoice_id IS NULL AND deleted_at IS NULL` **أياً كانت حالة الحجز** (الملغى قد يحمل عربوناً إذ لا مسار استرداد في الكود). الأعمدة: `booking_id, global_id, party_id, customer_name, customer_phone, amount, booking_status, starts_at, deposit_status` + السند: `voucher_number, voucher_id, voucher_amount, match, match_note`.
- `reconciliation_2134.csv` (إضافة على الخارطة): كل سطور الحساب 2134 من القيود المرحَّلة بغير المحذوفة بترتيب التاريخ مع الرصيد الجاري، ليُفسَّر أي فرق سطراً سطراً.
- `summary.md`: أعداد الصفوف (الكل/غير المحذوفة)، العرابين المحتجزة (عدد ومجموع) مقابل رصيد 2134 والفرق، الحجوزات المستقبلية غير الملغاة، الطاولات `reserved`، حجوزات الطاولات المعلّقة/المؤكدة، فواتير `status='booked'`، جدول لكل عميل، وبصمتا SHA-256.

### مطابقة السند

لا عمود يربط الحجز بسند القبض، فيُطابَق بـ`safe_transactions.category='booking_deposit'` + `party_id` + الوصف `عربون حجز #<id>` (الوصف الفعلي في الكود: `عربون حجز #<id> — <الاسم>`؛ المطابقة بالرقم بعد `#` متبوعاً بمسافة أو نهاية، فـ`#1` لا يطابق `#12`).

- **دقيقة:** سند واحد بنفس الرقم والعميل والمبلغ (فارق أقل من 0.005).
- **ملتبسة:** كل ما عداها (لا سند بالوصف، أو أكثر من سند، أو العميل/المبلغ يختلف، أو الحجز بلا `party_id`). `match_note` يشرح السبب ويقترح سنداً مرشَّحاً بالعميل والمبلغ. الخطر المعروف: وصف السند قد يُعدَّل يدوياً فتصير المطابقة ملتبسة (وتبقى المبالغ صحيحة).

### رصيد 2134 والفرق

رصيد 2134 = مجموع (دائن − مدين) لسطور القيود على الحساب بالرمز `2134` من قيود `is_posted` غير محذوفة. العرابين المطبَّقة (`invoice_id` غير فارغ) تُطفأ بقيد «خصم عربون» مدين 2134، فتخرج من الطرفين. الفرق غير الصفري يعني غالباً دفعات مقدمة أخرى على 2134 (ليست عرابين حجز) أو عرابين محذوفة/مستردة بلا قيد عكسي؛ يُفسَّر من `reconciliation_2134.csv`.

### فرق كشف العميل و`parties.balance`

السند يُنشأ بـ`skipPartyBalance: true` فالكشف يُظهر الدائن مبكراً ولا يتحرك `parties.balance` قبل التطبيق. عمود «الفرق المتوقع» في الملخص = −(المحتجز)، **مشتق من الجداول** (الأداة لا تُعيد حساب كشف الحساب لأنه منطق التطبيق). لم أتحقق من الفرق الفعلي في الكشف على قاعدة حقيقية.

## الاختبارات

```powershell
& D:\qa\tools\flutter_serial.ps1 powershell -NoProfile -File tool\qa\with_sqlcipher.ps1 flutter test test/tool/bookings_inventory_test.dart --no-pub
```

تحتاج SQLCipher الحقيقي (وإلا تُتخطى، ومع `PICPOS_REQUIRE_SQLCIPHER=1` تفشل؛ `with_sqlcipher.ps1` يضبطه). تغطي: (1) المحتوى والملخص على قاعدة تجريبية مشفَّرة + تنفيذ الاستعلامات على مخطط `AppDatabase` الكامل، (2) عدم التعديل بالبصمة وفشل INSERT/UPDATE/DELETE/DDL، (3) رفض غياب المفتاح أو صيغته أو خطئه أو ملف غير مشفَّر أو `cipher_version` فارغ، (4) سلامة الترميز العربي وBOM وتهريب CSV.

- قاعدة الـfixture تحوي **مجموعة جزئية** من أعمدة الجداول الفعلية (بأسمائها)؛ مطابقة الاستعلامات للمخطط الكامل يثبتها اختبار `AppDatabase.forTesting`. فحص PG أُجري يدوياً على قاعدة مؤقتة في 55432 (حُذفت) بمخطط جزئي مماثل، وليس اختباراً آلياً ضمن المجموعة.
- اختبار `cipher_version` الفارغ يحاكي المحرّك بـ`cipherVersionOverride` (لا يمكن تحميل sqlite عادية داخل تشغيل SQLCipher).
