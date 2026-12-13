# navlbl — اسم «إدارة المستودعات والمواقع» في القائمة الجانبية

## ما وجدتُه
- الاسم الظاهر في القائمة الجانبية مصدره الوحيد `label` في `lib/data/providers/nav_inventory_items.dart` (فهرس 91)، ويُعرض عبر `tr(item.label)` في `_buildGroupItem` (`lib/presentation/shell/nav_widgets.dart`).
- القصّ: عرض القائمة ثابت 200 (`kSidebarExpandedWidth`)، والنص داخل `Expanded` بخط 12 و`overflow: TextOverflow.ellipsis`. عرض النص المتاح نحو 129 بكسل بعد الهوامش والأيقونة.
- `app_main_screen_catalog.dart:296` (سجل الشاشات/عنوان التبويب)، و`admin_home_settings_picpos.dart:219` وعنوان الشاشة مصادر مستقلة عن القائمة، فلم تُغيَّر. كذلك مفتاح `en.json` القديم وبطاقة المساعد المولَّدة وبطاقة `packages/**` اليدوية.

## الاسم الجديد
**«المستودعات»** (في القائمة فقط؛ عنوان الشاشة يبقى «إدارة المستودعات والمواقع»).
- قياس بخط Cairo الحقيقي وبعرض القائمة الفعلي: «المستودعات والمواقع» تتّسع عند المقياس 1.0 لكنها تُقصّ عند 1.3. «المستودعات» تتّسع عند 1.0 و1.3. وهذا يوافق اقتراح المالك (حذف «المواقع»).
- مفتاح `en.json` «المستودعات» → «Warehouses» موجود أصلاً (سطر 11997)، فلم أضف مفتاحاً.
- بطاقة المساعد المولَّدة عنوانها من سجل الشاشات (لم يتغير)، و`tool/gen_assistant_kb.dart --check` ينجح بلا إعادة توليد.

## التغييرات
- `lib/data/providers/nav_inventory_items.dart`: `label` + تعليق.
- `test/structural/inventory_nav_wiring_test.dart`: الاسم المتوقع.
- جديد `test/widget/sidebar_warehouses_label_fit_test.dart`: يبني `AppShell` الحقيقي بعرض القائمة 200 وخط Cairo، ويتحقق من عدم تجاوز السطر ولا قصّ عند 1.0 و1.3.

## الاختبارات (كلها نجحت)
- الاختبار الجديد + `inventory_nav_wiring_test` + `warehouses_locations_picpos_test`.
- `test/structural` كاملاً (165 ملفاً، 3 دفعات): خضراء (مع المتخطّى الأصلي).
- widget المخزون (13 ملفاً بينها `sidebar_collapse_hide_show_test` و`sidebar_header_layout_test`) و`i18n_catalog_quality_test`: خضراء.
- `dart analyze lib` و`dart analyze test`: 0 أخطاء (تنبيهات info سابقة الوجود).
- `verify_delivery.ps1` بلا `-Fix`: FAIL=0 (WARN فقط لوجود عمليات flutter لعامل آخر).

## لم يتحقق / ملاحظات
- لم أشغّل `test/widget` كاملاً، بل ملفات المخزون والقائمة فقط.
- الاختبار يقيس بخط Cairo من الأصول لا بخط النظام على جهاز فعلي؛ ولم أفحص القائمة بصرياً على التطبيق.
- «المستودعات» قد يلتبس بـ«بطاقة المستودع» في المجموعة نفسها؛ الخيار البديل «المستودعات والمواقع» لا يتّسع عند 1.3.
