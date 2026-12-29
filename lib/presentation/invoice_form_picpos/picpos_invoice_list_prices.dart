// سعرُ السطر من قائمة قناة المحلّ في فاتورة المبيعات. القائمةُ يحسبها المنادي
// (`ChannelPriceBook`)، وهنا متى يتبعها السطر: عند إضافته، ومع كمّيّته (شريحةُ
// الكمّيّة)، ومع مخزنه (قائمةُ الفرع). سعرٌ كتبه المستخدم يبقى.
part of 'picpos_invoice_form.dart';

/// سعرُ [quantity] من الصنف في فرع المخزن؛ `null` إن لم تسعّره قائمة.
typedef PicPosListPriceOf = ({double price, int priceListId})? Function(
  int productId, {
  required double quantity,
  required int? warehouseId,
});

extension _ListPrices on _PicPosInvoiceFormState {
  PicPosInvoiceLine _listPriced(PicPosInvoiceLine line, {int? warehouseId}) {
    final listed = widget.listPriceOf?.call(line.productId,
        quantity: line.quantity, warehouseId: warehouseId ?? _warehouseId);
    if (listed != null) {
      return line.copyWith(
          unitPrice: listed.price, priceListId: listed.priceListId);
    }
    // خرج من القائمة (شريحةٌ أو فرع): يعود إلى سعر البطاقة.
    final card = line.priceListId == null
        ? null
        : _products.where((p) => p.id == line.productId).firstOrNull;
    return card == null ? line : line.copyWith(unitPrice: _initialUnitPrice(card));
  }

  List<PicPosProductOption> get _products =>
      [...widget.products, ..._extraProducts];

  /// هل سعرُ [line] ما وضعته القائمةُ أو البطاقة، لا يدُ المستخدم؟ سعرُ البطاقة
  /// على صنفٍ تسعّره القائمةُ الآن كُتب باليد.
  bool _isOwnPrice(PicPosInvoiceLine line) =>
      line.priceListId != null ||
      (widget.listPriceOf?.call(line.productId,
                  quantity: line.quantity, warehouseId: _warehouseId) ==
              null &&
          _products.any((p) =>
              p.id == line.productId && _initialUnitPrice(p) == line.unitPrice));

  /// [next] بدلَ [was]: شريحةُ القائمة تتبع الكمّيّةَ الجديدة.
  PicPosInvoiceLine _atNewQuantity(
          PicPosInvoiceLine was, PicPosInvoiceLine next) =>
      widget.listPriceOf == null ||
              next.quantity == was.quantity ||
              next.unitPrice != was.unitPrice ||
              !_isOwnPrice(was)
          ? next
          : _listPriced(next);

  void _selectWarehouse(int? id) {
    setState(() {
      if (widget.listPriceOf != null) {
        for (var i = 0; i < _lines.length; i++) {
          if (_isOwnPrice(_lines[i])) {
            _replaceLine(i, _listPriced(_lines[i], warehouseId: id));
          }
        }
      }
      _warehouseId = id;
    });
    _syncAutoPaid();
  }
}
