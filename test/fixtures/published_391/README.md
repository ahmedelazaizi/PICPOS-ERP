# قاعدة النسخة المنشورة 3.9.1+276 (مخطط 195)

ملفات كتبها **كود النسخة المنشورة نفسه** (الالتزام `c5f5056c6`) على المحركين، لا كود اليوم بعد نزع أعمدته. تُستعمل لإثبات الترقية من نسخة قائمة عند العميل.

- `v195.db.gz`: ملف SQLite غير مشفّر.
- `v195_pg.sql.gz`: ‏`pg_dump --inserts` لمخطط `public` (PostgreSQL 16).
- `books_sqlite.json` و`books_pg.json`: ميزان المراجعة والأرصدة والكميات والأعداد بالفلس، قاسها كود 3.9.1 قبل أي ترقية.
- `gen_published_test.dart.txt`: المولّد.

البيانات اصطناعية كلها: أصناف وعميل ومورد، شراء آجل، بيع آجل ونقدي وبضريبة، مرتجع جزئي، سند قبض وسند صرف، بيع 15.110، وصف في كل جدول قائم أضاف له 203 أعمدة ما عدا `table_order_payments`. لا بيانات عميل، ولا تثبت خصوصيات قاعدة عميل بعينها.

## إعادة التوليد

1. `git archive c5f5056c6` في مجلد مستقل، ثم `flutter pub get --offline`.
2. انسخ المولّد إلى `test/gen_published_test.dart` فيه، واضبط `out`، وأضف إلى `ScenarioWorld.create` معاملاً اختيارياً `AppDatabase? on` يُستعمل بدل `AppDatabase.forTesting()`.
3. شغّله بـ`flutter test --no-pub --run-skipped` ومتغير `PG_TEST_DSN` مضبوط على قاعدة اختبار.
4. ‏`pg_dump -n public --inserts --rows-per-insert=200 --no-owner --no-privileges`، واحذف منه `CREATE SCHEMA public` و`COMMENT ON SCHEMA` وسطري `\restrict` و`\unrestrict`، ثم اضغط الملفين gzip.

الاختباران: `test/integration/schema_v203_from_published_build_test.dart` و`test/integration_pg/pg_schema_v203_from_published_build_pg_test.dart`.
