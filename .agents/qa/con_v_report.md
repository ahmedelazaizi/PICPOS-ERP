# CON-V — عيب 375: زر «مرتجع» وتبويب «المرتجعات» حسب الصلاحية

الفرع `lane/conV` من `5f19952a`. لا commit.

## 1. ماذا تغيّر
- `mobile_pos/lib/shell/pos_return_access.dart` (جديد، 45 سطراً): `posReturnsVisible(grants)`؛ يقرأ `policy['permissions']` بالأسماء `Perm.posReturn` و`Perm.salesReturnCreate` من `picpos_permissions`. القائمة: الكود أو `cond:الكود` ⇒ ظاهر (المشروط يُعامَل كمملوك). الخريطة (كود ⇒ حالة) مدعومة بحذر؛ حالة غير مفهومة ⇒ ظاهر. غياب القائمة أو شكل غير مفهوم ⇒ ظاهر (السلوك القديم). قائمة فارغة ⇒ مخفي.
- `mobile_pos/lib/screens/sale_page.dart` (+11/-1): مَعامل `onPermissions` يُستدعى عند تبنّي bootstrap (الحي والمخزَّن)، وزر `sale.returns` لا يُبنى إن كانت الصلاحية غائبة.
- `mobile_pos/lib/shell/pos_shell.dart` (+89/-49): الفهرس مربوط بـ`enum _Tab` وبقائمة التبويبات الظاهرة (لا أرقام ثابتة): `selectedIndex` و`IndexedStack` و`onSelected` و`onOpenShift/onOpenReturns` كلها عبر القائمة الظاهرة. `initialIndex` ما زال يُحسب على الترتيب الكامل (5). إن صار التبويب المفتوح مخفياً يرجع إلى البيع. الصلاحيات تُقرأ من كل bootstrap؛ تسجيل الخروج يهدم الـshell فيُقرأ من جديد عند كل دخول.
- `mobile_pos/test/shell_returns_access_test.dart` (جديد، 162 سطراً): 9 اختبارات.
- لم أُزل أي معالجة 403 في `returns_page.dart` ولا `pos_manager_approval`؛ الخادم يبقى الحارس. لا رموز صلاحية جديدة ولا نصوص جديدة.
- بحثت عن «استبدال» و«مرتجع سريع»: لا وجود لهما في `mobile_pos/lib` (الوحيد `openReturns` = «مرتجع»).

## 2. الاختبارات (وصف)
بلا الصلاحيتين ⇒ لا زر، 4 تبويبات، تنقل سليم بين البيع/المعلّقة/الوردية/الإعدادات مع فهرس صحيح؛ قائمة فارغة ⇒ مخفي؛ `sales_return_create` أو `pos_return` أو المشروط ⇒ يظهران، والضغط على الزر يفتح `ReturnsPage` بالفهرس 3 والإعدادات بالفهرس 4؛ بلا قائمة ⇒ يظهران؛ اختبارات وحدة للقوائم والخرائط.

## 3. الأدلة
- طفرتان (SHA-256 قبل/بعد الاستعادة مطابق للأصل):
  - إظهار التبويب دوماً (`_showReturns => true`): sha256 `89C5810508518D6352500EBC260186C2D6CD9CD5191C11C38AA4BE2AAAC136F3` ⇒ فشل 2 اختبار.
  - إخفاء عند غياب القائمة (`posReturnsVisible` يرجع false بدل true): sha256 `9043A2F8C2DF7E9E793299B06BE52CE2A5D43390C8BB95AB1AF1B893890E8CA5` ⇒ فشل 2 اختبار.
  - الأصل: `pos_shell.dart` `57A0A328…03468`، `pos_return_access.dart` `033106E9…9531E`؛ استُعيدا وتطابقا.
- `flutter test --no-pub` الكاملة في `mobile_pos`: 486 ناجحة و3 متخطاة (477 + 9 جديدة).
- `dart analyze` في `mobile_pos`: No issues found.
- الجذر: `test/security` كلها ناجحة (194)؛ `test/structural` 1224 ناجحة و7 متخطاة؛ `dart run tool/gen_assistant_kb.dart --check` خروج 0.
- `git diff --numstat HEAD`: `sale_page.dart` 11/1، `pos_shell.dart` 89/49 + ملفان جديدان.
- `verify_delivery.ps1` بلا `-Fix`: FAIL=0 WARN=1 (تحذير وجود عمليات dart/flutter ليست لي).

## 4. ما لم يتحقق / ملاحظات
- لم يُختبر ضد خادم حقيقي؛ شكل الخريطة للصلاحيات تخمين دفاعي (الخادم اليوم يرسل قائمة).
- فرق الحالة بين bootstrap المخزَّن (دون اتصال) والحي: يُعتمد آخر ما وصل؛ إن رجع الاتصال بقائمة مختلفة يتحدّث التبويب.
- بين بدء الشاشة ووصول أول bootstrap يظهر تبويب المرتجعات (السلوك القديم) ثم يختفي إن لم تكن الصلاحية.
- أخطأتُ مرة فكتبت تعديل `sale_page.dart` عبر مسار نسبي في `D:\PICPOS-ERP`؛ عكسته فوراً بـ`git apply -R` (الفرق في الجذر لذلك الملف صار فارغاً) ونقلته إلى شجرتي. لم يُلمس غيره في الجذر. ملاحظة: حالة `git status` للجذر قد تُظهر `M` لذلك الملف لأسباب ختم الوقت فقط.
- نسخت `package_config/graph` (بلا BOM) و`sqlite3.dll` إلى الشجرة (مُتجاهَلة بـgit).
- التقرير نفسه (`.agents/qa/con_v_report.md`) ملف جديد غير متتبَّع ضمن عملي.
