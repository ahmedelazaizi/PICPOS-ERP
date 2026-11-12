part of 'picpos_invoice_form.dart';

extension _PurchaseCostFields on _PicPosInvoiceFormState {
  bool get _costLocked => widget.kind == PicPosInvoiceKind.purchase &&
      !widget.purchaseCostEditable;

  double _initialUnitPrice(PicPosProductOption product) =>
      product.priceFor(widget.kind) /
      (_costLocked ? widget.entryCurrency?.localPerForeign ?? 1 : 1);

  void _rescaleLockedCosts(PicPosInvoiceForm oldWidget) {
    if (!_costLocked) return;
    final oldRate = oldWidget.entryCurrency?.localPerForeign ?? 1;
    final newRate = widget.entryCurrency?.localPerForeign ?? 1;
    if (oldRate == newRate) return;
    // Changing the displayed currency must not change the authorized base cost.
    for (var i = 0; i < _lines.length; i++) {
      _lines[i] = _lines[i].copyWith(
          unitPrice: _lines[i].unitPrice * oldRate / newRate);
    }
  }
}
