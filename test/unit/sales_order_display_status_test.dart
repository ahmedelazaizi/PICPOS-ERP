// P3-ج3 (قرار المالك 2026-11-26): تسميةُ عرضِ حالة طلب البيع — الدالةُ النقيّة
// الواحدة، وزرُّ التحويل للمعتمد فقط، ومشتقّةُ المسودة.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/sales_document_line.dart';
import 'package:picpos_erp/domain/models/sales_order_display_status.dart';
import 'package:picpos_erp/domain/models/sales_order_draft.dart';
import 'package:picpos_erp/domain/models/sales_order_flow.dart';

String label(String status, bool invoiced) =>
    salesOrderDisplayStatusLabelAr(salesOrderDisplayStatus(status, invoiced));

void main() {
  test('cancelled بلا مفوتر ⇒ «ملغى»؛ مع مفوتر ⇒ «مفوتر جزئياً»', () {
    expect(label('cancelled', false), 'ملغى');
    expect(label('cancelled', true), 'مفوتر جزئياً');
    expect(salesOrderDisplayStatus('cancelled', true),
        SalesOrderDisplayStatus.cancelledPartiallyInvoiced);
  });

  test('confirmed جزئي ⇒ «محوَّل جزئياً» القائم؛ confirmed بلا مفوتر ⇒ «معتمد»', () {
    expect(label('confirmed', true), 'محوَّل جزئياً');
    expect(label('confirmed', false), 'معتمد');
  });

  test('delivered ⇒ «مفوتر»؛ draft/sent ⇒ «مسودة» (لا أثر لـhasInvoicedQty)', () {
    expect(label('delivered', true), 'مفوتر');
    expect(label('delivered', false), 'مفوتر');
    expect(label('draft', false), 'مسودة');
    expect(label('sent', false), 'مسودة');
    expect(label('weird', false), 'مسودة');
  });

  test('زرُّ التحويل للمعتمد فقط (غير المفوتر)', () {
    expect(salesOrderCanConvert('confirmed', null), isTrue);
    for (final s in ['draft', 'sent', 'delivered', 'cancelled']) {
      expect(salesOrderCanConvert(s, null), isFalse, reason: s);
    }
    expect(salesOrderCanConvert('confirmed', 7), isFalse);
  });

  test('SalesOrderDraft.displayStatus يشتقّ من convertedQty على الأسطر', () {
    SalesOrderDraft d(String status, double converted) => SalesOrderDraft(
          id: 1,
          orderDate: DateTime(2026, 11, 20),
          warehouseId: 1,
          status: status,
          lines: [
            SalesDocumentLine(
                productId: 1,
                productName: 'ص',
                quantity: 10,
                unitPrice: 5,
                lineId: 1,
                convertedQty: converted),
          ],
        );
    expect(d('cancelled', 4).displayStatus,
        SalesOrderDisplayStatus.cancelledPartiallyInvoiced);
    expect(d('cancelled', 0).displayStatus, SalesOrderDisplayStatus.cancelled);
    expect(d('confirmed', 4).displayStatus,
        SalesOrderDisplayStatus.partiallyConverted);
  });
}
