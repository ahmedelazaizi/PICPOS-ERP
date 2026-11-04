part of 'database.dart';

// ═══ INT-03 (2026-11-04): ختمُ `last_modified_at` عند الإدراج على SQLite ═══
//
// سحبُ الدلتا (`GET /api/sync/pull`) يرشّح بـ`last_modified_at IS NOT NULL
// AND >= since`. على PostgreSQL يختم المُشغِّلُ `fn_bump_row_version` العمودَ
// عند كلّ INSERT في [AppDatabase._syncHardenedTables]
// (`database_pg_sync_infra.dart`). أمّا SQLite فمُشغِّلُه v129 `AFTER UPDATE`
// وحده (`epoch_3_v119_v133.dart`)، فكان كلُّ صفٍّ جديدٍ على خادم SQLite
// يُولَد بـ`NULL` ولا يصل الأجهزةَ الأخرى إلا بسحبٍ كامل.
//
// والإصلاحُ بلا تغيير schema ولا هجرة: كلُّ إدراجٍ يمرّ بـ`into(table)` —
// وهو مسارُ الـDAOs والمستودعات واستراتيجيات المزامنة ومعالجات الـAPI معاً —
// يضيف الختمَ إلى قيم الإدراج نفسِها إن لم يحمله الصفّ (غائبٌ أو null).
// فلا UPDATE لاحق، ولا يتحرّك `row_version` (يبقى 0 كما على PostgreSQL).
//
// الحدود (مقصودة): على PostgreSQL لا شيء هنا (المُشغِّل يختم ويغلب)؛ والقيمةُ
// الصريحةُ التي يحملها الصفّ تُحترم (صفٌّ مسحوبٌ يُطبَّق بختم الخادم). ولا
// يشمل `batch.insert` ولا SQL الخامّ (`customStatement('INSERT …')`) لأنّهما
// لا يمرّان بـ`into` — والسحبُ على العميل يكتب بـSQL خامّ عمداً.
//
// الساعةُ ساعةُ Dart نفسُها التي يحسب منها الخادمُ `serverTime`، بدقّة الثانية
// (drift يخزّن DateTime ثوانيَ على SQLite).

final Set<String> _stampOnInsertTables = {...AppDatabase._syncHardenedTables};

const String _lastModifiedAtColumn = 'last_modified_at';

/// The stamping insert statement for [table], or null for a plain one.
InsertStatement<T, D>? _syncStampedInto<T extends Table, D>(
  AppDatabase db,
  TableInfo<T, D> table,
) {
  if (db._isPostgres) return null;
  if (!_stampOnInsertTables.contains(table.actualTableName)) return null;
  if (!table.columnsByName.containsKey(_lastModifiedAtColumn)) return null;
  return _StampedInsertStatement<T, D>(db, table);
}

class _StampedInsertStatement<T extends Table, D>
    extends InsertStatement<T, D> {
  _StampedInsertStatement(super.database, super.table);

  @override
  GenerationContext createContext(
    Insertable<D> entry,
    InsertMode mode, {
    UpsertClause<T, D>? onConflict,
    bool returning = false,
  }) => super.createContext(
    _StampedInsertable<D>(entry),
    mode,
    onConflict: onConflict,
    returning: returning,
  );
}

/// [inner]'s columns plus `last_modified_at = now` when it carries none.
class _StampedInsertable<D> implements Insertable<D> {
  _StampedInsertable(this._inner);

  final Insertable<D> _inner;

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final columns = _inner.toColumns(nullToAbsent);
    final current = columns[_lastModifiedAtColumn];
    final unset =
        current == null || (current is Variable && current.value == null);
    if (!unset) return columns;
    return {
      ...columns,
      _lastModifiedAtColumn: Variable<DateTime>(DateTime.now()),
    };
  }
}
