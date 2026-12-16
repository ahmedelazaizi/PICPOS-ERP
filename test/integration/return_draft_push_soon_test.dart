// Defect 354: approval snapshots must not wait for the periodic sync.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/return_drafts_repository.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';

void main() {
  for (final kind in ReturnDraftKind.values) {
    test('a $kind draft requests a push only when its snapshot changes', () async {
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      var requests = 0;
      final repository = ReturnDraftsRepository(db, onSnapshotChanged: () => requests++);
      ReturnDraftInput draft({int? id, double total = 10}) => ReturnDraftInput(
        id: id, kind: kind, originalInvoiceId: 1, quantities: const {1: 1}, total: total,
      );
      final id = await repository.saveDraft(draft());
      expect(requests, 1);
      await repository.saveDraft(draft(id: id));
      expect(requests, 1);
      await repository.saveDraft(draft(id: id, total: 20));
      expect(requests, 2);
    });
  }
}
