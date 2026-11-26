// حسابُ سند التسليم النقيّ (schema 201 §2) — أرقامٌ كاملة: كمّياتٌ كسرية، مرتجعٌ
// جزئي، عدّةُ أذون (المسلَّمُ والمفتوحُ يحجزان كميتَهما والملغى لا)، تجاوزُ
// المتبقي، تقدّمُ التسليم، وحالتان فقط (والإلغاءُ علامةٌ لا حالة).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/delivery_note_draft.dart';

DeliveryInvoiceLineInfo _line(
  int id, {
  int product = 1,
  double qty = 10,
  double qib = 1,
  int sort = 0,
  double total = 0,
}) => DeliveryInvoiceLineInfo(
  lineTotal: total,
  invoiceItemId: id,
  productId: product,
  productName: 'صنف $id',
  quantity: qty,
  quantityInBase: qib,
  sortOrder: sort,
);

DeliveryPriorEntry _prior(
  int noteId,
  int item,
  double qty, {
  DeliveryNoteStatus status = DeliveryNoteStatus.delivered,
  bool cancelled = false,
  bool deleted = false,
}) => DeliveryPriorEntry(
  noteId: noteId,
  noteNumber: 'DO-000$noteId',
  status: status,
  invoiceItemId: item,
  qty: qty,
  cancelled: cancelled,
  deleted: deleted,
);

DeliveryInvoiceInfo _invoice({
  required List<DeliveryInvoiceLineInfo> lines,
  Map<int, double> returned = const {},
  List<DeliveryPriorEntry> prior = const [],
  bool voided = false,
  bool isReturn = false,
}) => DeliveryInvoiceInfo(
  invoiceId: 1,
  invoiceNumber: 'SI-0002567',
  lines: lines,
  returnedBaseByProduct: returned,
  priorEntries: prior,
  voided: voided,
  isReturn: isReturn,
);

