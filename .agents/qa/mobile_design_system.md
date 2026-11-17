# نظام تصميم موحّد لتطبيقات الهاتف في PicPos

**الحالة:** دراسة وتصميم فقط. لم يُعدَّل أي كود، ولم يُشغَّل flutter، ولم يُتصل بأي PostgreSQL.
**المرجع البصري المعتمد:** معاينة `D:\qa\mockups\cashier_quick_sale\index.html` ووثيقة [cashier_quick_sale_redesign.md](<cashier_quick_sale_redesign.md>).
**التطبيقات المشمولة** (كل ما وُجد من تطبيقات الهاتف في المستودع):

| المجلد | الحزمة | المستخدم |
|---|---|---|
| `mobile/` | `picpos_van` | المندوب (فان البيع) |
| `mobile_pos/` | `picpos_pos` | الكاشير |
| `mobile_warehouse/` | `picpos_warehouse` | أمين المستودع والمشرف |
| `mobile_admin/` | `picpos_admin` | المالك والمدير المالي |

لا يوجد `mobile_*` آخر. `web_app/` ليس تطبيق هاتف وخارج النطاق.

> **أعمال متزامنة (ليست من هذه الجلسة):** عند كتابة الوثيقة كانت الملفات التالية معدّلة أو غير مُتتبَّعة: `mobile_pos/lib/screens/sale_page.dart` (معدّل)، `mobile_pos/test/sale_shift_visibility_test.dart`، `.agents/qa/phone_e2e_report.md`، `.agents/qa/cashier_quick_sale_redesign.md`، `.agents/qa/session_handoff_prompt.md`. لا تعتمد هذه الوثيقة على أرقام أسطر `sale_page.dart`.

> **حدّ التحقق:** أحجام الملفات بالبايت مأخوذة من القرص (`Get-ChildItem`) وقت الكتابة. لم يُشغَّل أي اختبار. كل أمر اختبار أدناه للمنفِّذ.

---

## 0. الخلاصة

1. **ثلاثة تطبيقات من أربعة تشترك أصلاً في ثيم واحد:** `mobile_pos` و`mobile_warehouse` و`mobile_admin` تعتمد كلها على [packages/picpos_ui](<../../packages/picpos_ui/lib/picpos_ui.dart>) عبر `PicPosMaterialApp`، وليس في أيٍّ منها `ThemeData` محلي ولا لون صلب.
2. **تطبيق المندوب `mobile/` هو الاستثناء:** لا يعتمد على `picpos_ui`، ويحمل نسخة يدوية من الثيم في [brand_theme.dart](<../../mobile/lib/theme/brand_theme.dart>) اختلفت عن الأصل في عدة نقاط (§1.3). ولا يوجد أي اختبار يضمن تطابقهما.
3. **ألوان المعاينة هي رموز `PicPosTokens` نفسها تقريباً:** الأزرق `#0250D3` والكحلي `#012258` والسماوي `#4A80E8` والأخضر `#16A34A` والأحمر `#DC2626` موجودة. **لا يلزم لون هوية جديد.** يلزم فقط:
   - رموز سطحية صغيرة: خلفية تحذير/خطأ للشارات، ولون تعبئة لزر الدفع يحقق التباين.
   - **أنماط خط دلالية:** إجمالي كبير، وتسمية زر الدفع، واسم بطاقة الصنف.
   - **مكوّنات مشتركة جديدة** تُضاف داخل `picpos_ui` كملفات جديدة.
4. **المشاركة دون تغيير pubspec ممكنة** للتطبيقات الثلاثة: إضافة ملفات داخل حزمة موجودة لا تتطلب أي تعديل في أي `pubspec.yaml`.
5. **تغيير pubspec الوحيد الذي لا مفر منه** هو لتطبيق المندوب، إذا أراد المالك مشاركة حقيقية (لا نسخاً): سطرا اعتماد في `mobile/pubspec.yaml` (§2.9). البديل دون تغيير: نسخة مرآة مع اختبار تطابق نصي. التوصية والأسباب في §2.9.
6. **أخطر مصيدة حجم ليست في الجذر بل في المستودع:** [strings.dart](<../../mobile_warehouse/lib/l10n/strings.dart>) حجمه 30,674 بايت، وسقف `structural_test` في `mobile_warehouse` هو 30,720. **الهامش 46 بايت.** أي مفتاح نص جديد يجب أن يذهب إلى ملف جزئي جديد، وحتى إضافة سطر `...kWhDesignStrings,` (≈27 بايت) مع سطر `import` (≈35 بايت) تتجاوز الهامش. لذلك يلزم نقل كتلة نصوص قائمة أولاً (§4).
7. **التنفيذ:** 4 جلسات أساس في `picpos_ui`، ثم جلسات مستقلة لكل تطبيق (§3.6). ≈ 17–19 جلسة، **دون جلسات الكاشير الخاصة** المقدّرة في وثيقة إعادة التصميم.

---

## 1. جرد الثيم الحالي

### 1.1 الحزمة المشتركة `packages/picpos_ui`

| الملف | الحجم | المحتوى |
|---|---|---|
| [tokens.dart](<../../packages/picpos_ui/lib/src/tokens.dart>) | 2,906 | `PicPosTokens` (27 لوناً فاتحاً وداكناً)، `PicPosSpacing` (4→64، `cardGap` 13، `gutter` 20)، `PicPosRadii` (field 10، button 10، formButton 11، card 14، chip 9، badge 12)، `PicPosBreakpoints` (600/840)، `PicPosFonts` (`packages/picpos_ui/Cairo` و`.../NotoNaskhArabic`) |
| [theme.dart](<../../packages/picpos_ui/lib/src/theme.dart>) | 6,442 | `picposColorScheme` (M3 من بذرة الأزرق مع أدوار مخصّصة)، `picposTextTheme` (Cairo: نص 600 بارتفاع 1.6–1.65، عناوين وتسميات 700، من 12 إلى 30)، `buildPicPosTheme` (بطاقات بلا ظل بحدّ شعري ونصف قطر 14، حقول معبأة بلا حد، أزرار Filled/Outlined بحد أدنى 64×48، شريط تنقّل ومؤشّر بشفافية 0.14)، والامتداد `context.picposCanvas/Card/Field/Hairline/Text/Muted/BrandInk` |
| [basics.dart](<../../packages/picpos_ui/lib/src/widgets/basics.dart>) | 6,920 | `PicPosTone`، `PicPosPageHeader` (شارة أيقونة 40×40 وخط سفلي 2.5)، `StatusPill` (≈24 ارتفاعاً، للعرض فقط)، `AmountText` (LTR، 800، أرقام جدولية)، `AsOfBadge`، `EmptyState` |
| [cards.dart](<../../packages/picpos_ui/lib/src/widgets/cards.dart>) | 8,275 | `KpiCard` (شريط بداية 3px، شارة 32×32)، `PicPosBlock` (**عنوان `fontSize: 14.5` وعنوان فرعي `fontSize: 11.5` صلبان**، :115 و:120)، `PicPosDataList` (بطاقات تحت 600، وجدول صفوفه ≈40px فوقها) |
| [adaptive_scaffold.dart](<../../packages/picpos_ui/lib/src/widgets/adaptive_scaffold.dart>) | 5,348 | `PicPosAdaptiveScaffold`: `NavigationBar` بتسميات دائمة تحت 600 مع ورقة «المزيد» بعد 5 وجهات، و`NavigationRail` من 600 فأعلى. `PicPosTwoPane` من 840 |
| [picpos_app.dart](<../../packages/picpos_ui/lib/src/widgets/picpos_app.dart>) | 1,470 | `PicPosMaterialApp`: ثيم فاتح وداكن و`themeMode` ولغة من `PicPosAppSettings`. **لا `builder` ولا تقييد لـ`textScaler`.** الاتجاه من اللغة فقط |
| [searchable_picker.dart](<../../packages/picpos_ui/lib/src/widgets/searchable_picker.dart>) | 2,626 | زر Outlined يفتح حوار بحث 440×0.55 |
| [settings_controls.dart](<../../packages/picpos_ui/lib/src/widgets/settings_controls.dart>) | 2,585 | `PicPosLanguageThemeControls` (`SegmentedButton` مزدوج) |
| [l10n.dart](<../../packages/picpos_ui/lib/src/l10n.dart>) | 4,231 | `L10nTable` من أزواج (ar, en)، `PicPosAppSettings` (افتراضي ar فاتح)، `PicPosSettingsScope` |
| [testing.dart](<../../packages/picpos_ui/lib/testing.dart>) | 925 | `loadPicPosFonts()` للاختبارات والـgoldens |
| [picpos_ui_test.dart](<../../packages/picpos_ui/test/picpos_ui_test.dart>) | 9,782 | أدوار الألوان = الرموز، Cairo وأوزانه، **تباين ≥4.5 للنص و≥3.0 للأساسي**، التغطية النصية، المبدّل التكيفي، اتجاه شريط KPI |

الخطوط مضمّنة في الحزمة (`packages/picpos_ui/fonts/Cairo-*.ttf` بأربعة أوزان، وNoto Naskh بوزنين).

### 1.2 كل تطبيق

