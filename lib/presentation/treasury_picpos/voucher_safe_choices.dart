import '../../domain/repositories/treasury_repository.dart' show SafeData;

/// Cash drawers and electronic transfer safes are distinct; cheques retain
/// their existing choice of safe because their posting follows a separate path.
List<T> voucherSafesForMethod<T>(
    String method, Iterable<T> safes, String Function(T) typeOf) {
  if (method == 'check') return safes.toList();
  return safes.where((safe) {
    final type = typeOf(safe);
    return method == 'cash' ? type == 'cash' : type == 'bank' || type == 'click';
  }).toList();
}

SafeData? voucherSelectedSafe(List<SafeData> choices, SafeData? selected) =>
    choices.where((s) => s.id == selected?.id).firstOrNull ??
    choices.where((s) => s.isDefault).firstOrNull ?? choices.firstOrNull;
