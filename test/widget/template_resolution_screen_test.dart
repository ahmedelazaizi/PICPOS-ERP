// شاشةُ حسم القوالب — التركيبُ وصدقُ ما تعرضه.
//
// ═══ ما يُقاس ═══
//
// ‏١) **التركيبُ على عرضين**: الشاشةُ جدولُ ستّةِ أعمدةٍ ولوحةٌ بعرض ٤٣٠.
//    وانهيارُ التخطيط لا يظهر في `analyze` إطلاقاً.
//
// ‏٢) **الحالُ مشتقٌّ من القاعدة لا مكتوب**: قالبٌ مربوطٌ ⇒ «مضبوط»، وبلا
//    رابطةٍ ولا افتراضيٍّ ⇒ «بلا قالب». وشارةٌ مكتوبةٌ بجانب ما تصفه تمرّ
//    خضراءَ وتكذب على المالك.
//
// ‏٣) **اللوحةُ تعرض الستّةَ كلَّها**: عرضُ الفائز وحدَه يجيب «ماذا» ولا يجيب
//    «لماذا لم تفز قاعدتي» — وهو السؤالُ الذي بُنيت له الشاشة.
//
// ⚠️ **ولا قاعدةَ بيانات هنا**: المستودعاتُ تُستبدَل بزائفةٍ **والمزوِّدُ
// يبقى** — فيُقاس توصيلُه لا يُلتفّ عليه. وفتحُ شاشةٍ على قاعدةٍ حيّةٍ في
// اختبار ودجت يعلّق (‏`db.close()` ينتظر مؤقّتَ drift في المنطقة الوهميّة).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/data/providers/repository_providers.dart';
import 'package:picpos_erp/domain/repositories/invoice_templates_repository.dart';
import 'package:picpos_erp/domain/repositories/printers_repository.dart';
import 'package:picpos_erp/presentation/template_resolution_picpos/screens/template_resolution_picpos_screen.dart';

final _t0 = DateTime.utc(2026, 1, 1);

InvoiceTemplate _template(
  int id,
  String name, {
  required String type,
  required String category,
  double width = 210,
  bool isDefault = false,
}) => InvoiceTemplate(
  id: id,
  name: name,
  type: type,
  templateCategory: category,
  isDefault: isDefault,
  paperSize: width > 100 ? 'A4' : 'thermal',
  paperWidth: width,
  margins: '10,10,10,10',
  defaultFont: 'Cairo',
  defaultFontSize: 10,
  isActive: true,
  layoutVersion: 1,
  createdAt: _t0,
  updatedAt: _t0,
);

TemplateBinding _binding(
  int id, {
  required String documentType,
  required int templateId,
  int? branchId,
  String? locale,
  int copies = 1,
}) => TemplateBinding(
  id: id,
  documentType: documentType,
  templateId: templateId,
  branchId: branchId,
  locale: locale,
  copies: copies,
  directPrint: false,
  priority: 0,
  createdAt: _t0,
  updatedAt: _t0,
);

/// مستودعُ قوالبَ زائفٌ يخدم الثلاثَ التي تقرؤها الشاشة.
///
/// `noSuchMethod` تغطّي الباقي فترمي: الشاشةُ لا يجوز أن تنادي غيرَها.
class _FakeTemplatesRepo implements IInvoiceTemplatesRepository {
  _FakeTemplatesRepo(this.templates, this.bindings);

  final List<InvoiceTemplate> templates;
  final List<TemplateBinding> bindings;

  @override
  Future<List<InvoiceTemplate>> getAllTemplates() async => templates;

  @override
  Future<List<TemplateBinding>> getAllBindings() async => bindings;

