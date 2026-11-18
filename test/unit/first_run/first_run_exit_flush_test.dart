import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_draft_store.dart';

void main() {
  test('DEFECT-089 exit waits for an autosave already in flight', () async {
    final writeGate = Completer<void>();
    var saved = false;
    final store = FirstRunDraftStore(
      read: (_) async => null,
      write: (_, _) async {
        await writeGate.future;
        saved = true;
      },
    );
    addTearDown(store.dispose);
    store.scheduleSave(store.fresh());
    final autosave = store.flush();
    var flushed = false;
    final exit = store.flushForExit().then((_) => flushed = true);
    await Future<void>.delayed(Duration.zero);
    expect(flushed, isFalse);
    writeGate.complete();
    await Future.wait([autosave, exit]);
    expect(saved, isTrue);
    expect(flushed, isTrue);
  });

  test(
    'DEFECT-089 an older failed save cannot replace a newer queued draft',
    () async {
      final firstWrite = Completer<void>();
      final settings = <String, String>{};
      var writes = 0;
      final store = FirstRunDraftStore(
        read: (key) async => settings[key],
        write: (key, text) async {
          if (++writes == 1) {
            await firstWrite.future;
            throw StateError('first write failed');
          }
          settings[key] = text;
        },
      );
      addTearDown(store.dispose);
      store.scheduleSave(store.fresh().copyWith(companyName: 'قديم'));
      final older = store.flush();
      await Future<void>.delayed(Duration.zero);
      store.scheduleSave(store.fresh().copyWith(companyName: 'جديد'));
      final newer = store.flush();
      firstWrite.complete();
      await Future.wait([older, newer]);
      await store.flushForExit();
      expect((await store.load())!.companyName, 'جديد');
    },
  );

  test(
    'DEFECT-089 failed save blocks exit and retains draft for retry',
    () async {
      var writable = false;
      String? saved;
      final store = FirstRunDraftStore(
        read: (_) async => saved,
        write: (_, text) async {
          if (!writable) throw StateError('disk full');
          saved = text;
        },
      );
      addTearDown(store.dispose);
      store.scheduleSave(store.fresh().copyWith(companyName: 'آخر تعديل'));
      await expectLater(store.flushForExit(), throwsStateError);
      expect(saved, isNull);
      writable = true;
      await store.flushForExit();
      expect((await store.load())!.companyName, 'آخر تعديل');
    },
  );
}
