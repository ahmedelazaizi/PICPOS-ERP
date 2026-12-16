import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

final cashierHasOpenShiftProvider = StreamProvider.autoDispose<bool>((ref) async* {
  final userId = ref.watch(authProvider.select((auth) => auth.user?.id));
  if (userId == null) return;
  final db = ref.watch(databaseProvider);
  final treasury = ref.watch(treasuryRepositoryProvider);
  await for (final _ in db.select(db.shifts).watch()) {
    yield await treasury.getCurrentOpenShift(userId) != null;
  }
});
