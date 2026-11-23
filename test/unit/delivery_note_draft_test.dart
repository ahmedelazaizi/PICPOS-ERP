// حسابُ سند التسليم النقيّ (S6A.1) — أرقامٌ كاملة: كمّياتٌ كسرية، مرتجعٌ
// جزئي، عدّةُ أذون، الملغى لا يُحسب، وتجاوزُ المتبقي.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/delivery_note_draft.dart';

DeliveryInvoiceLineInfo _line(
  int id, {
  int product = 1,
  double qty = 10,
  double qib = 1,
  int sort = 0,
}) => DeliveryInvoiceLineInfo(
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
  DeliveryNoteStatus status = DeliveryNoteStatus.approved,
  bool deleted = false,
}) => DeliveryPriorEntry(
  noteId: noteId,
  noteNumber: 'DO-000$noteId',
  status: status,
  invoiceItemId: item,
  deliveredQty: qty,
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

  group('المسلَّم سابقاً: المعتمدة غير الملغاة وغير المحذوفة فقط', () {
    test('عدّةُ أذونٍ معتمدة تُجمع: 20 + 5 = 25', () {
      final e = [_prior(1, 7, 20), _prior(2, 7, 5)];
      expect(deliveryPreviouslyDelivered(7, e), 25);
    });

    test('المسودّةُ والملغى والمحذوف لا تُحسب', () {
      final e = [
        _prior(1, 7, 20),
        _prior(2, 7, 3, status: DeliveryNoteStatus.draft),
        _prior(3, 7, 4, status: DeliveryNoteStatus.cancelled),
        _prior(4, 7, 2, deleted: true),
      ];
      expect(deliveryPreviouslyDelivered(7, e), 20);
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

  group('المتبقي = max(0, المطلوب − المسلَّم)', () {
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
    // سطر 1 (صنف 1): 30 مباعة، مرتجع 10 ⇒ مطلوب 20؛ أذنان معتمدان 8 + 7 ⇒ متبقٍّ 5.
    // سطر 2 (صنف 2): 15 مباعة، بلا مرتجع؛ أذنٌ ملغى 15 + مسودّة 4 لا يُحسبان ⇒ متبقٍّ 15.
    final inv = _invoice(
      lines: [
        _line(1, product: 1, qty: 30),
        _line(2, product: 2, qty: 15, sort: 1),
      ],
      returned: {1: 10},
      prior: [
        _prior(1, 1, 8),
        _prior(2, 1, 7),
        _prior(3, 2, 15, status: DeliveryNoteStatus.cancelled),
        _prior(4, 2, 4, status: DeliveryNoteStatus.draft),
      ],
    );

    test('الأرقام كاملة', () {
      final lines = buildDeliveryLines(inv);
      expect(lines[0].orderedQty, 20);
      expect(lines[0].previouslyDelivered, 15);
      expect(lines[0].remaining, 5);
      expect(lines[0].tone, DeliveryRemainingTone.pending);
      expect(lines[1].orderedQty, 15);
      expect(lines[1].previouslyDelivered, 0);
      expect(lines[1].remaining, 15);
    });

    test('الأذونُ المعتمدة السابقة: إذنان فقط بمجموعهما', () {
      final notes = inv.approvedNotes;
      expect(notes.map((n) => n.noteNumber), ['DO-0001', 'DO-0002']);
      expect(notes.map((n) => n.total), [8, 7]);
    });

    test('تسليمُ كلّ المتبقي ثمّ التصفير', () {
      final d = DeliveryNoteDraft.forInvoice(inv).deliverAllRemaining();
      expect(d.lines.map((l) => l.deliveredNow), [5, 15]);
      // لا مجموعَ كلّيّ: عدّادُ الأصناف (قرار A1) بدل `totalDeliveredNow`.
      expect(d.itemsInNote, 2);
      expect(d.isAllRemainingDelivered, isTrue);
      expect(d.clearDelivered().itemsInNote, 0);
      expect(d.clearDelivered().isAllRemainingDelivered, isFalse);
    });
  });

  group('أسبابُ المنع', () {
    final inv = _invoice(lines: [_line(1, qty: 10)]);

    test('بلا فاتورة: الحفظ والاعتماد ممنوعان', () {
      const d = DeliveryNoteDraft();
      expect(d.canSaveDraft, isFalse);
      expect(d.canApprove, isFalse);
      expect(d.saveIssues(), [DeliveryDraftIssue.noInvoice]);
    });

    test('فاتورةٌ بلا مسلَّمٍ موجب: تُحفظ مسودّةً ولا تُعتمد', () {
      final d = DeliveryNoteDraft.forInvoice(inv);
      expect(d.canSaveDraft, isTrue);
      expect(d.canApprove, isFalse);
      expect(d.approveIssues(), [DeliveryDraftIssue.noPositiveLine]);
    });

    test('مسلَّمٌ صالح ⇒ يُعتمد', () {
      final d = DeliveryNoteDraft.forInvoice(inv);
      final ok = d.copyWith(lines: [d.lines[0].copyWith(deliveredNow: 10)]);
      expect(ok.canApprove, isTrue);
    });

    test('تجاوزُ المتبقي يمنع الحفظ والاعتماد معاً', () {
      final d = DeliveryNoteDraft.forInvoice(inv);
      final bad = d.copyWith(lines: [d.lines[0].copyWith(deliveredNow: 11)]);
      expect(bad.hasInvalidQuantity, isTrue);
      expect(bad.canSaveDraft, isFalse);
      expect(bad.canApprove, isFalse);
      expect(bad.approveIssues(), [DeliveryDraftIssue.invalidQuantity]);
      // والعدّادُ لا يحسب السطرَ غيرَ الصالح ويعدّه مخالفاً.
      expect(bad.itemsInNote, 0);
      expect(bad.violatingLines, 1);
    });

    test('فاتورةٌ ملغاة أو مرتجعٌ: لا اعتماد ولا حفظ', () {
      final voided = DeliveryNoteDraft.forInvoice(
        _invoice(lines: [_line(1)], voided: true),
      );
      final ret = DeliveryNoteDraft.forInvoice(
        _invoice(lines: [_line(1)], isReturn: true),
      );
      expect(voided.saveIssues(), [DeliveryDraftIssue.invoiceVoided]);
      expect(ret.saveIssues(), [DeliveryDraftIssue.invoiceIsReturn]);
      expect(voided.canApprove, isFalse);
      expect(ret.canApprove, isFalse);
    });

    test('تنبيهُ مرتجعٍ بعد تسليم يظهر ولا يمنع', () {
      final d = DeliveryNoteDraft.forInvoice(
        _invoice(
          lines: [_line(1, qty: 10)],
          returned: {1: 2},
          prior: [_prior(1, 1, 10)],
        ),
      );
      expect(d.overDeliveredLines, hasLength(1));
      expect(d.canSaveDraft, isTrue);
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
          status: DeliveryNoteStatus.approved,
          invoiceItemId: 1,
          deliveredQty: 8,
        ),
        DeliveryPriorEntry(
          noteId: 1,
          noteNumber: 'DO-1',
          noteDate: DateTime(2026, 11, 1),
          status: DeliveryNoteStatus.approved,
          invoiceItemId: 2,
          deliveredQty: 2,
        ),
        DeliveryPriorEntry(
          noteId: 2,
          noteNumber: 'DO-2',
          noteDate: DateTime(2026, 11, 5),
          status: DeliveryNoteStatus.draft,
          invoiceItemId: 1,
          deliveredQty: 5,
        ),
        DeliveryPriorEntry(
          noteId: 3,
          noteNumber: 'DO-3',
          noteDate: DateTime(2026, 11, 6),
          status: DeliveryNoteStatus.cancelled,
          invoiceItemId: 1,
          deliveredQty: 4,
        ),
        DeliveryPriorEntry(
          noteId: 4,
          noteNumber: 'DO-4',
          status: DeliveryNoteStatus.approved,
          invoiceItemId: 1,
          deliveredQty: 9,
          deleted: true,
        ),
      ],
    );

    test('priorNotes: كلُّ إذنٍ غيرِ محذوف مرّةً واحدة بتاريخه وحالته ومجموعه', () {
      final notes = inv.priorNotes;
      expect(notes.map((n) => n.noteNumber), ['DO-1', 'DO-2', 'DO-3']);
      expect(notes.map((n) => n.status), [
        DeliveryNoteStatus.approved,
        DeliveryNoteStatus.draft,
        DeliveryNoteStatus.cancelled,
      ]);
      expect(notes[0].noteDate, DateTime(2026, 11, 1));
      // عددُ الأصناف لا مجموعُ الكمّيّات (وحداتٌ مختلفة).
      expect(notes.map((n) => n.itemCount), [2, 1, 1]);
      expect(notes.map((n) => n.counts), [true, false, false]);
    });

    test('المحتسَبُ في «المسلَّم سابقاً» هو المعتمدُ وحدَه (س-8)', () {
      expect(deliveryPreviouslyDelivered(1, inv.priorEntries), 8);
      expect(inv.approvedNotes.map((n) => n.noteNumber), ['DO-1']);
    });

    test('حالةُ المستند ورقمُه ومفتاحُ الطلب تبقى عبر copyWith', () {
      final d = DeliveryNoteDraft(clientRequestId: 'k1').copyWith(
        status: DeliveryNoteStatus.approved,
        noteId: 7,
        noteNumber: 'DO-7',
      );
      final e = d.copyWith(notes: 'x');
      expect(e.status, DeliveryNoteStatus.approved);
      expect(e.noteId, 7);
      expect(e.noteNumber, 'DO-7');
      expect(e.clientRequestId, 'k1');
      expect(const DeliveryNoteDraft().status, DeliveryNoteStatus.draft);
    });

    test('غيرُ المسودّة لا يُحفظ ولا يُعتمد ثانيةً', () {
      final d = DeliveryNoteDraft.forInvoice(
        _invoice(lines: [_line(1, qty: 10)]),
      );
      final ok = d.copyWith(lines: [d.lines[0].copyWith(deliveredNow: 5)]);
      expect(ok.canApprove, isTrue);
      for (final s in [DeliveryNoteStatus.approved, DeliveryNoteStatus.cancelled]) {
        final x = ok.copyWith(status: s);
        expect(x.saveIssues(), [DeliveryDraftIssue.notDraft]);
        expect(x.approveIssues(), contains(DeliveryDraftIssue.notDraft));
        expect(x.canApprove, isFalse);
        expect(x.canSaveDraft, isFalse);
      }
    });

    test('newDeliveryRequestId: غيرُ فارغٍ وفريدٌ', () {
      final ids = {for (var i = 0; i < 50; i++) newDeliveryRequestId()};
      expect(ids, hasLength(50));
      expect(ids.every((s) => s.length >= 16), isTrue);
    });

    test('الواجهةُ المجرّدة: طرائقُ الإذن المحفوظ بلا مخزنٍ ولا قيد', () {
      final port = File(
        'lib/domain/repositories/delivery_note_port.dart',
      ).readAsStringSync();
      final methods = RegExp(
        r'^\s+Future<[^;]+?>\s+(\w+)\(',
        multiLine: true,
      ).allMatches(port).map((m) => m.group(1)).toSet();
      expect(
        methods,
        containsAll(['loadNote', 'approveNote', 'cancelNote']),
      );
      final code = port
          .split('\n')
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n')
          .toLowerCase();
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

  test('حالةُ التجهيز: قائمةٌ ثابتةٌ بثلاث قيم ورموزها المخزَّنة', () {
    expect(DeliveryPrepStatus.values.map((s) => s.code), [
      'preparing',
      'ready',
      'delivered',
    ]);
    expect(DeliveryPrepStatus.fromCode('ready'), DeliveryPrepStatus.ready);
    expect(DeliveryPrepStatus.fromCode('x'), DeliveryPrepStatus.preparing);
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
