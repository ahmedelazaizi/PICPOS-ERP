part of 'fixed_assets_picpos_screen.dart';

/// نسبةُ ما أُهلك من المبلغ القابل للإهلاك — من صفرٍ إلى واحد.
double _deprRatio(FixedAssetData a) {
  final base = _depreciableAmount(a);
  if (base <= 0) return 1;
  final r = a.accumulatedDepreciation / base;
  return r.clamp(0.0, 1.0);
}
