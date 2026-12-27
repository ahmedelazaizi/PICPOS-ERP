# QSEED — بذرة وصل البيع السريع

الشجرة `D:\PICPOS-lanes\qseed`، فرع `lane/qseed`، الأساس `4c207f81e`. بلا commit.

## ما تغيّر
إعادة ترتيب فقط: العمود والكتالوج صارا ثلاثة ودجتات تعيد عناصر اليوم نفسها. لا يُقصد أي تغيير سلوك.
`showQsNewCustomer` و`restoreLine` و`QsTokens` جديدة **ولا ينادي أيّاً منها أحد بعد**.

الاختصارات: `PP/` = `lib/presentation/pos_picpos/`.

## الواجهات

### `PP/widgets/qs/qs_tokens.dart`
`QsTokens.of(context)` (أو `QsTokens.light` / `QsTokens.dark`) بحقول `Color`:
`navy, total, blue, card, canvas, green, red, amber, hairline, ink`.
- قيم الفاتح من القسم 15 حرفياً.
- **قيم الغامق اشتقاق مني**؛ الوثيقة لا تعطيها: الأسطح والنص من ثيم PicPos الداكن، وألوان التعبئة كما هي.
- `navy/blue/green/red/amber` تعبئات. إن كُتبت نصاً على بطاقة فمرّرها عبر `readableOn` (`lib/core/theme/readable_colors.dart`).
- `total` حبر الإجمالي.

### `PP/widgets/qs/qs_center_panel.dart` — د2
`QsCenterPanel` (`ConsumerWidget`)، كل المعاملات `required`:
- `String? returnInvoiceNumber, exchangeInvoiceNumber`
- `Widget? returnTable`: غير `null` يحلّ محلّ جدول السلة
- `int? selectedIndex`، `ValueChanged<int> onSelect, onRemove`
- `VoidCallback onRefocusScanner, onPickCustomer, onShowLastInvoice, onCancelInvoice`
- `double sizeRatio`، `ValueChanged<double> onSizeRatio`
- `Widget oversellBadge, returnEntryToggle, clearCartButton`: تعرّفها مكتبة الشاشة فتُمرَّر جاهزة

فيه `Expanded` فيلزمه ارتفاع محدود. يراقب بنفسه وضعي المرتجع والاستبدال وإجمالي السلة.

### `PP/widgets/qs/qs_catalog_panel.dart` — د2
`QsCatalogPanel({barcodeController, barcodeFocus, Function(String) onSearchBarcode, Function(ProductEntity) onProductTap, VoidCallback onOffersClosed})`.

### `PP/widgets/qs/qs_side_panel.dart` — د1
`QsSidePanel` بـ12 `VoidCallback`:
`onCheckout, onSave, onLastInvoice, onEditDiscount, onPickCustomer, onPreviousInvoices, onOpenDrawer, onExpense, onHold, onHeldOrders, onQuickReturn, onExchange`.
اليوم يعيد `PicPosPaymentPanel` كما هي. ارتفاعها طبيعي وتوضع تحت الوسط بفاصل 6.

### `PP/widgets/customer/qs_new_customer.dart` — د3 يبدّل الداخل، د1 ينادي
`Future<void> showQsNewCustomer(BuildContext context, WidgetRef ref)`
تمرّ بـ`ensureSelectCustomerPermission` ثم تفتح `PosCustomerSelectionDialog`. على المنادي إعادة التركيز للماسح بعد `await`.

### `lib/presentation/pos/providers/cart_undo.dart` — د2
`bool ref.read(cartControllerProvider.notifier).restoreLine(int index, CartItemEntity item)`
- `item` هو المرجع **نفسه** من `state.deletedItems`، مثل `deletedItems.last` بعد الحذف. موضعه الأصلي يحفظه المنادي.
- يعيده في `index` (مقصوصاً إلى حدود السلة)، ويخرجه من `deletedItems`، ثم يعيد تقييم العروض.
- يرجع `false` دون تغيير إن لم يكن هناك: ضغطة ثانية، أو بعد مسح السلة.
- **لا يكتب سجل عمليات**، مع أن الحذف يُسجَّل `cart_remove`. على د2 إضافة سجل الاستعادة ومفتاح `en.json`.
- لا اختبار له بعد.

## تنبيهات للدمج
- `picpos_pos_screen.dart` ملف د1، وهو الذي يبني `QsCenterPanel`. أي معامل جديد يحتاجه د2 يمسّه. ما يصل إليه د2 عبر `ref` لا يحتاج ذلك.
- اختبارات مصدرية تشترط بقاء `returnMode != null` و`_buildQuickReturnTable(returnMode)` و`picposShortcutAllowed(` وسطري `ref.watch` للسياسة والتكديس في ملف الشاشة.
- `_filterProducts` **لم تُنقل** (فرع `tblui`)، فملف `pos_product_visibility.dart` المذكور في الخطة غير موجود في هذه البذرة.
- `_MiniToggle` و`_buildSizeControls` انتقلا إلى `qs_center_panel.dart`.
- `cart_controller.dart` صغر: أضيف `part` و`with _CartUndo` و`@override`، وحُذف سطر تعليق ميت.
- اختباران وُسّعا ليتبعا الكود المنقول: `offers3_quick_sale_button_test.dart` (فيضان `qs_center_panel.dart`) و`screens_theme_contrast_round6a_test.dart` (الملف في القائمة).

## التحقق
- `dart analyze lib test`: صفر أخطاء، و459 ملاحظة info/warning. لا warning في `lib`.
- `verify_delivery.ps1` (الأساس `4c207f81e` وقائمة المجمّد): `FAIL=0 WARN=1`. التحذير: عمليتا dart قائمتان على الجهاز لم أوقفهما. أول تشغيل أظهر 4 ملفات انقلبت CRLF فأُصلحت بـ`-Fix`.
- **لم يُشغَّل `flutter test` ولا `build\verify.ps1`**. تطابق اللقطات وغياب الفيضان غير مُثبتين.
- أمر القائد: `powershell -NoProfile -File D:\PICPOS-lanes\qseed\build\verify.ps1`، والسجل `build\qseed_tests.log`. المجلد `build/` خارج git.
