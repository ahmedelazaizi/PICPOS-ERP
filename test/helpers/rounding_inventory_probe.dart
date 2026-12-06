// ═══════════════════════════════════════════════════════════════════════════
// أداة جرد التقريب (ح-5 الخطوة أ): تقيس ما يصل إلى كاتب القيد من باقٍ.
// ═══════════════════════════════════════════════════════════════════════════
//
// لا تغيير في lib/. الفكرة: كاتب القيد (`createJournalEntry`) يقرّب كل سطر
// على حدة ثم يجمع بالوحدات الصغرى؛ فإن بقي فرق ≠ 0 أضاف سطراً على حساب الغرض
// `rounding_difference` (وفي وضع العميل بلا الحساب يدمجه في أكبر طرف). فقياس
// الباقي قبل الكاتب يساوي قراءة ذلك السطر من القيد المحفوظ:
//
//     residualMinor (مدين − دائن قبل الكاتب) = دائن − مدين لسطر rounding_difference
//
// وسياسة تقريب النقد (خطوات 0.05 …) تكتب هي أيضاً على الحساب نفسه عن قصد؛ لذا
// يُمرَّر مقدارها [policyAdjMinor] (موجب = مدين) فيُطرح، ويبقى ما أضافه الكاتب.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/database.dart';

/// ما حُفظ لقيدٍ واحد.
class EntryProbe {
  EntryProbe({
    required this.id,
    required this.referenceType,
    required this.debitMinor,
    required this.creditMinor,
    required this.roundingNetCreditMinor,
    required this.roundingLines,
    this.cashRoundingNetCreditMinor = 0,
    this.cashRoundingLines = 0,
  });

  final int id;
  final String? referenceType;
  final int debitMinor;
  final int creditMinor;

  /// (دائن − مدين) بالوحدات الصغرى لأسطر حساب `rounding_difference`.
  final int roundingNetCreditMinor;
  final int roundingLines;

  /// DEFECT-217: (دائن − مدين) لأسطر حساب `cash_rounding` (سياسة تقريب النقد).
  final int cashRoundingNetCreditMinor;
  final int cashRoundingLines;

  @override
  String toString() => 'JE#$id[$referenceType] Dr=$debitMinor Cr=$creditMinor '
      'roundingLines=$roundingLines roundingNetCr=$roundingNetCreditMinor '
      'cashRoundingLines=$cashRoundingLines '
      'cashRoundingNetCr=$cashRoundingNetCreditMinor';
}

/// نتيجة تشغيل مسار ترحيل واحد.
class PathProbe {
  PathProbe({
    required this.entries,
    required this.error,
    required this.failedAutoposts,
    required this.policyAdjMinor,
  });

  final List<EntryProbe> entries;
  final Object? error;
  final int failedAutoposts;
  final int policyAdjMinor;

  /// الباقي الذي وصل الكاتب بالوحدات الصغرى (مجموع القيود المنشأة).
  int get residualMinor {
    // سطر السياسة على `cash_rounding` يُطرح مقداره المقصود [policyAdjMinor]؛
    // فإن خالفه (سطر ناقص/زائد) ظهر الفرق باقياً.
    var sum = 0;
    for (final e in entries) {
      sum += e.roundingNetCreditMinor + e.cashRoundingNetCreditMinor;
    }
    return sum + policyAdjMinor;
  }

  /// أسطر `rounding_difference` (باقي الحساب فقط بعد DEFECT-217).
  int get roundingLines => entries.fold<int>(0, (s, e) => s + e.roundingLines);

  /// أسطر `cash_rounding` (التقريب النقدي المقصود).
  int get cashRoundingLines =>
      entries.fold<int>(0, (s, e) => s + e.cashRoundingLines);

  /// صافي (دائن − مدين) على `cash_rounding` عبر كل القيود.
  int get cashRoundingNetCreditMinor =>
      entries.fold<int>(0, (s, e) => s + e.cashRoundingNetCreditMinor);

  /// هل أنتج المسار قيداً واحداً على الأقل بلا خطأ ولا فشل ترحيل.
  bool get posted => error == null && failedAutoposts == 0 && entries.isNotEmpty;

