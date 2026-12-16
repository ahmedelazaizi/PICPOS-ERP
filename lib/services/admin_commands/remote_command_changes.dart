import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

final _changes = StreamController<int>.broadcast(sync: true);
int _epoch = 0;

void announceRemoteCommandExecuted() => _changes.add(++_epoch);

final remoteCommandsEpochProvider = StreamProvider<int>((ref) async* {
  yield _epoch;
  yield* _changes.stream;
});
