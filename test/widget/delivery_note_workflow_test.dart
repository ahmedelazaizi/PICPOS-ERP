// إذن التسليم (schema 201 §2) — الأذونُ السابقةُ بتاريخها وحالتها (المسلَّمُ والمفتوحُ
// يحجزان كميتَهما والملغى لا)، شارةُ حالة المستند (حالتان فقط والإلغاءُ علامة)،
// **قفلُ كلّ شيءٍ بعد الإصدار**، تقدّمُ التسليم، ملخّصُ أسباب تعطيل الإصدار،
// التأكيدُ، **الإلغاءُ بسببٍ إلزاميّ**، رفضُ التعارض، `clientRequestId` ثابتٌ،
// ومنعُ النقر المزدوج.
//
// حُذف من النسخة السابقة (بدليل §2 الذي أزال «ثلاث حالات + prep_status»):
// اختبارُ شارة «مسودة/معتمد» و«حفظ مسودّة» وحقل «حالة التجهيز» — لا مسودّاتٍ في
// الإذن: يُصدَر مباشرةً (`not_delivered`) ثم يُؤكَّد (`delivered`).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/delivery_note_draft.dart';

import '../helpers/delivery_note_harness.dart';
import '../helpers/real_cairo_font.dart';

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

Finder _issue() => find.byKey(const Key('delivery_note_issue'));
Finder _confirm() => find.byKey(const Key('delivery_note_confirm'));
Finder _cancel() => find.byKey(const Key('delivery_note_cancel'));

bool _enabled(WidgetTester tester, Finder f) =>
    tester.widget<ButtonStyleButton>(f).onPressed != null;

bool _issueEnabled(WidgetTester tester) => _enabled(tester, _issue());

/// إذنٌ صادرٌ بحالةٍ معيّنة، يحمل كمّيّاتٍ موجبة.
DeliveryNoteDraft _savedNote({
  DeliveryNoteStatus status = DeliveryNoteStatus.notDelivered,
  bool cancelled = false,
  String? reason,
}) {
  final d = DeliveryNoteDraft.forInvoice(sampleInvoice());
  return d.copyWith(
    status: status,
    cancelled: cancelled,
    cancelReason: reason,
    noteId: 9,
    noteNumber: 'DO-0000874',
    deliveryAddress: 'عنوان محفوظ',
    notes: 'ملاحظة محفوظة',
    lines: [
      for (final l in d.lines)
        l.copyWith(deliveredNow: l.invoiceItemId == 101 ? 5 : 0),
    ],
  );
}