  /// ⚠️ **صريحةٌ لا عبر `noSuchMethod`**: الأخيرةُ ترمي، والمزوّدُ ينتظرها
  /// فيُعلَّق `pumpAndSettle` حتّى المهلة بدل أن يُبلغ عن خطأ. و`null` هنا
  /// تعني «لا مِزلاجَ في هذه التجهيزة» — وهو ما يفحصه بقيّةُ الملفّ.
  @override
  Future<int?> quickSaleTemplateId(String documentType) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePrintersRepo implements IPrintersRepository {
  _FakePrintersRepo(this.printers);

  final List<Printer> printers;

  @override
  Future<List<Printer>> getPrinters() async => printers;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // تجهيزةٌ تُنتج ثلاثةَ أحوالٍ مختلفةٍ **من البيانات وحدَها**:
  //   • `sales_invoice` ⇐ رابطةٌ عامّةٌ صريحة        ⇒ «مضبوط»
  //   • `sales_receipt` ⇐ افتراضيُّ فئةٍ لا يتقاسمه أحد ⇒ «بالفئة»
  //   • ما عداهما بلا رابطةٍ ولا افتراضيّ            ⇒ «بلا قالب»
  final templates = [
    _template(1, 'فاتورة مبيعات ضريبية — A4', type: 'a4', category: 'invoice'),
    _template(3, 'قالب بعرض 58', type: 'a4', category: 'invoice', width: 58),
    _template(
      2,
      'بيع سريع حراري — 80mm',
      type: 'thermal',
      category: 'receipt',
      width: 80,
      isDefault: true,
    ),
  ];

  final bindings = [
    _binding(1, documentType: 'sales_invoice', templateId: 1, copies: 2),
  ];

  const branches = [
    Branche(
      id: 1,
      name: 'فرع المعادي',
      isActive: true,
      isSystemDefault: true,
      rowVersion: 0,
    ),
    Branche(
      id: 2,
      name: 'فرع مدينة نصر',
      isActive: true,
      isSystemDefault: false,
      rowVersion: 0,
    ),
  ];

  final printer80 = Printer(
    id: 17,
    name: 'طابعة 80',
    printerType: 'thermal',
    purpose: 'pos_receipt',
    isActive: true,
    paperWidthMm: 80,
    createdAt: _t0,
    rowVersion: 0,
  );

  Future<void> open(
    WidgetTester tester,
    Size size, {
    List<Printer> printers = const [],
    List<InvoiceTemplate>? templatesOverride,
    List<TemplateBinding>? bindingsOverride,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          invoiceTemplatesRepositoryProvider.overrideWithValue(
            _FakeTemplatesRepo(
              templatesOverride ?? templates,
              bindingsOverride ?? bindings,
            ),
          ),
          printersRepositoryProvider.overrideWithValue(
            _FakePrintersRepo(printers),
          ),
          allBranchesProvider.overrideWith((ref) => Stream.value(branches)),
        ],
        child: const MaterialApp(home: TemplateResolutionPicposScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> teardownTree(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  group('التركيبُ على عرضين', () {
    for (final e in const [
      ('عرضٌ يتّسع', Size(1920, 1080)),
      ('عرضٌ ضيّق', Size(1280, 800)),
    ]) {
      testWidgets('${e.$1} — بلا فيضٍ ولا انهيار', (tester) async {
        await open(tester, e.$2);
        expect(
          tester.takeException(),
          isNull,
          reason: 'انهيارُ تخطيطٍ عند العرض ${e.$2.width}',
        );

        // ومحتوىً ظاهرٌ فعلاً — لا شجرةٌ فارغةٌ تمرّ خضراء.
        expect(find.text('حسم القوالب والطابعات'), findsOneWidget);
        expect(find.text('فاتورة مبيعات'), findsWidgets);
        expect(find.text('طلب مطبخ'), findsWidgets);
        await teardownTree(tester);
      });
    }

    testWidgets('واللوحةُ تُطوى تحت العرض الأدنى ولا تنهار', (tester) async {
      await open(tester, const Size(900, 760));
      expect(tester.takeException(), isNull);
      expect(find.text('حسم القوالب والطابعات'), findsOneWidget);
      // الجدولُ باقٍ واللوحةُ غائبة.
      expect(find.text('فاتورة مبيعات'), findsWidgets);
      expect(find.text('سلسلة السقوط'), findsNothing);
      await teardownTree(tester);
    });
  });

  group('الحالُ مشتقٌّ من القاعدة لا مكتوب', () {
    testWidgets('رابطةٌ صريحةٌ ⇒ «مضبوط» · افتراضيُّ فئةٍ ⇒ «بالفئة»', (
      tester,
    ) async {
      await open(tester, const Size(1920, 1080));

      // `sales_invoice` أوّلُ صفٍّ فهو المحدَّد ابتداءً، فحالُه يظهر
      // **مرّتين**: شارةً في الجدول وعنواناً لصندوق الحكم في اللوحة.
      expect(
        find.text('مضبوط'),
        findsNWidgets(2),
        reason: 'رابطةُ `sales_invoice` وحدَها صريحة — شارةٌ وحكم',
      );
      expect(
        find.text('بالفئة'),
        findsOneWidget,
        reason:
            'افتراضيُّ (thermal, receipt) يخدم `sales_receipt` وحدَه، '
            'وهو غيرُ محدَّدٍ فلا حكمَ له في اللوحة',
      );

      // والقالبُ المحسومُ يُقرأ باسمه من القاعدة.
      expect(find.text('فاتورة مبيعات ضريبية — A4'), findsWidgets);
      await teardownTree(tester);
    });

    testWidgets('وما لا قالبَ له ⇒ «بلا قالب» — بعدد الأنواع الباقية', (
      tester,
    ) async {
      await open(tester, const Size(1920, 1080));
      // عشرةُ أنواعٍ، اثنان محسومان ⇒ ثمانيةٌ بلا قالب.
      expect(find.text('بلا قالب'), findsNWidgets(8));
      await teardownTree(tester);
    });

    testWidgets('وعدّادُ الترويسة يعدّ ما تعرضه الشجرةُ نفسُها', (
      tester,
    ) async {
      await open(tester, const Size(1920, 1080));
      expect(find.text('مسارات الطباعة'), findsWidgets);
      expect(find.text('حسم سليم'), findsOneWidget);
      expect(find.text('يحتاج معالجة'), findsOneWidget);
      // ثمانيةٌ «بلا قالب» — وهي الحمراءُ الوحيدةُ في هذه التجهيزة.
      expect(
        find.text('8'),
        findsWidgets,
        reason: 'عدّادُ «يحتاج معالجة» ليس ٨',
      );
      await teardownTree(tester);
    });
  });

  group('اللوحةُ تشرح السلسلةَ كاملةً', () {
    testWidgets('المستوياتُ السبعةُ معروضةٌ وفائزٌ واحدٌ موسوم', (
      tester,
    ) async {
      await open(tester, const Size(1920, 1080));

      expect(find.text('سلسلة السقوط'), findsOneWidget);
      for (final level in const [
        '١ · مستند + فرع + طابعة + لغة',
        '٢ · مستند + فرع + لغة',
        '٣ · مستند + لغة',
        '٤ · مستند',
        '٥ · مِزلاج البيع السريع',
        '٦ · الفئة (السلوك القائم)',
        '٧ · التصميم المدمج في الكود',
      ]) {
        expect(
          find.text(level),
          findsOneWidget,
          reason: 'المستوى «$level» غائب',
        );
      }

      expect(
        find.text('المُطبَّق'),
        findsOneWidget,
        reason: 'فائزان معروضان = سلسلةٌ تكذب',
      );
      await teardownTree(tester);
    });

    testWidgets('والمفتاحُ المعروضُ يتبع الفرعَ المختار', (tester) async {
      await open(tester, const Size(1920, 1080));

      // «كل الفروع» ابتداءً: الأوّلُ يشترط فرعاً ولم يُعطَ، فشَرطةٌ لا نجمة.
      expect(find.text('sales_invoice · — · — · ar'), findsOneWidget);
      expect(find.text('sales_invoice · * · * · ar'), findsOneWidget);

      await tester.tap(find.text('فرع مدينة نصر'));
      await tester.pumpAndSettle();

      expect(
        find.text('sales_invoice · 2 · — · ar'),
        findsOneWidget,
        reason:
            'المفتاحُ لا يتبع المرشِّح — فالشاشةُ تصف حسماً غيرَ '
            'المطلوب',
      );
      expect(find.text('sales_invoice · 2 · * · ar'), findsOneWidget);
      await teardownTree(tester);
    });

    testWidgets('والمستوياتُ الأربعةُ الأولى بمفاتيحَ متمايزة', (tester) async {
      // أربعةُ سطورٍ بمفتاحٍ واحدٍ لا تقول أيُّها أخفق ولماذا.
      await open(tester, const Size(1920, 1080));
      for (final key in const [
        'sales_invoice · — · — · ar',
        'sales_invoice · — · * · ar',
        'sales_invoice · * · * · ar',
        'sales_invoice · * · * · *',
      ]) {
        expect(find.text(key), findsOneWidget, reason: 'المفتاحُ «$key»');
      }
      await teardownTree(tester);
    });

    testWidgets('حوار الربط يعرض عروض الورق ويشرح القالب غير المتوافق', (
      tester,
    ) async {
      await open(tester, const Size(1920, 1080), printers: [printer80]);
      await tester.tap(find.text('ربط بطابعة').first);
      await tester.pumpAndSettle();

      expect(find.text('ربط القالب بطابعة'), findsOneWidget);
      // اسمُ الطابعة في قائمتها (التحذيرُ المضمَّنُ يذكر «عرض الطابعة 80مم»).
      expect(find.text('طابعة 80 · 80.0 مم'), findsOneWidget);
      expect(find.textContaining('80.0 مم'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('binding-template-picker')));
      await tester.pumpAndSettle();
      expect(find.textContaining('سيُقصّ المطبوع'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('إلغاء').last);
      await tester.pumpAndSettle();
      await teardownTree(tester);
    });

    testWidgets('واللغةُ كذلك تدخل المفتاح', (tester) async {
      await open(tester, const Size(1920, 1080));
      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();
      expect(find.text('sales_invoice · * · * · en'), findsOneWidget);
      await teardownTree(tester);
    });
  });

  group('سلوكُ الطباعة: لا قيمَ محفوظةٌ لا يقرؤها أحد', () {
    testWidgets('لا «عدد النُّسخ» ولا «طباعة مباشرة» ولا عمودَ نُسخ', (
      tester,
    ) async {
      await open(tester, const Size(1920, 1080));
      expect(find.text('سلوك الطباعة'), findsOneWidget);
      // الصفّان الباقيان في الصندوق مقروءان فعلاً من مسار الطباعة.
      expect(find.text('عرض القالب'), findsOneWidget);
      expect(find.text('مسار الطباعة'), findsWidgets);
      expect(find.text('عدد النُّسخ'), findsNothing);
      expect(find.text('طباعة مباشرة'), findsNothing);
      expect(find.text('النُّسخ'), findsNothing);
      await teardownTree(tester);
    });
  });

  group('«يستخدمه: …» لكلّ نوع مستند', () {
    const expected = {
      'sales_invoice': 'طباعة الفاتورة من تفاصيل الفاتورة، حفظ وطباعة',
      'sales_receipt': 'إيصال نقطة البيع، آخر فاتورة، إعادة الطباعة',
      'sales_return': 'طباعة المرتجع',
      'purchase_invoice': 'طباعة فاتورة المشتريات',
      'purchase_return': 'طباعة مرتجع المشتريات',
      'quotation': 'عرض السعر يطبع بقالب فاتورة المبيعات',
      'kitchen_order': 'طباعة طلب المطبخ',
      'shift_closing': 'إقفال الوردية',
      'party_statement': 'كشف الحساب',
      'report': 'التقارير تُطبع بتصميمها المدمج',
    };

    testWidgets('كلُّ صفٍّ يحمل سطرَه، والمحدَّدُ يكرّره في اللوحة', (
      tester,
    ) async {
      await open(tester, const Size(1920, 1080));
      for (final e in expected.entries) {
        final line = tester.widget<Text>(find.byKey(ValueKey('usage-${e.key}')));
        expect(line.data, startsWith('يستخدمه: '), reason: e.key);
        expect(line.data, contains(e.value), reason: e.key);
      }
      // `sales_invoice` محدَّدٌ ابتداءً ⇒ سطرُ اللوحة.
      final panel = tester.widget<Text>(find.byKey(const ValueKey('document-usage')));
      expect(panel.data, contains(expected['sales_invoice']!));
      await teardownTree(tester);
    });
  });

  group('«اختبار الحسم»', () {
    final pdf = Printer(
      id: 21,
      name: 'Microsoft Print to PDF',
      printerType: 'thermal',
      purpose: 'pos_receipt',
      isActive: true,
      paperWidthMm: 80,
      createdAt: _t0,
      rowVersion: 0,
    );
    final narrowInvoice = _template(
      6,
      'فاتورة 80mm',
      type: 'thermal',
      category: 'invoice',
      width: 80,
    );
    final rollReturn = _template(
      4,
      'إيصال مرتجع 80mm',
      type: 'thermal',
      category: 'sales_return',
      width: 80,
      isDefault: true,
    );
    final a4Return = _template(
      5,
      'إيصال مرتجع A4',
      type: 'a4',
      category: 'sales_return',
    );
    final all = [...templates, narrowInvoice, rollReturn, a4Return];

    Future<void> runTest(WidgetTester tester, {String? printerName}) async {
      await tester.tap(find.byKey(const ValueKey('route-test-button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('اختبار الحسم —'), findsOneWidget);
      if (printerName != null) {
        await tester.tap(find.byKey(const ValueKey('route-test-printer')));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining(printerName).last);
        await tester.pumpAndSettle();
      }
    }

    String resultText(WidgetTester tester) => tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('route-test-result')),
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data)
        .join('\n');

    testWidgets('رابطةٌ صريحةٌ على طابعة PDF: يبقى القالبُ ويُقسَّم', (
      tester,
    ) async {
      await open(
        tester,
        const Size(1920, 1080),
        printers: [pdf],
        templatesOverride: all,
        bindingsOverride: [
          _binding(1, documentType: 'sales_invoice', templateId: 6, locale: 'ar'),
        ],
      );
      await runTest(tester, printerName: 'Microsoft Print to PDF');
      final text = resultText(tester);
      expect(text, contains('رابطة صريحة (المستوى 3)'));
      expect(text, contains('فاتورة 80mm'));
      expect(text, contains('ورقة A4 مقطوعة'));
      expect(text, contains('الرابطة الصريحة تغلب'));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();
      await teardownTree(tester);
    });

    testWidgets('السلسلةُ الافتراضيّةُ على PDF: يُستبدل بقالب A4 ويقول لماذا', (
      tester,
    ) async {
      await open(
        tester,
        const Size(1920, 1080),
        printers: [pdf],
        templatesOverride: all,
        bindingsOverride: const [],
      );
      await tester.tap(find.byKey(const ValueKey('usage-sales_return')));
      await tester.pumpAndSettle();
      await runTest(tester, printerName: 'Microsoft Print to PDF');
      final text = resultText(tester);
      expect(text, contains('قالب افتراضي (المستوى 6)'));
      expect(text, contains('إيصال مرتجع 80mm'));
      expect(text, contains('لا رابطة صريحة'));
      expect(text, contains('يُستبدل بقالب A4 «إيصال مرتجع A4»'));
      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();
      await teardownTree(tester);
    });

    testWidgets('طابعةٌ حراريّةٌ حقيقيّة: يُطبع كما هو على لفّة', (tester) async {
      await open(
        tester,
        const Size(1920, 1080),
        printers: [printer80],
        templatesOverride: all,
        bindingsOverride: const [],
      );
      await tester.tap(find.byKey(const ValueKey('usage-sales_return')));
      await tester.pumpAndSettle();
      await runTest(tester, printerName: 'طابعة 80');
      final text = resultText(tester);
      expect(text, contains('لفّة حرارية'));
      expect(text, contains('يُطبع القالب كما هو'));
      expect(text, isNot(contains('يُستبدل')));
      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();
      await teardownTree(tester);
    });
  });
}
