// عدّةُ لقطات التصميم B: تُقلع `MainScreen` الحقيقية بنطاق «لايت» على قاعدةٍ في
// الذاكرة ببياناتٍ ثابتة، فيمرّ كلُّ مشهدٍ من كتالوج الشاشات الفعليّ وغلافه.
//
// اختبارُ إقلاعٍ واحدٌ لكلّ ملفّ (مهامُّ إقلاع `MainScreen` ساكنةٌ على مستوى
// العملية)، ولذلك تتبدّل المقاساتُ والوضعان داخل الاختبار الواحد.
//
//   $env:PICPOS_GOLDENS='1'
//   flutter test --no-pub test/widget/design_b/<ملف>            ← مقارنة/قياس
//   flutter test --no-pub --update-goldens test/widget/design_b/quick_sale_classic_golden_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/app_main_screen.dart';
import 'package:picpos_erp/core/config/app_config.dart';
import 'package:picpos_erp/core/config/business_profile_provider.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/guest_order_requests_provider.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/screen_navigation_provider.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/presentation/pos/providers/cfd_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/screenshot_fonts.dart';

/// اللقطاتُ خاصّةٌ بويندوز (تنعيمُ الخطّ)، فلا تعمل في البوّابة العاديّة.
String? get designBSkip =>
    Platform.isWindows && Platform.environment['PICPOS_GOLDENS'] == '1'
    ? null
    : 'لقطات ويندوز فقط: اضبط PICPOS_GOLDENS=1 لتشغيلها';

/// المقاسان المعتمدان في قبول التصميم B (S-02 وS-11).
const designBSizes = [Size(1366, 768), Size(1100, 700)];

/// يومٌ ثابتٌ لكلّ بيانات العيّنة.
final _day = DateTime(2026, 12, 20, 10);

class _Cfd extends CfdController {
  @override
  void build() {}
}

class _Lite extends BusinessProfileNotifier {
  @override
  BusinessProfile build() => BusinessProfile.lite;
}

class _Auth extends AuthNotifier {
  @override
  AuthState build() => AuthState(
    userWithRole: UserWithRole(
      user: User(
        id: 1,
        username: 'admin',
        passwordHash: '',
        passwordSalt: '',
        displayName: 'أحمد يوسف',
        roleId: 1,
        defaultScreen: '0',
        isLocked: false,
        isActive: true,
        discountLimitIsPercent: true,
        forcePasswordChange: false,
        createdAt: _day,
        rowVersion: 1,
      ),
      role: Role(
        id: 1,
        name: 'مدير النظام',
        isSystemRole: true,
        createdAt: _day,
        rowVersion: 1,
      ),
    ),
    isAuthenticated: true,
    loginTime: _day,
    lastActivity: _day,
  );
}

class DesignBRig {
  DesignBRig._(this.tester, this.container, this._mode, this._previousOnError);

  final WidgetTester tester;
  final ProviderContainer container;
  final ValueNotifier<ThemeMode> _mode;
  final FlutterExceptionHandler? _previousOnError;

  /// بلاغاتُ الفيضان منذ آخر [takeOverflows] — سطرُ المقدار وموضعُ الودجت.
  final List<String> _overflows = [];

  /// أخطاءٌ أخرى التُقطت أثناء الرسم (لا تُبتلع: يعيدها [takeErrors]).
  final List<String> _errors = [];

