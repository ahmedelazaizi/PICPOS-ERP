// WP3b — إصلاحُ إقلاعٍ idempotent لإعداد أغراض الحسابات.
//
// يُستدعى من الإقلاع **بعد** `ensureStagedTransferAccounts` (ترتيبٌ مقصود:
// حساب «بضاعة بالطريق» يأخذ 1138 أوّلاً ثم نأخذ 1139) وقبل التدقيق.
//
// القواعد:
//  • يضيف الحسابات/الربط الناقصة فقط (1139 نصف مصنّع، 318 أرصدة افتتاحية،
//    2136 التزام الولاء) — لا يحذف حساباً أبداً.
//  • لا يُعيد توجيه ربطٍ قائمٍ إلى حسابٍ عليه قيود (يتركه ويحذّر التدقيق).
//  • نوع 4211/4212 يُصحَّح إلى contra_revenue (تصنيفٌ لا أثر له على الصافي:
//    التقارير تعالج النوعين).
//  • الأغراض المحذوفة ([kRetiredPurposes]) تُنقل تخصيصاتُها اليدوية إلى الغرض
//    الباقي ثم تُحذف صفوفُها.
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../../../core/utils/uuid_v7.dart';
import '../database.dart';

class _NewAccountSpec {
  final String code;
  final String name;
  final String type;
  final String normal;
  final int level;
  final String parentCode;
  final String purpose;
  const _NewAccountSpec(
    this.code,
    this.name,
    this.type,
    this.normal,
    this.level,
    this.parentCode,
    this.purpose,
  );
}

const List<_NewAccountSpec> _kNewAccounts = [
  _NewAccountSpec('1139', 'مخزون نصف مصنّع', 'asset', 'debit', 4, '113',
      'semi_finished'),
  _NewAccountSpec('318', 'أرصدة افتتاحية', 'equity', 'credit', 3, '31',
      'opening_equity'),
  _NewAccountSpec('2136', 'التزام نقاط الولاء', 'liability', 'credit', 4,
      '213', 'loyalty_liability'),
  // الاستبدال كخصم قبل الضريبة (قرار المحاسب) + إيراد مؤجل عند الكسب
  // (المذكّرة 1-د): حسابٌ مقابلُ إيراد تحت 42 مدينُه عند الكسب.
  _NewAccountSpec('4213', 'إيراد مؤجل لنقاط الولاء', 'contra_revenue', 'debit',
      3, '42', 'loyalty_deferral'),
  // انتهاء صلاحية النقاط (المذكّرة 1-د/1-هـ): مدين 2136 / دائن هذا الحساب.
  _NewAccountSpec('415', 'إيراد نقاط ولاء منتهية', 'revenue', 'credit', 3, '41',
      'loyalty_breakage_revenue'),
];

/// أغراضُ العكسِ-الإيراد التي يجب أن يكون حسابُها `contra_revenue`.
const List<String> _kContraPurposes = ['sales_return', 'sales_discount'];

extension AccountPurposeRepair on AppDatabase {
  /// يُنفَّذ كلَّ إقلاع (غير العميل). يعيد وصفَ ما فعله (فارغ = لا تغيير).
  Future<List<String>> ensureAccountPurposeConfiguration() async {
    final did = <String>[];
    await transaction(() async {
      final created = <String, Account>{};
      for (final spec in _kNewAccounts) {
        final acc = await _ensureWp3bAccount(spec, did);
        if (acc != null) created[spec.purpose] = acc;
      }
      for (final e in created.entries) {
        await _ensureGlobalMapping(e.key, e.value, did);
      }
      await _repointLegacyOpeningEquity(created['opening_equity'], did);
      await _fixContraRevenueTypes(did);
      await _retireDuplicatePurposes(did);
    });
    for (final m in did) {
      debugPrint('[Startup] account-purpose repair: $m');
    }
    return did;
  }

  /// نسخةٌ لا ترمي أبداً (للإقلاع): الفشل يُسجَّل فقط.
  Future<List<String>> ensureAccountPurposeConfigurationSafe() async {
    try {
      return await ensureAccountPurposeConfiguration();
    } catch (e) {
      debugPrint('[Startup] ensureAccountPurposeConfiguration: $e');
      return const <String>[];
    }
  }

