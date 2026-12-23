// TABS-2 — الخروج من نموذج فاتورةٍ فُتح في الشاشة الفرعيّة (96/97) يعيد تبويبَ
// القائمة نفسَه (17/9)، لا يترك قائمةَ الفواتير مرسومةً داخل «فاتورة مبيعات».
//
// المقيسُ على `MainScreen` الحقيقيّة: تبويباتُ `AppShell` ونشطُها.
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/app_main_screen.dart';
import 'package:picpos_erp/core/config/app_config.dart';
import 'package:picpos_erp/core/config/business_profile_provider.dart';
import 'package:picpos_erp/core/enums/app_screen.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/guest_order_requests_provider.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/screen_navigation_provider.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';
import 'package:picpos_erp/presentation/pos/providers/cfd_controller.dart';
import 'package:picpos_erp/presentation/shell/app_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CfdController extends CfdController {
  @override
  void build() {}
}

class _BusinessProfileNotifier extends BusinessProfileNotifier {
  @override
  BusinessProfile build() => BusinessProfile.unified;
}

class _AuthNotifier extends AuthNotifier {
  @override
  AuthState build() {
    final now = DateTime.now();
    final role = Role(
      id: 1,
      name: 'مدير النظام',
      isSystemRole: true,
      createdAt: now,
      rowVersion: 1,
    );
    final user = User(
      id: 1,
      username: 'admin',
      passwordHash: '',
      passwordSalt: '',
      displayName: 'مدير النظام',
      roleId: role.id,
      // قيمةٌ مخزَّنةٌ لا تغيّر شاشةَ البدء (HOME-1): من له الرئيسيةُ يقلع عليها.
      defaultScreen: '${AppScreen.salesInvoiceCreate.value}',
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

final _sales = AppScreen.salesInvoices.value;
final _salesCreate = AppScreen.salesInvoiceCreate.value;
final _purchases = AppScreen.purchases.value;
final _purchaseCreate = AppScreen.purchaseInvoiceCreate.value;

void _drainLayoutErrors(WidgetTester tester) {
  Object? error;
  while ((error = tester.takeException()) != null) {
    final text = '$error';
    if (!text.contains('overflow') &&
        !text.contains('RenderFlex') &&
        !text.contains('was not laid out') &&
        !text.contains('Multiple exceptions')) {
      throw TestFailure('Unexpected widget exception: $text');
    }
  }
}

/// تحميلُ النموذج يمرّ ببثوثٍ من القاعدة، فيُضخّ حتى تهدأ.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  _drainLayoutErrors(tester);
}

Future<ProviderContainer> _pumpShell(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  AppConfig.updateProfile(BusinessProfile.unified);
  AppConfig.updateFeatures(FeaturePolicy.fromProfile(BusinessProfile.unified));

  final db = AppDatabase.forTesting();
  await tester.runAsync(() async {
    await db.getBranches();
    await db.into(db.products).insert(
          ProductsCompanion.insert(
            code: 'TABS2-1',
            name: 'ورق طباعة',
            barcode: const Value('6221'),
          ),
        );
  });

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        authProvider.overrideWith(_AuthNotifier.new),
        cfdControllerProvider.overrideWith(_CfdController.new),
        businessProfileProvider.overrideWith(_BusinessProfileNotifier.new),
        userAllowedScreensProvider.overrideWith(
          (ref) async => [for (final s in AppScreen.values) s.value],
        ),
        userNavItemsProvider.overrideWith((ref) async => kAllNavItemDefs),
        currentUserPermissionsProvider.overrideWith(
          (ref) async => <String>['system_admin'],
        ),
        userRoleProvider.overrideWith((ref) async => null),
        showTopBarProvider.overrideWith((ref) async => true),
        guestOrderRequestsProvider.overrideWith(
          (ref) => Stream.value(const []),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const MainScreen(),
      ),
    ),
  );
  await _settle(tester);
  return ProviderScope.containerOf(tester.element(find.byType(MainScreen)));
}

Future<void> _open(
  WidgetTester tester,
  ProviderContainer container,
  int screen,
) async {
  container.read(screenNavigationProvider.notifier).open(screen);
  await _settle(tester);
}

Future<void> _tearDownShell(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(minutes: 2));
  _drainLayoutErrors(tester);
}

int _active(WidgetTester tester) =>
    tester.widget<AppShell>(find.byType(AppShell)).currentIndex;

List<int> _tabs(WidgetTester tester) => [
      for (final t in tester.widget<AppShell>(find.byType(AppShell)).tabs)
        t.index,
    ];

final _form = find.byType(PicPosInvoiceForm);
final _back = find.byKey(const Key('picpos_invoice_back'));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await _settle(tester);
}

Future<void> _openFormFromList(
  WidgetTester tester,
  ProviderContainer container,
  int list,
) async {
  await _open(tester, container, list);
  await _tap(tester, find.text(tr('فاتورة جديدة')));
  expect(_form, findsOneWidget, reason: 'النموذجُ لم يُفتح');
}

Future<void> _addLine(WidgetTester tester) async {
  await tester.enterText(find.byKey(quickAddSearchKey), '6221');
  await _tap(tester, find.text(tr('إضافة')).last);
}

