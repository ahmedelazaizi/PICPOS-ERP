// WP3a — فاحصُ إعداد أغراض الحسابات (posting_engine_design.md B.4).
//
// قراءةٌ فقط: لا يكتب ولا يرمي ولا يمنع. يقارن `account_mappings` والدليلَ
// بالسجلّ ([kAccountPurposeRegistry]) ويُرجع تقريراً مُهيكلاً. وضعُ «الإنفاذ»
// (رفض البيع/الشراء عند خطأ) يُفعَّل في WP3b فقط.
import '../database.dart';
import 'account_purpose_registry.dart';

/// مشكلةٌ (أو ملاحظةٌ) على غرضٍ واحد.
enum AccountPurposeIssue {
  /// لا ربط عاماً: الترحيل يسقط صامتاً إلى الرمز الافتراضي.
  unmapped,

  /// لا ربط ولا حساب بالرمز الافتراضي (الطرف يُتخطّى أو يُرفض بحسب المنادي).
  fallbackAccountMissing,

  /// الربط يشير إلى معرّف حساب غير موجود.
  mappingAccountMissing,

  /// الحساب المربوط غير فعّال.
  inactive,

  /// الحساب المربوط تجميعي (`view`): الـDAO يعيد توجيهه صامتاً لأول ورقة.
  summaryAccount,

  /// نوع الحساب لا يطابق المسموح للغرض.
  wrongKind,

  /// الحساب نفسه مربوط بغرض آخر والسجلّ يقول «منفصلان».
  sharedAccount,

  /// أكثر من صفّ ربط عام للغرض نفسه (الـDAO يختار `limit(1)` بلا ترتيب).
  multipleMappingRows,

  /// (معلومة) الغرض مقترح في السجلّ ولا يقرؤه الترحيل بعد.
  notWired,

  /// (معلومة) الغرض يحتاج حساباً جديداً غير مزروع.
  needsNewAccount,
}

/// المعلومات غير المعدودة مشكلة.
const Set<AccountPurposeIssue> kInformationalIssues = {
  AccountPurposeIssue.notWired,
  AccountPurposeIssue.needsNewAccount,
};

enum AccountPurposeSource { mapping, fallback, none }

class AccountPurposeFinding {
  final AccountPurposeSpec spec;
  final AccountPurposeSource source;
  final int? accountId;
  final String? accountCode;
  final String? accountName;
  final String? accountType;
  final String? accountNature;
  final bool? accountActive;

  /// للحساب التجميعي: الورقة التي يعيد `getLeafAccountByPurpose` توجيهه إليها.
  final String? reroutedToCode;

  final Set<AccountPurposeIssue> issues;

  /// الأغراض التي تشارك هذا الحساب (لـ [AccountPurposeIssue.sharedAccount]).
  final List<String> sharedWith;

  const AccountPurposeFinding({
    required this.spec,
    required this.source,
    required this.issues,
    this.accountId,
    this.accountCode,
    this.accountName,
    this.accountType,
    this.accountNature,
    this.accountActive,
    this.reroutedToCode,
    this.sharedWith = const [],
  });

  String get key => spec.key;

  /// المشاكل الفعلية (بلا المعلومات).
  Set<AccountPurposeIssue> get problems =>
      issues.where((i) => !kInformationalIssues.contains(i)).toSet();

  bool get hasProblem => problems.isNotEmpty;

  /// حالة العرض الأحادية للواجهة (الأشدّ أولاً).
  AccountPurposeIssue? get primaryProblem {
    const order = [
      AccountPurposeIssue.mappingAccountMissing,
      AccountPurposeIssue.fallbackAccountMissing,
      AccountPurposeIssue.inactive,
      AccountPurposeIssue.summaryAccount,
      AccountPurposeIssue.wrongKind,
      AccountPurposeIssue.sharedAccount,
      AccountPurposeIssue.multipleMappingRows,
      AccountPurposeIssue.unmapped,
    ];
    for (final i in order) {
      if (issues.contains(i)) return i;
    }
    return null;
  }

  String describe() {
    final p = problems.map((i) => i.name).join('+');
    final acct = accountCode == null ? '-' : accountCode!;
    final share = sharedWith.isEmpty ? '' : ' shares=${sharedWith.join('/')}';
    final reroute = reroutedToCode == null ? '' : ' ->$reroutedToCode';
    return '$key[$acct$reroute]:$p$share';
  }
}

class AccountPurposeAuditReport {
  final List<AccountPurposeFinding> findings;

  /// مفاتيح في `account_mappings` لا يعرفها السجلّ.
  final List<String> unknownMappedPurposes;

  const AccountPurposeAuditReport({
    required this.findings,
    this.unknownMappedPurposes = const [],
  });

