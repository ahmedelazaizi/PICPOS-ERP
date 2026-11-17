import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/trial/trial_limits.dart';
import 'package:picpos_erp/core/trial/trial_policy.dart';
import 'package:picpos_erp/core/trial/trial_state.dart';
import 'package:picpos_erp/core/utils/accounting_post_failure.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/server_rejected_exception.dart';

// The HTTP boundary refuses; no internal accounting or state objects are mocked.
class _RefusingServer implements SyncInterceptor {
  _RefusingServer(this.refusal);
  final ServerRejectedException refusal;
  @override
  bool get isClientModeImpl => true;
  @override
  Future<void> submitJournalEntry({
    required String description, required DateTime date,
    required List<dynamic> lines, String? referenceType, int? referenceId,
    bool isAutoPosted = false, int? costCenterId, int? branchId, String? globalId,
  }) async => throw refusal;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late List<JournalLine> lines;
  late ServerRejectedException refusal;
  late List<TrialLimitException> notifications;

  setUp(() async {
    SyncInterceptor.instance = null;
    TrialState.enforcementEnabled = true;
    TrialState.isActivatedCached = false;
    TrialState.activePolicy = TrialPolicy.defaultTrial;
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    final accounts = await db.select(db.accounts).get();
    final leaves = accounts.where((a) => !accounts.any((c) => c.parentId == a.id)).toList();
    lines = [JournalLine(accountId: leaves[0].id, debit: 1),
      JournalLine(accountId: leaves[1].id, credit: 1)];
    refusal = ServerRejectedException.fromResponse(402,
      '{"error":"trial_limit_reached","code":"trial_limit_reached",'
      '"message":"حد التجربة","kind":"journalEntries","limit":50,'
      '"remaining":{"journalEntries":0,"invoices":40,"products":30}}')!;
    notifications = [];
    TrialEnforcer.onLimitReached = notifications.add;
  });

  tearDown(() async {
    SyncInterceptor.instance = null;
    TrialEnforcer.onLimitReached = null;
    TrialState.enforcementEnabled = false;
    TrialState.isActivatedCached = false;
    TrialState.activePolicy = TrialPolicy.defaultTrial;
    await db.close();
  });

  Future<int> create({bool draft = false}) => db.createJournalEntry(
    description: 'client journal', date: DateTime.now(), lines: lines,
    referenceType: 'daily', asDraft: draft);

  for (final approval in [false, true]) {
    test('trial ${approval ? 'approval' : 'creation'} reports server quota refusal', () async {
      final draftId = approval ? await create(draft: true) : null;
      SyncInterceptor.instance = _RefusingServer(refusal);
      final Future<void> push;
      if (draftId == null) {
        push = create().then((_) {});
      } else {
        final approver = (await db.select(db.users).get()).first.id;
        push = db.approveJournalEntry(draftId, approver);
      }
      await expectLater(push, throwsA(same(refusal)));
      expect(notifications, hasLength(1));
      expect(notifications.single.kind, TrialLimitKind.journalEntries);
      expect(notifications.single.usage.journalEntries, 50);
      // HTTP follows local commit: never pretend that throwing rolled it back.
      expect(await db.select(db.journalEntries).get(), hasLength(1));
    });
  }

  test('queued post-commit refusal still notifies the trial UI', () async {
    SyncInterceptor.instance = _RefusingServer(refusal);
    await PostCommitQueue.run(() => create());
    expect(notifications, hasLength(1));
  });

  ServerRejectedException identityRefusal() => ServerRejectedException.fromResponse(409,
    '{"error":"source identity conflict","code":"journal_source_identity_required"}')!;

  for (final deferred in [false, true]) {
    test('source identity refusal is visible and durable (deferred: $deferred)', () async {
      final conflict = identityRefusal();
      SyncInterceptor.instance = _RefusingServer(conflict);
      if (deferred) {
        await PostCommitQueue.run(() => create());
      } else {
        await expectLater(create(), throwsA(same(conflict)));
      }
      final conflicts = await db.select(db.syncConflictLog).get();
      expect(conflicts, hasLength(1));
      expect(conflicts.single.conflictTable, 'journals');
      expect(conflicts.single.resolution, 'skipped');
      expect(conflicts.single.clientPayload, contains('journal_source_identity_required'));
      expect(await db.auditDashboardDao.getUnresolvedConflictCount(), 1);
      expect(notifications, isEmpty, reason: 'an identity conflict is not a quota error');
    });
  }

  test('approval source identity refusal remains an unresolved conflict', () async {
    final draftId = await create(draft: true);
    final conflict = identityRefusal();
    SyncInterceptor.instance = _RefusingServer(conflict);
    final approver = (await db.select(db.users).get()).first.id;
    await expectLater(db.approveJournalEntry(draftId, approver), throwsA(same(conflict)));
    expect(await db.auditDashboardDao.getUnresolvedConflictCount(), 1);
    expect(notifications, isEmpty);
  });

  for (final status in [402, 409]) {
    test('activated push keeps legacy error handling unchanged ($status)', () async {
      TrialState.isActivatedCached = true;
      SyncInterceptor.instance = _RefusingServer(status == 402 ? refusal : identityRefusal());
      final id = await create();
      expect(id, greaterThan(0));
      expect(notifications, isEmpty);
      expect(await db.select(db.syncConflictLog).get(), isEmpty);
    });
  }
}
