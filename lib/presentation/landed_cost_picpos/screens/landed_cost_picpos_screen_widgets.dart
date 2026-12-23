part of 'landed_cost_picpos_screen.dart';

/// حسابُ الورقة — مقيسٌ من الصفوف المكتوبة فعلاً، لا منقولٌ من التصميم.
class _Computed {
  const _Computed({
    required this.origSum,
    required this.allocSum,
    required this.qtySum,
    required this.maxAlloc,
    required this.minDelta,
    required this.maxDelta,
    required this.lines,
  });

  final double origSum;
  final double allocSum;
  final double qtySum;
  final double maxAlloc;
  final double minDelta;
  final double maxDelta;
  final List<_AllocLine> lines;

  bool get hasLines => lines.isNotEmpty;
}
