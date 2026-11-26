// واجهة إذن التسليم (schema 201 §2): الحسابُ يظهر صحيحاً، المتبقي يتلوّن، لا
// يُقبل تجاوزُ المتبقي، لا أثرَ مخزنيّاً، المقاسات والاتّجاه، وحارسُ فقد البيانات.
// (لا مسودّاتٍ ولا «حفظ مسودّة»: إصدارٌ ثم تأكيدٌ أو إلغاء — الباقي في
// delivery_note_workflow_test.dart.)
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/dirty_screens_registry.dart';
import 'package:picpos_erp/core/theme/app_colors.dart';
import 'package:picpos_erp/domain/models/delivery_note_draft.dart';

import '../helpers/delivery_note_harness.dart';
import '../helpers/real_cairo_font.dart';

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

Finder _approve() => find.byKey(const Key('delivery_note_issue'));

bool _enabled(WidgetTester tester, Finder f) =>
    tester.widget<ButtonStyleButton>(f).onPressed != null;

void main() {
  setUpAll(loadRealCairoFont);

  group('الحساب يظهر صحيحاً', () {
    testWidgets('المطلوب والمسلَّم سابقاً والمتبقي لكلّ سطر', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      // 101: مرتجع 10 من 30 ⇒ 20 ؛ على أذون 8 (مسلَّم) + 7 (مفتوح يحجز) ⇒ 5.
      expect(_textOf(tester, 'delivery_ordered_101'), '20');
      expect(_textOf(tester, 'delivery_prior_101'), '15');
      expect(_textOf(tester, 'delivery_remaining_101'), '5');
      // 102: 30 ؛ 12+8 ⇒ 10.
      expect(_textOf(tester, 'delivery_ordered_102'), '30');
      expect(_textOf(tester, 'delivery_prior_102'), '20');
      expect(_textOf(tester, 'delivery_remaining_102'), '10');
      // 103: بلا سابق.
      expect(_textOf(tester, 'delivery_remaining_103'), '15');
      // 104: كسريّ 2.5 − 1.1 = 1.4.
      expect(_textOf(tester, 'delivery_ordered_104'), '2.5');
      expect(_textOf(tester, 'delivery_prior_104'), '1.1');
      expect(_textOf(tester, 'delivery_remaining_104'), '1.4');
      // 105: مكتمل.
      expect(_textOf(tester, 'delivery_remaining_105'), '0');
    });

    testWidgets('العميل والمخزن والمندوب والرقم من الفاتورة', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      expect(_textOf(tester, 'delivery_note_party'), 'مؤسسة الرمال التجارية');
      expect(_textOf(tester, 'delivery_note_warehouse'), 'المخزن الرئيسي');
      // قرارُ المالك: لا رقمَ متوقَّعاً — «يُولَّد عند الإصدار».
      expect(_textOf(tester, 'delivery_note_number'), 'يُولَّد عند الإصدار');
      expect(_textOf(tester, 'delivery_note_invoice_number'), 'SI-0002567');
      expect(
        find.text('أحمد العلي'),
        findsOneWidget,
        reason: 'مندوبُ الفاتورة',
      );
      // عدّةُ أذونٍ معتمدة، لكلٍّ منها عددُ أصنافه (لا مجموعُ كمّيّاتٍ بوحداتٍ
      // مختلفة: كان «21.1» = 8+12+1.1 كيساً وكيساً ومتراً!). والأول: 101 و102 و104،
      // والثاني: 101 و102 و105. وإذنُ المسودّة (DO-0000103) يظهر الآن شريحةً
      // باهتةً «لا يُحتسب» (قرار المالك س-8) — تفصيلُه في
      // delivery_note_workflow_test.dart.
      expect(
        find.byKey(const Key('delivery_note_prior_notes')),
        findsOneWidget,
      );
      expect(_textOf(tester, 'delivery_note_prior_items_1'), '3 أصناف');
      expect(_textOf(tester, 'delivery_note_prior_items_2'), '3 أصناف');
      expect(_textOf(tester, 'delivery_note_prior_number_1'), 'DO-0000101');
    });

    // قرارُ ردّ الشركة الثاني §05 (A1): كان هنا اختبارٌ يثبّت «مجموع المسلَّم
    // الآن» = 4.25 (3 كيس + 1.25 متر)، أي جمعَ وحداتٍ مختلفة — وهذا ممنوع.
    // استُبدل بعدّاد «أصناف ضمن الإذن: n من m» (والتفصيلُ في
    // delivery_note_quantities_test.dart).
    testWidgets('عدّادُ الأصناف ضمن الإذن يتبع الحقول (لا مجموعَ مختلط)', (
      tester,
    ) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await enterDelivered(tester, 101, '3');
      await enterDelivered(tester, 104, '1.25');
      expect(
        _textOf(tester, 'delivery_note_items_count'),
        contains('2 من 5'),
      );
      expect(find.byKey(const Key('delivery_note_total_value')), findsNothing);
    });
  });

  group('المتبقي يتلوّن', () {
    testWidgets('0 أخضر والموجب برتقالي', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      expect(textColorOf(tester, 'delivery_remaining_105'), AppColors.success);
      expect(textColorOf(tester, 'delivery_remaining_101'), AppColors.warning);
      expect(textColorOf(tester, 'delivery_remaining_103'), AppColors.warning);
    });

    testWidgets('مرتجعٌ بعد إصدار ⇒ أحمر وتنبيهٌ ظاهر', (
      tester,
    ) async {
      const inv = DeliveryInvoiceInfo(
        invoiceId: 1,
        invoiceNumber: 'SI-1',
        partyName: 'ع',
        lines: [
          DeliveryInvoiceLineInfo(
            invoiceItemId: 1,
            productId: 1,
            productName: 'س',
            quantity: 10,
          ),
        ],
        returnedBaseByProduct: {1: 2},
        priorEntries: [
          DeliveryPriorEntry(
            noteId: 1,
            noteNumber: 'DO-1',
            status: DeliveryNoteStatus.delivered,
            invoiceItemId: 1,
            qty: 10,
          ),
        ],
      );
      await pumpDeliveryForm(tester, initialInvoice: inv);
      expect(textColorOf(tester, 'delivery_remaining_1'), AppColors.error);
      expect(find.byKey(const Key('delivery_note_over_alert')), findsOneWidget);
    });
  });

  group('لا يُقبل تجاوزُ المتبقي', () {
    testWidgets('أكبر من المتبقي ⇒ خطأٌ ظاهر وتعطيلُ الإصدار', (
      tester,
    ) async {
      final h = await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await enterDelivered(tester, 102, '10');
      expect(find.byKey(const Key('delivery_error_102')), findsNothing);
      expect(_enabled(tester, _approve()), isTrue);

      await enterDelivered(tester, 102, '10.5');
      expect(find.byKey(const Key('delivery_error_102')), findsOneWidget);
      expect(_textOf(tester, 'delivery_error_102'), contains('أكبر من المتبقي'));
      expect(_enabled(tester, _approve()), isFalse);
      // ولا يُعدّ السطرُ المخالف ضمن الأصناف (وبقيّةُ الأسطر صفر).
      expect(
        _textOf(tester, 'delivery_note_items_count'),
        contains('0 من 5'),
      );

      // اختصارُ F9 لا يتجاوز التعطيل.
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.pumpAndSettle();
      expect(h.port.calls.contains('issue'), isFalse);
    });

    testWidgets('سطرٌ متبقّيه صفرٌ لا يقبل أيَّ موجب', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await enterDelivered(tester, 105, '1');
      expect(find.byKey(const Key('delivery_error_105')), findsOneWidget);
      expect(_enabled(tester, _approve()), isFalse);
    });

    testWidgets('سالبٌ ونصٌّ غيرُ رقم', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await enterDelivered(tester, 103, '-2');
      expect(_textOf(tester, 'delivery_error_103'), contains('سالبة'));
      await enterDelivered(tester, 103, 'abc');
      expect(_textOf(tester, 'delivery_error_103'), contains('رقماً صحيحاً'));
      expect(_enabled(tester, _approve()), isFalse);
      await enterDelivered(tester, 103, '4');
      expect(_enabled(tester, _approve()), isTrue);
    });

    testWidgets('بلا كميةٍ موجبة: لا يُصدَر وسببُ التعطيل نصّاً', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      expect(_enabled(tester, _approve()), isFalse);
      expect(
        _textOf(tester, 'delivery_note_approve_reasons'),
        contains('كميةً موجبةً'),
      );
      expect(find.byKey(const Key('delivery_note_save_draft')), findsNothing,
          reason: 'لا مسودّات: حالتان فقط');
    });

    testWidgets('رفضُ الخادم يُعرض كما هو ولا يُغلق الشاشة', (tester) async {
      final port = FakeDeliveryPort(rejectWith: 'المسلَّم أكبر من المتبقي');
      final h = await pumpDeliveryForm(
        tester,
        port: port,
        initialInvoice: sampleInvoice(),
      );
      await enterDelivered(tester, 103, '4');
      await tester.tap(_approve());
      await tester.pumpAndSettle();
      expect(find.text('المسلَّم أكبر من المتبقي'), findsOneWidget);
      expect(h.saved, isEmpty);
    });
  });

  group('تسليم كل المتبقي', () {
    testWidgets('يملأ المتبقي في كلّ سطرٍ ثمّ يصفّر', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await tester.tap(find.byKey(const Key('delivery_note_deliver_all')));
      await tester.pumpAndSettle();
      // 5 + 10 + 15 + 1.4 أسطرٌ موجبة، والخامسُ متبقّيه صفر ⇒ 4 من 5.
      expect(
        _textOf(tester, 'delivery_note_items_count'),
        contains('4 من 5'),
      );
      expect(find.byKey(const Key('delivery_error_101')), findsNothing);
      expect(_enabled(tester, _approve()), isTrue);

      await tester.tap(find.byKey(const Key('delivery_note_deliver_all')));
      await tester.pumpAndSettle();
      expect(
        _textOf(tester, 'delivery_note_items_count'),
        contains('0 من 5'),
      );
    });
  });

  group('رقم الفاتورة إلزامي ويستدعي العميل والأصناف', () {
    testWidgets('بلا فاتورة: إطارٌ أحمر ونجمة، والإصدار معطّل', (
      tester,
    ) async {
      await pumpDeliveryForm(tester);
      final box = tester.widget<Container>(
        find
            .descendant(
              of: find.byKey(const Key('delivery_note_invoice_box')),
              matching: find.byType(Container),
            )
            .first,
      );
      final border = (box.decoration as BoxDecoration).border! as Border;
      expect(border.top.color, AppColors.error);
      expect(find.text(' *'), findsOneWidget);
      expect(_enabled(tester, _approve()), isFalse);
      expect(
        find.byKey(const Key('delivery_note_lines_empty')),
        findsOneWidget,
      );
    });

    testWidgets('البحثُ النصيّ ثمّ الاختيار يملأ العميل والأصناف', (
      tester,
    ) async {
      final h = await pumpDeliveryForm(tester);
      await tester.enterText(
        find.byKey(const Key('delivery_note_invoice_field')),
        'SI-00',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delivery_note_invoice_option_1')));
      await tester.pumpAndSettle();
      expect(_textOf(tester, 'delivery_note_party'), 'مؤسسة الرمال التجارية');
      expect(find.text('أرز بسمتي فاخر 5 كغم'), findsOneWidget);
      expect(_textOf(tester, 'delivery_remaining_101'), '5');
      expect(
        h.port.calls,
        containsAllInOrder(['searchInvoices', 'loadInvoice']),
      );
    });
  });

  group('لا أثرَ مخزنيّاً ولا ماليّاً', () {
    testWidgets('الإصدارُ ينادي طريقةً واحدة، ولا شيءَ سواها من المخزن', (
      tester,
    ) async {
      final h = await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await enterDelivered(tester, 103, '4');
      await tester.tap(_approve());
      await tester.pumpAndSettle();
      expect(h.port.calls.where((c) => c == 'issue'), hasLength(1));
      // `peekNoteNumber` غابت عن المسموح: لا رقمَ متوقَّعاً (قرار المالك)؛
      // و`loadNote` إعادةُ تحميلِ الإذن الصادر لتحديث الشرائح بعد الإصدار.
      const allowed = {'searchInvoices', 'loadInvoice', 'issue', 'loadNote'};
      expect(h.port.calls.toSet().difference(allowed), isEmpty);
      expect(
        h.port.issued!.lines
            .firstWhere((l) => l.invoiceItemId == 103)
            .deliveredNow,
        4,
      );
      expect(h.saved, hasLength(1));
    });

    test(
      'الواجهةُ المجرّدة طرائقُ إذنٍ بلا مخزنٍ ولا قيد، ولا الشاشةُ تستورد قاعدة',
      () {
        final port = File(
          'lib/domain/repositories/delivery_note_port.dart',
        ).readAsStringSync();
        final methods = RegExp(
          r'^\s+Future<[^;]+?>\s+(\w+)\(',
          multiLine: true,
        ).allMatches(port).map((m) => m.group(1)).toSet();
        expect(methods, {
          'searchInvoices',
          'loadInvoice',
          'peekNoteNumber',
          'listNotes',
          'issue',
          'previewPrint',
          // تحميلُ إذنٍ محفوظ وتأكيدُه وإلغاؤه — بلا أثرٍ مخزنيٍّ ولا ماليّ.
          'loadNote',
          'confirm',
          'cancel',
        });
        final code = port
            .split('\n')
            .where((l) => !l.trimLeft().startsWith('//'))
            .join('\n')
            .toLowerCase();
        for (final bad in [
          'stock',
          'inventory',
          'journal',
          'movement',
          'ledger',
        ]) {
          expect(code.contains(bad), isFalse, reason: 'الواجهة تذكر $bad');
        }
        for (final f in Directory(
          'lib/presentation/delivery_notes_picpos',
        ).listSync().whereType<File>()) {
          final lines = f.readAsLinesSync();
          // الاستيرادات فقط (التعليقاتُ تذكر `data/database` لتشرح المنع).
          for (final i in lines.where((l) => l.startsWith('import '))) {
            expect(i.contains('data/'), isFalse, reason: '${f.path}: $i');
            expect(i.contains('database'), isFalse, reason: '${f.path}: $i');
          }
          final code = lines.where((l) => !l.trimLeft().startsWith('//'));
          expect(code.any((l) => l.contains('adjustStock')), isFalse,
              reason: f.path);
        }
      },
    );

    testWidgets('المعاينةُ (إن دعمها المنفِّذ) لا تُصدِر شيئاً', (tester) async {
      final h = await pumpDeliveryForm(
        tester,
        port: FakeDeliveryPort(supportsPreview: true),
        initialInvoice: sampleInvoice(),
      );
      await tester.tap(find.byKey(const Key('delivery_note_preview')));
      await tester.pumpAndSettle();
      expect(h.port.calls, contains('previewPrint'));
      expect(h.port.calls.contains('issue'), isFalse);
    });

    testWidgets('منفِّذٌ بلا معاينةٍ ⇒ لا زرَّ معاينة', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      expect(find.byKey(const Key('delivery_note_preview')), findsNothing);
    });
  });

  group('المقاسات: عرض الحاوية ومقياس الخطّ', () {
    for (final width in [1366.0, 1166.0, 1024.0, 824.0]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('عرض $width وخطّ $scale بلا فيض', (tester) async {
          final overflows = <String>[];
          await pumpDeliveryForm(
            tester,
            width: width,
            textScale: scale,
            initialInvoice: sampleInvoice(),
            overflows: overflows,
          );
          await enterDelivered(tester, 102, '11'); // يُظهر رسالة الخطأ أيضاً
          expect(overflows, isEmpty, reason: overflows.join('\n'));
          expect(tester.takeException(), isNull);
          // الشريط السفليّ داخل النافذة وأزرارُه كلُّها ظاهرة.
          final bar = tester.getRect(
            find.byKey(const Key('delivery_note_bottom_bar')),
          );
          expect(bar.bottom, lessThanOrEqualTo(760.5));
          for (final k in const ['delivery_note_issue', 'delivery_note_back']) {
            final r = tester.getRect(find.byKey(Key(k)));
            expect(bar.contains(r.center), isTrue, reason: k);
            expect(r.height, greaterThanOrEqualTo(36 * 1.0 - .5), reason: k);
          }
        });
      }
    }

    for (final width in [1366.0, 824.0]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('الشريط السفلي يملأ عرض الحاوية $width بخط $scale', (
          tester,
        ) async {
          final overflows = <String>[];
          await pumpDeliveryForm(
            tester,
            width: width,
            textScale: scale,
            initialInvoice: sampleInvoice(),
            overflows: overflows,
          );
          final bar = find.byKey(const Key('delivery_note_bottom_bar'));
          expect(tester.renderObject<RenderBox>(bar).size.width, width);
          expect(tester.getBottomLeft(bar).dy, closeTo(760, .5));
          expect(overflows, isEmpty, reason: overflows.join('\n'));
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('عنوان التسليم حقلٌ متعدّد الأسطر يصل إلى الإصدار', (
      tester,
    ) async {
      final h = await pumpDeliveryForm(
        tester,
        initialInvoice: sampleInvoice(),
      );
      final field = tester.widget<TextField>(
        find.byKey(const Key('delivery_note_address')),
      );
      expect(field.maxLines, greaterThan(1));
      await tester.enterText(
        find.byKey(const Key('delivery_note_address')),
        'عمّان - شارع الجامعة\nبناية 5 - الطابق 2',
      );
      await tester.pump();
      await enterDelivered(tester, 102, '3');
      await tester.tap(_approve());
      await tester.pumpAndSettle();
      expect(
        h.port.issued?.deliveryAddress,
        'عمّان - شارع الجامعة\nبناية 5 - الطابق 2',
      );
      expect(h.port.issued?.notes, isEmpty, reason: 'لا دمجَ في الملاحظات');
    });

    testWidgets('الترويسة: ستّةُ أعمدةٍ عند 1166 وثلاثةٌ عند 824', (
      tester,
    ) async {
      await pumpDeliveryForm(
        tester,
        width: 1166,
        initialInvoice: sampleInvoice(),
      );
      var n = tester.getTopLeft(find.byKey(const Key('delivery_note_number')));
      var w = tester.getTopLeft(
        find.byKey(const Key('delivery_note_warehouse')),
      );
      expect((n.dy - w.dy).abs(), lessThan(1), reason: 'صفٌّ واحد');

      await pumpDeliveryForm(
        tester,
        width: 824,
        initialInvoice: sampleInvoice(),
      );
      n = tester.getTopLeft(find.byKey(const Key('delivery_note_number')));
      w = tester.getTopLeft(find.byKey(const Key('delivery_note_warehouse')));
      expect(w.dy, greaterThan(n.dy + 20), reason: 'صفّان');
    });

    testWidgets('عرضٌ ضيّق: الجدولُ يتمرّر أفقياً داخل بطاقته', (tester) async {
      await pumpDeliveryForm(
        tester,
        width: 824,
        textScale: 1.3,
        initialInvoice: sampleInvoice(),
      );
      expect(
        find.byKey(const Key('delivery_note_table_hscroll')),
        findsOneWidget,
      );
    });
  });

  group('RTL / LTR', () {
    testWidgets('RTL: الرقم يمين التاريخ والرجوع يمين الإصدار', (
      tester,
    ) async {
      await pumpDeliveryForm(
        tester,
        initialInvoice: sampleInvoice(),
        rtl: true,
      );
      expect(
        tester.getCenter(find.byKey(const Key('delivery_note_number'))).dx,
        greaterThan(
          tester.getCenter(find.byKey(const Key('delivery_note_date'))).dx,
        ),
      );
      expect(
        tester.getCenter(find.byKey(const Key('delivery_note_issue'))).dx,
        greaterThan(
          tester.getCenter(find.byKey(const Key('delivery_note_back'))).dx,
        ),
      );
    });

    testWidgets('LTR: تنعكس الأماكن ولا فيضَ', (tester) async {
      final overflows = <String>[];
      await pumpDeliveryForm(
        tester,
        initialInvoice: sampleInvoice(),
        rtl: false,
        overflows: overflows,
      );
      expect(overflows, isEmpty, reason: overflows.join('\n'));
      expect(
        tester.getCenter(find.byKey(const Key('delivery_note_number'))).dx,
        lessThan(
          tester.getCenter(find.byKey(const Key('delivery_note_date'))).dx,
        ),
      );
      expect(
        tester.getCenter(find.byKey(const Key('delivery_note_issue'))).dx,
        lessThan(
          tester.getCenter(find.byKey(const Key('delivery_note_back'))).dx,
        ),
      );
    });
  });

  group('حارسُ فقد البيانات', () {
    testWidgets('بلا بياناتٍ: الرجوع مباشرٌ', (tester) async {
      final registry = DirtyScreensRegistry();
      final h = await pumpDeliveryForm(tester, registry: registry);
      expect(registry.hasDirty(), isFalse);
      await tester.tap(find.byKey(const Key('delivery_note_back')));
      await tester.pumpAndSettle();
      expect(h.cancels, hasLength(1));
    });

    testWidgets('بعد اختيار فاتورةٍ: يسأل، «متابعة» تبقي و«تجاهل» تغادر', (
      tester,
    ) async {
      final registry = DirtyScreensRegistry();
      final h = await pumpDeliveryForm(
        tester,
        registry: registry,
        initialInvoice: sampleInvoice(),
      );
      expect(registry.hasDirty(), isTrue);

      await tester.tap(find.byKey(const Key('delivery_note_back')));
      await tester.pumpAndSettle();
      expect(find.text('تجاهل إذن التسليم؟'), findsOneWidget);
      await tester.tap(find.byKey(const Key('delivery_note_discard_stay')));
      await tester.pumpAndSettle();
      expect(h.cancels, isEmpty);

      await tester.tap(find.byKey(const Key('delivery_note_back')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delivery_note_discard_confirm')));
      await tester.pumpAndSettle();
      expect(h.cancels, hasLength(1));
    });

    testWidgets('Esc يسأل أيضاً، وبعد الإصدار لا شاشةَ متّسخة', (tester) async {
      final registry = DirtyScreensRegistry();
      final h = await pumpDeliveryForm(
        tester,
        registry: registry,
        initialInvoice: sampleInvoice(),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('تجاهل إذن التسليم؟'), findsOneWidget);
      await tester.tap(find.byKey(const Key('delivery_note_discard_stay')));
      await tester.pumpAndSettle();

      await enterDelivered(tester, 103, '4');
      await tester.tap(_approve());
      await tester.pumpAndSettle();
      expect(h.saved, hasLength(1));
      expect(registry.hasDirty(), isFalse);
    });

    testWidgets('مسحُ الفاتورة بعد إدخال كمّيّاتٍ يسأل', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await enterDelivered(tester, 103, '4');
      await tester.tap(find.byKey(const Key('delivery_note_invoice_clear')));
      await tester.pumpAndSettle();
      expect(find.text('تجاهل إذن التسليم؟'), findsOneWidget);
      await tester.tap(find.byKey(const Key('delivery_note_discard_confirm')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('delivery_note_lines_empty')),
        findsOneWidget,
      );
    });
  });
}
