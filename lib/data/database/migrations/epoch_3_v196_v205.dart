part of '../database.dart';

// Epoch 3, steps v196 → v205 (tables / reservations / permissions plan,
// docs/plans/2026-10-18-tables-reservations-permissions-plan.md §C-P0).
// New steps are APPENDED here in ascending order (v197 table-reservation
// engine, v198 booking services → products …); the next file starts at v206.
extension Epoch3V196ToV205Migrations on AppDatabase {
  Future<void> _migrateEpoch3V196ToV205(Migrator m, int from) async {
    // v196 — customers are the single reference for reservations (P3): the
    // local party_dedup_suspects report table and, while the retired
    // reservation tables still exist, table_reservations.party_id + party
    // indexes. v201 (§7-أ): the F.1 backfill (`backfillReservationParties`) was
    // removed with the reservation classes — the reservations feature is retired.
    if (from < 196) {
      await _safeMigrate(
        'v196 reservation parties',
        ensureReservationPartiesSchema,
      );
    }
    // v197 — nullable printer paper width; additive and data-preserving.
    if (from < 197) {
      await _safeMigrate('v197 printer paper width', () async {
        await customStatement(
          'ALTER TABLE printers ADD COLUMN paper_width_mm REAL NULL',
        );
      });
    }

    // v198 — INT-03: SQLite AFTER INSERT / AFTER UPDATE sync-stamp triggers on
    // every sync table (sqlite_sync_triggers.dart). DDL only, no table/column
    // change; `IF NOT EXISTS` keeps the v129…v173 update triggers as they are.
    if (from < 198) {
      await _safeMigrate(
        'v198 sqlite sync stamp triggers',
        ensureSqliteSyncStampTriggers,
      );
    }

    // v199 — isolated M1 POS holds; not part of generic sync or legacy holds.
    if (from < 199) {
      await _safeMigrate('v199 M1 POS holds', ensureM1PosHoldsSchema);
    }

    // v200 — storage-location tree + product_locations, warehouse card columns,
    // bond from/to locations, item-card columns, commercial_papers.branch_id
    // (+ best-effort backfill from the safe's branch). Additive, idempotent.
    if (from < 200) {
      await _safeMigrate(
        'v200 inventory locations',
        ensureInventoryLocationsV200,
      );
    }

    // v201 — documents, delivery notes, partial conversion and per-branch
    // permissions (`.agents/qa/schema_201_spec_v2.md` §9-أ). Each step is its
    // own `_safeMigrate` (the upgrade is NOT inside a transaction: an interrupted
    // boot replays every step, and a step whose error is swallowed must not skip
    // the rest). Steps run in the spec's order. NO `DROP`, NO deposit copy, NO
    // touch to `parties.balance` or account 2134 (step 8: the transfer is an
    // operator tool, appendix A-6).
    if (from < 201) {
      await _safeMigrate('v201 delivery notes tables', () async {
        for (final t in <TableInfo>[deliveryNotes, deliveryNoteItems]) {
          try {
            await m.createTable(t);
          } catch (e) {
            if (!isIdempotentMigrationError(e.toString())) rethrow;
          }
        }
      });
      await _safeMigrate('v201 user branch permissions table', () async {
        await m.createTable(userBranchPermissions);
      });
      await _safeMigrate('v201 sales document columns', addV201Columns);
      await _safeMigrate('v201 schema ensure', ensureSchemaV201);
      await _safeMigrate(
        'v201 permissions',
        () => applyV201Permissions(includeExisting: true),
      );
      await _safeMigrate(
        'v201 finance manager branch link',
        linkFinanceManagersToBranches,
      );
      await _safeMigrate(
        'v201 retired tables marker',
        markRetiredBookingTables,
      );
    }

    // v202 — the single generation window (`.agents/qa/schema_202_design_v9.md`
    // §3-أ, §5-ج): 15 new Drift tables, 23 existence-checked columns on ten
    // existing tables, and two data fills. NOT added here on purpose:
    // `journal_entries.created_by` and `commercial_papers.drawer_name` (raw
    // columns that already exist; declared in Drift only). NO raw tables, NO
    // raw indexes, NO permission seeds: those ship with their own waves.
    if (from < 202) {
      await _safeMigrate('v202 new tables', () => createV202Tables(m));
      await _safeMigrate('v202 added columns', addV202Columns);
      await _safeMigrate('v202 data fill', fillV202Data);
    }

    // v203 — price-list channels, modifier stock, combos, tables, report center:
    // 9 new Drift tables, 24 existence-checked columns on nine existing tables
    // and 3 raw columns on `modifier_items`. Additive only: NO data fill, NO
    // foreign keys on the added columns, NO CHECK.
    if (from < 203) {
      // Labels name the content: the numbering guard rejects a label that
      // repeats under two version numbers.
      await _safeMigrate(
          'v203 price list, combo, booking and report tables',
          () => createV203Tables(m));
      await _safeMigrate('v203 price list and table columns', addV203Columns);
      await _safeMigrate('v203 modifier columns', addV203ModifierColumns);
    }
  }
}