| | `mobile_pos` | `mobile_warehouse` | `mobile_admin` | `mobile/` (المندوب) |
|---|---|---|---|---|
| **مصدر الثيم** | `PicPosMaterialApp` في [app.dart](<../../mobile_pos/lib/app.dart>) | `PicPosMaterialApp` في [app.dart](<../../mobile_warehouse/lib/app.dart>) | `PicPosMaterialApp` في [app.dart](<../../mobile_admin/lib/app.dart>) | `MaterialApp` + `buildTheme` المحلي في [app.dart](<../../mobile/lib/app.dart>) |
| **الوضع الداكن** | من الإعدادات | من الإعدادات | من الإعدادات | يتبع النظام فقط، بلا مفتاح داخل التطبيق |
| **اللغة/RTL** | ar افتراضياً، من الإعدادات | كذلك | كذلك | `Locale('ar')` وزر تبديل في شريط التطبيق |
| **الخط** | Cairo من الحزمة | Cairo من الحزمة | Cairo من الحزمة | Cairo **مسجّل في `mobile/pubspec.yaml`** باسم `'Cairo'` (`mobile/assets/fonts/`) |
| **ألوان صلبة في `lib/`** | 0 | 0 | 0 | 1 خطأ فعلي: `Icon(Icons.check_circle, color: Colors.green)` في [expense_screen.dart:229](<../../mobile/lib/screens/expense_screen.dart#L229>). والباقي رموز الثيم والإيصال (مقصود) |
| **`fontSize` صلب** | 1 (PDF تقرير الوردية، مقبول) | 0 | 2: `18` (بصمة مفتاح) و**`11`** في [onboarding_screen.dart:89](<../../mobile_admin/lib/screens/onboarding_screen.dart#L89>) و[:192](<../../mobile_admin/lib/screens/onboarding_screen.dart#L192>) | 1: **`11`** في [pairing_screen.dart:102](<../../mobile/lib/screens/pairing_screen.dart#L102>) |
| **الأيقونات** | Material، `_outlined` غالباً، والمملوءة للوجهة المختارة | Material، `_outlined` غالباً | Material، `_outlined` مع بعض المملوءة (`refresh`، `sync`، `logout`…) | Material **مختلطة** (`receipt_long` و`receipt_long_outlined`، و`print` و`print_outlined`) |
| **الغلاف** | `PicPosAdaptiveScaffold`، 5 وجهات ([pos_shell.dart](<../../mobile_pos/lib/shell/pos_shell.dart>)) | `PicPosAdaptiveScaffold`، 5 وجهات + `OfflineBanner` ([warehouse_shell.dart](<../../mobile_warehouse/lib/shell/warehouse_shell.dart>)) | `PicPosAdaptiveScaffold`، 6 وجهات (اثنتان تحت «المزيد») ([admin_shell.dart](<../../mobile_admin/lib/shell/admin_shell.dart>)) | `AppBar` بأربعة إجراءات + `NavigationBar` بثلاث وجهات + `IndexedStack` (في `app.dart`) |
| **`structural_test`** | يمنع الألوان الصلبة + مفاتيح النصوص. **بلا سقف حجم** | يمنع الألوان الصلبة + مفاتيح النصوص + **سقف 30 KB لكل ملف** | يمنع الألوان الصلبة + مفاتيح النصوص. بلا سقف حجم | **غير موجود إطلاقاً** |
| **goldens** | `sale_*` | `home_*` + `docs_golden_test` | `dashboard_*` (8) | لا يوجد |
| **مصفوفة خط/لوحة مفاتيح** | `phone_*_test` (عدة) | `phone_keyboard_forms_test` (7 نماذج × ar/en × 0.85/1.0/1.3 × لوحة 260) | `font_scale_layout_test` (6 وجهات، **بلا لوحة مفاتيح**) | `phone_keyboard_layout_test` و`phone_search_focus_survival_test` (شاشة البيع فقط) |
| **مكوّنات محلية** | `SalePhoneLayout`، `SaleMessageViewport`، `SaleCartLine` | `kBigTarget = 56`، `ScanField`، `QtyKeypad`/`askQuantity`، `OfflineBanner`، `ltr()`، `ItemSuggestPanel` ([wh_widgets.dart](<../../mobile_warehouse/lib/widgets/wh_widgets.dart>)) | لا شيء ذو بال | `InfoRow`، `money()` (منزلتان عشريتان)، `VisitChip` ([common.dart](<../../mobile/lib/screens/common.dart>)، [visit_actions.dart](<../../mobile/lib/screens/visit_actions.dart>)) |
| **النصوص** | `S.table` = `L10nTable` من أزواج | كذلك، مقسّم إلى 5 ملفات جزئية | كذلك | جدول يدوي `_t` من أزواج بـ`S.of(context).t('key')` (لا يستخدم `L10nTable`) |

### 1.3 التكرار والانحراف

**التكرار الحرفي:** [theme.dart](<../../packages/picpos_ui/lib/src/theme.dart>) يقول بنفسه إنه «مرفوع من `mobile/lib/theme/brand_theme.dart`». `Brand` في تطبيق المندوب و`PicPosTokens` يحملان القيم نفسها، و`_text()` و`picposTextTheme()` متطابقتان في السلّم. **الفرق أن الحزمة تطورت والنسخة لم تتبعها:**

| البند | `picpos_ui` | `mobile/brand_theme.dart` |
|---|---|---|
| `headlineLarge` | 21/700 | **غائب** |
| `success` | `success #22C55E` و`successDeep #16A34A` | `success #16A34A` فقط (الاسم نفسه بقيمة مختلفة) |
| `warning` / `error` | زوجان (عادي + deep) | `#D97706` و`#DC2626` فقط |
| الحقول | معبأة **بلا حد**، `isDense`، حشوة 14/13، حد تركيز أساسي بعرض 2 | معبأة **بحد شعري**، بلا حد تركيز مخصّص |
| `OutlinedButton` | لون كحلي وحد 1.5 | افتراضي M3 |
| `TextButton` | لون العلامة | غير معرَّف |
| `AppBar` | عنوان `headlineSmall` و`elevation: 0` | بلا نمط عنوان |
| `NavigationBar`/`Rail` | خلفية `surface` ومؤشّر 0.14 وتسميات `labelSmall` | **افتراضي M3** (مؤشّر بنفسجي-أزرق من البذرة) |
| `surfaceContainer` | معرَّف | غير معرَّف |
| `switchTheme` | معرَّف | غير معرَّف |

**تكرار آخر بين التطبيقات:**
- `scan/scanner_resume_retry.dart` بالحجم نفسه (2,230 بايت) في `mobile_pos` و`mobile_warehouse` و`mobile_admin`، و`camera_scan_view.dart` بأحجام متقاربة (3,715 / 4,077 / 3,715). **خارج نطاق هذه الوثيقة** (منطق مسح لا تصميم)، ويُذكر كفرصة لاحقة.
- `app_lock.dart` في `mobile_admin` (8,344) و`mobile_warehouse/lib/session/` (8,317) بنسختين شبه متطابقتين، وكلاهما يكتب `EdgeInsets.all(24)` و`SizedBox(height: 12/24)` بدل `PicPosSpacing`، ويبني رأساً يدوياً بدل `PicPosPageHeader`.
- **«سطح الحالة الفارغة/الخطأ»** يتكرر يدوياً: `Center(Text(...))` في `count_pages` و`receive_pages` و`approvals_page` (المستودع)، و`SizedBox(height: 160/220)` حول `EmptyState` في لوحة المدير.
- **الكمية:** ثلاثة أنماط مختلفة للمفهوم نفسه: `−/+` بـ`IconButton` في الكاشير، و`IconButton` متجاوران في `trailing` لـ`ListTile` في سلة المندوب ومرتجعاته، و`QtyKeypad` في المستودع.
- **المبالغ:** الكاشير والمستودع يستعملان `AmountText`، والمدير يعرض `toString()` خاماً، والمندوب يستعمل `money()` محلياً.

---

## 2. نظام التصميم المشترك المقترح

### 2.1 المبادئ

1. **رموز `DESIGN.md` هي المصدر**، والمعاينة تطبيق لها. حيث تختلف المعاينة عن الرموز بفروق رمادية صغيرة (منقولة من لوحة Tailwind) تُعتمد الرموز. وحيث تضيف المعاينة شيئاً غير موجود، يُضاف رمز جديد.
2. **إضافي أولاً:** كل رمز ومكوّن جديد يُضاف دون تغيير الموجود، فلا تتغير goldens أي تطبيق حتى تتبنّاه شاشته. التغييرات الجارفة في `buildPicPosTheme` (التي تمسّ goldens الثلاثة معاً) محصورة في جلسة واحدة بعد موافقة بصرية (DS-4).
3. **عرض فقط:** المكوّنات تستقبل قيماً منسَّقة جاهزة واستدعاءات. لا تحسب مالاً، ولا تستورد عميل API أو مخزناً أو منطق بيع.
4. **النصوص من التطبيق:** المكوّنات لا تحمل نصوصاً عربية/إنجليزية ثابتة إلا ما في `picposUiStrings`. التسميات تُمرَّر محلولة من `build` في التطبيق.
5. **شجرة ثابتة:** لوحة المفاتيح وحجم الخط يغيّران المقاسات والظهور فقط، لا الآباء (درس DEFECT-078).

### 2.2 رموز الألوان

**مطابقة متغيّرات المعاينة بالرموز الحالية:**

| المعاينة | القيمة | الرمز المعتمد | ملاحظة |
|---|---|---|---|
| `--primary` | `#0250D3` | `PicPosTokens.brandBlue` → `cs.primary` | تباين مع الأبيض ≈6.8 |
| `--primary-dark` | `#012258` | `brandNavy` → `cs.secondary` | لون الإجمالي والعناوين |
| `--primary-light` | `#4A80E8` | `brandSky` | — |
| `--success` | `#16A34A` | `successDeep` | **لا يصلح تعبئةً لنص أبيض بحجم 18:** التباين ≈3.3 (أقل من 4.5، ودون حد «النص الكبير» 18.67px عريض) |
| `--success-d` | `#15803D` | **جديد: `successStrong`** | تباين مع الأبيض ≈5.0. **يُعتمد تعبئةً لزر الدفع/الحفظ الرئيسي** (وهو أيضاً لون زر الدفع المكتبي) |
| `--error` | `#DC2626` | `errorDeep` → `cs.error` | — |
| `--error-l` | `#FEE2E2` | **جديد: `errorSurface`** | خلفية زر الحذف في سطر الفاتورة |
| `--surface` | `#F8FAFC` | `canvas #F2F5FA` | فرق طفيف، يُعتمد الرمز |
| `--border` | `#E2E8F0` | `hairline #DCE3EE` | يُعتمد الرمز |
| `--text` | `#0F172A` | `ink #000000` | يُعتمد الرمز (اختبار التباين قائم عليه) |
| `--muted` | `#6B7280` | `inkMuted` | مطابق |
| خلفية المبدّل `#E2E8F0` | — | `hairline` | — |
| زر معطّل `#94A3B8` | — | `inkMutedDark` في الفاتح (أو `cs.onSurface.withValues(alpha: .12)` كما في M3) | يُفضَّل سلوك M3 الافتراضي |
| شارة «تقديري» `#FEF3C7`/`#92400E` | — | **جديد: `warningSurface` و`onWarningSurface`** | تباين ≈6.4 |
| شارة العدد على الأيقونة `#F59E0B` بنص أسود | — | `warning` + `ink` | تباين ≈9 |
| شارة «غير متوفر» `#64748B` | — | **جديد: `neutralBadge`** (أو `inkSecondary #374151` الموجود) | أبيض عليه ≈4.75. يُفضَّل الموجود لتقليل الرموز |
| نقطة «متصل» `#4ADE80` | — | `success #22C55E` | على الرأس الكحلي |
| تدرّج الرأس `navy→blue` | — | **جديد: `PicPosGradients.header`** | انظر الداكن أدناه |

**الإضافات النهائية إلى [tokens.dart](<../../packages/picpos_ui/lib/src/tokens.dart>)** (إضافية، لا تغيّر قيمة قائمة):

```dart
// PicPosTokens
static const successStrong = Color(0xFF15803D);    // success-strong (primary pay/save fill)
static const errorSurface = Color(0xFFFEE2E2);     // error-surface
static const errorSurfaceDark = Color(0xFF3B1418); // error-surface-dark
static const warningSurface = Color(0xFFFEF3C7);   // warning-surface
static const onWarningSurface = Color(0xFF92400E); // on-warning-surface
static const warningSurfaceDark = Color(0xFF3A2A0A);
static const onWarningSurfaceDark = Color(0xFFFCD34D);
```

```dart
abstract final class PicPosGradients {
  static const headerLight = LinearGradient(colors: [PicPosTokens.brandNavy, PicPosTokens.brandBlue]);
  static const headerDark = LinearGradient(colors: [PicPosTokens.canvasDark, PicPosTokens.brandNavy]);
}
```

- **الاتجاه:** التدرّج من «البداية» إلى «النهاية»، فيُبنى بـ`AlignmentDirectional.centerStart → centerEnd` عبر `.resolve(Directionality.of(context))`. في العربية يبدأ الكحلي من اليمين كما في المعاينة.
- **الوضع الداكن:** المعاينة فاتحة فقط. المقترح: الرأس من `canvasDark` إلى `brandNavy`، والأساسي `brandInkDark`، وزر الدفع `successStrong` نفسه (تباينه مع الأبيض ثابت). وأسطح الشارات بنظائرها الداكنة أعلاه. **قيم الداكن قرار تصميمي يحتاج نظرة المالك في DS-4.**
- **لا ألوان صلبة في التطبيقات:** كل ما سبق يُستهلك من الحزمة، فتبقى قاعدة `structural_test` كما هي. والقيم السداسية داخل `tokens.dart` في الحزمة لا تخضع لحارس التطبيقات.
- **امتداد السياق** في [theme.dart](<../../packages/picpos_ui/lib/src/theme.dart>): `context.picposSuccessStrong`، `picposErrorSurface`، `picposWarningSurface`، `picposOnWarningSurface`، `picposHeaderGradient`، على نمط `picposCard` الحالي.

### 2.3 سلّم الخطوط (Cairo)

**القاعدة:** لا نص أصغر من **12sp** في أي واجهة. ولا `FittedBox` على مبلغ أو اسم (يصغّر خط ضعيف البصر ويُبطل 1.3). وكل حجم يمر عبر `TextTheme` فيتضاعف بـ`textScaler` تلقائياً.

**السلّم الحالي يبقى كما هو** (لا تغيير في `picposTextTheme`، فلا تتغير goldens). وتُضاف **أنماط دلالية** مشتقة منه في ملف جديد `src/text_styles.dart`، على هيئة امتداد:

| الدور الدلالي | المقاس/الوزن | المشتق من | الاستعمال (من المعاينة) |
|---|---|---|---|
| `amountHero` | 24 / 800، أرقام جدولية، `height: 1.2` | `headlineMedium` | إجمالي شريط الدفع |
| `amountHeroCompact` | 20 / 800 | — | الإجمالي حين تكون لوحة المفاتيح مفتوحة |
| `amountTotal` | 18 / 800، لون `secondary` | `headlineSmall` | سطر «الإجمالي» في لوحة الإجماليات |
| `primaryAction` | 18 / 800 | `headlineSmall` | تسمية زر الدفع/الحفظ الرئيسي |
| `actionLabel` | 14 / 700 | `labelLarge` | الأزرار السريعة، التبويبات |
| `tileTitle` | 13 / 600، `height: 1.35`، سطران | `bodySmall` | اسم بطاقة الصنف |
| `tilePrice` | 14 / 800، لون `primary`، جدولي | `titleSmall` | سعر البطاقة |
| `lineMeta` | 14 / 600، `onSurfaceVariant`، جدولي | `bodyMedium` | «السعر ×» في سطر الفاتورة |
| `caption` | 12 / 700 | `labelSmall` | الشارات وتسميات الشريط السفلي. **الحد الأدنى المطلق** |

```dart
extension PicPosTextRoles on TextTheme {
  TextStyle get amountHero => headlineMedium!.copyWith(
      fontSize: 24, fontWeight: FontWeight.w800, height: 1.2,
      fontFeatures: const [FontFeature.tabularFigures()]);
  // … بقية الأدوار بالنمط نفسه
}
```

**إصلاحات الحد الأدنى** (تتبع جلسة كل تطبيق، لا جلسة الأساس):
- `PicPosBlock`: `11.5` → `labelSmall` (12)، و`14.5` → `titleSmall` (14) بوزن 800 ([cards.dart:115-120](<../../packages/picpos_ui/lib/src/widgets/cards.dart#L115-L120>)). **يمسّ goldens الثلاثة، لذلك يدخل في DS-4.**
- المدير: `fontSize: 11` (`'LAB TLS PIN ACTIVE'`) → `labelSmall`، ونقل النص الإنجليزي الثابت إلى الجدول.
- المندوب: `fontSize: 11` في `pairing_screen` → `labelSmall`.

**الأرقام:** المبالغ دائماً عبر `AmountText` (LTR، جدولي) أو `Directionality(ltr)`. والمندوب ينتقل من `money()` إلى `AmountText` أو مكافئه المحلي (§2.9).

**حجم الخط 1.3:** لا يُقيَّد `textScaler` (لا حد أعلى ولا أدنى) في `PicPosMaterialApp`، لأن 1.3 يجب أن يعمل فعلاً لا أن يُخفى. **قرار للمالك:** هل يُضاف سقف وقائي عند 1.5 أو 2.0 عبر `MediaQuery.withClampedTextScaling(maxScaleFactor: ...)` في `builder`؟ التوصية: لا سقف الآن، ومصفوفات الاختبار تغطي 0.85/1.0/1.3.

### 2.4 المسافات والأنصاف والأهداف

**المسافات:** `PicPosSpacing` يكفي كما هو. والمطابقة مع المعاينة:

| الموضع | المعاينة | الرمز |
|---|---|---|
| هامش الشاشة الجانبي على الهاتف | ≈10px (`.7em`) | `md` 12 (أقل من 600dp). و`gutter` 20 من 600 فأعلى |
| فجوة الشبكة | ≈7px (`.5em`) | `sm` 8 |
| فجوة الأزرار السريعة | 10px | `sm` 8 + حشوة داخلية، أو `md` 12 |
| حشوة شريط الدفع | 10/12 | `md` 12 |
| بين سطور الفاتورة | ≈6px | `sm` 8 |

**الأنصاف:** يُضاف إلى `PicPosRadii` ما ينقص من سلّم `DESIGN.md` (`rounded:`)، دون تغيير الموجود:

```dart
static const tile = 12.0;   // DESIGN.md rounded.tile  — بطاقة الصنف، سطر الفاتورة، المبدّل
static const block = 17.0;  // rounded.block
static const dialog = 18.0; // rounded.dialog
static const pill = 999.0;  // rounded.pill — الشارات
```

| العنصر | المعاينة | النصف |
|---|---|---|
| بطاقة الصنف وسطر الفاتورة ولوحة الإجماليات | `.8–.9em` ≈ 11–13 | `tile` 12 |
| زر الدفع والأزرار السريعة | 14 | `card` 14 |
| حقل البحث | `.8em` ≈ 11 | `formButton` 11 |
| زر الكاميرا وأزرار الكمية والتبويب الداخلي | `.6em` ≈ 8 | `chip` 9 |
| الشارات | `1em` | `pill` |

**أهداف اللمس (إلزامية):**

| الفئة | الحد الأدنى | أمثلة |
|---|---|---|
| أي عنصر قابل للمس | **48×48dp** | أيقونات الرأس، حذف السطر، `−`/`+`، الكاميرا، تبويبات المبدّل، وجهات الشريط السفلي |
| إجراء متكرر | **52dp ارتفاعاً** | الأزرار السريعة |
| الإجراء الرئيسي للشاشة | **56dp ارتفاعاً** وعرض ≥150 | دفع، حفظ الفاتورة، تأكيد الاستلام. وهذا يوحّد `kBigTarget = 56` في المستودع مع الكاشير |

- يُرفع `kBigTarget` من [wh_widgets.dart:17](<../../mobile_warehouse/lib/widgets/wh_widgets.dart#L17>) إلى رمز مشترك `PicPosTargets.primary = 56`، ويُضاف `PicPosTargets.min = 48` و`PicPosTargets.quick = 52`.
- `TextButton` في `buildPicPosTheme` بلا حد أدنى اليوم، فيُضاف `minimumSize: Size(48, 48)` (DS-4).
- `PicPosDataList` (وضع الجدول، صف ≈40px) حين يكون الصف قابلاً للمس: `minHeight: 48` (DS-4).
- العناصر الزخرفية (`StatusPill` ≈24، شارة الرأس 40) ليست أهدافاً ولا تُكبَّر، **بشرط ألا تُعطى `onTap`**.

### 2.5 الأزرار

| النوع | الشكل | الاستعمال | التنفيذ |
|---|---|---|---|
| **رئيسي (Primary action)** | تعبئة `successStrong`، نص أبيض `primaryAction`، نصف 14، ارتفاع ≥56 | واحد فقط في الشاشة: دفع، حفظ، تأكيد | `PicPosPrimaryButton` (جديد) فوق `FilledButton.styleFrom` |
| **ممتلئ (Filled)** | `cs.primary`، 48، نصف 10 | إجراءات تأكيد عادية | الثيم الحالي |
| **إجراء سريع** | خلفية `canvas`، حد 1.5 `outlineVariant`، نصف 14، ارتفاع 52، أيقونة 20 + تسمية `actionLabel`. نغمة `danger` بلون `cs.error` | صف الإجراءات القابل للتمرير | `PicPosQuickAction` (جديد) |
| **أيقونة الرأس** | خلفية أبيض بشفافية 0.16، 48×48، نصف 9، شارة عدد اختيارية | مزامنة، معلّقة، طباعة | `PicPosHeaderAction` (جديد) |
| **خطِر (حذف سطر)** | `errorSurface` + أيقونة `cs.error`، 48×48 | حذف سطر | `IconButton.filledTonal` بلون مخصّص من الامتداد |
| **محيطي (Outlined)** | الثيم الحالي | ثانوي | — |
| **معطَّل** | سلوك M3 الافتراضي | — | لا لون صلب |

### 2.6 البطاقات والأسطح

| المكوّن | الوصف | المصدر في المعاينة |
|---|---|---|
| `PicPosItemTile` | بطاقة صنف: اسم `tileTitle` بسطرين مع `ellipsis`، وسعر `tilePrice` بمحاذاة النهاية، وشارة كمية في زاوية البداية (`PositionedDirectional`)، وحد `primary` بعرض 2 حين يكون في السلة، وحالة «غير متوفر» بشفافية 0.42 وشارة. الارتفاع **محسوب** لا ثابت | `.card` |
| `picposTileExtent(context)` | دالة: `ارتفاع سطرين × textScaler + سطر السعر + الحشوة`. تُمرَّر إلى `SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 168, mainAxisExtent: …)`. النتيجة 3 أعمدة على 411 بخط 1.0 وعمودان بخط 1.3 | `.grid` و`.screen.big .grid` |
| `PicPosLineCard` | سطر فاتورة/مستند: صف علوي (اسم بسطر واحد + زر حذف 48)، وصف سفلي (`lineMeta` + `PicPosQtyStepper` + مجموع السطر). **يقبل `Widget? trailing` بدل الحذف** ليصلح لسطور الاستلام والجرد | `.line` |
| `PicPosQtyStepper` | `[−] ك [+]` بأزرار 48×48، والكمية قابلة للمس تفتح محرّر التطبيق (حوار الكاشير أو `QtyKeypad` المستودع). **لا يحسب، يستدعي فقط** | `.qty` |
| `PicPosTotalsPanel` | قائمة صفوف (تسمية، مبلغ منسَّق، `tone` اختياري) + صف إجمالي `amountTotal` + شارة اختيارية («تقديري») بلون `warningSurface` | `.totals` و`.est` |
| `PicPosBlock` / `KpiCard` / `EmptyState` | تبقى، بإصلاحات الحد الأدنى للخط في DS-4 | — |

**البطاقات** تبقى بلا ظل وبحد شعري (الثيم الحالي). الظل الوحيد المسموح هو **ظل شريط الدفع اللاصق إلى الأعلى** (`0 -4 14 / 6%`)، لأنه يفصل المحتوى المتمرّر عن الإجراء الثابت.

### 2.7 الرأس والشريط السفلي والأشرطة اللاصقة

**`PicPosHeroBar`** (جديد): الرأس المضغوط بالتدرّج.
- ارتفاع المحتوى 56 (هدف 48 + حشوة)، ويتمدّد مع الخط.
- العنوان `headlineSmall` بلون أبيض، و`ConnectionChip` أو نقطة حالة، ثم `PicPosHeaderAction`s.
- يُستعمل **بدلاً من `PicPosPageHeader` على الهاتف فقط** (أقل من 600dp) في الشاشات الرئيسية للتبويبات. ويبقى `PicPosPageHeader` على الجهاز اللوحي وفي الشاشات الفرعية.
- **لا يحل محل `AppBar` في الشاشات المدفوعة (`push`)**، بل يمكن أن يغلّفها لاحقاً. الهدف تقليل المخاطرة.

**`PicPosSegmentedTabs`** (جديد): مبدّل بخلفية `hairline` ونصف `tile`، والتبويب المختار أبيض بنص `primary` وظل خفيف، وارتفاع ≥48، وعدّاد اختياري «الفاتورة (3)». لا يعيد إنشاء أبنائه (`IndexedStack` عند المستهلك).

**`PicPosQuickActions`** (جديد): `SingleChildScrollView` أفقي من `PicPosQuickAction`، بحد علوي شعري. **يُطوى حين تكون لوحة المفاتيح مفتوحة** بـ`Visibility(maintainState: true, maintainSize: false)`. يبقى في الشجرة ولا يُزال.

**`PicPosStickyActionBar`** (جديد، المكوّن الأهم للتعميم):

```
┌─────────────────────────────────────────┐
│ ٣ أصناف · ٦ وحدات            ┌──────────┐│
│ 12.450 د.أ                    │  دفع  ◀  ││
└─────────────────────────────────────────┘
```

- الفتحة الأولى `summary`: `Widget` (عدّاد + مبلغ)، و`onSummaryTap` اختياري (يبدّل العرض في الكاشير)، و`summaryKey` يمرّره المستهلك (`cart.summary` في الكاشير).
- الفتحة الثانية: `PicPosPrimaryButton`.
- **مع لوحة المفاتيح** (`MediaQuery.viewInsetsOf(context).bottom > 0`): يختفي سطر العدّاد ويصبح المبلغ `amountHeroCompact`، **ويبقى الزر قابلاً للضغط.**
- يُعاد استعماله في:
  - **الكاشير:** دفع.
  - **المندوب:** حفظ فاتورة المبيعات والتحصيل والمرتجع.
  - **المستودع:** تأكيد الاستلام والجرد والتحويل وفاتورة الشراء، وهو اليوم `FilledButton` بـ`Size.fromHeight(kBigTarget)` في `Padding` أسفل `Column`.

**الشريط السفلي (`NavigationBar`):** يبقى من `PicPosAdaptiveScaffold` دون تغيير هيكلي. يُضبط في DS-4 فقط:
- `height` ≥ 64، وتسميات `caption` (12/700)، ومؤشّر `primary` بشفافية 0.14 (قائم).
- **يُخفى حين تكون لوحة المفاتيح مفتوحة** (كما في المعاينة `.screen.kb .nav`). يُنفَّذ داخل `PicPosAdaptiveScaffold` بـ`Visibility(maintainState: true)` على الشريط وحده، فلا يتأثر جسم الشاشة. **يحتاج تحققاً من أن `Scaffold.resizeToAvoidBottomInset` لا يتعارض.**
- تطبيق المندوب ينتقل إلى `PicPosAdaptiveScaffold` (مع خيار §2.9-ب)، أو يضبط `NavigationBarThemeData` المحلي بالقيم نفسها (خيار §2.9-أ).

### 2.8 الأيقونات

**المجموعة:** Material Icons المضمّنة في Flutter فقط. أيقونات Phosphor المستعملة على سطح المكتب (`phosphor_flutter` في `pubspec.yaml` الجذري) **لا تُضاف** إلى تطبيقات الهاتف، لأنها تتطلب اعتماداً جديداً في كل `pubspec.yaml`. إن أراد المالك Phosphor فهو تغيير pubspec صريح في الحزمة (`packages/picpos_ui/pubspec.yaml`: سطر `phosphor_flutter: ^2.1.0`) وليس مقترحاً هنا.

**النمط:** `_outlined` لكل الأيقونات في الحالة العادية، ونسختها المملوءة **فقط** للوجهة المختارة في الشريط السفلي. يُنهى خلط `receipt_long`/`receipt_long_outlined` في المندوب، و`refresh`/`sync`/`logout` المملوءة في المدير.

**سجل دلالي واحد** `PicPosIcons` في ملف جديد `src/icons.dart`، حتى يأخذ المفهوم الواحد الأيقونة نفسها في كل التطبيقات:

| المفهوم | الأيقونة | بديل المعاينة |
|---|---|---|
| بيع / سلة | `shopping_cart_outlined` / `shopping_cart` | — |
| مسح بالكاميرا | `qr_code_scanner` (لا نسخة outlined لها) | 📷 |
| بحث | `search` | 🔍 |
| مزامنة | `sync` | ⟳ |
| تعليق / معلّقة | `pause_circle_outline` | ⏸ |
| قائمة الفواتير | `receipt_long_outlined` | 📋 |
| مرتجع | `assignment_return_outlined` | ↩ |
| إيصال | `receipt_outlined` | 🧾 |
| حذف / تفريغ | `delete_outline` | 🗑، ✕ |
| دفع | `payments_outlined` | ◀ (لا سهم اتجاهي) |
| طباعة | `print_outlined` | — |
| تحصيل | `account_balance_wallet_outlined` | — |
| مسار / عملاء | `route_outlined` / `storefront_outlined` | — |
| مخزون / صنف | `inventory_2_outlined` | — |
| جرد | `fact_check_outlined` | — |
| استلام | `move_to_inbox_outlined` | — |
| تحويل | `swap_horiz` | — |
| موافقات | `approval_outlined` | — |
| إعدادات | `settings_outlined` / `settings` | — |
| غير متصل | `cloud_off_outlined` | — |

- الأحجام: 24 افتراضياً، و20 داخل الأزرار السريعة، و18 داخل الشارات. **لا أيقونة تتخذ حجم 48 كهدف**، بل الزر هو الهدف.
- الاتجاه: لا أيقونة سهم في أي إجراء غير اتجاهي. والأسهم الاتجاهية (رجوع) تُترك لـMaterial الذي يعكسها تلقائياً.
- **ممنوع:** أي أيقونة درج نقدية في الكاشير (قاعدة وثيقة إعادة التصميم). لا يُضاف مفهوم «درج» إلى `PicPosIcons` أصلاً.

### 2.9 المشاركة: كيف تصل إلى كل تطبيق

**التطبيقات الثلاثة (`mobile_pos`، `mobile_warehouse`، `mobile_admin`):** تعتمد على `picpos_ui` بمسار محلي. أي ملف جديد يُضاف تحت `packages/picpos_ui/lib/src/` ويُصدَّر من [picpos_ui.dart](<../../packages/picpos_ui/lib/picpos_ui.dart>) يصل إليها **دون أي تغيير في أي `pubspec.yaml`**. والخطوط موجودة في الحزمة أصلاً.

**الملفات الجديدة في الحزمة** (كلٌّ ≤ 8 KB هدفاً):

| الملف | المحتوى |
|---|---|
| `src/tokens.dart` (تعديل إضافي) | الألوان الجديدة، `PicPosRadii.tile/block/dialog/pill`، `PicPosTargets`، `PicPosGradients` |
| `src/text_styles.dart` | `PicPosTextRoles` |
| `src/icons.dart` | `PicPosIcons` |
| `src/widgets/hero_bar.dart` | `PicPosHeroBar`، `PicPosHeaderAction` |
| `src/widgets/segmented_tabs.dart` | `PicPosSegmentedTabs` |
| `src/widgets/action_bars.dart` | `PicPosPrimaryButton`، `PicPosStickyActionBar`، `PicPosQuickAction(s)` |
| `src/widgets/item_tile.dart` | `PicPosItemTile`، `picposTileExtent` |
| `src/widgets/line_card.dart` | `PicPosLineCard`، `PicPosQtyStepper`، `PicPosTotalsPanel` |
| `src/keyboard.dart` | `context.picposKeyboardOpen` (اسم واحد بدل تكرار `viewInsets.bottom > 0`) |

**تطبيق المندوب `mobile/` (لا يعتمد على الحزمة):** خياران.

**(أ) دون تغيير pubspec: نسخة مرآة مع اختبار تطابق.**
1. تحديث [brand_theme.dart](<../../mobile/lib/theme/brand_theme.dart>) ليطابق `theme.dart` و`tokens.dart` في الحزمة: الأدوار الناقصة، والحقول، والأزرار، و`NavigationBar`.
2. نسخ المكوّنات التي يحتاجها (شريط لاصق، سطر، كمية، إجماليات، رأس، أيقونات) إلى `mobile/lib/ui/`.
3. اختبار جديد `mobile/test/theme_parity_test.dart` يقرأ **نصياً** `../packages/picpos_ui/lib/src/tokens.dart` (مسار نسبي، دون استيراد)، ويستخرج كل `Color(0x…)` باسمه، ويقارنها بقيم `Brand`.

- **العيب:** تكرار ≈25–30 KB من كود المكوّنات، وانحراف مؤكد مع الزمن، واختبار التطابق يغطي الألوان لا السلوك.

**(ب) مع تغيير pubspec واحد لا مفر منه: اعتماد الحزمة.**

التغيير **الوحيد** المطلوب في `mobile/pubspec.yaml`، تحت `dependencies:`:

```yaml
  picpos_ui:
    path: ../packages/picpos_ui
```

- **التوافق:** `sdk: ^3.8.0` مطابق. والحزمة تعتمد على `flutter_localizations` الموجود أصلاً في المندوب. ولا تتعارض مع أي اعتماد آخر فيه.
- **سيتغير `mobile/pubspec.lock`** بعد `flutter pub get`، وهذا جزء من الجلسة نفسها.
- **الخطوط:** تبقى كتلة `fonts:` الحالية في `mobile/pubspec.yaml` دون تغيير في الجلسة الأولى. ستحمل حزمة APK خط Cairo مرتين (≈0.9 MB). حذف الكتلة المحلية **تغيير pubspec ثانٍ اختياري** يُقرَّر لاحقاً، ويتطلب أن يبقى `NotoNaskhArabic` متاحاً لـ`receipt_renderer.dart` باسم `PicPosFonts.print`.
- **لا يتطلب ترحيل النصوص:** يبقى جدول `_t` المحلي، فالمكوّنات لا تحمل نصوصاً.
- **يتطابق مع ADR-M1** في [ARCHITECTURE-M.md](<../../docs/mobile/ARCHITECTURE-M.md>): «picpos_van may migrate later, optional».

**التوصية: (ب)**. هدف المالك هو «نفس النمط» في كل التطبيقات، والنسخة المرآة هي بالضبط ما أنتج انحراف §1.3. **لكنه قرار المالك**، لأن قراراً سابقاً قال «تطبيق المندوب يبقى كما هو». إن رُفض (ب) تُتبع (أ) دون تغيير في خطة الشاشات، والفرق فقط في مصدر الاستيراد.

---

## 3. الشاشات الرئيسية في كل تطبيق وكيف تتأثر

**مفتاح التأثير:** 🟢 ثيم فقط (يأتي تلقائياً من DS-4)، 🟡 تركيب مكوّنات مشتركة حول الشجرة نفسها، 🔴 إعادة تخطيط.

### 3.1 الكاشير `mobile_pos`

يتبع [cashier_quick_sale_redesign.md](<cashier_quick_sale_redesign.md>) كما هو، مع تعديل واحد: **ودجات `screens/quick_sale/` العامة تستهلك مكوّنات الحزمة** بدل بنائها محلياً.

| الشاشة | الحجم | التأثير | التفصيل |
|---|---|---|---|
| البيع `sale_page.dart` + `sale_phone_layout.dart` + `sale_cart_line.dart` | 73,262 + 2,001 + 3,113 | 🔴 | حسب الوثيقة. يستعمل: `PicPosHeroBar`، `PicPosSegmentedTabs`، `PicPosItemTile` + `picposTileExtent`، `PicPosLineCard`، `PicPosTotalsPanel`، `PicPosQuickActions` (بلا درج)، `PicPosStickyActionBar` بمفتاح `cart.summary` |
| حوار الدفع [pos_payment_dialog.dart](<../../mobile_pos/lib/screens/pos_payment_dialog.dart>) | 7,554 | 🟡 | زر التأكيد → `PicPosPrimaryButton`، ونصف `dialog` 18. لا تغيير في الحقول أو `PosPayment` |
| الإيصال [sale_receipt_page.dart](<../../mobile_pos/lib/screens/sale_receipt_page.dart>) | 9,456 | 🟡 | `PicPosTotalsPanel` للعرض، و«بيع جديد» → `PicPosStickyActionBar` |
| المعلّقة [holds_page.dart](<../../mobile_pos/lib/screens/holds_page.dart>) | 6,278 | 🟡 | سطور → `PicPosLineCard` بلا مُعدِّل كمية، ومبلغ بـ`AmountText` |
| الوردية [shift_page.dart](<../../mobile_pos/lib/screens/shift_page.dart>) | 21,754 | 🟡 | `PicPosHeroBar`، وزر الفتح/الإغلاق → `PicPosStickyActionBar`. **الملف كبير، فأي إضافة تُستخرج إلى ملف جديد** |
| المرتجعات [returns_page.dart](<../../mobile_pos/lib/screens/returns_page.dart>) | 6,829 | 🟡 | `PicPosLineCard` + `PicPosQtyStepper`، وتأكيد → شريط لاصق |
| الإعدادات، الدخول، الاقتران | 2,615 / 4,130 / 9,065 | 🟢 | ثيم فقط |

### 3.2 المندوب `mobile/` (`picpos_van`)

| الشاشة | الحجم | التأثير | التفصيل |
|---|---|---|---|
| الغلاف `HomeShell` في [app.dart](<../../mobile/lib/app.dart>) | 5,449 | 🟡 | `AppBar` بأربعة إجراءات (لغة، مصروف، طباعة بشارة، مزامنة) → `PicPosHeroBar` + `PicPosHeaderAction` (الطباعة بشارة الطابور). `NavigationBar` بثلاث وجهات → ثيم DS-4 (أو `PicPosAdaptiveScaffold` في الخيار ب). زر اللغة ينتقل إلى الإعدادات **فقط إن وافق المالك**، وإلا يبقى أيقونة 48 |
| المسار [route_screen.dart](<../../mobile/lib/screens/route_screen.dart>) | 2,589 | 🟡 | `Card`/`ListTile` بـ`minTileHeight: 64` (جيد) → بطاقة عميل: الاسم `titleMedium`، والرصيد `AmountText`، و`VisitChip` → `StatusPill` |
| العميل [customer_screen.dart](<../../mobile/lib/screens/customer_screen.dart>) | 4,249 | 🟡 | أزرار البيع/التحصيل/المرتجع → شبكة 3 أزرار كبيرة (56) بأيقونات `PicPosIcons`، وبيانات العميل في `PicPosBlock` |
| **فاتورة المبيعات** [sale_screen.dart](<../../mobile/lib/screens/sale_screen.dart>) + [phone_sale_workspace.dart](<../../mobile/lib/screens/phone_sale_workspace.dart>) | 18,277 + 899 | 🔴 | **أقرب شاشة إلى معاينة الكاشير:** حقل باركود + لوحة اقتراحات (`maxHeight: 420`) + سلة `ListTile` فيها `IconButton`ان متجاوران في `trailing` (يضيق عند 1.3) + تذييل إجماليات. المقترح: `PicPosLineCard` + `PicPosQtyStepper` + `PicPosTotalsPanel` + `PicPosStickyActionBar` (حفظ). **لا شبكة أصناف ولا مبدّل في المرحلة الأولى**: المندوب يبيع لعميل بعينه من مخزون الفان، وتدفّقه الحالي بالبحث/الباركود. الشبكة قرار للمالك بعد تجربة الكاشير. **يجب أن تبقى `PhoneSaleWorkspace` (minHeight 520) وسلوك التمرير**، لأنهما حلّ اختبار لوحة المفاتيح القائم |
| التحصيل [collection_screen.dart](<../../mobile/lib/screens/collection_screen.dart>) | 4,042 | 🟡 | نموذج في `ListView` → حقول بالثيم + `PicPosStickyActionBar` (المبلغ + حفظ) |
| المرتجع [return_screen.dart](<../../mobile/lib/screens/return_screen.dart>) | 8,325 | 🟡 | `ReturnLinesScreen`: `IconButton`ان في `trailing` → `PicPosLineCard` + `PicPosQtyStepper`، وتأكيد → شريط لاصق |
| مخزون الفان + المزامنة [sync_screen.dart](<../../mobile/lib/screens/sync_screen.dart>) | 6,750 | 🟡 | بطاقة حالة المزامنة → `PicPosBlock` + `StatusPill`، وقائمة الصادر → `PicPosLineCard` للعرض |
| المصروف [expense_screen.dart](<../../mobile/lib/screens/expense_screen.dart>) | 10,017 | 🟡 | **إصلاح `Colors.green`** → `cs.successDeep`/الامتداد، وحفظ → شريط لاصق |
| الطباعة [print_screen.dart](<../../mobile/lib/screens/print_screen.dart>) | 9,909 | 🟢 | توحيد الأيقونات (10 استعمالات مختلطة) |
| الاقتران والدخول [pairing_screen.dart](<../../mobile/lib/screens/pairing_screen.dart>) | 6,900 | 🟢 | `fontSize: 11` → `labelSmall` |
| الماسح [barcode_scanner.dart](<../../mobile/lib/screens/barcode_scanner.dart>) | 3,641 | 🟢 | منظار ثابت 280×160: يبقى، ويُتأكد أنه داخل `LayoutBuilder` على 360 |

**مكوّنات محلية تُستبدل:** `money()` (منزلتان ثابتتان) → التنسيق يبقى منطق التطبيق، **لكن العرض** عبر `AmountText`. لا يُغيَّر عدد المنازل العشرية في هذا العمل، فهو قرار مالي/عرضي منفصل (الدينار الأردني بثلاث منازل في المعاينة مقابل منزلتين في المندوب). `InfoRow` → صفوف `PicPosTotalsPanel`. `VisitChip` → `StatusPill`.

### 3.3 المستودع `mobile_warehouse`

| الشاشة | الحجم | التأثير | التفصيل |
|---|---|---|---|
| الغلاف [warehouse_shell.dart](<../../mobile_warehouse/lib/shell/warehouse_shell.dart>) | 3,104 | 🟡 | `OfflineBanner` فوق `Expanded` يبقى، ويُضاف `PicPosHeroBar` للصفحات الجذرية على الهاتف |
| الرئيسية [home_page.dart](<../../mobile_warehouse/lib/screens/home_page.dart>) | 4,558 | 🟡 | الأدوار → `StatusPill`، وكتل الصلاحيات → `PicPosBlock` |
| المستندات [documents_page.dart](<../../mobile_warehouse/lib/screens/documents_page.dart>) | 3,035 | 🔴 خفيف | محور أزرار (استلام، شراء، جرد، تحويل، سند، موافقات، ملصقات) → **شبكة بلاطات** كبيرة (أيقونة 24 من `PicPosIcons` + تسمية `actionLabel`، ارتفاع ≥88، عمودان على الهاتف) بنصف `tile`. تبقى صلاحيات الظهور كما هي |
| البحث عن صنف [lookup_page.dart](<../../mobile_warehouse/lib/screens/lookup_page.dart>) + [item_suggest.dart](<../../mobile_warehouse/lib/widgets/item_suggest.dart>) | 7,182 + 7,977 | 🟡 | النتيجة → `PicPosBlock` مع `AmountText` للكميات. `ScanField` يبقى (زر الكاميرا 56 جيد)، وتُوحَّد أيقونته مع `PicPosIcons.scan` |
| الجرد [count_pages.dart](<../../mobile_warehouse/lib/screens/count_pages.dart>) | 8,169 | 🟡 | `Column(ScanField, …, Expanded(ListView), FilledButton)` → السطور `PicPosLineCard`، والزر السفلي → `PicPosStickyActionBar` (عدد السطور + تأكيد). `QtyKeypad` يبقى المحرّر، ويفتحه نقر الكمية في `PicPosQtyStepper` |
| الاستلام [receive_pages.dart](<../../mobile_warehouse/lib/screens/receive_pages.dart>) | 13,899 | 🟡 | النمط نفسه. والأيقونة الثابتة `size: 48` في الحالة الفارغة → `EmptyState` |
| **فاتورة الشراء** [purchase_invoice_page.dart](<../../mobile_warehouse/lib/screens/purchase_invoice_page.dart>) | 21,955 | 🟡 | `PicPosLineCard` + `PicPosTotalsPanel` (عرض قيم الصفحة فقط، **لا حساب**) + شريط لاصق. شاشة النجاح بأيقونة 72 → `EmptyState` بنغمة success. **الملف 21.9 KB من 30: أي إضافة تُستخرج إلى ملف جديد** |
| التحويل والسند [transfer_pages.dart](<../../mobile_warehouse/lib/screens/transfer_pages.dart>) | 14,712 | 🟡 | `Size(0, 48)` → `PicPosTargets`، والتأكيد → شريط لاصق |
| الملصقات [labels_page.dart](<../../mobile_warehouse/lib/screens/labels_page.dart>) | 5,158 | 🟡 | عدّاد النسخ `+/-` → `PicPosQtyStepper` |
| الصادر والموافقات | 6,096 / 7,359 | 🟡 | `Center(Text)` لحالات الخطأ → `EmptyState` بنغمة خطأ وزر إعادة |
| القفل [app_lock.dart](<../../mobile_warehouse/lib/session/app_lock.dart>) | 8,317 | 🟢 | `24`/`12` → `PicPosSpacing` |
| الإعدادات، الطابعة، الدخول، الاقتران | — | 🟢 | `Size.fromHeight(56/48)` → `PicPosTargets` |

**لوحة الأرقام `QtyKeypad`:** مفاتيحها `SizedBox(height: kBigTarget)` بأرقام `headlineSmall`. عند 1.3 قد تضيق. تُغيَّر إلى `ConstrainedBox(minHeight: 56)` لا ارتفاع ثابت، مع اختبار عند 1.3.

### 3.4 الإدارة `mobile_admin`

| الشاشة | الحجم | التأثير | التفصيل |
|---|---|---|---|
| الغلاف [admin_shell.dart](<../../mobile_admin/lib/shell/admin_shell.dart>) | 3,571 | 🟢 | توحيد الأيقونات (15 استعمالاً) |
| **اللوحة** [dashboard_page.dart](<../../mobile_admin/lib/screens/dashboard_page.dart>) | 8,493 | 🟡 | `PicPosHeroBar` بـ`AsOfBadge`. `EmptyState` داخل `SizedBox(height: 160)` (أقرب مصدر فيض عند 1.3) و`220` → إزالة الارتفاع الثابت. المبالغ `toString()` الخام → `AmountText`. تكرار `LayoutBuilder` + `Wrap` مرتين → دالة محلية واحدة |
| **الموافقات** [approvals_page.dart](<../../mobile_admin/lib/screens/approvals_page.dart>) | 11,913 | 🔴 خفيف | `ListTile.trailing` يحمل `Wrap` من مبلغ + زرّي أيقونة + `TextButton` + مؤشّر 18×18، فيضغط العنوان على الهاتف عند 1.3 → `PicPosLineCard`: العنوان والمبلغ في الصف الأعلى، وصف أزرار «رفض» (Outlined 48) و«موافقة» (`PicPosPrimaryButton` مصغّر 48) في الأسفل. **لا تغيير في استدعاءات الموافقة/الرفض** |
| الاقتران [onboarding_screen.dart](<../../mobile_admin/lib/screens/onboarding_screen.dart>) | 16,415 | 🟢 | `fontSize: 11` وسلسلة `'LAB TLS PIN ACTIVE'` → `labelSmall` + مفتاح جدول. `fontSize: 18` للبصمة → `titleMedium` بخط أحادي إن لزم |
| القفل [app_lock.dart](<../../mobile_admin/lib/app_lock.dart>) | 8,344 | 🟢 | `PicPosSpacing` + `PicPosPageHeader` |
| التقارير، العمليات، الإشعارات | 894 | — | ما زالت `PlaceholderPage`، فلا عمل تصميم الآن. وحين تُبنى تتبع هذا النظام |

---

### 3.5 الاختبارات

**في الحزمة** (`packages/picpos_ui/test/`، ملفات جديدة بجانب [picpos_ui_test.dart](<../../packages/picpos_ui/test/picpos_ui_test.dart>)):

| الملف | ما يؤكده |
|---|---|
| `tokens_contrast_test.dart` | أبيض على `successStrong` ≥4.5. `onWarningSurface` على `warningSurface` ≥4.5 (فاتح وداكن). `cs.error` على `errorSurface` ≥4.5. أبيض على طرفي `PicPosGradients.header*` ≥4.5. **ونفي:** أبيض على `successDeep` < 4.5 (يوثّق سبب عدم استعماله للتعبئة) |
| `text_roles_test.dart` | كل دور ≥12. `amountHero`/`tilePrice` تحمل `tabularFigures`. العائلة `PicPosFonts.ui` |
| `targets_test.dart` | لكل مكوّن تفاعلي جديد: `tester.getSize(find.byType(X)).height >= 48` (و≥52 للسريع، و≥56 للرئيسي) عند 0.85 و1.0 و1.3 |
| `action_bars_layout_test.dart` | 360×640 و411×891 × (ar, en) × (0.85, 1.0, 1.3) × لوحة (0, 260, 330): `takeException()` فارغ. الزر الرئيسي `hitTestable`. مع لوحة المفاتيح يختفي العدّاد ويبقى الزر. `PicPosQuickActions` يبقى في الشجرة (`find.byType(..., skipOffstage: false)`) |
| `item_tile_test.dart` | 3 أعمدة على 411 بخط 1.0، وعمودان بخط 1.3 (عبر `getTopLeft`). اسم عربي طويل بلا فيض. الشارة في زاوية البداية في ar والعكس في en |
| `line_card_test.dart` | أزرار `−`/`+`/الحذف ≥48. الاستدعاءات تُنادى. **لا يعرض المكوّن إلا ما مُرِّر** (نص المجموع يساوي المُدخل حرفياً) |
| `hero_bar_test.dart` | ترتيب العنوان والإجراءات معكوس بين ar وen. التدرّج يبدأ بالكحلي في جهة البداية |
| `icons_test.dart` | لا أيقونة في `PicPosIcons` اسمها يحوي `drawer`/`درج`، وكل القيم من `Icons` |
| `picpos_ui_test.dart` (موجود) | يبقى أخضر دون تعديل توقعاته (الإضافات لا تغيّر الأدوار القائمة) |

**في كل تطبيق، مع كل جلسة شاشات:**
- مصفوفة خط × لوحة مفاتيح للشاشات المعدّلة. تُوسَّع الملفات القائمة: `phone_keyboard_forms_test` في المستودع، و`phone_keyboard_layout_test` في المندوب، و`font_scale_layout_test` في المدير (**ويُضاف إليه بُعد لوحة المفاتيح** للاقتران والقفل وحوار سبب الرفض).
- اختبار RTL: ترتيب `dx` للزر الرئيسي والمبلغ، وأرقام LTR.
- goldens: تُعاد توليدها **بعد موافقة المالك البصرية** فقط، وفي الجلسة التي غيّرت الشاشة.
- **المندوب:** يُضاف `mobile/test/structural_test.dart` بالقواعد نفسها الموجودة في التطبيقات الأخرى: منع الألوان الصلبة باستثناء `// dark-ok:` للإيصال، ومفاتيح النصوص، و**سقف 30 KB** (مع استثناء صريح مؤقت لـ`state/app_controller.dart` بحجم 35,880 بقائمة أساس **لا تُرفع**، لأنه منطق لا يمسّه هذا العمل).
- **تكافؤ عرضي** (للشاشات المالية: بيع الكاشير، بيع المندوب، فاتورة الشراء): ما يعرضه `PicPosTotalsPanel` يساوي حرفياً ما كانت الشاشة تعرضه من مصدرها الحالي قبل التغيير.

**الأوامر (لم تُشغَّل):**

```
cd packages/picpos_ui && flutter analyze && flutter test
cd mobile_pos        && flutter analyze && flutter test
cd mobile_warehouse  && flutter analyze && flutter test
cd mobile_admin      && flutter analyze && flutter test
cd mobile            && flutter analyze && flutter test
# بعد موافقة المالك البصرية فقط، في التطبيق المعني:
flutter test --update-goldens test/golden_test.dart
# حارس الجذر (يجب أن يبقى أخضر؛ لا يغطي mobile_* ولا packages/ لكنه يُشغَّل للتأكد):
flutter test test/structural/file_size_ratchet_test.dart
```

### 3.6 ترتيب التنفيذ: جلسات صغيرة مستقلة

كل جلسة: نطاق ملفات محدد، واختبارات خضراء قبل الإنهاء، وقابلة للمراجعة وحدها، ولا تترك تطبيقاً في حالة مكسورة. **DS-1 إلى DS-3 إضافية بحتة: لا تتغير أي شاشة ولا أي golden.**

| # | الجلسة | الملفات | الاختبارات | يعتمد على |
|---|---|---|---|---|
| **DS-1** | الرموز: ألوان جديدة، `PicPosRadii` الناقصة، `PicPosTargets`، `PicPosGradients`، `PicPosTextRoles`، `PicPosIcons`، امتداد السياق، `picposKeyboardOpen` | `tokens.dart` (إضافة)، `theme.dart` (امتداد فقط)، ملفات جديدة `text_styles.dart`/`icons.dart`/`keyboard.dart`، `picpos_ui.dart` (تصدير) | `tokens_contrast_test`، `text_roles_test`، `icons_test` | — |
| **DS-2** | الأشرطة: `PicPosHeroBar`، `PicPosHeaderAction`، `PicPosSegmentedTabs`، `PicPosPrimaryButton`، `PicPosQuickAction(s)`، `PicPosStickyActionBar` | `hero_bar.dart`، `segmented_tabs.dart`، `action_bars.dart` | `action_bars_layout_test`، `hero_bar_test`، `targets_test` | DS-1 |
| **DS-3** | المحتوى: `PicPosItemTile`، `picposTileExtent`، `PicPosLineCard`، `PicPosQtyStepper`، `PicPosTotalsPanel` | `item_tile.dart`، `line_card.dart` | `item_tile_test`، `line_card_test`، توسيع `targets_test` | DS-1 |
| **DS-4** | ضبط الثيم المشترك (يمسّ 3 تطبيقات): `TextButton` بحد 48، `NavigationBar` بارتفاع 64 وإخفاء مع لوحة المفاتيح، `PicPosBlock` 14/12، `PicPosDataList` صف ≥48 حين يكون قابلاً للمس، قيم الداكن | `theme.dart`، `cards.dart`، `adaptive_scaffold.dart` | `picpos_ui_test` + **كل** اختبارات `mobile_pos`/`mobile_warehouse`/`mobile_admin` + إعادة توليد goldens الثلاثة **بعد موافقة بصرية** | DS-1. **يُنسَّق مع جلسة الكاشير الجارية** (goldens `sale_*`) |
| POS-* | جلسات الكاشير حسب [cashier_quick_sale_redesign.md §7](<cashier_quick_sale_redesign.md>) مع استهلاك مكوّنات DS-2/DS-3 | `mobile_pos/lib/screens/quick_sale/` إلخ | حسب الوثيقة | DS-2، DS-3 |
| **VAN-0** | قرار §2.9. في (ب): سطر الاعتماد + `pub get` + تحويل `app.dart` إلى `buildPicPosTheme` مع **إبقاء** `brand_theme.dart` حتى نهاية VAN-1. وفي (أ): تحديث `brand_theme.dart` + `theme_parity_test` | `mobile/pubspec.yaml` (ب فقط)، `app.dart`، `theme/brand_theme.dart` | `widget_test` (RTL) + كل اختبارات `mobile/` | قرار المالك |
| **VAN-1** | `structural_test` للمندوب + إصلاح `Colors.green` و`fontSize: 11` + توحيد الأيقونات | `test/structural_test.dart` (جديد)، `expense_screen.dart`، `pairing_screen.dart`، `print_screen.dart` | الاختبار الجديد + الكل | VAN-0 |
| **VAN-2** | الغلاف + المسار + العميل | `app.dart`، `route_screen.dart`، `customer_screen.dart`، `visit_actions.dart` | مصفوفة 1.3/RTL جديدة للشاشات الثلاث | VAN-1، DS-2 |
| **VAN-3** | فاتورة المبيعات | `sale_screen.dart` (يجب أن **يصغر**)، ملفات جديدة في `mobile/lib/screens/sale/` | `phone_keyboard_layout_test`، `phone_search_focus_survival_test`، `sale_predictive_search_test` **دون تغيير توقعاتها** + تكافؤ عرضي | VAN-2، DS-3 |
| **VAN-4** | التحصيل + المرتجع + المصروف | `collection_screen.dart`، `return_screen.dart`، `expense_screen.dart` | مصفوفة لوحة مفاتيح للنماذج الثلاثة | VAN-3 |
| **VAN-5** | المزامنة + مخزون الفان + الطباعة | `sync_screen.dart`، `print_screen.dart` | مصفوفة 1.3 | VAN-2 |
| **WH-0** | **تفريغ هامش النصوص:** نقل كتلة مفاتيح قائمة من `strings.dart` إلى ملف جزئي جديد (مثلاً `strings_wh_docs.dart`) دون تغيير أي قيمة | `l10n/strings.dart`، ملف جزئي جديد | `structural_test` (السقف + المفاتيح) + الكل | — |
| **WH-1** | الغلاف + الرئيسية + محور المستندات (بلاطات) + `kBigTarget` → `PicPosTargets` | `warehouse_shell.dart`، `home_page.dart`، `documents_page.dart`، `wh_widgets.dart` | `shell_test`، `golden_test`، `docs_golden_test` (توليد بعد موافقة) | WH-0، DS-2، DS-4 |
| **WH-2** | البحث + الجرد + الاستلام + `QtyKeypad` بحد أدنى لا ثابت | `lookup_page.dart`، `count_pages.dart`، `receive_pages.dart`، `wh_widgets.dart` | `phone_keyboard_forms_test` (يُوسَّع)، اختبار 1.3 للوحة الأرقام | WH-1، DS-3 |
| **WH-3** | فاتورة الشراء | `purchase_invoice_page.dart` (يجب أن **يصغر**)، ملفات جديدة | تكافؤ عرضي + لوحة مفاتيح | WH-2 |
| **WH-4** | التحويل + الملصقات + الصادر + الموافقات + القفل | `transfer_pages.dart`، `labels_page.dart`، `outbox_page.dart`، `approvals_page.dart`، `app_lock.dart` | `outbox_page_test` + مصفوفة | WH-2 |
| **AD-1** | اللوحة: رأس، إزالة الارتفاعات الثابتة، `AmountText` | `dashboard_page.dart` | `golden_test` (توليد بعد موافقة)، `font_scale_layout_test` بسيناريو لوحة ببيانات | DS-2، DS-4 |
| **AD-2** | الموافقات + الاقتران + القفل | `approvals_page.dart`، `onboarding_screen.dart`، `app_lock.dart`، `strings.dart` | `approvals_page_test`، `user_facing_strings_test`، `font_scale_layout_test` + بُعد لوحة المفاتيح | AD-1 |

**المجموع التقديري:** DS 4 + VAN 6 + WH 5 + AD 2 = **17 جلسة**، و≈19 مع هامش المراجعة البصرية. يُضاف إليها جلسات الكاشير (5–6) من وثيقتها.

**التوازي الآمن:** بعد DS-4 تصبح مسارات VAN وWH وAD مستقلة (مجلدات مختلفة). أما DS-4 فيجب ألا يتوازى مع أي جلسة تعيد توليد goldens في التطبيقات الثلاثة.

---

## 4. المخاطر والضوابط

| الخطر | التفصيل | الضابط |
|---|---|---|
| **مصيدة حجم الجذر** [file_size_ratchet_test.dart](<../../test/structural/file_size_ratchet_test.dart>) | يفحص `lib/` في الجذر فقط (30 KB بالبايت بعد حذف CR، وأساس `test/structural/file_size_baseline.txt`). **لا يغطي `mobile*` ولا `packages/`**، وهذا العمل لا يمسّ `lib/` الجذري | **لا يُرفع أي سطر في `file_size_baseline.txt` ولا يُشغَّل `tool/update_file_size_baseline.dart`.** ويُشغَّل الاختبار في نهاية كل جلسة للتأكد |
| **سقف المستودع: `strings.dart` بهامش 46 بايت** | `structural_test` في `mobile_warehouse` يقيس `lengthSync()` (بما فيها CR) مقابل 30,720. أي مفتاح جديد يكسره | جلسة **WH-0** تنقل كتلة قائمة إلى ملف جزئي أولاً. لا يُرفع السقف. كل نص جديد يذهب إلى ملف جزئي |
| **ملفات كبيرة قريبة من السقف** | `purchase_invoice_page.dart` 21,955 و`shift_page.dart` 21,754 و`onboarding_screen.dart` (المدير) 16,415. وفي المندوب `app_controller.dart` 35,880 و`sale_screen.dart` 18,277، والكاشير `sale_page.dart` 73,262 و`strings.dart` 35,374 (بلا حارس) | قاعدة: الكود الجديد في ملفات جديدة صغيرة، والملف المعدَّل يجب أن **يصغر أو يبقى**. واختبار `structural_test` الجديد للمندوب يثبّت `app_controller.dart` بأساس لا يُرفع |
| **تغيير المنطق المالي** | الإجماليات والضريبة والخصم والدفع والطابور في `PosInvoiceCalculator` و`PosPayment` (الكاشير)، و`sale_math.dart`/`app_controller.dart` (المندوب)، وحسابات فاتورة الشراء (المستودع) | المكوّنات تعرض قيماً منسَّقة ممرَّرة فقط، ولا تستورد عميل API أو مخزناً. واختبارات تكافؤ عرضي للشاشات المالية. **لا تغيير في عدد المنازل العشرية** (منزلتان في المندوب مقابل ثلاث في المعاينة) ضمن هذا العمل، فهو قرار منفصل. ولا «مستلَم/باقٍ» إلا بقرار المالك وكحاسبة عرض |
| **Drift و`build_runner`** | تطبيقات الهاتف لا تستعمل Drift (المندوب `sqflite`، والبقية عملاء شبكة) | لا تعديل على أي جدول أو مخطط، ولا تشغيل `build_runner`، ولا ملفات `*.g.dart`. العمل كله في طبقة العرض |
| **تغيير pubspec** | تطبيقات `pos`/`warehouse`/`admin` لا تحتاجه. والمندوب يحتاجه في الخيار (ب) فقط | تغيير واحد مسمّى (§2.9-ب) بقرار المالك. لا اعتماد جديد آخر (لا Phosphor، ولا `google_fonts`) |
| **goldens الثلاثة تتغير معاً في DS-4** | `picpos_ui` مشترك، فأي تعديل في `buildPicPosTheme` يغيّر `sale_*` و`home_*` و`dashboard_*` | DS-1 إلى DS-3 إضافية، وDS-4 جلسة واحدة معزولة بعد موافقة بصرية. **التنسيق مع جلسة الكاشير الجارية** على `sale_page.dart` قبل إعادة توليد `sale_*` |
| **جلسة متزامنة على `sale_page.dart`** | الملف معدَّل الآن في جلسة أخرى | هذه الخطة لا تعدّله. جلسات POS تتبع وثيقتها، مع قراءة الملف قبل كل تعديل والإبلاغ عند أي تداخل |
| **إعادة إنشاء الحقول مع لوحة المفاتيح** (DEFECT-078) | الأشرطة الجديدة تُطوى مع لوحة المفاتيح | `Visibility(maintainState: true)` لا شرط `if`. واختبار هوية `Element` لأول `TextField` في المصفوفات. `PhoneSaleWorkspace` في المندوب يبقى |
| **إخفاء `NavigationBar` مع لوحة المفاتيح** | قد يغيّر ارتفاع الجسم فيعيد تخطيط شاشات لم تُصمَّم لذلك | داخل `PicPosAdaptiveScaffold` فقط، ومع اختبار كل `phone_*_test` القائمة في DS-4. إن أظهر أي اختبار فشلاً يُؤجَّل هذا البند وحده |
| **الألوان الصلبة** | الحارس قائم في 3 تطبيقات، وغائب في المندوب | كل لون من الحزمة/الثيم. ويُضاف الحارس للمندوب في VAN-1 |
| **تباين زر الدفع** | الأخضر `#16A34A` في المعاينة يعطي ≈3.3 مع الأبيض | تعبئة `successStrong #15803D` (≈5.0)، مع اختبار. **فرق بصري طفيف عن المعاينة المعتمدة يُذكر للمالك** |
| **النصوص** | الهاتف يستعمل `L10nTable`/`S` لا `tr()` | تسميات المكوّنات تُمرَّر من `build`. لا `static final` بنص محلول. ولكل مفتاح جديد زوج (ar, en)، ويتحقق منه `structural_test` |
| **الدرج في الكاشير** | قد يُنسخ سهواً من المكتب | لا مفهوم «درج» في `PicPosIcons` أو `PicPosQuickActions`، و`icons_test` يثبّته، إضافة إلى `quick_sale_no_drawer_test` في وثيقة الكاشير |
| **العلامة المزدوجة** | قاعدة «لا أثر لـUralCash في PicPos» | تطبيقات الهاتف PicPos فقط، و`picpos_ui` لا يستورد `lib/` الجذري. لا مساس بـ`packages/shared_widgets` (UralCash) |

---

## 5. قرارات مطلوبة من المالك

1. **تطبيق المندوب:** (ب) اعتماد `picpos_ui` بسطرين في `mobile/pubspec.yaml` (موصى به)، أم (أ) نسخة مرآة دون تغيير pubspec؟
2. **لون زر الدفع/الحفظ:** `#15803D` (تباين 5.0، وهو لون المكتب) بدل `#16A34A` في المعاينة (3.3)؟
3. **ألوان الوضع الداكن** للرأس والشارات (§2.2)، تُعرض في DS-4.
4. **سقف حجم الخط:** لا سقف (موصى به)، أم سقف وقائي عند 1.5/2.0؟
5. **شبكة الأصناف في فاتورة المندوب:** تؤجَّل حتى تجربة الكاشير (موصى به)، أم تُبنى في VAN-3؟
6. **زر اللغة في رأس المندوب:** يبقى أيقونة، أم ينتقل إلى الإعدادات كبقية التطبيقات؟
7. **حذف خطوط المندوب المحلية** بعد (ب): تغيير pubspec ثانٍ اختياري يوفّر ≈0.9 MB.
