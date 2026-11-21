// قرارُ المالك: الفاتورةُ تُعرَض داخل **منطقة المحتوى** بجوار القائمة الجانبية
// الظاهرة (لا فوق النافذة كلّها)، وتمتدّ فوراً لعرض الحاوية عند طيّ القائمة (٥٦)
// أو إخفائها (٠) أو إظهارها (٢٠٠).
//
// المقيس على نافذة ١٣٦٦ بإطار `AppShell` الحقيقيّ: عرضُ النموذج ١١٦٦ ← ١٣١٠
// ← ١٣٦٦ (مفتوحة ← مطويّة ← مخفيّة) والترويسةُ تتبدّل بحسب عرض الحاوية.
//
// المضيفُ هنا يفتح النموذجَ بنفس نداء الإنتاج: `showGeneralDialog` بـ
// `useRootNavigator: false` فيدفعه على ملّاح المحتوى المتداخل (يحرس ذلك أيضاً
// اختبارٌ بنيويٌّ على نصّ المنادِيَين الفعليَّين).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/enums/app_screen.dart';
import 'package:picpos_erp/core/i18n/locale_provider.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/navigation/dirty_screens_registry.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';
import 'package:picpos_erp/presentation/pos/providers/cfd_controller.dart';
import 'package:picpos_erp/presentation/shell/app_shell.dart';
import 'package:picpos_erp/presentation/shell/screen_tabs_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/real_cairo_font.dart';

const _sidebarKey = ValueKey('appShellSidebar');
const _collapseKey = ValueKey('sidebarCollapseButton');
const _hideKey = ValueKey('sidebarHideButton');
const _showKey = ValueKey('sidebarShowMenuButton');
const _shotKey = ValueKey('invoiceLayoutShot');

/// لقطاتُ المراجعة البصريّة تُنتَج فقط حين يُضبَط `INVOICE_LAYOUT_SNAPSHOTS=1`.
final bool _kSnapshots = Platform.environment['INVOICE_LAYOUT_SNAPSHOTS'] == '1';
const _kShotDir = r'D:\qa\invoice_layout_impl\v2';

class _TestCfdController extends CfdController {
  @override
  void build() {}
}

class _TestThemeModeNotifier extends ThemeModeNotifier {
  @override
  ThemeMode build() => ThemeMode.light;
}

class _TestLocaleNotifier extends UserLocaleNotifier {
  @override
  Locale build() {
    I18nCatalog.setLocale(defaultUserLocale);
    return defaultUserLocale;
  }
}

class _FixedAuthNotifier extends AuthNotifier {
  @override
  AuthState build() {
    final now = DateTime.now();
    final role = Role(
        id: 1,
        name: 'محاسب',
        isSystemRole: false,
        createdAt: now,
        rowVersion: 1);
    final user = User(
      id: 7,
      username: 'u7',
      passwordHash: '',
      passwordSalt: '',
      displayName: 'u7',
      roleId: 1,
      defaultScreen: '0',
      isLocked: false,
      isActive: true,
      discountLimitIsPercent: true,
      forcePasswordChange: false,
      createdAt: now,
      rowVersion: 1,
    );
    return AuthState(
      userWithRole: UserWithRole(user: user, role: role),
      isAuthenticated: true,
      loginTime: now,
      lastActivity: now,
    );
  }
}

/// يفتح الفاتورةَ بعد أوّل إطار — كما تفعل `SalesInvoiceCreatePage`.
class _Host extends StatefulWidget {
  const _Host({required this.registry, this.party});
  final DirtyScreensRegistry registry;