void main() {
  // اختبارٌ واحدٌ متسلسلٌ عمداً: مهامُّ إقلاع `MainScreen` ساكنةٌ على مستوى العملية،
  // فإقلاعٌ ثانٍ في اختبارٍ آخرَ من الملفّ نفسِه يعلق على مستقبَلِ منطقةٍ ماتت.
  testWidgets('الخروجُ من نموذج الفاتورة يعيد تبويبَ قائمتها ولا يترك 96/97',
      (tester) async {
    final container = await _pumpShell(tester);

    Future<void> expectBack(int list, int create, String scenario) async {
      expect(_form, findsNothing, reason: scenario);
      expect(_active(tester), list, reason: scenario);
      expect(_tabs(tester), isNot(contains(create)), reason: scenario);
    }

    expect(_active(tester), AppScreen.dashboard.value);

    // ٠ — 96 بلا فتحِ قائمتها أوّلاً: حفظٌ منها ينتهي إلى الاستعلام بلا سؤالِ
    // «تجاهل».
    await _open(tester, container, _salesCreate);
    expect(_active(tester), _salesCreate);
    expect(_form, findsOneWidget);
    await _addLine(tester);
    await _tap(tester, find.byKey(const Key('picpos_invoice_save_draft')));
    expect(find.byKey(const Key('picpos_invoice_discard_confirm')), findsNothing);
    await expectBack(_sales, _salesCreate, 'حفظٌ من شاشة البدء');

    // ١ — «رجوع» من نموذجٍ فُتح من قائمة المبيعات.
    await _open(tester, container, AppScreen.dashboard.value);
    await _openFormFromList(tester, container, _sales);
    expect(_active(tester), _salesCreate);
    await _tap(tester, _back);
    await expectBack(_sales, _salesCreate, 'رجوع المبيعات');

    // ٢ — والمشتريات 9 → 97.
    await _openFormFromList(tester, container, _purchases);
    expect(_active(tester), _purchaseCreate);
    await _tap(tester, _back);
    await expectBack(_purchases, _purchaseCreate, 'رجوع المشتريات');

    // ٣ — 96 من القائمة الجانبيّة مباشرةً تنتهي إلى الاستعلام.
    await _open(tester, container, AppScreen.dashboard.value);
    await _open(tester, container, _salesCreate);
    expect(_form, findsOneWidget);
    await _tap(tester, _back);
    await expectBack(_sales, _salesCreate, 'فتح من الجانبيّة');

    // ٤ — بنودٌ غيرُ محفوظة: التأكيدُ القائمُ كما هو.
    await _openFormFromList(tester, container, _sales);
    await _addLine(tester);
    await _tap(tester, _back);
    await _tap(tester, find.byKey(const Key('picpos_invoice_discard_stay')));
    expect(_form, findsOneWidget, reason: 'متابعة التحرير');
    expect(_active(tester), _salesCreate);
    await _tap(tester, _back);
    await _tap(tester, find.byKey(const Key('picpos_invoice_discard_confirm')));
    await expectBack(_sales, _salesCreate, 'تجاهل ومغادرة');

    // ٥ — الحفظُ (مسودةً) يغلق النموذجَ فيعود الاستعلام.
    await _openFormFromList(tester, container, _sales);
    await _addLine(tester);
    await _tap(tester, find.byKey(const Key('picpos_invoice_save_draft')));
    await expectBack(_sales, _salesCreate, 'بعد الحفظ');

    // ٦ — تنقّلٌ والنموذجُ مفتوح: الوجهةُ تبقى نشطةً ولا تبقى 96.
    await _openFormFromList(tester, container, _sales);
    await _open(tester, container, AppScreen.dashboard.value);
    await expectBack(
        AppScreen.dashboard.value, _salesCreate, 'تنقّل والنموذج مفتوح');
    expect(_tabs(tester), contains(_sales));

    // ٧ — إعادة اختيار التاب النشط لا تسقط الفاتورة ولا تعرض تأكيداً.
    await _openFormFromList(tester, container, _sales);
    await _addLine(tester);
    await _open(tester, container, _salesCreate);
    expect(_form, findsOneWidget, reason: 'النقر على النشط يجب أن يكون بلا أثر');
    expect(find.byKey(const Key('picpos_invoice_discard_confirm')), findsNothing);

    // ٨ — X يسأل عن البنود: الإلغاء يبقي التاب والنموذج، والتأكيد يغلقهما.
    await tester.tap(find.byIcon(PhosphorIconsBold.x).first);
    await _settle(tester);
    await _tap(tester, find.byKey(const Key('picpos_invoice_discard_stay')));
    expect(_form, findsOneWidget);
    expect(_tabs(tester), contains(_salesCreate));
    await tester.tap(find.byIcon(PhosphorIconsBold.x).first);
    await _settle(tester);
    await _tap(tester, find.byKey(const Key('picpos_invoice_discard_confirm')));
    await _settle(tester);
    expect(_form, findsNothing);
    expect(_tabs(tester), isNot(contains(_salesCreate)));

    await _tearDownShell(tester);
  });
}
