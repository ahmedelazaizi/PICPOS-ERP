part of 'split_table_dialog.dart';

/// وصلُ الحلقة بالعالم: المنسّقُ للخطّة والتسوية، والسلّةُ وورقةُ الدفع
/// للشحن. لا منطقَ قرارٍ هنا — كلُّه في [SplitSettlementRunner].
class _DialogSplitPort implements SplitSettlementPort, SplitShareAligner {
  _DialogSplitPort(this._state, this._orderId, this._mode);

  final _SplitTableDialogState _state;
  final int _orderId;
  final SplitMode _mode;

  TableCheckoutCoordinator get _coordinator =>
      _state.ref.read(tableCheckoutCoordinatorProvider);

  @override
  Future<SplitPlan> buildPlan() => _coordinator.buildSplitPlan(
        orderId: _orderId,
        mode: _mode,
        ways: _state._ways,
        assignment:
            _mode == SplitMode.byItems ? Map.of(_state._itemAssignment) : null,
        amounts: _mode == SplitMode.byAmounts
            ? _state._amountControllers
                .map((c) => double.tryParse(c.text.trim()) ?? 0)
                .toList()
            : null,
      );

  @override
  Future<List<SplitPart>> unsettledParts(SplitPlan plan) =>
      _coordinator.unsettledParts(orderId: _orderId, plan: plan);

  @override
  Future<int?> settledInvoiceId() => _coordinator.settledInvoiceId(_orderId);

  @override
  Future<int> reservePart(SplitPart part) =>
      _coordinator.reservePart(orderId: _orderId, part: part);

  @override
  Future<List<int>> reserveParts(List<SplitPart> parts) =>
      _coordinator.reserveParts(orderId: _orderId, parts: parts);

  @override
  Future<void> confirmPart(int reservationId, int invoiceId) => _coordinator
      .confirmPart(reservationId: reservationId, invoiceId: invoiceId);

  @override
  Future<void> releaseReservations(List<int> reservationIds) =>
      _coordinator.releaseReservations(reservationIds);

  @override
  Future<double> fillCart(Map<int, double>? itemQuantities) =>
      _state._fillCart(_orderId, itemQuantities);

  @override
  double alignCart(double share) => alignCartToShare(_state.ref.read, share);

  @override
  Future<SplitCharge?> choosePayment(double chargeTotal) =>
      _state._choosePayment(chargeTotal);

  @override
  void onPartSettled(SplitPart part) => _state._bumpPaid(part.amount);
}