  AccountPurposeFinding? find(String key) {
    for (final f in findings) {
      if (f.key == key) return f;
    }
    return null;
  }

  int _count(bool Function(AccountPurposeFinding) test) =>
      findings.where(test).length;

  int get totalPurposes => findings.length;
  int get mandatoryPurposes => _count((f) => f.spec.mandatory);
  int get okPurposes => _count((f) => !f.hasProblem);
  int countIssue(AccountPurposeIssue i) => _count((f) => f.issues.contains(i));

  /// مشاكل على أغراض إلزامية.
  List<AccountPurposeFinding> get errors =>
      findings.where((f) => f.spec.mandatory && f.hasProblem).toList();

  /// مشاكل على أغراض غير إلزامية.
  List<AccountPurposeFinding> get warnings =>
      findings.where((f) => !f.spec.mandatory && f.hasProblem).toList();

  /// بوّابة الإقلاع المستقبلية (WP3b): لا أخطاء على أغراض إلزامية.
  bool get isConfigurationValid => errors.isEmpty;

  /// الوضع الصارم (WP3b): لا مشكلة على أيّ غرض، ولا ربط بغرضٍ مجهول.
  bool get isStrictlyValid =>
      errors.isEmpty && warnings.isEmpty && unknownMappedPurposes.isEmpty;

  /// أزواج الأغراض التي تتشارك حساباً (مرتّبة، كلّ زوج مرة).
  List<String> get sharedPairs {
    final out = <String>{};
    for (final f in findings) {
      for (final o in f.sharedWith) {
        final pair = [f.key, o]..sort();
        out.add('${pair[0]}+${pair[1]}');
      }
    }
    return out.toList()..sort();
  }

  /// أول [n] مشاكل (الإلزامية أولاً).
  List<String> firstProblems([int n = 5]) => [
        ...errors.map((f) => f.describe()),
        ...warnings.map((f) => f.describe()),
      ].take(n).toList();

  /// سطر سجلّ موجز `[ACCOUNT-AUDIT]` (بلا الوسم، يضيفه المنادي).
  String summaryLine({int firstN = 5}) {
    final first = firstProblems(firstN);
    return 'purposes=$totalPurposes mandatory=$mandatoryPurposes '
        'ok=$okPurposes '
        'unmapped=${countIssue(AccountPurposeIssue.unmapped)} '
        'summary=${countIssue(AccountPurposeIssue.summaryAccount)} '
        'inactive=${countIssue(AccountPurposeIssue.inactive)} '
        'wrongKind=${countIssue(AccountPurposeIssue.wrongKind)} '
        'shared=${countIssue(AccountPurposeIssue.sharedAccount)} '
        'missing=${countIssue(AccountPurposeIssue.fallbackAccountMissing) + countIssue(AccountPurposeIssue.mappingAccountMissing)} '
        'notWired=${countIssue(AccountPurposeIssue.notWired)} '
        'needsNewAccount=${countIssue(AccountPurposeIssue.needsNewAccount)} '
        'errors=${errors.length} warnings=${warnings.length}'
        '${first.isEmpty ? '' : ' first: ${first.join('; ')}'}';
  }
}

class AccountPurposeAudit {
  AccountPurposeAudit._();

  /// يفحص القاعدة. **قراءةٌ فقط**.
  static Future<AccountPurposeAuditReport> run(AppDatabase db) async {
    final accounts = await db.select(db.accounts).get();
    final mappings = await db.select(db.accountMappings).get();
    return evaluate(accounts, mappings);
  }