void main() {
  setUpAll(loadRealCairoFont);

  group('الأذونُ السابقة: رقمٌ وتاريخٌ وحالة', () {
    testWidgets('شريحةٌ لكلّ إذنٍ غيرِ محذوف بتاريخها وحالتها', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      // 1 مسلَّم، 2 مفتوح، 3 و4 ملغيان؛ و5 محذوفٌ فلا شريحةَ له.
      for (final id in [1, 2, 3, 4]) {
        expect(
          find.byKey(Key('delivery_note_prior_chip_$id')),
          findsOneWidget,
          reason: 'إذن $id',
        );
      }
      expect(find.byKey(const Key('delivery_note_prior_chip_5')), findsNothing);
      expect(find.textContaining('DO-0000105'), findsNothing);

      expect(_text(tester, 'delivery_note_prior_number_1'), 'DO-0000101');
      expect(_text(tester, 'delivery_note_prior_date_1'), '2026-11-11');
      expect(_text(tester, 'delivery_note_prior_status_1'), 'تم التسليم');
      expect(_text(tester, 'delivery_note_prior_status_2'), 'لم يتم التسليم');
      expect(_text(tester, 'delivery_note_prior_date_2'), '2026-11-12');
      expect(_text(tester, 'delivery_note_prior_status_3'), 'ملغى');
      expect(_text(tester, 'delivery_note_prior_status_4'), 'ملغى');
    });

    testWidgets('الملغى باهتٌ ومكتوبٌ «لا يُحتسب»؛ والمسلَّمُ والمفتوحُ يُحتسبان', (
      tester,
    ) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      for (final id in [3, 4]) {
        expect(_text(tester, 'delivery_note_prior_uncounted_$id'), 'لا يُحتسب');
        final dim = tester.widget<Opacity>(
          find.byKey(Key('delivery_note_prior_dim_$id')),
        );
        expect(dim.opacity, lessThan(1), reason: 'إذن $id');
      }
      for (final id in [1, 2]) {
        expect(
          find.byKey(Key('delivery_note_prior_uncounted_$id')),
          findsNothing,
        );
        final dim = tester.widget<Opacity>(
          find.byKey(Key('delivery_note_prior_dim_$id')),
        );
        expect(dim.opacity, 1);
      }
      // المحسوبُ على الأذون: المسلَّمُ 8 + المفتوحُ 7 = 15 (والملغى 3 لا يُحسب).
      expect(_text(tester, 'delivery_prior_101'), '15');
      expect(_text(tester, 'delivery_prior_103'), '0');
    });

    testWidgets('النقر على الشريحة يطلب فتحَ الإذن', (tester) async {
      final h = await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await tester.tap(find.byKey(const Key('delivery_note_prior_chip_2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delivery_note_prior_chip_3')));
      await tester.pumpAndSettle();
      expect(h.opened, [2, 3]);
    });

    testWidgets('تقدّمُ التسليم للفاتورة: رقمٌ مشتقٌّ من المؤكَّد وحدَه', (
      tester,
    ) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      // 101: 8/20، 102: 12/30، 103: 0/15، 104: 1.1/2.5، 105: 0/20 (المفتوحُ لا يُحتسب مسلَّماً)
      // المتوسّط = (0.4 + 0.4 + 0 + 0.44 + 0) / 5 = 0.248 ⇒ 25%.
      expect(_text(tester, 'delivery_note_progress'), '25%');
    });
  });

  group('شارةُ حالة المستند: حالتان والإلغاءُ علامة', () {
    testWidgets('إذنٌ جديد: لم يتم التسليم', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      expect(_text(tester, 'delivery_note_status_badge'), 'لم يتم التسليم');
      expect(find.text('مسودة'), findsNothing);
      expect(find.text('معتمد'), findsNothing);
    });

    for (final c in const [
      (DeliveryNoteStatus.notDelivered, false, 'لم يتم التسليم'),
      (DeliveryNoteStatus.delivered, false, 'تم التسليم'),
      (DeliveryNoteStatus.notDelivered, true, 'ملغى'),
    ]) {
      testWidgets('إذنٌ صادرٌ ${c.$3}: كلُّ شيءٍ مقفل', (tester) async {
        await pumpDeliveryForm(
          tester,
          initialNote: _savedNote(
            status: c.$1,
            cancelled: c.$2,
            reason: c.$2 ? 'خطأ' : null,
          ),
        );
        expect(_text(tester, 'delivery_note_status_badge'), c.$3);
        // الرقمُ الحقيقيُّ بعد الإصدار.
        expect(_text(tester, 'delivery_note_number'), 'DO-0000874');
        // لا تعديلَ بعد الإصدار: الكمياتُ والعنوانُ والملاحظاتُ والمندوبُ
        // والفاتورةُ والتاريخُ والتبديلُ كلُّها مقفلة.
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('delivery_delivered_101')))
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('delivery_note_address')))
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('delivery_note_notes')))
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<DropdownButton<int?>>(find.byKey(const Key('delivery_note_rep')))
              .onChanged,
          isNull,
        );
        expect(
          find.byKey(const Key('delivery_note_invoice_clear')),
          findsNothing,
        );
        expect(
          tester.widget<Switch>(find.byKey(const Key('delivery_note_deliver_all'))).onChanged,
          isNull,
        );
        expect(_issue(), findsNothing, reason: 'لا إصدارَ ثانٍ');
        expect(find.byKey(const Key('delivery_note_prep')), findsNothing,
            reason: 'لا حالةَ تجهيز (prep_status) في §2');
      });
    }

    testWidgets('الإلغاء: السببُ ظاهرٌ والحالةُ تبقى «لم يتم» ولا أزرار', (
      tester,
    ) async {
      await pumpDeliveryForm(
        tester,
        initialNote: _savedNote(cancelled: true, reason: 'كمية خاطئة'),
      );
      expect(
        _text(tester, 'delivery_note_cancelled_text'),
        contains('كمية خاطئة'),
      );
      expect(_confirm(), findsNothing);
      expect(_cancel(), findsNothing);
    });

    testWidgets('المسلَّم: إعلانُ التسليم ولا تأكيدَ ولا إلغاء', (tester) async {
      await pumpDeliveryForm(
        tester,
        initialNote: _savedNote(status: DeliveryNoteStatus.delivered),
      );
      expect(find.byKey(const Key('delivery_note_delivered_text')), findsOneWidget);
      expect(_confirm(), findsNothing);
      expect(_cancel(), findsNothing, reason: 'المسلَّم لا يُلغى');
    });
  });

  group('ملخّصُ أسباب تعطيل الإصدار', () {
    testWidgets('بلا فاتورة: سببٌ نصّيٌّ بجوار الزرّ', (tester) async {
      await pumpDeliveryForm(tester);
      expect(_issueEnabled(tester), isFalse);
      expect(
        _text(tester, 'delivery_note_approve_reasons'),
        contains('اختر رقم الفاتورة أولاً'),
      );
    });

    testWidgets('بلا سطرٍ موجب: السببُ نصّاً', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      expect(_issueEnabled(tester), isFalse);
      expect(
        _text(tester, 'delivery_note_approve_reasons'),
        contains('أدخل كميةً موجبةً'),
      );
      await enterDelivered(tester, 103, '4');
      expect(_issueEnabled(tester), isTrue);
      expect(find.byKey(const Key('delivery_note_approve_reasons')), findsNothing);
    });

    testWidgets('كميةٌ مخالفة: «صحّح الكميات» نصّاً', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await enterDelivered(tester, 103, '99');
      expect(
        _text(tester, 'delivery_note_approve_reasons'),
        contains('صحّح الكميات'),
      );
    });

    testWidgets('بلا صلاحية إصدار: السببُ نصّاً', (tester) async {
      await pumpDeliveryForm(
        tester,
        initialInvoice: sampleInvoice(),
        canIssue: false,
      );
      await enterDelivered(tester, 103, '4');
      expect(_issueEnabled(tester), isFalse);
      expect(
        _text(tester, 'delivery_note_approve_reasons'),
        contains('صلاحية إصدار'),
      );
    });

    testWidgets('F9 والزرُّ معطَّل يعرض الأسبابَ ولا ينادي المنفِّذ', (
      tester,
    ) async {
      final h = await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.textContaining('أدخل كميةً موجبةً'),
        ),
        findsOneWidget,
      );
      expect(h.port.calls.contains('issue'), isFalse);
    });
  });

  group('رسالةُ النجاح والقفلُ بعد الإصدار', () {
    testWidgets('بعد الإصدار: رسالةٌ برقم الإذن الحقيقيّ ويُقفل كلُّ شيء', (
      tester,
    ) async {
      final h = await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await enterDelivered(tester, 103, '4');
      await tester.tap(_issue());
      await tester.pumpAndSettle();
      expect(find.textContaining('تم إصدار إذن التسليم'), findsOneWidget);
      expect(find.textContaining('DO-0000874'), findsWidgets);
      expect(h.saved, hasLength(1));
      // الرقمُ يظهر بعد الإصدار فقط، والحالةُ «لم يتم» ولا إصدارَ ثانٍ.
      expect(_text(tester, 'delivery_note_number'), 'DO-0000874');
      expect(_text(tester, 'delivery_note_status_badge'), 'لم يتم التسليم');
      expect(_issue(), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('delivery_delivered_103')))
            .enabled,
        isFalse,
        reason: 'لا تعديلَ بعد الإصدار',
      );
      // ويظهر الآن التأكيدُ والإلغاءُ لغير المسلَّم.
      expect(_confirm(), findsOneWidget);
      expect(_cancel(), findsOneWidget);
    });
  });

  group('تأكيد التسليم', () {
    testWidgets('يؤكّد ويُحدّث الحالةَ ويخفي التأكيدَ والإلغاء', (tester) async {
      final h = await pumpDeliveryForm(tester, initialNote: _savedNote());
      expect(_enabled(tester, _confirm()), isTrue);
      await tester.tap(_confirm());
      await tester.pumpAndSettle();
      expect(h.port.confirmed, [9]);
      expect(find.textContaining('تم تأكيد تسليم الإذن'), findsOneWidget);
      expect(_text(tester, 'delivery_note_status_badge'), 'تم التسليم');
      expect(_confirm(), findsNothing);
      expect(_cancel(), findsNothing, reason: 'المسلَّم لا يُلغى');
      expect(find.byKey(const Key('delivery_note_delivered_box')), findsOneWidget);
      expect(h.saved, hasLength(1));
    });

    testWidgets('بلا صلاحية تأكيد: الزرُّ معطَّلٌ وسببُه نصّاً', (tester) async {
      final h = await pumpDeliveryForm(
        tester,
        initialNote: _savedNote(),
        canConfirm: false,
      );
      expect(_enabled(tester, _confirm()), isFalse);
      expect(find.text('لا تملك صلاحية تأكيد تسليم الإذن'), findsOneWidget);
      expect(h.port.confirmed, isEmpty);
    });

    testWidgets('رفضُ التأكيد بتعارض (مرتجعٌ بعد الإصدار): يبقى «لم يتم» وتظهر الرسالة',
        (tester) async {
      final port = FakeDeliveryPort(notes: {9: _savedNote()})
        ..confirmConflict = 'تغيّر المتبقي منذ الإصدار — ألغِ الإذن وأعد إصداره';
      final h = await pumpDeliveryForm(
        tester,
        port: port,
        initialNote: _savedNote(),
      );
      await tester.tap(_confirm());
      await tester.pumpAndSettle();
      expect(_text(tester, 'delivery_note_conflict_banner'),
          contains('ألغِ الإذن وأعد إصداره'));
      expect(_text(tester, 'delivery_note_status_badge'), 'لم يتم التسليم');
      expect(h.port.confirmed, isEmpty);
      expect(_cancel(), findsOneWidget, reason: 'الحلُّ المنصوص: الإلغاء');
      expect(h.port.calls, contains('loadNote'), reason: 'أُعيد تحميلُ الإذن');
    });
  });

  group('الإلغاء بسببٍ إلزاميّ', () {
    testWidgets('الحوارُ لا يقبل سبباً فارغاً، ثم يلغي بالسبب', (tester) async {
      final h = await pumpDeliveryForm(tester, initialNote: _savedNote());
      await tester.tap(_cancel());
      await tester.pumpAndSettle();
      final submit = find.byKey(const Key('delivery_note_cancel_submit'));
      expect(tester.widget<FilledButton>(submit).onPressed, isNull,
          reason: 'السببُ إلزامي');
      await tester.enterText(
          find.byKey(const Key('delivery_note_cancel_reason')), '   ');
      await tester.pump();
      expect(tester.widget<FilledButton>(submit).onPressed, isNull,
          reason: 'مسافاتٌ فقط');
      await tester.enterText(
          find.byKey(const Key('delivery_note_cancel_reason')), 'كمية خاطئة');
      await tester.pump();
      expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(h.port.cancelled, [(9, 'كمية خاطئة')]);
      expect(_text(tester, 'delivery_note_status_badge'), 'ملغى');
      expect(_text(tester, 'delivery_note_cancelled_text'),
          contains('كمية خاطئة'));
      expect(_confirm(), findsNothing);
      expect(_cancel(), findsNothing);
      expect(h.saved, hasLength(1));
    });

    testWidgets('التراجع لا يلغي شيئاً', (tester) async {
      final h = await pumpDeliveryForm(tester, initialNote: _savedNote());
      await tester.tap(_cancel());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delivery_note_cancel_dismiss')));
      await tester.pumpAndSettle();
      expect(h.port.cancelled, isEmpty);
      expect(_text(tester, 'delivery_note_status_badge'), 'لم يتم التسليم');
    });

    testWidgets('بلا صلاحية إلغاء: الزرُّ معطَّلٌ وسببُه نصّاً', (tester) async {
      await pumpDeliveryForm(
        tester,
        initialNote: _savedNote(),
        canCancel: false,
      );
      expect(_enabled(tester, _cancel()), isFalse);
      expect(find.text('لا تملك صلاحية إلغاء إذن التسليم'), findsOneWidget);
    });
  });

  group('رفضُ التعارض عند الإصدار', () {
    testWidgets('المتبقي يُحدَّث من المنفِّذ ويبقى المُدخَل والرسالةُ ظاهرة', (
      tester,
    ) async {
      // بعد فتح الإذن صدر إذنٌ آخرُ بـ3 كيس من السطر 101 ⇒ المتبقي 2.
      final changed = sampleInvoice();
      final after = DeliveryInvoiceInfo(
        invoiceId: changed.invoiceId,
        invoiceNumber: changed.invoiceNumber,
        invoiceDate: changed.invoiceDate,
        total: changed.total,
        partyId: changed.partyId,
        partyName: changed.partyName,
        warehouseId: changed.warehouseId,
        warehouseName: changed.warehouseName,
        repEmployeeId: changed.repEmployeeId,
        lines: changed.lines,
        returnedBaseByProduct: changed.returnedBaseByProduct,
        priorEntries: [
          ...changed.priorEntries,
          const DeliveryPriorEntry(
            noteId: 6,
            noteNumber: 'DO-0000106',
            status: DeliveryNoteStatus.notDelivered,
            invoiceItemId: 101,
            qty: 3,
          ),
        ],
      );
      final port = FakeDeliveryPort(
        conflictOnce: true,
        afterConflict: {1: after},
      );
      final h = await pumpDeliveryForm(
        tester,
        port: port,
        initialInvoice: sampleInvoice(),
      );
      await enterDelivered(tester, 101, '5');
      await enterDelivered(tester, 103, '4');
      expect(_text(tester, 'delivery_remaining_101'), '5');

      await tester.tap(_issue());
      await tester.pumpAndSettle();

      // أُعيد التحميلُ من المنفِّذ فتحدّث المتبقي (5 − 3 = 2) والمحسوبُ على الأذون.
      expect(port.calls.where((c) => c == 'loadInvoice'), hasLength(1));
      expect(_text(tester, 'delivery_prior_101'), '18');
      expect(_text(tester, 'delivery_remaining_101'), '2');
      // ما أدخله المستخدمُ بقي (5 على 101 و4 على 103) والزائدُ يُعلَّم.
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('delivery_delivered_101')))
            .controller!
            .text,
        '5',
      );
      expect(_text(tester, 'delivery_error_101'), 'أكبر من المتبقي (2)');
      expect(find.byKey(const Key('delivery_error_103')), findsNothing);
      // رسالةُ التعارض ظاهرةٌ في الصفحة (لا لحظيّةً فقط).
      expect(
        _text(tester, 'delivery_note_conflict_banner'),
        contains('تغيّر المتبقي'),
      );
      // والرسالةُ داخل الشاشة فعلاً (أعلى الصفحة) لا خارجَها.
      final banner = tester.getRect(
        find.byKey(const Key('delivery_note_conflict_banner')),
      );
      expect(banner.top, greaterThanOrEqualTo(0));
      expect(banner.bottom, lessThanOrEqualTo(tester.view.physicalSize.height));
      expect(_issueEnabled(tester), isFalse);
      expect(h.saved, isEmpty);

      // يصحّح المستخدمُ فيُصدَر، بمفتاحِ طلبٍ جديدٍ (الرفضُ قاطعٌ لا مجهولُ النتيجة).
      await enterDelivered(tester, 101, '2');
      expect(
        find.byKey(const Key('delivery_note_conflict_banner')),
        findsNothing,
      );
      await tester.tap(_issue());
      await tester.pumpAndSettle();
      expect(h.saved, hasLength(1));
      expect(port.issueRequestIds, hasLength(2));
      expect(port.issueRequestIds[0], isNot(port.issueRequestIds[1]));
    });
  });

  group('clientRequestId ومنعُ التكرار', () {
    testWidgets('إعادةُ المحاولة بعد فشل الشبكة ⇒ المفتاحُ نفسُه', (
      tester,
    ) async {
      final port = FakeDeliveryPort(networkFailures: 1);
      final h = await pumpDeliveryForm(
        tester,
        port: port,
        initialInvoice: sampleInvoice(),
      );
      await enterDelivered(tester, 103, '4');
      await tester.tap(_issue());
      await tester.pumpAndSettle();
      expect(h.saved, isEmpty, reason: 'فشل الشبكة ⇒ لم يُصدَر');
      expect(find.textContaining('تعذّر إصدار إذن التسليم'), findsOneWidget);
      expect(_issueEnabled(tester), isTrue, reason: 'يُعاد التمكين للمحاولة');

      await tester.tap(_issue());
      await tester.pumpAndSettle();
      expect(h.saved, hasLength(1));
      expect(port.issueRequestIds, hasLength(2));
      expect(port.issueRequestIds[0], isNotEmpty);
      expect(port.issueRequestIds[0], port.issueRequestIds[1]);
    });

    testWidgets('النقرُ المزدوج على «إصدار الإذن» ⇒ نداءٌ واحدٌ للمنفِّذ', (
      tester,
    ) async {
      final gate = Completer<void>();
      final port = FakeDeliveryPort(gate: gate);
      final h = await pumpDeliveryForm(
        tester,
        port: port,
        initialInvoice: sampleInvoice(),
      );
      await enterDelivered(tester, 103, '4');
      // نقرتان قبل أن يُعاد البناء، ثمّ F9 أيضاً.
      await tester.tap(_issue());
      await tester.tap(_issue());
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(port.calls.where((c) => c == 'issue'), hasLength(1));
      expect(h.saved, hasLength(1));
    });

    test('الإذنُ يحمل مفتاحاً ثابتاً يبقى بين النسخ ومفاتيحُ مختلفة', () {
      final a = DeliveryNoteDraft(clientRequestId: newDeliveryRequestId());
      final b = DeliveryNoteDraft(clientRequestId: newDeliveryRequestId());
      expect(a.clientRequestId, isNotEmpty);
      expect(a.clientRequestId, isNot(b.clientRequestId));
      expect(a.copyWith(notes: 'x').clientRequestId, a.clientRequestId);
      expect(
        a.copyWith(clientRequestId: 'k2').clientRequestId,
        'k2',
      );
    });
  });
}