  static Future<DesignBRig> boot(WidgetTester tester) async {
    await loadScreenshotFonts();
    // منصّةُ الإنتاج: كثافةُ ويندوز `compact` وهدفُ اللمس `shrinkWrap` يغيّران
    // ارتفاعَ الزرّ والحقل، والافتراضيُّ في الاختبارات أندرويد.
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    WidgetsApp.debugAllowBannerOverride = false;
    EditableText.debugDeterministicCursor = true;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    AppConfig.updateProfile(BusinessProfile.lite);
    AppConfig.updateFeatures(FeaturePolicy.fromProfile(BusinessProfile.lite));
    tester.view.physicalSize = designBSizes.first;
    tester.view.devicePixelRatio = 1;

    final db = AppDatabase.forTesting();
    await tester.runAsync(() async {
      await db.getBranches();
      await _seed(db);
    });

    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        authProvider.overrideWith(_Auth.new),
        cfdControllerProvider.overrideWith(_Cfd.new),
        businessProfileProvider.overrideWith(_Lite.new),
        userNavItemsProvider.overrideWith((ref) async => kAllNavItemDefs),
        currentUserPermissionsProvider.overrideWith(
          (ref) async => const ['system_admin'],
        ),
        userRoleProvider.overrideWith((ref) async => null),
        guestOrderRequestsProvider.overrideWith(
          (ref) => Stream.value(const []),
        ),
      ],
    );
    final mode = ValueNotifier(ThemeMode.light);
    final rig = DesignBRig._(tester, container, mode, FlutterError.onError);
    FlutterError.onError = rig._record;
    addTearDown(() {
      WidgetsApp.debugAllowBannerOverride = true;
      EditableText.debugDeterministicCursor = false;
      tester.view.reset();
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: ValueListenableBuilder<ThemeMode>(
          valueListenable: mode,
          builder: (_, value, _) => MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: value,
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
      ),
    );
    await rig.beat(20);
    return rig;
  }

  void _record(FlutterErrorDetails details) {
    // إخفاقُ الاختبار نفسِه (`expect`) يصل من هنا أيضاً: ابتلاعُه كان يخفي سببَه
    // ويعلّق المشغّلَ حتى المهلة.
    if (details.library == 'Flutter test framework') {
      _previousOnError?.call(details);
      return;
    }
    final text = details.toString();
    if (text.contains('overflowed by')) {
      final amount = RegExp(r'overflowed by [^\n]*').firstMatch(text)![0]!;
      final where = RegExp(r'lib/[^\s)]+\.dart:\d+').firstMatch(text)?[0];
      _overflows.add('$amount @ ${where ?? '?'}');
    } else {
      _errors.add(details.exceptionAsString().split('\n').first);
    }
  }

  List<String> takeOverflows() => _take(_overflows);
  List<String> takeErrors() => _take(_errors);

  static List<String> _take(List<String> from) {
    final out = from.toSet().toList();
    from.clear();
    return out;
  }

  /// نبضاتٌ حقيقيّةٌ: قراءاتُ القاعدة تكتمل خارج الساعة الوهميّة.
  Future<void> beat([int n = 8]) async {
    for (var i = 0; i < n; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> show({Size? size, bool? dark}) async {
    if (size != null) tester.view.physicalSize = size;
    if (dark != null) _mode.value = dark ? ThemeMode.dark : ThemeMode.light;
    await beat();
  }

  Future<void> open(int screenIndex) async {
    container.read(screenNavigationProvider.notifier).open(screenIndex);
    await beat(12);
  }

  /// صورةُ النافذة أو جزءٍ منها ([of])، والتواريخُ والأوقاتُ فيها مغطّاة: تتبع
  /// يومَ التشغيل لا الكود.
  Future<ui.Image> capture({Finder? of}) async {
    final view = tester.binding.renderViews.first;
    final bounds = of == null
        ? Offset.zero & tester.view.physicalSize
        : tester.getRect(of);
    final masks = _dynamicTextRects(bounds);
    // ignore: invalid_use_of_protected_member
    final layer = view.debugLayer! as OffsetLayer;
    return (await tester.runAsync(() async {
      final raw = await layer.toImage(bounds);
      if (masks.isEmpty) return raw;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..drawImage(raw, Offset.zero, Paint());
      for (final m in masks) {
        canvas.drawRect(
          m.shift(-bounds.topLeft),
          Paint()..color = const Color(0xFF888888),
        );
      }
      return recorder.endRecording().toImage(raw.width, raw.height);
    }))!;
  }

  static final _dynamic = RegExp(r'\d{4}[-/]\d{1,2}|\d{1,2}[-/]\d{1,2}[-/]\d{4}|\d{1,2}:\d{2}');

  List<Rect> _dynamicTextRects(Rect bounds) => [
    for (final e in find.byType(RichText).evaluate())
      if (_dynamic.hasMatch((e.widget as RichText).text.toPlainText()))
        if (e.renderObject case final RenderBox box when box.hasSize)
          if ((box.localToGlobal(Offset.zero) & box.size) case final r
              when r.overlaps(bounds))
            Rect.fromLTRB(
              (r.left / 8).floor() * 8.0 - 8,
              r.top,
              (r.right / 8).ceil() * 8.0 + 8,
              r.bottom,
            ),
  ];

  Future<void> savePng(String path, {Finder? of}) async {
    final image = await capture(of: of);
    final bytes = await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.png),
    );
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  }

  Future<void> close() async {
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 2));
    container.dispose();
    await tester.pump(const Duration(minutes: 1));
    debugDefaultTargetPlatformOverride = null;
    // قبل أيّ `expect` في الاختبار: إخفاقٌ والمعالجُ مستبدَلٌ يعلّق المشغّل.
    FlutterError.onError = _previousOnError;
    _overflows.clear();
    _errors.clear();
  }
}

Future<void> _seed(AppDatabase db) async {
  final category = await db
      .into(db.categories)
      .insert(CategoriesCompanion.insert(name: 'مشروبات ساخنة'));
  const products = [
    ('قهوة تركية وسط', 3.5),
    ('شاي أخضر بالنعناع', 1.25),
    ('مياه معدنية 500 مل', 0.35),
    ('كرواسون بالجبنة', 1.75),
    ('عصير برتقال طازج', 2.5),
    ('سكر أبيض ناعم 1 كغم', 0.9),
    ('حليب كامل الدسم 1 لتر', 1.4),
    ('أرز بسمتي طويل الحبة 5 كغم', 9.25),
  ];
  for (var i = 0; i < products.length; i++) {
    await db
        .into(db.products)
        .insert(
          ProductsCompanion.insert(
            code: 'P-${1001 + i}',
            name: products[i].$1,
            barcode: Value('62500100${10 + i}'),
            categoryId: Value(category),
            salePrice: Value(products[i].$2),
            costPrice: Value(products[i].$2 * .6),
            currentStock: Value(12.0 * i),
            minStock: const Value(10),
          ),
        );
  }
  const parties = [
    ('مؤسسة الياسمين التجارية', true, false),
    ('شركة الأفق للتوريدات', false, true),
    ('مطعم الديوان', true, false),
    ('سوبرماركت النخبة', true, false),
    ('مصنع الريان للأغذية', true, true),
  ];
  for (final p in parties) {
    await db
        .into(db.parties)
        .insert(
          PartiesCompanion.insert(
            name: p.$1,
            isCustomer: Value(p.$2),
            isSupplier: Value(p.$3),
          ),
        );
  }
  final warehouse = await db
      .into(db.warehouses)
      .insert(WarehousesCompanion.insert(name: 'المستودع الرئيسي'));
  for (var i = 0; i < 6; i++) {
    await db
        .into(db.salesInvoices)
        .insert(
          SalesInvoicesCompanion.insert(
            invoiceNumber: 'SINV-${1177 + i}',
            warehouseId: warehouse,
            userId: 1,
            total: Value(35.25 * (i + 1)),
            invoiceDate: _day,
          ),
        );
  }
}
