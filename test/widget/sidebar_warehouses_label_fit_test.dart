// اسمُ «المستودعات» في القائمة الجانبية يتّسع بعرضها الحقيقيّ (200)
// بلا قصٍّ «…» ولا التفافٍ إلى سطرٍ ثانٍ، عند مقياس الخطّ 1.0 و1.3.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/enums/app_screen.dart';
import 'package:picpos_erp/core/i18n/locale_provider.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/nav_inventory_items.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/providers/cfd_controller.dart';
import 'package:picpos_erp/presentation/shell/app_shell.dart';
import 'package:picpos_erp/presentation/shell/screen_tabs_bar.dart';
import 'package:picpos_erp/presentation/shell/sidebar_mode.dart';

import '../helpers/real_cairo_font.dart';

class _AuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(isAuthenticated: true);
}

class _CfdController extends CfdController {
  @override
  void build() {}
}

class _ThemeModeNotifier extends ThemeModeNotifier {
  @override
  ThemeMode build() => ThemeMode.light;
}

class _LocaleNotifier extends UserLocaleNotifier {
  @override
  Locale build() {
    I18nCatalog.setLocale(defaultUserLocale);
    return defaultUserLocale;
  }
}

const _label = 'المستودعات';
const _screenTitle = 'إدارة المستودعات والمواقع';

NavItemDef _warehousesItem() =>
    kInventoryNavItemDefs.singleWhere(
      (n) => n.index == AppScreen.warehousesLocations.value,
    );

Widget _app(double scale) {
  final item = _warehousesItem();
  return ProviderScope(
    overrides: [
      userLocaleProvider.overrideWith(_LocaleNotifier.new),
      cfdControllerProvider.overrideWith(_CfdController.new),
      authProvider.overrideWith(_AuthNotifier.new),
      userNavItemsProvider.overrideWith((ref) async => [item]),
      currentUserPermissionsProvider.overrideWith(
        (ref) async => [PermissionCodes.posAccess],
      ),
      userRoleProvider.overrideWith((ref) async => null),
      showTopBarProvider.overrideWith((ref) async => true),
      themeModeProvider.overrideWith(_ThemeModeNotifier.new),
    ],
    child: MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      locale: defaultUserLocale,
      supportedLocales: const [defaultUserLocale, englishUserLocale],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
        ),
        child: child!,
      ),
      home: AppShell(
        currentIndex: item.index,
        onNavigate: (_) {},
        tabs: const [],
        onSelectTab: (_) {},
        onCloseTab: (_) {},
        child: const SizedBox.shrink(),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadRealCairoFont);
  setUp(() => I18nCatalog.setCatalog(const {}));
  tearDown(() {
    I18nCatalog.setCatalog(const {});
    I18nCatalog.setLocale(defaultUserLocale);
  });

  test('the nav entry carries the short name; the screen title stays long', () {
    expect(_warehousesItem().label, _label);
    expect(_label, isNot(_screenTitle));
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('sidebar label is not truncated at text scale $scale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_app(scale));
      await tester.pump(const Duration(milliseconds: 400));

      // Real sidebar width, unchanged.
      expect(sidebarWidthFor(SidebarMode.expanded), 200);

      final finder = find.text(_label);
      expect(finder, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(finder);
      expect(paragraph.didExceedMaxLines, isFalse);
      // One line only: the rendered height is a single line of this style.
      final style = paragraph.text.style;
      final oneLine = TextPainter(
        text: TextSpan(text: _label, style: style),
        textDirection: TextDirection.rtl,
        textScaler: TextScaler.linear(scale),
      )..layout();
      expect(tester.getSize(finder).height, closeTo(oneLine.height, 1.0));
      // The text's natural width fits the width it was given.
      expect(oneLine.width, lessThanOrEqualTo(tester.getSize(finder).width));
    });
  }
}