  /// باقٍ في قيدٍ منفرد (يمنع أن يُلغي باقي قيدٍ باقيَ آخر: قيد وعكسه).
  bool get anyEntryResidual =>
      policyAdjMinor == 0 &&
      entries.any((e) =>
          e.roundingNetCreditMinor != 0 || e.cashRoundingNetCreditMinor != 0);

  /// «ناجح» بمعيار ح-5: قيد صدر، لا خطأ، لا باقٍ، وبلا سطر فرق تقريب زائد.
  bool get zeroResidual =>
      posted && residualMinor == 0 && !anyEntryResidual;

  String describe(String label) =>
      '[ROUNDING-INV] $label: entries=${entries.length} '
      'residualMinor=$residualMinor roundingLines=$roundingLines '
      'cashRoundingLines=$cashRoundingLines '
      'failedAutoposts=$failedAutoposts error=${error ?? "-"} '
      '${entries.join(" | ")}';
}

class RoundingProbe {
  RoundingProbe(this.db);

  final AppDatabase db;
  int? _roundingAccountId;
  int? _cashRoundingAccountId;

  Future<int?> roundingAccountId() async {
    _roundingAccountId ??=
        (await db.getLeafAccountByPurpose('rounding_difference'))?.id;
    return _roundingAccountId;
  }

  Future<int?> cashRoundingAccountId() async {
    _cashRoundingAccountId ??=
        (await db.getLeafAccountByPurpose('cash_rounding'))?.id;
    return _cashRoundingAccountId;
  }

  Future<int> _maxEntryId() async {
    final r = await db
        .customSelect('SELECT COALESCE(MAX(id),0) m FROM journal_entries')
        .getSingle();
    return r.data['m'] as int;
  }

  Future<int> _failedAutoposts() async {
    final r = await db
        .customSelect('SELECT COUNT(*) c FROM failed_autoposts')
        .getSingle();
    return r.data['c'] as int;
  }

  /// يشغّل [action] ثم يقرأ كل القيود الجديدة. الخطأ المرمي يُلتقط ويُسجَّل.
  Future<PathProbe> run(
    Future<void> Function() action, {
    int policyAdjMinor = 0,
  }) async {
    final roundingId = await roundingAccountId();
    final cashRoundingId = await cashRoundingAccountId();
    final mark = await _maxEntryId();
    final failedBefore = await _failedAutoposts();
    Object? error;
    try {
      await action();
    } catch (e) {
      error = e;
    }
    final rows = await db.customSelect(
      'SELECT id, reference_type FROM journal_entries WHERE id > ? ORDER BY id',
      variables: [Variable.withInt(mark)],
    ).get();
    final entries = <EntryProbe>[];
    for (final row in rows) {
      final id = row.data['id'] as int;
      final lines = await (db.select(db.journalEntryLines)
            ..where((l) => l.entryId.equals(id)))
          .get();
      var d = 0, c = 0, net = 0, n = 0, cashNet = 0, cashN = 0;
      for (final l in lines) {
        d += FinancialUtils.toMinorUnits(l.debit);
        c += FinancialUtils.toMinorUnits(l.credit);
        if (cashRoundingId != null && l.accountId == cashRoundingId) {
          cashN++;
          cashNet += FinancialUtils.toMinorUnits(l.credit) -
              FinancialUtils.toMinorUnits(l.debit);
        }
        if (roundingId != null && l.accountId == roundingId) {
          n++;
          net += FinancialUtils.toMinorUnits(l.credit) -
              FinancialUtils.toMinorUnits(l.debit);
        }
      }
      entries.add(EntryProbe(
        id: id,
        referenceType: row.data['reference_type'] as String?,
        debitMinor: d,
        creditMinor: c,
        roundingNetCreditMinor: net,
        roundingLines: n,
        cashRoundingNetCreditMinor: cashNet,
        cashRoundingLines: cashN,
      ));
    }
    return PathProbe(
      entries: entries,
      error: error,
      failedAutoposts: (await _failedAutoposts()) - failedBefore,
      policyAdjMinor: policyAdjMinor,
    );
  }
}

/// سبب موحّد لرسالة التأكيد.
String residualReason(PathProbe p, String label) => p.describe(label);
