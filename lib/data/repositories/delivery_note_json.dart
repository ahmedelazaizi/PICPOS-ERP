// تحويلُ JSON إذن التسليم (من `DeliveryNoteService` محلياً أو من المضيف عبر
// HTTP) إلى نماذج النطاق النقية — مساراً واحداً للطريقين.
import '../../domain/models/delivery_note_draft.dart';
import '../../domain/repositories/delivery_note_port.dart';

double _d(Object? v) => v is num ? v.toDouble() : 0.0;
int _i(Object? v) => v is num ? v.toInt() : 0;
DateTime? _t(Object? v) => v is String ? DateTime.tryParse(v) : null;

DeliveryInvoiceInfo deliveryInvoiceFromJson(Map<String, dynamic> j) {
  final returned = <int, double>{};
  final rb = j['returnedBaseByProduct'];
  if (rb is Map) {
    rb.forEach((k, v) {
      final id = int.tryParse('$k');
      if (id != null) returned[id] = _d(v);
    });
  }
  return DeliveryInvoiceInfo(
    invoiceId: _i(j['id']),
    invoiceNumber: '${j['invoiceNumber'] ?? ''}',
    invoiceDate: _t(j['invoiceDate']),
    total: _d(j['total']),
    partyId: j['partyId'] is num ? _i(j['partyId']) : null,
    partyName: '${j['partyName'] ?? ''}',
    warehouseId: j['warehouseId'] is num ? _i(j['warehouseId']) : null,
    warehouseName: '${j['warehouseName'] ?? ''}',
    repEmployeeId: j['repEmployeeId'] is num ? _i(j['repEmployeeId']) : null,
    voided: j['voided'] == true,
    isReturn: j['isReturn'] == true,
    returnedBaseByProduct: returned,
    lines: [
      for (final l in (j['lines'] as List? ?? const []))
        DeliveryInvoiceLineInfo(
          invoiceItemId: _i((l as Map)['invoiceItemId']),
          productId: _i(l['productId']),
          productName: '${l['productName'] ?? ''}',
          productCode: '${l['productCode'] ?? ''}',
          barcode: '${l['barcode'] ?? ''}',
          quantity: _d(l['quantity']),
          unitName: l['unitName'] as String?,
          quantityInBase: l['quantityInBase'] is num ? _d(l['quantityInBase']) : 1,
          sortOrder: _i(l['sortOrder']),
          lineTotal: l['lineTotal'] is num ? _d(l['lineTotal']) : 0,
        ),
    ],
    priorEntries: [
      for (final p in (j['priorEntries'] as List? ?? const []))
        DeliveryPriorEntry(
          noteId: _i((p as Map)['noteId']),
          noteNumber: '${p['noteNumber'] ?? ''}',
          noteDate: _t(p['noteDate']),
          status: DeliveryNoteStatus.fromCode(p['status'] as String?),
          cancelled: p['cancelled'] == true,
          invoiceItemId: _i(p['invoiceItemId']),
          qty: _d(p['qty']),
        ),
    ],
  );
}

List<DeliveryInvoiceSummary> deliverySummariesFromJson(Map<String, dynamic> j) => [
      for (final r in (j['invoices'] as List? ?? const []))
        DeliveryInvoiceSummary(
          invoiceId: _i((r as Map)['id']),
          invoiceNumber: '${r['invoiceNumber'] ?? ''}',
          partyName: '${r['partyName'] ?? ''}',
          invoiceDate: _t(r['invoiceDate']),
          total: _d(r['total']),
        ),
    ];

List<DeliveryNoteListItem> deliveryListFromJson(Map<String, dynamic> j) => [
      for (final r in (j['notes'] as List? ?? const []))
        DeliveryNoteListItem(
          noteId: _i((r as Map)['id']),
          noteNumber: '${r['noteNumber'] ?? ''}',
          noteDate: _t(r['noteDate']),
          status: DeliveryNoteStatus.fromCode(r['status'] as String?),
          cancelled: r['cancelled'] == true,
          invoiceId: _i(r['invoiceId']),
          invoiceNumber: '${r['invoiceNumber'] ?? ''}',
          partyName: '${r['partyName'] ?? ''}',
          itemCount: _i(r['itemCount']),
          invoiceProgress: _d(r['invoiceProgress']),
        ),
    ];

/// الإذنُ المحفوظ: الأسطرُ من الفاتورة **دون هذا الإذن** (المحسوبُ على غيره)،
/// والكميةُ هي كميةُ الإذن (صفرٌ للسطر الذي ليس فيه).
DeliveryNoteDraft deliveryNoteFromJson(Map<String, dynamic> j) {
  final invJson = j['invoice'];
  final invoice = invJson is Map<String, dynamic>
      ? deliveryInvoiceFromJson(invJson)
      : null;
  final noteId = _i(j['id']);
  final qtyByItem = {
    for (final i in (j['items'] as List? ?? const []))
      _i((i as Map)['invoiceItemId']): _d(i['qty']),
  };
  var lines = <DeliveryNoteLine>[];
  if (invoice != null) {
    final returned =
        allocateReturnedToLines(invoice.lines, invoice.returnedBaseByProduct);
    final sorted = [...invoice.lines]
      ..sort((a, b) {
        final c = a.sortOrder.compareTo(b.sortOrder);
        return c != 0 ? c : a.invoiceItemId.compareTo(b.invoiceItemId);
      });
    lines = [
      for (final l in sorted)
        DeliveryNoteLine(
          invoiceItemId: l.invoiceItemId,
          productId: l.productId,
          productName: l.productName,
          productCode: l.productCode,
          barcode: l.barcode,
          unitName: l.unitName,
          quantityInBase: l.quantityInBase,
          sortOrder: l.sortOrder,
          orderedQty: deliveryOrderedQty(
            invoiceQty: l.quantity,
            returnedQty: returned[l.invoiceItemId] ?? 0,
          ),
          previouslyDelivered: deliveryPreviouslyDelivered(
            l.invoiceItemId,
            invoice.priorEntries,
            excludeNoteId: noteId,
          ),
          deliveredNow: qtyByItem[l.invoiceItemId] ?? 0,
        ),
    ];
  }
  return DeliveryNoteDraft(
    invoice: invoice,
    lines: lines,
    repEmployeeId: j['repEmployeeId'] is num ? _i(j['repEmployeeId']) : null,
    deliveryDate: _t(j['noteDate']),
    deliveryAddress: '${j['deliveryAddress'] ?? ''}',
    notes: '${j['notes'] ?? ''}',
    status: DeliveryNoteStatus.fromCode(j['status'] as String?),
    cancelled: j['cancelled'] == true,
    cancelReason: j['cancelReason'] as String?,
    deliveredAt: _t(j['deliveredAt']),
    noteId: noteId,
    noteNumber: '${j['noteNumber'] ?? ''}',
  );
}
