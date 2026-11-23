// إذن التسليم — الجلسة A2 (ردّ الشركة الثاني، §05/§06): الأذونُ السابقةُ بتاريخها
// وحالتها (والمسودّةُ لا تُحتسب)، شارةُ حالة المستند، ملخّصُ أسباب تعطيل
// الاعتماد، رسالةُ النجاح، رفضُ التعارض، `clientRequestId` ثابتٌ للمسودّة،
// ومنعُ النقر المزدوج.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/delivery_note_draft.dart';

import '../helpers/delivery_note_harness.dart';
import '../helpers/real_cairo_font.dart';

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

Finder _approve() => find.byKey(const Key('delivery_note_approve'));

bool _approveEnabled(WidgetTester tester) =>
    tester.widget<ButtonStyleButton>(_approve()).onPressed != null;

/// إذنٌ محفوظٌ بحالةٍ معيّنة، يحمل كمّيّاتٍ موجبة.
DeliveryNoteDraft _savedNote(DeliveryNoteStatus status) {
  final d = DeliveryNoteDraft.forInvoice(sampleInvoice());
  return d.copyWith(
    status: status,
    noteId: 9,
    noteNumber: 'DO-0000874',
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
      // 1 و2 معتمدان، 3 مسودّة، 4 ملغى؛ و5 محذوفٌ فلا شريحةَ له.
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
      expect(_text(tester, 'delivery_note_prior_status_1'), 'معتمد');
      expect(_text(tester, 'delivery_note_prior_status_2'), 'معتمد');
      expect(_text(tester, 'delivery_note_prior_date_2'), '2026-11-12');
      expect(_text(tester, 'delivery_note_prior_status_3'), 'مسودة');
      expect(_text(tester, 'delivery_note_prior_status_4'), 'ملغى');
    });

    testWidgets('غيرُ المعتمد باهتٌ ومكتوبٌ «لا يُحتسب»، والمعتمدُ يُحتسب', (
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
      // والمسلَّمُ سابقاً لا يشمل المسودّةَ (3 كيس) ولا الملغى (2 عبوة).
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
  });

  group('شارةُ حالة المستند', () {
    testWidgets('إذنٌ جديد: مسودّة', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      expect(_text(tester, 'delivery_note_status_badge'), 'مسودة');
      expect(find.text('محوّل'), findsNothing);
    });

    for (final c in const [
      (DeliveryNoteStatus.draft, 'مسودة'),
      (DeliveryNoteStatus.approved, 'معتمد'),
      (DeliveryNoteStatus.cancelled, 'ملغى'),
    ]) {
      testWidgets('إذنٌ محفوظٌ ${c.$2}', (tester) async {
        await pumpDeliveryForm(tester, initialNote: _savedNote(c.$1));
        expect(_text(tester, 'delivery_note_status_badge'), c.$2);
        // الرقمُ الحقيقيُّ بعد الحفظ.
        expect(_text(tester, 'delivery_note_number'), 'DO-0000874');
        final editable = c.$1 == DeliveryNoteStatus.draft;
        final field = tester.widget<TextField>(
          find.byKey(const Key('delivery_delivered_101')),
        );
        expect(field.enabled, editable);
        if (!editable) {
          // لا اعتمادٌ مكرَّر، وسببُه مكتوبٌ نصّاً.
          expect(_approveEnabled(tester), isFalse);
          expect(
            _text(tester, 'delivery_note_approve_reasons'),
            contains('ليس مسودة'),
          );
        }
      });
    }
  });

  group('ملخّصُ أسباب تعطيل الاعتماد', () {
    testWidgets('بلا فاتورة: سببٌ نصّيٌّ بجوار الزرّ', (tester) async {
      await pumpDeliveryForm(tester);
      expect(_approveEnabled(tester), isFalse);
      expect(
        _text(tester, 'delivery_note_approve_reasons'),
        contains('اختر رقم الفاتورة أولاً'),
      );
    });

    testWidgets('بلا سطرٍ موجب: السببُ نصّاً والحفظُ مسودّةً متاح', (
      tester,
    ) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      expect(_approveEnabled(tester), isFalse);
      expect(
        _text(tester, 'delivery_note_approve_reasons'),
        contains('أدخل كميةً مسلَّمةً موجبةً'),
      );
      await enterDelivered(tester, 103, '4');
      expect(_approveEnabled(tester), isTrue);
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

    testWidgets('بلا صلاحية اعتماد: السببُ نصّاً', (tester) async {
      await pumpDeliveryForm(
        tester,
        initialInvoice: sampleInvoice(),
        canApprove: false,
      );
      await enterDelivered(tester, 103, '4');
      expect(_approveEnabled(tester), isFalse);
      expect(
        _text(tester, 'delivery_note_approve_reasons'),
        contains('صلاحية'),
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
          matching: find.textContaining('أدخل كميةً مسلَّمةً موجبةً'),
        ),
        findsOneWidget,
      );
      expect(h.port.calls.contains('saveAndApprove'), isFalse);
    });
  });

  group('رسالةُ النجاح', () {
    testWidgets('بعد الاعتماد: رسالةٌ برقم الإذن الحقيقيّ ويُقفل التحرير', (
      tester,
    ) async {
      final h = await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await enterDelivered(tester, 103, '4');
      await tester.tap(_approve());
      await tester.pumpAndSettle();
      expect(find.textContaining('تم اعتماد إذن التسليم'), findsOneWidget);
      expect(find.textContaining('DO-0000874'), findsWidgets);
      expect(h.saved, hasLength(1));
      // الرقمُ يظهر بعد الحفظ فقط، والحالةُ معتمد فلا اعتمادَ ثانٍ.
      expect(_text(tester, 'delivery_note_number'), 'DO-0000874');
      expect(_text(tester, 'delivery_note_status_badge'), 'معتمد');
      expect(_approveEnabled(tester), isFalse);
    });

    testWidgets('بعد حفظ المسودّة: رسالةُ حفظ', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await tester.tap(find.byKey(const Key('delivery_note_save_draft')));
      await tester.pumpAndSettle();
      expect(find.textContaining('تم حفظ إذن التسليم'), findsOneWidget);
      expect(_text(tester, 'delivery_note_status_badge'), 'مسودة');
    });
  });

  group('رفضُ التعارض', () {
    testWidgets('المتبقي يُحدَّث من المنفِّذ ويبقى المُدخَل والرسالةُ ظاهرة', (
      tester,
    ) async {
      // بعد فتح الإذن اعتمد موظفٌ آخرُ 3 كيس من السطر 101 ⇒ المتبقي 2.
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
          DeliveryPriorEntry(
            noteId: 6,
            noteNumber: 'DO-0000106',
            status: DeliveryNoteStatus.approved,
            invoiceItemId: 101,
            deliveredQty: 3,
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

      await tester.tap(_approve());
      await tester.pumpAndSettle();

      // أُعيد التحميلُ من المنفِّذ فتحدّث المتبقي (5 − 3 = 2) والمسلَّمُ سابقاً.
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
      expect(_approveEnabled(tester), isFalse);
      expect(h.saved, isEmpty);

      // يصحّح المستخدمُ فيُعتمد، بمفتاحِ طلبٍ جديدٍ (الرفضُ قاطعٌ لا مجهولُ النتيجة).
      await enterDelivered(tester, 101, '2');
      expect(
        find.byKey(const Key('delivery_note_conflict_banner')),
        findsNothing,
      );
      await tester.tap(_approve());
      await tester.pumpAndSettle();
      expect(h.saved, hasLength(1));
      expect(port.approveRequestIds, hasLength(2));
      expect(port.approveRequestIds[0], isNot(port.approveRequestIds[1]));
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
      await tester.tap(_approve());
      await tester.pumpAndSettle();
      expect(h.saved, isEmpty, reason: 'فشل الشبكة ⇒ لم يُحفَظ');
      expect(find.textContaining('تعذّر حفظ إذن التسليم'), findsOneWidget);
      expect(_approveEnabled(tester), isTrue, reason: 'يُعاد التمكين للمحاولة');

      await tester.tap(_approve());
      await tester.pumpAndSettle();
      expect(h.saved, hasLength(1));
      expect(port.approveRequestIds, hasLength(2));
      expect(port.approveRequestIds[0], isNotEmpty);
      expect(port.approveRequestIds[0], port.approveRequestIds[1]);
    });

    testWidgets('النقرُ المزدوج على «حفظ واعتماد» ⇒ نداءٌ واحدٌ للمنفِّذ', (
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
      await tester.tap(_approve());
      await tester.tap(_approve());
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();
      expect(port.calls.where((c) => c == 'saveAndApprove'), hasLength(1));
      expect(h.saved, hasLength(1));
    });

    test('المسودّةُ تحمل مفتاحاً ثابتاً يبقى بين النسخ ومفاتيحُ مسودّاتٍ مختلفة', () {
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
