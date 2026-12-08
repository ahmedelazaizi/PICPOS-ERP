# المساعد الذكي — إصلاح الزر العائم (DEFECT-270)

ملاحظة المالك: «الزر العائم شغال تمام بس بيغطي على زر جوه السلة في شاشة نقطة البيع أو البيع السريع».

## ما غُيِّر
- **جديد** `lib/presentation/assistant_picpos/assistant_fab.dart`: `kAssistantFabHiddenScreens` (القائمة الموثّقة الوحيدة)، `assistantFabHiddenFor(index)`، نموذج الموضع `AssistantFabPos`، `assistantFabPosProvider` (حفظ/استعادة)، `AssistantFloatingEntry` (السحب والالتصاق)، و`AssistantEntryButton` (نُقل من `assistant_shell_host.dart` مع معامل `dragging` لمؤشر بصري: رفع الظل وشفافية 0.8).
- `assistant_shell_host.dart`: استبدال `PositionedDirectional(end:12,bottom:12)` بـ`AssistantFloatingEntry` مشروطاً بـ`!assistantFabHiddenFor(widget.currentIndex)`، وحذف الصنف المنقول. الاختصار `Ctrl+Shift+A` لم يُمسّ (يبقى في `CallbackShortcuts`).
- لم يُمسّ: `app_shell.dart`، `screen_tabs_bar.dart`، اللوحة، المحرك، المفاتيح الثلاثة، أي شاشة، `pubspec.yaml`، أي Drift/ترحيل. لا نصوص `tr()` جديدة (التلميح نفسه).
- الاختبارات: **جديد** `test/widget/assistant_fab_test.dart`؛ وأُضيفت مجموعة `(ي)` في `test/widget/assistant_shell_test.dart`.
- `defects_register.md`: DEFECT-270 صار «مُعالَج بهذه الدفعة»، وأُضيف DEFECT-271 (تغطية شاشات أخرى غير مقيسة بصرياً).

## المعرّفات الفعلية للشاشات المخفية وكيف حُدّدت
`kAssistantFabHiddenScreens = {ScreenId.pos}` (فهرس التنقل 1). التحديد بالقراءة:
- `lib/app_main_screen_catalog.dart` سطر 14-19: `AppScreen.pos` ← `PicPosPosScreen` بوسم `tr('البيع السريع')`؛ وهذا الاستدعاء هو **الوحيد** لـ`PicPosPosScreen` في الكتالوج.
- `lib/data/providers/auth_providers.dart:703`: عنصر القائمة «البيع السريع» بـ`index: 1`؛ و`permission_codes.dart:1913`: `'pos': tr('البيع السريع')`.
- `enum ScreenId` و`AppScreen` ليس فيهما `quickSale` ولا غيره: **«نقطة البيع» و«البيع السريع» اسمان لشاشة واحدة** `pos(1)` وليس لـ«البيع السريع» معرّف مستقل. فالقائمة تغطي الاثنين.
- مثيل سلّة آخر في الكود: `TablePosScreen` (`lib/presentation/pos/screens/pos_table_service_screen.dart`) يُفتح بـ`Navigator.push` من `screens/tables/table_order_dialogs.dart` و`table_operations.dart` (مجمَّدة) ولا معرّف `ScreenId` له؛ لا يمكن إخفاء الزر بالمعرّف عنه. لم أتحقق عملياً هل يعلوه الزر (يعتمد على كون الـNavigator جذرياً) — **غير مُتحقَّق**.

## كيف خُزِّن الموضع
`shared_preferences`، المفتاح `assistant_fab_position` (`kAssistantFabPrefsKey`، ليس إعداد قاعدة بيانات)، القيمة نصية `end:0.8500` أو `start:0.3000`: الحافة الأفقية بالنسبة للبداية/النهاية (فتنعكس صحيحاً مع RTL) ونسبة رأسية 0..1 داخل المدى `[12, ارتفاع-48-12]`. الافتراضي `end:1` (أسفل النهاية بهامش 12). القيمة التالفة ⇒ الافتراضي. تُقرأ عند بناء المزوّد وتُكتب عند الإفلات. الإحداثيات تُحسب من `LayoutBuilder` بالأبعاد الفعلية فلا يخرج الزر من الحدود ولو تغيّر حجم النافذة. الإفلات: الحافة الأقرب لمركز الزر.

## الاختبارات
`assistant_fab_test.dart`: (أ) الموضع الافتراضي LTR وRTL؛ (ب) السحب يحفظ ويُستعاد بجلسة جديدة (`setMockInitialValues` + `resetStatic`) وقيمة تالفة؛ (ج) 12 تركيبة اتجاه×حجم (360×640، 800×500، 1400×900)×خط (1.0، 1.3) بسحب خارج الحدود، والتصاق النصفين، وRTL نسبي للبداية؛ (د) الضغطة تفتح اللوحة والسحب لا يفتحها والضغطة بعد السحب تفتحها؛ (و) ≥48×48 بعد السحب وبخط 1.3؛ (هـ) pos مخفي وغيره ظاهر والقائمة = `{pos}`.
`assistant_shell_test.dart` المجموعة (ي): في شاشة pos عبر `AppShell` الكامل لا زر، شاشة أخرى يظهر، و`Ctrl+Shift+A` يفتح اللوحة في pos.

## نتائج التشغيل / mutation / التسليم
- `dart analyze lib` و`dart analyze test`: لا أي `error` (lib: 4 ملاحظات info/warning قديمة، test: 336 ملاحظة قديمة؛ الوحيدة في ملفاتي: info `prefer_null_aware_operators` في سطر قديم من `assistant_shell_host.dart`).
- `run_full_gate.ps1 -Target` ⇒ exit=0 لكلٍّ من: `assistant_fab_test` (26 اختبار)، `assistant_shell_test` (19)، `assistant_wiring_test` (15)، `assistant_panel_test` (16)، `unit/assistant_navigation_refs_test` (4)، و`test/structural` كاملاً.
- **mutation**: جعل القائمة `<ScreenId>{}` ⇒ `assistant_fab_test` فشل (24 نجاح/2 فشل) و`assistant_shell_test` فشل (18/1)؛ ثم أُعيد الملف وتطابق SHA-256 (`14827D7C…4AC6`).
- `verify_delivery.ps1` بلا `-Fix`: اشتكى من تحويل EOL في ملفين من ملفاتي (قاعدتهما LF)؛ حوّلتهما يدوياً إلى LF فصار FAIL=0 (exit 0، تحذير واحد: عملية dart أخرى تعمل). لم يُشغَّل `-Fix`.
- ملاحظات: بعد تحويل EOL لم أُعد تشغيل الاختبارات (تغيير نهايات أسطر فقط). نُسخ `sqlite3.dll` من الشجرة الرئيسية قراءةً فقط إلى `build/` للبوابة. شُغّل `flutter pub get` عبر القفل.

## ما لم يتحقق
- **الشكل الفعلي**: لم يُشغَّل التطبيق ولا لقطة شاشة؛ الإحساس بالسحب والمؤشر البصري غير مُعايَنين.
- **تغطية الزر لعناصر في شاشات أخرى** (أزرار أسفل الجداول والنماذج): لم تُفحص؛ الزر الآن قابل للسحب لتجاوزها، وإن ظهرت شاشة أخرى بمشكلة تُضاف إلى `kAssistantFabHiddenScreens` (DEFECT-271).
- سلّة `TablePosScreen` كما أعلاه.