void main() {
  group('المطلوب = كمية السطر − المرتجع', () {
    test('بلا مرتجع: المطلوب كمية السطر', () {
      expect(deliveryOrderedQty(invoiceQty: 30, returnedQty: 0), 30);
    });

    test('مرتجعٌ جزئيٌّ وكميةٌ كسرية: 2.5 − 0.75 = 1.75', () {
      expect(deliveryOrderedQty(invoiceQty: 2.5, returnedQty: 0.75), 1.75);
    });

    test('مرتجعٌ كامل ⇒ صفر، ولا يصير سالباً', () {
      expect(deliveryOrderedQty(invoiceQty: 4, returnedQty: 4), 0);
      expect(deliveryOrderedQty(invoiceQty: 4, returnedQty: 5), 0);
    });
  });

  group('تخصيص المرتجع على الأسطر (بالصنف وبالوحدة الأساسية)', () {
    test('يُوزَّع على أسطر الصنف بترتيب sort_order', () {
      // سطران لصنفٍ واحد: 10 ثم 5. مرتجع أساسي 12 ⇒ الأول 10 والثاني 2.
      final lines = [_line(11, qty: 5, sort: 1), _line(10, qty: 10, sort: 0)];
      final r = allocateReturnedToLines(lines, {1: 12});
      expect(r[10], 10);
      expect(r[11], 2);
    });

    test('يُقسم على quantity_in_base: كرتونة = 12 قطعة', () {
      // 3 كراتين = 36 قطعة، مرتجع 18 قطعة ⇒ 1.5 كرتونة، فالمطلوب 1.5.
      final lines = [_line(20, qty: 3, qib: 12)];
      final r = allocateReturnedToLines(lines, {1: 18});
      expect(r[20], 1.5);
      expect(deliveryOrderedQty(invoiceQty: 3, returnedQty: r[20]!), 1.5);
    });

    test('صنفان مستقلان: مرتجعُ أحدهما لا يمسّ الآخر', () {
      final lines = [
        _line(1, product: 1, qty: 10),
        _line(2, product: 2, qty: 8),
      ];
      final r = allocateReturnedToLines(lines, {2: 3});
      expect(r[1], 0);
      expect(r[2], 3);
    });

    test('مرتجعٌ يزيد على كلّ الأسطر لا يتجاوز كمّياتها', () {
      final lines = [_line(1, qty: 4), _line(2, qty: 6, sort: 1)];
      final r = allocateReturnedToLines(lines, {1: 100});
      expect(r[1], 4);
      expect(r[2], 6);
    });
  });

  group('المحسوب على الأذون: غير الملغاة وغير المحذوفة (مسلَّمةً ومفتوحةً)', () {
    test('عدّةُ أذونٍ تُجمع: 20 + 5 = 25', () {
      final e = [_prior(1, 7, 20), _prior(2, 7, 5)];
      expect(deliveryPreviouslyDelivered(7, e), 25);
    });

    test('المفتوحُ (لم يتم التسليم) يحجز كميتَه؛ والملغى والمحذوف لا يُحسبان', () {
      final e = [
        _prior(1, 7, 20),
        _prior(2, 7, 3, status: DeliveryNoteStatus.notDelivered),
        _prior(3, 7, 4, cancelled: true),
        _prior(5, 7, 6, status: DeliveryNoteStatus.notDelivered, cancelled: true),
        _prior(4, 7, 2, deleted: true),
      ];
      expect(deliveryPreviouslyDelivered(7, e), 23);
    });

    test('لا يختلط سطرٌ بسطر', () {
      final e = [_prior(1, 7, 20), _prior(1, 8, 9)];
      expect(deliveryPreviouslyDelivered(8, e), 9);
    });

    test('كسورٌ بلا ضجيج عائم: 0.1 + 0.2 = 0.3 تماماً', () {
      final e = [_prior(1, 7, 0.1), _prior(2, 7, 0.2)];
      expect(deliveryPreviouslyDelivered(7, e), 0.3);
    });

    test('استثناءُ إذنٍ بعينه', () {
      final e = [_prior(1, 7, 20), _prior(2, 7, 5)];
      expect(deliveryPreviouslyDelivered(7, e, excludeNoteId: 2), 20);
    });
  });

  group('المتبقي = max(0, المطلوب − المحسوب على الأذون)', () {
    test('30 مطلوب و25 مسلَّم ⇒ 5 برتقالي', () {
      expect(deliveryRemaining(ordered: 30, previouslyDelivered: 25), 5);
      expect(deliveryRemainingTone(5), DeliveryRemainingTone.pending);
    });

    test('تسليمٌ كامل ⇒ 0 أخضر', () {
      expect(deliveryRemaining(ordered: 20, previouslyDelivered: 20), 0);
      expect(deliveryRemainingTone(0), DeliveryRemainingTone.done);
    });

    test('مرتجعٌ بعد تسليم: الخام −2 والمتبقي 0 وتنبيهٌ أحمر', () {
      final raw = deliveryRemainingRaw(ordered: 8, previouslyDelivered: 10);
      expect(raw, -2);
      expect(deliveryRemaining(ordered: 8, previouslyDelivered: 10), 0);
      expect(deliveryRemainingTone(raw), DeliveryRemainingTone.over);
    });

    test('كسورٌ: 2.5 − 1.1 = 1.4', () {
      expect(deliveryRemaining(ordered: 2.5, previouslyDelivered: 1.1), 1.4);
    });
  });

  group('التحقق: المسلَّم ≤ المتبقي', () {
    test('يساوي المتبقي ⇒ صالح، وصفرٌ صالح', () {
      expect(validateDelivered(10, 10), isNull);
      expect(validateDelivered(0, 10), isNull);
    });

    test('يتجاوز المتبقي ⇒ exceedsRemaining ولو بكسرٍ حقيقي', () {
      expect(validateDelivered(10.01, 10), DeliveredError.exceedsRemaining);
      expect(validateDelivered(11, 10), DeliveredError.exceedsRemaining);
    });

    test('ضجيجُ الفاصلة العائمة لا يُرفض: 0.1+0.2 على متبقٍّ 0.3', () {
      expect(validateDelivered(0.1 + 0.2, 0.3), isNull);
    });

    test('سالبٌ وغيرُ رقم', () {
      expect(validateDelivered(-1, 10), DeliveredError.negative);
      expect(validateDelivered(double.nan, 10), DeliveredError.notANumber);
    });

    test('متبقٍّ صفر لا يقبل أيَّ موجب', () {
      expect(validateDelivered(1, 0), DeliveredError.exceedsRemaining);
    });
  });

  group('بناء الأسطر من الفاتورة (عدّةُ أذون + مرتجع)', () {
    // سطر 1 (صنف 1): 30 مباعة، مرتجع 10 ⇒ مطلوب 20؛ أذنان 8 (مسلَّم) + 7 (مفتوح) ⇒ متبقٍّ 5.
    // سطر 2 (صنف 2): 15 مباعة، بلا مرتجع؛ أذنٌ ملغى 15 لا يُحسب + مفتوحٌ 4 يحجز ⇒ متبقٍّ 11.
    final inv = _invoice(
      lines: [
        _line(1, product: 1, qty: 30),
        _line(2, product: 2, qty: 15, sort: 1),
      ],
      returned: {1: 10},
      prior: [
        _prior(1, 1, 8),
        _prior(2, 1, 7, status: DeliveryNoteStatus.notDelivered),
        _prior(3, 2, 15, cancelled: true),
        _prior(4, 2, 4, status: DeliveryNoteStatus.notDelivered),
      ],
    );

    test('الأرقام كاملة', () {
      final lines = buildDeliveryLines(inv);
      expect(lines[0].orderedQty, 20);
      expect(lines[0].previouslyDelivered, 15);
      expect(lines[0].remaining, 5);
      expect(lines[0].tone, DeliveryRemainingTone.pending);
      expect(lines[1].orderedQty, 15);
      expect(lines[1].previouslyDelivered, 4);
      expect(lines[1].remaining, 11);
    });

    test('الأذونُ السابقة: الملغى يظهر ولا يُحتسب، والمفتوحُ يُحتسب', () {
      final notes = inv.priorNotes;
      expect(notes.map((n) => n.noteNumber), [
        'DO-0001',
        'DO-0002',
        'DO-0003',
        'DO-0004',
      ]);
      expect(notes.map((n) => n.counts), [true, true, false, true]);
      expect(notes.map((n) => n.cancelled), [false, false, true, false]);
    });

    test('تسليمُ كلّ المتبقي ثمّ التصفير', () {
      final d = DeliveryNoteDraft.forInvoice(inv).deliverAllRemaining();
      expect(d.lines.map((l) => l.deliveredNow), [5, 11]);
      // لا مجموعَ كلّيّ: عدّادُ الأصناف (قرار A1) بدل `totalDeliveredNow`.
      expect(d.itemsInNote, 2);
      expect(d.isAllRemainingDelivered, isTrue);
      expect(d.clearDelivered().itemsInNote, 0);
      expect(d.clearDelivered().isAllRemainingDelivered, isFalse);
    });
  });

  group('أسبابُ منع الإصدار', () {
    final inv = _invoice(lines: [_line(1, qty: 10)]);

    test('بلا فاتورة: الإصدار ممنوع', () {
      const d = DeliveryNoteDraft();
      expect(d.canIssue, isFalse);
      expect(d.issueIssues(), [DeliveryDraftIssue.noInvoice]);
    });

    test('فاتورةٌ بلا كميةٍ موجبة: لا يُصدَر', () {
      final d = DeliveryNoteDraft.forInvoice(inv);
      expect(d.canIssue, isFalse);
      expect(d.issueIssues(), [DeliveryDraftIssue.noPositiveLine]);
    });

    test('كميةٌ صالحة ⇒ يُصدَر', () {
      final d = DeliveryNoteDraft.forInvoice(inv);
      final ok = d.copyWith(lines: [d.lines[0].copyWith(deliveredNow: 10)]);
      expect(ok.canIssue, isTrue);
    });

    test('تجاوزُ المتبقي يمنع الإصدار', () {
      final d = DeliveryNoteDraft.forInvoice(inv);
      final bad = d.copyWith(lines: [d.lines[0].copyWith(deliveredNow: 11)]);
      expect(bad.hasInvalidQuantity, isTrue);
      expect(bad.canIssue, isFalse);
      expect(bad.issueIssues(), [DeliveryDraftIssue.invalidQuantity]);
      // والعدّادُ لا يحسب السطرَ غيرَ الصالح ويعدّه مخالفاً.
      expect(bad.itemsInNote, 0);
      expect(bad.violatingLines, 1);
    });

    test('فاتورةٌ ملغاة أو مرتجعٌ: لا إصدار', () {
      final voided = DeliveryNoteDraft.forInvoice(
        _invoice(lines: [_line(1)], voided: true),
      );
      final ret = DeliveryNoteDraft.forInvoice(
        _invoice(lines: [_line(1)], isReturn: true),
      );
      expect(voided.issueIssues(), contains(DeliveryDraftIssue.invoiceVoided));
      expect(ret.issueIssues(), contains(DeliveryDraftIssue.invoiceIsReturn));
      expect(voided.canIssue, isFalse);
      expect(ret.canIssue, isFalse);
    });

    test('تنبيهُ مرتجعٍ بعد إصدار يظهر ولا يمنع التحميل', () {
      final d = DeliveryNoteDraft.forInvoice(
        _invoice(
          lines: [_line(1, qty: 10)],
          returned: {1: 2},
          prior: [_prior(1, 1, 10)],
        ),
      );
      expect(d.overDeliveredLines, hasLength(1));
    });
  });
  group('A1: عدّادُ الأصناف ومجاميعُ كلّ وحدةٍ على حدة', () {
    DeliveryNoteDraft mixed() {
      final inv = _invoice(
        lines: [
          const DeliveryInvoiceLineInfo(
            invoiceItemId: 1,
            productId: 1,
            productName: 'أرز',
            quantity: 20,
            unitName: 'كيس',
          ),
          const DeliveryInvoiceLineInfo(
            invoiceItemId: 2,
            productId: 2,
            productName: 'سكر',
            quantity: 30,
            unitName: 'كيس',
          ),
          const DeliveryInvoiceLineInfo(
            invoiceItemId: 3,
            productId: 3,
            productName: 'زيت',
            quantity: 15,
            unitName: 'عبوة',
          ),
          const DeliveryInvoiceLineInfo(
            invoiceItemId: 4,
            productId: 4,
            productName: 'قماش',
            quantity: 2.5,
            unitName: 'متر',
          ),
          const DeliveryInvoiceLineInfo(
            invoiceItemId: 5,
            productId: 5,
            productName: 'بلا وحدة',
            quantity: 3,
          ),
        ],
      );
      final d = DeliveryNoteDraft.forInvoice(inv);
      return d.copyWith(
        lines: [
          d.lines[0].copyWith(deliveredNow: 5),
          d.lines[1].copyWith(deliveredNow: 10),
          d.lines[2].copyWith(deliveredNow: 4),
          d.lines[3].copyWith(deliveredNow: 1.4),
          d.lines[4].copyWith(deliveredNow: 0),
        ],
      );
    }

    test('«n من m»: الأسطرُ ذاتُ المسلَّم الموجب الصالح فقط', () {
      final d = mixed();
      expect(d.itemsInNote, 4);
      expect(d.lines.length, 5);
      expect(d.violatingLines, 0);
    });

    test('المجاميعُ لكلّ وحدةٍ: الكيس يجمع الكيس فقط ولا شيءَ يجمع الوحدات', () {
      final byUnit = mixed().deliveredByUnit;
      expect(byUnit, {'كيس': 15.0, 'عبوة': 4.0, 'متر': 1.4});
      expect(byUnit.values.every((v) => v != 20.4), isTrue);
    });

    test('سطرٌ مخالفٌ لا يدخل المجاميعَ ولا العدّاد', () {
      final d = mixed();
      final bad = d.copyWith(
        lines: [
          d.lines[0].copyWith(deliveredNow: 99), // أكبر من المتبقي
          ...d.lines.sublist(1),
        ],
      );
      expect(bad.itemsInNote, 3);
      expect(bad.violatingLines, 1);
      expect(bad.deliveredByUnit['كيس'], 10);
    });

    test('المتبقي بعد الإذن: 20/15 ⇒ 5 ثمّ 0 عند 5 وخطأٌ عند 6', () {
      const l = DeliveryNoteLine(
        invoiceItemId: 1,
        productId: 1,
        productName: 'أرز',
        orderedQty: 20,
        previouslyDelivered: 15,
      );
      expect(l.copyWith(deliveredNow: 5).remainingAfter, 0);
      expect(l.copyWith(deliveredNow: 5).error, isNull);
      expect(l.copyWith(deliveredNow: 6).error, DeliveredError.exceedsRemaining);
      expect(l.copyWith(deliveredNow: -1).error, DeliveredError.negative);
    });

    test('30/20/10: 12 مرفوض، و2.5/1.1/1.4: 1.4⇒0 و1⇒0.4 بالدقة الكسرية', () {
      const sugar = DeliveryNoteLine(
        invoiceItemId: 1,
        productId: 1,
        productName: 'سكر',
        orderedQty: 30,
        previouslyDelivered: 20,
      );
      expect(sugar.copyWith(deliveredNow: 12).error, isNotNull);
      const cloth = DeliveryNoteLine(
        invoiceItemId: 2,
        productId: 2,
        productName: 'قماش',
        orderedQty: 2.5,
        previouslyDelivered: 1.1,
      );
      expect(cloth.remaining, 1.4);
      expect(cloth.copyWith(deliveredNow: 1.4).remainingAfter, 0);
      expect(cloth.copyWith(deliveredNow: 1).remainingAfter, 0.4);
    });

    test('متبقٍ صفرٌ مع إدخالٍ موجب ⇒ رفض', () {
      const done = DeliveryNoteLine(
        invoiceItemId: 1,
        productId: 1,
        productName: 'ملح',
        orderedQty: 20,
        previouslyDelivered: 20,
      );
      expect(done.copyWith(deliveredNow: 1).error, isNotNull);
      expect(done.copyWith(deliveredNow: 0).error, isNull);
    });
  });

  group('A2: الأذونُ السابقة بتاريخها وحالتها، وحالةُ المستند والمفتاح', () {
    final inv = _invoice(
      lines: [_line(1, qty: 30)],
      prior: [
        DeliveryPriorEntry(
          noteId: 1,
          noteNumber: 'DO-1',
          noteDate: DateTime(2026, 11, 1),
          status: DeliveryNoteStatus.delivered,
          invoiceItemId: 1,
          qty: 8,
        ),
        DeliveryPriorEntry(
          noteId: 1,
          noteNumber: 'DO-1',
          noteDate: DateTime(2026, 11, 1),
          status: DeliveryNoteStatus.delivered,
          invoiceItemId: 2,
          qty: 2,
        ),
        DeliveryPriorEntry(
          noteId: 2,
          noteNumber: 'DO-2',
          noteDate: DateTime(2026, 11, 5),
          status: DeliveryNoteStatus.notDelivered,
          invoiceItemId: 1,
          qty: 5,
        ),
        DeliveryPriorEntry(
          noteId: 3,
          noteNumber: 'DO-3',
          noteDate: DateTime(2026, 11, 6),
          status: DeliveryNoteStatus.notDelivered,
          cancelled: true,
          invoiceItemId: 1,
          qty: 4,
        ),
        DeliveryPriorEntry(
          noteId: 4,
          noteNumber: 'DO-4',
          status: DeliveryNoteStatus.delivered,
          invoiceItemId: 1,
          qty: 9,
          deleted: true,
        ),
      ],
    );

    test('priorNotes: كلُّ إذنٍ غيرِ محذوف مرّةً واحدة بتاريخه وحالته ومجموعه', () {
      final notes = inv.priorNotes;
      expect(notes.map((n) => n.noteNumber), ['DO-1', 'DO-2', 'DO-3']);
      expect(notes.map((n) => n.status), [
        DeliveryNoteStatus.delivered,
        DeliveryNoteStatus.notDelivered,
        DeliveryNoteStatus.notDelivered,
      ]);
      expect(notes.map((n) => n.cancelled), [false, false, true]);
      expect(notes[0].noteDate, DateTime(2026, 11, 1));
      // عددُ الأصناف لا مجموعُ الكمّيّات (وحداتٌ مختلفة).
      expect(notes.map((n) => n.itemCount), [2, 1, 1]);
      expect(notes.map((n) => n.counts), [true, true, false]);
    });

    test('المحتسَبُ: المسلَّمُ والمفتوحُ معاً (8 + 5) والملغى والمحذوف لا', () {
      expect(deliveryPreviouslyDelivered(1, inv.priorEntries), 13);
    });

    test('حالةُ المستند ورقمُه ومفتاحُ الطلب تبقى عبر copyWith', () {
      final d = DeliveryNoteDraft(clientRequestId: 'k1').copyWith(
        status: DeliveryNoteStatus.delivered,
        noteId: 7,
        noteNumber: 'DO-7',
      );
      final e = d.copyWith(notes: 'x');
      expect(e.status, DeliveryNoteStatus.delivered);
      expect(e.noteId, 7);
      expect(e.noteNumber, 'DO-7');
      expect(e.clientRequestId, 'k1');
      expect(const DeliveryNoteDraft().status, DeliveryNoteStatus.notDelivered);
      expect(const DeliveryNoteDraft().cancelled, isFalse);
    });

    test('لا تعديلَ بعد الإصدار: الصادرُ مقفلٌ ولا يُصدَر ثانيةً', () {
      final d = DeliveryNoteDraft.forInvoice(
        _invoice(lines: [_line(1, qty: 10)]),
      );
      final ok = d.copyWith(lines: [d.lines[0].copyWith(deliveredNow: 5)]);
      expect(ok.isNew, isTrue);
      expect(ok.isLocked, isFalse);
      expect(ok.canIssue, isTrue);
      final issued = ok.copyWith(noteId: 3, noteNumber: 'DO-3');
      expect(issued.isLocked, isTrue);
      expect(issued.canIssue, isFalse);
      expect(issued.issueIssues(), contains(DeliveryDraftIssue.alreadyIssued));
    });

    test('التأكيد والإلغاء: لغير المسلَّم وغير الملغى فقط (المسلَّمُ لا يُلغى)', () {
      const issued = DeliveryNoteDraft(noteId: 3);
      expect(issued.canConfirm, isTrue);
      expect(issued.canCancel, isTrue);
      final delivered = issued.copyWith(status: DeliveryNoteStatus.delivered);
      expect(delivered.canConfirm, isFalse);
      expect(delivered.canCancel, isFalse, reason: 'المسلَّم لا يُلغى');
      final cancelled = issued.copyWith(cancelled: true, cancelReason: 'خطأ');
      expect(cancelled.status, DeliveryNoteStatus.notDelivered,
          reason: 'الإلغاء ليس حالةً ثالثة');
      expect(cancelled.canConfirm, isFalse);
      expect(cancelled.canCancel, isFalse);
      // إذنٌ جديدٌ لم يُصدَر: لا تأكيدَ ولا إلغاء.
      expect(const DeliveryNoteDraft().canConfirm, isFalse);
      expect(const DeliveryNoteDraft().canCancel, isFalse);
    });

    test('newDeliveryRequestId: غيرُ فارغٍ وفريدٌ', () {
      final ids = {for (var i = 0; i < 50; i++) newDeliveryRequestId()};
      expect(ids, hasLength(50));
      expect(ids.every((s) => s.length >= 16), isTrue);
    });

    test('الواجهةُ المجرّدة: إصدارٌ وتأكيدٌ وإلغاءٌ بلا مخزنٍ ولا قيد', () {
      final port = File(
        'lib/domain/repositories/delivery_note_port.dart',
      ).readAsStringSync();
      final methods = RegExp(
        r'^\s+Future<[^;]+?>\s+(\w+)\(',
        multiLine: true,
      ).allMatches(port).map((m) => m.group(1)).toSet();
      expect(
        methods,
        containsAll(['loadNote', 'issue', 'confirm', 'cancel', 'listNotes']),
      );
      final code = port
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n')
          .toLowerCase();
      // (لا saveDraft ولا approveNote: لا مسودّاتٍ ولا حالةَ «معتمد» في §2.)
      expect(methods, isNot(contains('saveDraft')));
      expect(methods, isNot(contains('approveNote')));
      for (final bad in ['stock', 'inventory', 'journal', 'movement', 'ledger']) {
        expect(code.contains(bad), isFalse, reason: 'الواجهة تذكر $bad');
      }
    });
  });

  test('عنوان التسليم عمودٌ مستقلّ في المسودّة (لا دمجَ في الملاحظات)', () {
    const d = DeliveryNoteDraft();
    expect(d.deliveryAddress, '');
    final e = d.copyWith(deliveryAddress: 'سطر 1\nسطر 2', notes: 'ن');
    expect(e.deliveryAddress, 'سطر 1\nسطر 2');
    expect(e.notes, 'ن');
    // نسخةٌ أخرى لا تمسح العنوان.
    expect(e.copyWith(notes: 'م').deliveryAddress, 'سطر 1\nسطر 2');
  });

  test('حالتان فقط: not_delivered وdelivered (والإلغاءُ علامةٌ لا حالة)', () {
    expect(DeliveryNoteStatus.values.map((s) => s.code), [
      'not_delivered',
      'delivered',
    ]);
    expect(
      DeliveryNoteStatus.fromCode('delivered'),
      DeliveryNoteStatus.delivered,
    );
    expect(
      DeliveryNoteStatus.fromCode('x'),
      DeliveryNoteStatus.notDelivered,
    );
    expect(
      DeliveryNoteStatus.fromCode('cancelled'),
      DeliveryNoteStatus.notDelivered,
      reason: 'لا حالةَ ثالثة',
    );
  });

  group('تقدّمُ التسليم: رقمٌ مشتقٌّ (مسلَّم ÷ مطلوب) لا حالةٌ مخزَّنة', () {
    test('المتوسّطُ على الأسطر: 5/10 و10/10 ⇒ 0.75', () {
      expect(deliveryProgressOf(const [(10, 5), (10, 10)]), 0.75);
    });

    test('لا مطلوبَ (فاتورةٌ كلُّها مرتجع) ⇒ 0، والزائدُ يُحصر في 1', () {
      expect(deliveryProgressOf(const [(0, 0)]), 0);
      expect(deliveryProgressOf(const []), 0);
      expect(deliveryProgressOf(const [(4, 9)]), 1);
    });

    test('من الفاتورة: المسلَّمُ المؤكَّد وحدَه (لا المفتوح ولا الملغى)', () {
      final inv = _invoice(
        lines: [_line(1, qty: 30), _line(2, product: 2, qty: 10, sort: 1)],
        returned: {1: 10},
        prior: [
          _prior(1, 1, 10), // مسلَّم: 10/20
          _prior(2, 1, 5, status: DeliveryNoteStatus.notDelivered), // مفتوح
          _prior(3, 2, 10, cancelled: true), // ملغى
          _prior(4, 2, 5), // مسلَّم: 5/10
        ],
      );
      expect(inv.deliveryProgress, (0.5 + 0.5) / 2);
      expect(_invoice(lines: [_line(1)]).deliveryProgress, 0);
    });
  });
  group('P3-ج2 (6): التقدّم موزون بقيمة السطر', () {
    test('سطر 10 وحدات بقيمة 1000 مسلَّم كله وسطر بقيمة 10 غير مسلَّم ⇒ 99.0%', () {
      final inv = _invoice(
        lines: [_line(1, qty: 10, total: 1000), _line(2, product: 2, qty: 1, total: 10, sort: 1)],
        prior: [_prior(1, 1, 10)],
      );
      expect(inv.deliveryProgress, closeTo(1000 / 1010, 1e-9));
      expect((inv.deliveryProgress * 100).toStringAsFixed(1), '99.0');
      expect(inv.deliveryProgress, isNot(0.5));
    });

    test('الدالة الموزونة: Σ(نسبة×قيمة) ÷ Σقيمة', () {
      expect(deliveryProgressWeightedOf(const [(10, 10, 1000), (1, 0, 10)]),
          closeTo(1000 / 1010, 1e-9));
      expect(deliveryProgressWeightedOf(const [(10, 5, 300), (10, 10, 100)]), 0.625);
    });

    test('مجموع القيم صفر (فاتورة قيمتها صفر) ⇒ يرجع إلى المتوسط', () {
      expect(deliveryProgressWeightedOf(const [(10, 5, 0), (10, 10, 0)]), 0.75);
      final inv = _invoice(
        lines: [_line(1, total: 0), _line(2, product: 2, sort: 1, total: 0)],
        prior: [_prior(1, 1, 10)],
      );
      expect(inv.deliveryProgress, 0.5);
    });

    test('سطر بلا مطلوب (مرتجع كامل) لا يدخل الوزن', () {
      final inv = _invoice(
        lines: [_line(1, qty: 4, total: 400), _line(2, product: 2, qty: 10, total: 100, sort: 1)],
        returned: {1: 4},
        prior: [_prior(1, 2, 10)],
      );
      expect(inv.deliveryProgress, 1);
    });
  });

  test('الملفّان النقيّان لا يستوردان قاعدةً ولا واجهة ولا يذكران مخزوناً', () {
    for (final path in const [
      'lib/domain/models/delivery_note_draft.dart',
      'lib/domain/repositories/delivery_note_port.dart',
    ]) {
      final lines = File(path).readAsLinesSync();
      final imports = lines.where((l) => l.startsWith('import ')).toList();
      for (final i in imports) {
        expect(i.contains('data/'), isFalse, reason: '$path: $i');
        expect(i.contains('presentation/'), isFalse, reason: '$path: $i');
        expect(i.contains('package:flutter'), isFalse, reason: '$path: $i');
      }
      final code = lines
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      for (final bad in const [
        'adjustStock',
        'reserveStock',
        'createJournalEntry',
        'stock_movement',
        'inventory_balance',
      ]) {
        expect(code.contains(bad), isFalse, reason: '$path يذكر $bad');
      }
    }
  });
}
