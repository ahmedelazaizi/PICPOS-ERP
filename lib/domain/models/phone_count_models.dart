// T2: counts submitted from the warehouse phones, as the desktop approver sees
// them (expected / counted / variance / cost value). Counter-facing phone DTOs
// never carry these numbers (blind rule) — this model is for stock_adjust_approve
// holders only.

class PhoneCountSummary {
  const PhoneCountSummary({
    required this.taskId,
    required this.ref,
    required this.warehouseId,
    required this.warehouseName,
    required this.taskDate,
    required this.submittedAt,
    required this.counterNames,
    required this.passes,
    required this.lineCount,
    required this.varianceQty,
    required this.varianceValue,
    required this.absVarianceValue,
    required this.recountNeeded,
    required this.readyForApproval,
  });
  final int taskId;
  final String ref;
  final int warehouseId;
  final String warehouseName;
  final DateTime taskDate;
  final DateTime? submittedAt;
  final List<String> counterNames;
  final int passes;
  final int lineCount;

  /// Net (signed) quantity and cost value of counted − system.
  final double varianceQty;
  final double varianceValue;

  /// Sum of |variance| × cost: the size of the discrepancy whatever its sign.
  final double absVarianceValue;
  final bool recountNeeded;
  final bool readyForApproval;
}

class PhoneCountLine {
  const PhoneCountLine({
    required this.productId,
    required this.name,
    required this.expected,
    required this.counted,
    required this.unitCost,
    required this.movementsSinceCount,
  });
  final int productId;
  final String name;
  final double expected;
  final double? counted;
  final double unitCost;
  final int movementsSinceCount;

  double? get variance => counted == null ? null : counted! - expected;
  double? get varianceValue => variance == null ? null : variance! * unitCost;
}

class PhoneCountReview {
  const PhoneCountReview(this.summary, this.lines);
  final PhoneCountSummary summary;
  final List<PhoneCountLine> lines;
}
