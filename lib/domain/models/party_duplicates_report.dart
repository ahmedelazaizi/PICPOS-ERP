import 'party_name_match.dart';
import 'party_name_normalizer.dart';

/// Read-only duplicate report: normalized-name groups and legacy dual parties.
class PartyDuplicatesReport {
  const PartyDuplicatesReport({required this.groups, required this.dualParties});

  /// Groups of 2+ parties sharing one normalized name (dual parties excluded).
  final List<List<PartyNameMatch>> groups;

  /// Existing parties that are both customer and supplier.
  final List<PartyNameMatch> dualParties;
}

PartyDuplicatesReport buildPartyDuplicatesReport(
    Iterable<PartyNameMatch> parties) {
  final dual = <PartyNameMatch>[];
  final byName = <String, List<PartyNameMatch>>{};
  for (final p in parties) {
    if (p.isCustomer && p.isSupplier) {
      dual.add(p);
      continue;
    }
    final key = normalizePartyName(p.name);
    if (key.isEmpty) continue;
    byName.putIfAbsent(key, () => []).add(p);
  }
  final groups = byName.values.where((g) => g.length > 1).toList()
    ..sort((a, b) => a.first.id.compareTo(b.first.id));
  for (final g in groups) {
    g.sort((a, b) => a.id.compareTo(b.id));
  }
  return PartyDuplicatesReport(groups: groups, dualParties: dual);
}
