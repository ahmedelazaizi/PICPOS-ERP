import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/party_duplicates_report.dart';
import '../database/daos/party_name_search.dart';
import 'providers.dart';

/// Read-only duplicate-names report, limited to the parties the user may see.
final partyDuplicatesReportProvider =
    FutureProvider.autoDispose<PartyDuplicatesReport>((ref) async {
  final scope = await ref.watch(branchScopeProvider.future);
  final visible = await ref
      .watch(partiesRepositoryProvider)
      .watchAllPartiesForBranches(scope.allowedBranchIds)
      .first;
  final ids = {for (final p in visible) p.id};
  final all = await PartyNameSearch(ref.watch(databaseProvider)).all();
  return buildPartyDuplicatesReport(all.where((p) => ids.contains(p.id)));
});
