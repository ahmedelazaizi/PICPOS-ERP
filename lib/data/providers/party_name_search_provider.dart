import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/party_name_match.dart';
import '../database/daos/party_name_search.dart';
import 'providers.dart';

final partyNameMatchesProvider = FutureProvider.family<List<PartyNameMatch>, String>(
  (ref, name) => PartyNameSearch(ref.read(databaseProvider)).find(name),
);

/// معرّفُ الطرف ← رمزُ حسابه في الدليل (مثل `1121-00012`).
final partyAccountCodesProvider =
    FutureProvider.autoDispose<Map<int, String>>((ref) async => {
          for (final p in await PartyNameSearch(ref.read(databaseProvider)).all())
            p.id: ?p.accountCode,
        });