  /// طرفُ الاختبار — الافتراضيّ بلا حدّ ائتماني.
  final PicPosPartyOption? party;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      showGeneralDialog<void>(
        context: context,
        useRootNavigator: false,
        barrierDismissible: false,
        barrierLabel: 'Sales Invoice',
        pageBuilder: (ctx, _, _) => Scaffold(
          body: PicPosInvoiceForm(
            kind: PicPosInvoiceKind.sales,
            dirtyRegistry: widget.registry,
            canOverrideCreditLimit: true,
            parties: [widget.party ?? const PicPosPartyOption(id: 7, name: 'شركة النور')],
            products: const [
              PicPosProductOption(
                id: 1,
                name: 'ورق طباعة A4',
                salePrice: 60,
                costPrice: 40,
                taxRate: 14,
                barcode: '6221',
              ),
              PicPosProductOption(
                id: 2,
                name: 'قلم حبر جاف أزرق',
                salePrice: 2,
                costPrice: 1,
                taxRate: 14,
                barcode: '6222',
              ),
              PicPosProductOption(
                id: 3,
                name: 'دفتر ملاحظات سلك',
                salePrice: 5,
                costPrice: 3,
                taxRate: 14,
                barcode: '6223',
              ),
            ],
            warehouses: const [
              PicPosWarehouseOption(
                  id: 2, name: 'الرئيسي', branchName: 'الفرع الرئيسي'),
            ],
            costCenters: const [],
            systemTaxRate: 14,
            invoiceNumberPreview: 'يُولَّد تلقائياً',
            userName: 'محمود',
            initialWarehouseId: 2,
            onCancel: () => Navigator.pop(ctx),
            onSave: ({
              required partyId,
              required supplierInvoiceNumber,
              required date,
              required subtotal,
              required discount,
              required tax,
              required net,
              required paid,
              required notes,
              required items,
              required warehouseId,
              required costCenterId,
              required paymentMethod,
              required printAfterSave,
              required sourceOrderId,
            }) async {},
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

Widget _app(DirtyScreensRegistry registry,
        {double textScale = 1.0, PicPosPartyOption? party}) =>
    RepaintBoundary(
      key: _shotKey,
      child: ProviderScope(
      overrides: [
        userLocaleProvider.overrideWith(_TestLocaleNotifier.new),
        cfdControllerProvider.overrideWith(_TestCfdController.new),
        authProvider.overrideWith(_FixedAuthNotifier.new),
        userNavItemsProvider.overrideWith((ref) async => const [
              NavItemDef(
                icon: PhosphorIconsBold.shoppingCart,
                label: 'المبيعات',
                index: 0,
                group: 'sales',
              ),
            ]),
        currentUserPermissionsProvider.overrideWith((ref) async => const [
              PermissionCodes.systemSidebarCollapse,
              PermissionCodes.systemSidebarHide,
              PermissionCodes.systemSidebarShow,
            ]),
        userRoleProvider.overrideWith((ref) async => null),
        showTopBarProvider.overrideWith((ref) async => true),
        themeModeProvider.overrideWith(_TestThemeModeNotifier.new),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        locale: defaultUserLocale,
        supportedLocales: const [defaultUserLocale, englishUserLocale],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: AppShell(
          currentIndex: AppScreen.settings.value,
          onNavigate: (_) {},
          tabs: const [
            ScreenTabView(
              index: 12,
              label: 'الإعدادات',
              icon: PhosphorIconsBold.gear,
            ),
          ],
          onSelectTab: (_) {},
          onCloseTab: (_) {},
          child: _Host(registry: registry, party: party),
        ),
      ),
    ));

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<DirtyScreensRegistry> _open(WidgetTester tester,
    {double width = 1366,
    double textScale = 1.0,
    PicPosPartyOption? party}) async {
  tester.view.physicalSize = Size(width, 768);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final registry = DirtyScreensRegistry();
  await tester.pumpWidget(_app(registry, textScale: textScale, party: party));
  await _settle(tester);
  await _settle(tester);
  await _settle(tester);
  return registry;
}

double _formWidth(WidgetTester tester) =>
    tester.getSize(find.byType(PicPosInvoiceForm)).width;

Rect _sidebar(WidgetTester tester) => tester.getRect(find.byKey(_sidebarKey));

Future<void> _snap(WidgetTester tester, String name) async {
  if (!_kSnapshots) return;
  final boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(_shotKey));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_kShotDir\\$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _addItems(WidgetTester tester) async {
  for (final code in ['6221', '6222', '6223']) {
    await tester.enterText(find.byKey(quickAddSearchKey), code);
    await tester.tap(find.text('إضافة'));
    await tester.pumpAndSettle();
  }
}

Future<void> _pickParty(WidgetTester tester) async {
  await tester.tap(find.text('اختر العميل'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('شركة النور').last);
  await tester.pumpAndSettle();
}

/// الإجماليّات والدفع والأزرار **داخل الشريط السفليّ وضمن النافذة بلا تمرير**،
/// ومنطقةُ الجدول لا يقتطعها الشريط. (المرحلة ٢)
void _expectBarVisibleWithoutScroll(WidgetTester tester, {double height = 768}) {
  final bar = tester.getRect(find.byKey(const Key('picpos_invoice_bottom_bar')));
  final form = tester.getRect(find.byType(PicPosInvoiceForm));
  expect(bar.bottom, lessThanOrEqualTo(height + .5), reason: 'الشريط تحت حافّة النافذة');
  expect(bar.left, greaterThanOrEqualTo(form.left - .5));
  expect(bar.right, lessThanOrEqualTo(form.right + .5));
  for (final k in const [
    'picpos_invoice_grand_total',
    'picpos_invoice_discount_field',
    'picpos_paid_field',
    'picpos_remaining',
    'picpos_invoice_approve',
    'picpos_invoice_save_print',
    'picpos_invoice_notes_button',
    'picpos_invoice_back',
  ]) {
    final r = tester.getRect(find.byKey(Key(k)));
    expect(bar.contains(r.center), isTrue, reason: '$k خارج الشريط');
  }
  final scroll = tester.getRect(find.byKey(const Key('picpos_invoice_scroll')));
  expect(scroll.bottom, lessThanOrEqualTo(bar.top + .5), reason: 'الشريط يغطّي الجدول');
  expect(scroll.height, greaterThan(200), reason: 'الشريط ابتلع منطقة الجدول');
}

Future<void> _tearDown(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  setUpAll(loadRealCairoFont);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    I18nCatalog.setCatalog({
      'المبيعات': 'Sales',
      'الإعدادات': 'Settings',
      'طي': 'Collapse',
      'إخفاء': 'Hide',
      'إغلاق': 'Close',
      'فتح القائمة': 'Open menu',
    });
  });

  tearDown(() {
    I18nCatalog.setCatalog(const {});
    I18nCatalog.setLocale(defaultUserLocale);
  });

  testWidgets('الفاتورةُ داخل منطقة المحتوى والقائمةُ الجانبيةُ ظاهرةٌ',
      (tester) async {
    await _open(tester);
    expect(find.byType(PicPosInvoiceForm), findsOneWidget);
    final side = _sidebar(tester);
    expect(side.width, 200, reason: 'القائمةُ مفتوحةٌ ٢٠٠');
    expect(_formWidth(tester), 1166, reason: 'حاويةٌ ١٣٦٦ − ٢٠٠');
    // لا تداخلَ بين القائمة والنموذج: هو بجوارها لا فوقها.
    final form = tester.getRect(find.byType(PicPosInvoiceForm));
    expect(form.overlaps(side), isFalse,
        reason: 'النموذجُ غطّى القائمةَ الجانبيّة');
    // والقائمةُ ما زالت تستقبل النقرَ (لا حاجزَ نافذةٍ فوقها).
    expect(find.byKey(_collapseKey).hitTestable(), findsOneWidget);
    await _tearDown(tester);
  });

  testWidgets('الطيّ ثمّ الإخفاء: ١١٦٦ ← ١٣١٠ ← ١٣٦٦ والترويسةُ صفّان',
      (tester) async {
    await _open(tester);
    expect(_formWidth(tester), 1166);

    await tester.tap(find.byKey(_collapseKey));
    await _settle(tester);
    expect(_sidebar(tester).width, 56);
    expect(_formWidth(tester), 1310, reason: 'يمتدّ فور الطيّ');
    expect(find.byKey(const Key('picpos_invoice_header_two_rows')),
        findsOneWidget);

    // من المطويّة: ☰ يفتحها ٢٠٠ فيعود ١١٦٦.
    await tester.tap(find.byKey(_showKey));
    await _settle(tester);
    expect(_formWidth(tester), 1166);

    await tester.tap(find.byKey(_hideKey));
    await _settle(tester);
    expect(_sidebar(tester).width, 0);
    expect(_formWidth(tester), 1366, reason: 'يمتدّ فور الإخفاء');

    await tester.tap(find.byKey(_showKey));
    await _settle(tester);
    expect(_formWidth(tester), 1166, reason: 'يتقلّص فور الإظهار');
    await _tearDown(tester);
  });

  testWidgets('نافذة ١٠٢٤ والقائمةُ مفتوحة: حاوية ٨٢٤ ← ثلاثةُ أعمدة',
      (tester) async {
    await _open(tester, width: 1024);
    expect(_formWidth(tester), 824);
    expect(find.byKey(const Key('picpos_invoice_header_three_columns')),
        findsOneWidget);
    // طيُّ القائمة يُبقيها ثلاثةً (٩٦٨ < ١٠٤٠).
    await tester.tap(find.byKey(_collapseKey));
    await _settle(tester);
    expect(_formWidth(tester), 968);
    expect(find.byKey(const Key('picpos_invoice_header_three_columns')),
        findsOneWidget);
    // وإخفاؤها (١٠٢٤) يبقى ثلاثةً أيضاً.
    await tester.tap(find.byKey(_showKey));
    await _settle(tester);
    await tester.tap(find.byKey(_hideKey));
    await _settle(tester);
    expect(_formWidth(tester), 1024);
    expect(find.byKey(const Key('picpos_invoice_header_three_columns')),
        findsOneWidget);
    await _tearDown(tester);
  });

  testWidgets('فاتورةٌ فيها بنودٌ تُسجَّل «متّسخة» في سجلّ الشاشات',
      (tester) async {
    final registry = await _open(tester);
    expect(registry.hasDirty(screenIndex: kInvoiceFormDirtyScreenIndex),
        isFalse, reason: 'فاتورةٌ فارغةٌ لا تُسأل');
    await tester.enterText(find.byKey(quickAddSearchKey), '6221');
    await tester.tap(find.text('إضافة'));
    await tester.pumpAndSettle();
    expect(registry.hasDirty(screenIndex: kInvoiceFormDirtyScreenIndex),
        isTrue, reason: 'بنودٌ غيرُ محفوظة ← يسأل التنقّل قبل ضياعها');
    // «رجوع» يسأل، والتأكيدُ يغلق المسار.
    await tester.tap(find.byKey(const Key('picpos_invoice_back')));
    await tester.pumpAndSettle();
    expect(find.text('تجاهل الفاتورة؟'), findsOneWidget);
    await tester.tap(find.byKey(const Key('picpos_invoice_discard_confirm')));
    await tester.pumpAndSettle();
    expect(find.byType(PicPosInvoiceForm), findsNothing);
    expect(find.byKey(_sidebarKey), findsOneWidget);
    await _tearDown(tester);
  });

  for (final w in [1366.0, 1024.0]) {
    testWidgets('داخل الإطار بخطّ ١٫٣ على نافذة ${w.toInt()}: بلا فيض (حتى مع بنود)',
        (tester) async {
      // أيُّ فيضٍ يُبلَّغ كخطأٍ فيُسقط الاختبار.
      await _open(tester, width: w, textScale: 1.3);
      await _addItems(tester);
      expect(find.byType(PicPosInvoiceForm), findsOneWidget);
      await _tearDown(tester);
    });
  }

  // ═══ المرحلة ٢: الإجماليّات والدفع ظاهرةٌ بلا تمرير داخل الإطار الحقيقيّ ═══
  testWidgets('١٣٦٦×٧٦٨ والقائمةُ مفتوحة: الإجماليّات والدفع بلا تمرير',
      (tester) async {
    await _open(tester);
    await _pickParty(tester);
    await _addItems(tester);
    expect(_formWidth(tester), 1166);
    _expectBarVisibleWithoutScroll(tester);
    await _tearDown(tester);
  });

  testWidgets('١٣٦٦ مطويّةً ثمّ مخفيّة: الشريطُ يمتدّ مع الحاوية وتبقى العناصرُ ظاهرة',
      (tester) async {
    await _open(tester);
    await _pickParty(tester);
    await _addItems(tester);
    final openBar =
        tester.getRect(find.byKey(const Key('picpos_invoice_bottom_bar')));
    await tester.tap(find.byKey(_collapseKey));
    await _settle(tester);
    _expectBarVisibleWithoutScroll(tester);
    expect(tester.getRect(find.byKey(const Key('picpos_invoice_bottom_bar'))).width,
        1310);
    await tester.tap(find.byKey(_showKey));
    await _settle(tester);
    await tester.tap(find.byKey(_hideKey));
    await _settle(tester);
    _expectBarVisibleWithoutScroll(tester);
    expect(tester.getRect(find.byKey(const Key('picpos_invoice_bottom_bar'))).width,
        1366);
    expect(openBar.width, 1166);
    await _tearDown(tester);
  });

  testWidgets('نافذة ١٠٢٤ والقائمةُ مفتوحة (حاوية ٨٢٤): ظاهرةٌ بلا تمرير والشريطُ يلتفّ',
      (tester) async {
    await _open(tester, width: 1024);
    await _pickParty(tester);
    await _addItems(tester);
    expect(_formWidth(tester), 824);
    _expectBarVisibleWithoutScroll(tester);
    final approveTop =
        tester.getTopLeft(find.byKey(const Key('picpos_invoice_approve'))).dy;
    final backTop =
        tester.getTopLeft(find.byKey(const Key('picpos_invoice_back'))).dy;
    expect(backTop, greaterThan(approveTop + 20), reason: 'لم يلتفّ على ٨٢٤');
    await _tearDown(tester);
  });

  for (final w in [1366.0, 1024.0]) {
    testWidgets('مقياس ١٫٣ على ${w.toInt()}: بلا فيضٍ والإجماليّات ظاهرةٌ (مع صندوق الائتمان)',
        (tester) async {
      await _open(tester,
          width: w,
          textScale: 1.3,
          party: const PicPosPartyOption(
              id: 7, name: 'شركة النور', creditLimit: 100, balance: 80));
      await _pickParty(tester);
      await _addItems(tester);
      await tester.ensureVisible(find.byKey(const ValueKey('picpos_method_credit')));
      await tester.tap(find.byKey(const ValueKey('picpos_method_credit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('picpos_credit_block_box')), findsOneWidget);
      final bar =
          tester.getRect(find.byKey(const Key('picpos_invoice_bottom_bar')));
      expect(bar.bottom, lessThanOrEqualTo(768.5));
      expect(bar.height, lessThanOrEqualTo(384.5), reason: 'الشريط > نصف الارتفاع');
      await _tearDown(tester);
    });
  }

  // لقطاتُ المراجعة البصريّة — لا تفعل شيئاً إلّا مع INVOICE_LAYOUT_SNAPSHOTS=1.
  testWidgets('لقطات v2: ١٣٦٦ مفتوحة/مطويّة/مخفيّة و١٠٢٤ و١٫٣ وحالة منع الائتمان',
      (tester) async {
    if (!_kSnapshots) return;
    await _open(tester);
    await _pickParty(tester);
    await _addItems(tester);
    await _snap(tester, '1_1366_open');
    await tester.tap(find.byKey(_collapseKey));
    await _settle(tester);
    await _snap(tester, '2_1366_collapsed');
    await tester.tap(find.byKey(_showKey));
    await _settle(tester);
    await tester.tap(find.byKey(_hideKey));
    await _settle(tester);
    await _snap(tester, '3_1366_hidden');
    await _tearDown(tester);

    await _open(tester, width: 1024);
    await _pickParty(tester);
    await _addItems(tester);
    await _snap(tester, '4_1024_open');
    await _tearDown(tester);

    await _open(tester, textScale: 1.3);
    await _pickParty(tester);
    await _addItems(tester);
    await _snap(tester, '5_1366_open_scale_1_3');
    await _tearDown(tester);

    const limited = PicPosPartyOption(
        id: 7, name: 'شركة النور', creditLimit: 100, balance: 80);
    await _open(tester, party: limited);
    await _pickParty(tester);
    await _addItems(tester);
    await tester.tap(find.byKey(const ValueKey('picpos_method_credit')));
    await tester.pumpAndSettle();
    await _snap(tester, '6_1366_credit_block');
    await _tearDown(tester);

    await _open(tester, width: 1024, textScale: 1.3, party: limited);
    await _pickParty(tester);
    await _addItems(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('picpos_method_credit')));
    await tester.tap(find.byKey(const ValueKey('picpos_method_credit')));
    await tester.pumpAndSettle();
    await _snap(tester, '7_1024_scale_1_3_credit_block');
    await _tearDown(tester);
  });
  test('المنادِيان الفعليّان يدفعان النموذجَ على ملّاح المحتوى لا الجذر', () {
    for (final path in [
      'lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart',
      'lib/presentation/purchases_picpos/screens/purchases_picpos_crud.dart',
    ]) {
      final src = File(path).readAsStringSync();
      final at = RegExp(r'showGeneralDialog(<void>)?\(').firstMatch(src)?.start ?? -1;
      expect(at, greaterThan(-1), reason: path);
      final window = src.substring(at, at + 300);
      expect(window.contains('useRootNavigator: false'), isTrue,
          reason: '$path: الفاتورةُ يجب أن تُعرَض بجوار القائمة لا فوق النافذة');
    }
  });
}