  /// نفس الفحص على بياناتٍ محمّلة (للشاشة: لا حاجة لقاعدة بيانات ثانية).
  static AccountPurposeAuditReport evaluate(
    List<Account> allAccounts,
    List<AccountMapping> allMappings,
  ) {
    final byId = {for (final a in allAccounts) a.id: a};
    // `getAccountByCode` يأخذ `limit(1)` — أول صفٍّ بالرمز.
    final byCode = <String, Account>{};
    for (final a in allAccounts) {
      byCode.putIfAbsent(a.code, () => a);
    }
    final globalRows = allMappings.where((m) => m.costCenterId == null).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final rowsByPurpose = <String, List<int>>{};
    for (final r in globalRows) {
      (rowsByPurpose[r.purpose] ??= []).add(r.accountId);
    }

    // الحساب الفعّال لكل غرض (مثل `getAccountByPurpose` دون إعادة التوجيه).
    final drafts = <String, _Draft>{};
    for (final spec in kAccountPurposeRegistry) {
      final ids = rowsByPurpose[spec.key];
      final issues = <AccountPurposeIssue>{};
      Account? acct;
      var source = AccountPurposeSource.none;
      if (ids != null && ids.isNotEmpty) {
        source = AccountPurposeSource.mapping;
        acct = byId[ids.first];
        if (acct == null) issues.add(AccountPurposeIssue.mappingAccountMissing);
        if (ids.length > 1) issues.add(AccountPurposeIssue.multipleMappingRows);
      } else {
        if (spec.inDaoMap) {
          issues.add(AccountPurposeIssue.unmapped);
        } else {
          issues.add(AccountPurposeIssue.notWired);
        }
        if (spec.defaultCode != null) {
          source = AccountPurposeSource.fallback;
          acct = byCode[spec.defaultCode];
          if (acct == null && spec.inDaoMap) {
            issues.add(AccountPurposeIssue.fallbackAccountMissing);
          }
        }
      }
      if (spec.needsNewAccount) issues.add(AccountPurposeIssue.needsNewAccount);
      if (acct != null) {
        if (!acct.isActive || acct.deletedAt != null) {
          issues.add(AccountPurposeIssue.inactive);
        }
        // نفس شرط الـDAO (`getLeafAccountByPurpose`): التجميعي = `view`.
        if (acct.accountNature == kSummaryNature) {
          issues.add(AccountPurposeIssue.summaryAccount);
        }
        if (!spec.allowedTypes.contains(acct.accountType)) {
          issues.add(AccountPurposeIssue.wrongKind);
        }
      }
      drafts[spec.key] = _Draft(spec, source, acct, issues);
    }

    // أغراض تتشارك الحساب نفسه (إلا ما يسمح به السجلّ).
    final byAccount = <int, List<String>>{};
    for (final d in drafts.values) {
      final a = d.account;
      if (a != null) (byAccount[a.id] ??= []).add(d.spec.key);
    }
    final shared = <String, List<String>>{};
    for (final keys in byAccount.values) {
      if (keys.length < 2) continue;
      for (final k in keys) {
        final spec = kAccountPurposeByKey[k]!;
        final others = keys.where((o) {
          if (o == k) return false;
          final os = kAccountPurposeByKey[o]!;
          return !spec.mayShareWith.contains(o) &&
              !os.mayShareWith.contains(k);
        }).toList()
          ..sort();
        if (others.isNotEmpty) shared[k] = others;
      }
    }

    final findings = <AccountPurposeFinding>[];
    for (final spec in kAccountPurposeRegistry) {
      final d = drafts[spec.key]!;
      final a = d.account;
      final issues = {...d.issues};
      final sharedWith = shared[spec.key] ?? const <String>[];
      if (sharedWith.isNotEmpty) issues.add(AccountPurposeIssue.sharedAccount);
      String? reroute;
      if (a != null && a.accountNature == kSummaryNature) {
        reroute = _firstLeafDescendant(allAccounts, a)?.code;
      }
      findings.add(AccountPurposeFinding(
        spec: spec,
        source: d.source,
        issues: issues,
        accountId: a?.id,
        accountCode: a?.code,
        accountName: a?.name,
        accountType: a?.accountType,
        accountNature: a?.accountNature,
        accountActive: a == null ? null : (a.isActive && a.deletedAt == null),
        reroutedToCode: reroute,
        sharedWith: sharedWith,
      ));
    }

    final unknown = rowsByPurpose.keys
        .where((k) => !kAccountPurposeByKey.containsKey(k))
        .toList()
      ..sort();
    return AccountPurposeAuditReport(
      findings: findings,
      unknownMappedPurposes: unknown,
    );
  }
}

/// نسخةٌ في الذاكرة من `findFirstLeafDescendant` في الـDAO (نفس الترتيب
/// والنفس نمط الاجتياز): أول ورقة فعّالة تحت [root] بترتيب (code, id).
Account? _firstLeafDescendant(List<Account> all, Account root) {
  if (root.accountNature != 'view') return root;
  final visited = <int>{root.id};
  final stack = <Account>[root];
  while (stack.isNotEmpty) {
    final current = stack.removeLast();
    final children = all
        .where((a) => a.parentId == current.id && a.isActive)
        .toList()
      ..sort((x, y) {
        final c = x.code.compareTo(y.code);
        return c != 0 ? c : x.id.compareTo(y.id);
      });
    for (final child in children) {
      if (!visited.add(child.id)) continue;
      if (child.accountNature != 'view') return child;
      stack.add(child);
    }
  }
  return null;
}

class _Draft {
  final AccountPurposeSpec spec;
  final AccountPurposeSource source;
  final Account? account;
  final Set<AccountPurposeIssue> issues;
  _Draft(this.spec, this.source, this.account, this.issues);
}
