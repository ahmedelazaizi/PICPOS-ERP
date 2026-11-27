import '../../domain/models/party_name_normalizer.dart';
import '../database/database_barrel.dart' show Party;
import '../../domain/repositories/parties_repository.dart';
import 'excel_import_result.dart';

/// Decides, per imported row, whether to update an existing party or create a
/// new one (P4-و, company decision و-4).
///
/// - Same normalized name + same role + same phone: a literal duplicate, so the
///   existing party is updated (re-running a file stays idempotent).
/// - Same normalized name but anything else differs (phone or role): never merged
///   silently. A warning is recorded and the caller creates a new party.
class PartyImportMatcher {
  PartyImportMatcher._(this._repo, this._known);

  final IPartiesRepository _repo;
  final List<Party> _known;

  /// Name collisions that were imported as new parties, for the import report.
  final List<ImportRowWarning> warnings = [];

  static Future<PartyImportMatcher> load(IPartiesRepository repo) async {
    final all = await repo.getParties();
    return PartyImportMatcher._(repo, [
      for (final p in all)
        if (p.isActive && p.deletedAt == null) p,
    ]);
  }

  /// The party to update, or null when a new one must be created.
  /// [row] is the 1-based spreadsheet row (header = 1).
  Party? match({
    required int row,
    required String name,
    required String? phone,
    required bool isSupplier,
  }) {
    final key = normalizePartyName(name);
    final sameName = _known
        .where((p) => normalizePartyName(p.name) == key)
        .toList();
    if (sameName.isEmpty) return null;
    final wantedPhone = (phone ?? '').trim();
    for (final p in sameName) {
      if (p.isSupplier == isSupplier && (p.phone ?? '').trim() == wantedPhone) {
        return p;
      }
    }
    final other = sameName.first;
    warnings.add(ImportRowWarning(
      row: row,
      code: other.code ?? '',
      name: name,
      message: 'تحذير: اسم مطابق لطرف قائم (${other.name}) بهاتف أو صفة مختلفة'
          '؛ أُنشئ طرف جديد ولم يُدمج',
    ));
    return null;
  }

  /// Registers a party created by the import so later rows see it.
  Future<void> inserted(int id) async {
    final p = await _repo.getPartyById(id);
    if (p != null) _known.add(p);
  }
}