  Future<Account?> _ensureWp3bAccount(
    _NewAccountSpec s,
    List<String> did,
  ) async {
    final atCode = await getAccountByCode(s.code);
    if (atCode != null && atCode.name == s.name) return atCode;
    // نفس الاسم في رمزٍ آخر (أُنشئ سابقاً بعد تعارض رمز).
    final byName = await (select(accounts)
          ..where((a) =>
              a.name.equals(s.name) &
              a.accountType.equals(s.type) &
              a.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull();
    if (byName != null) return byName;

    var code = s.code;
    if (atCode != null) {
      // الرمز المقترح مشغولٌ بحسابٍ آخر: أوّل رمزٍ حرّ بعده.
      var n = int.tryParse(s.code);
      if (n == null) {
        did.add('${s.purpose}: code ${s.code} taken and not numeric — skipped');
        return null;
      }
      do {
        n = n! + 1;
        code = '$n';
      } while (await getAccountByCode(code) != null);
      did.add('${s.purpose}: code ${s.code} taken by "${atCode.name}" — '
          'using $code');
    }
    final parent = await getAccountByCode(s.parentCode);
    await into(accounts).insert(
      AccountsCompanion.insert(
        code: code,
        name: s.name,
        accountType: s.type,
        parentId: Value(parent?.id),
        accountNature: const Value('detail'),
        normalBalance: Value(s.normal),
        level: Value(parent != null ? parent.level + 1 : s.level),
        isSystem: const Value(true),
        globalId: Value(UuidV7.deriveSeedGlobalId(
            table: 'accounts', seedKey: 'wp3b_account_${s.code}')),
      ),
    );
    did.add('created account $code ${s.name} (${s.purpose})');
    return getAccountByCode(code);
  }

  Future<List<AccountMapping>> _globalRows(String purpose) =>
      (select(accountMappings)
            ..where((m) => m.purpose.equals(purpose) & m.costCenterId.isNull())
            ..orderBy([(m) => OrderingTerm.asc(m.id)]))
          .get();

  Future<void> _ensureGlobalMapping(
    String purpose,
    Account account,
    List<String> did,
  ) async {
    if ((await _globalRows(purpose)).isNotEmpty) return;
    await into(accountMappings).insert(
      AccountMappingsCompanion.insert(
        purpose: purpose,
        accountId: account.id,
        description: Value('Default mapping for $purpose'),
      ),
    );
    did.add('mapped $purpose -> ${account.code} ${account.name}');
  }

  Future<int> _postedLines(int accountId) async =>
      await (selectOnly(journalEntryLines)
            ..addColumns([journalEntryLines.id.count()])
            ..where(journalEntryLines.accountId.equals(accountId)))
          .map((r) => r.read(journalEntryLines.id.count()) ?? 0)
          .getSingle();

  /// `opening_equity` على 313 المشترك مع `retained_earnings` (بذرةٌ قديمة):
  /// يُنقل إلى 318 **فقط** إن لم يكن على 313 قيد. وإلا يُترك ويحذّر التدقيق.
  Future<void> _repointLegacyOpeningEquity(
    Account? target,
    List<String> did,
  ) async {
    if (target == null) return;
    final rows = await _globalRows('opening_equity');
    if (rows.isEmpty) return;
    final row = rows.first;
    if (row.accountId == target.id) return;
    final retained = await _globalRows('retained_earnings');
    final sharesRetained =
        retained.isNotEmpty && retained.first.accountId == row.accountId;
    if (!sharesRetained) return; // اختيارُ المستخدم — لا يُمسّ
    final posted = await _postedLines(row.accountId);
    if (posted > 0) {
      did.add('opening_equity kept on shared retained-earnings account '
          '(id ${row.accountId}, $posted posted lines) — audit will warn');
      return;
    }
    await (update(accountMappings)..where((m) => m.id.equals(row.id))).write(
      AccountMappingsCompanion(accountId: Value(target.id)),
    );
    did.add('repointed opening_equity -> ${target.code} ${target.name}');
  }

  Future<void> _fixContraRevenueTypes(List<String> did) async {
    for (final purpose in _kContraPurposes) {
      final rows = await _globalRows(purpose);
      final acc = rows.isNotEmpty
          ? await getAccountById(rows.first.accountId)
          : await getAccountByCode(
              AccountingDaoReadsExt.accountPurposes[purpose]!);
      if (acc == null || acc.accountType == 'contra_revenue') continue;
      if (acc.accountType != 'revenue') continue; // نوعٌ مخصَّص آخر — لا يُمسّ
      await (update(accounts)..where((a) => a.id.equals(acc.id))).write(
        const AccountsCompanion(
          accountType: Value('contra_revenue'),
          normalBalance: Value('debit'),
        ),
      );
      did.add('account ${acc.code} ($purpose) type revenue -> contra_revenue');
    }
  }

  Future<void> _retireDuplicatePurposes(List<String> did) async {
    for (final e in kRetiredPurposes.entries) {
      final alias = e.key;
      final target = e.value;
      final aliasRows = await (select(accountMappings)
            ..where((m) => m.purpose.equals(alias)))
          .get();
      if (aliasRows.isEmpty) continue;
      final aliasGlobal = aliasRows.where((m) => m.costCenterId == null);
      if (target != null && aliasGlobal.isNotEmpty) {
        final a = aliasGlobal.first;
        final userEdited = a.description != 'Default mapping for $alias';
        final targetRows = await _globalRows(target);
        if (userEdited) {
          // تخصيصٌ يدويٌّ على الاسم المستعار كان يغلب (`alias ?? target`):
          // يُحفظ على الغرض الباقي إن لم يخصَّص الأخيرُ يدوياً.
          if (targetRows.isEmpty) {
            await into(accountMappings).insert(
              AccountMappingsCompanion.insert(
                purpose: target,
                accountId: a.accountId,
                description: Value('Migrated from $alias'),
              ),
            );
            did.add('moved custom $alias mapping to $target');
          } else if (targetRows.first.accountId != a.accountId &&
              targetRows.first.description == 'Default mapping for $target') {
            await (update(accountMappings)
                  ..where((m) => m.id.equals(targetRows.first.id)))
                .write(AccountMappingsCompanion(
              accountId: Value(a.accountId),
              description: Value('Migrated from $alias'),
            ));
            did.add('moved custom $alias mapping to $target');
          }
        }
      }
      await (delete(accountMappings)..where((m) => m.purpose.equals(alias)))
          .go();
      did.add('removed retired purpose "$alias" '
          '(${aliasRows.length} mapping row(s))');
    }
  }
}
