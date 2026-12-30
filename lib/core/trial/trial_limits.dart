/// Trial-build limits: typed rejection + the single enforcement entry point.
///
/// ═══ Owner decision 2026-11-15 (rc1_additional_requirements §3) ═══
/// Every delivered desktop build is a TRIAL until activated with a signed
/// licence key. Agreed limits: **50 journal entries, 50 invoices, 50 items**.
///
/// Counting rules (declared, owner may change them):
///  * **Invoices** = sales invoices + purchase invoices TOGETHER (50 total).
///    Sales *returns* (`sale_type='return'`) are not counted: a return must
///    never be blocked. Voided/soft-deleted rows STAY counted (the counter is
///    "documents ever created", so void-and-recreate cannot reset it).
///  * **Journal entries** = USER-CREATED entries: `is_auto_posted = 0`
///    and no system source (null or daily/adjustment/salary), account-transfer
///    vouchers, plus trial API creations marked independently of classification.
///    Existing journal globalId replays and server-generated system postings
///    do not consume additional slots. Historical NULL-source manual rows count;
///    desktop labels and transfers before the persisted ID cutoff are exempt.
///  * **Products** = every row of `products`.
///
/// Counters are always DERIVED from database counts (never memory), so a
/// restart / reopened database does not reset them.
library;

import 'trial_state.dart';

export 'manual_journal_source.dart';

enum TrialLimitKind { journalEntries, invoices, products }

/// Current usage against the trial limits.
class TrialUsage {
  final int journalEntries;
  final int invoices;
  final int products;
  const TrialUsage({
    required this.journalEntries,
    required this.invoices,
    required this.products,
  });

  int usedOf(TrialLimitKind k) => switch (k) {
        TrialLimitKind.journalEntries => journalEntries,
        TrialLimitKind.invoices => invoices,
        TrialLimitKind.products => products,
      };
}

/// Thrown when a create would exceed the trial limit.
class TrialLimitException implements Exception {
  final TrialLimitKind kind;
  final int limit;
  final TrialUsage usage;

  const TrialLimitException(this.kind, this.limit, this.usage);

  static String kindLabel(TrialLimitKind k) => switch (k) {
        TrialLimitKind.journalEntries =>
          EffectiveEdition.isLite ? 'حركة' : 'قيد',
        TrialLimitKind.invoices => 'فاتورة',
        TrialLimitKind.products => 'صنف',
      };

  /// «المتبقي: قيود X · فواتير Y · أصناف Z» for the current policy.
  static String remainingText(TrialUsage u) {
    final p = TrialState.activePolicy;
    String left(int? max, int used) =>
        max == null ? '∞' : '${(max - used).clamp(0, max)}';
    final entries = EffectiveEdition.isLite
        ? ''
        : 'قيود ${left(p.maxJournalEntries, u.journalEntries)} · ';
    return 'المتبقي: $entriesفواتير ${left(p.maxInvoices, u.invoices)}'
        ' · أصناف ${left(p.maxProducts, u.products)}';
  }

  /// Arabic message shown to the user (desktop dialog / API error text).
  String get message =>
      'نسخة تجريبية: بلغتَ حدّ $limit ${kindLabel(kind)} — فعّل النظام '
      'من الإعدادات ← التفعيل. ${remainingText(usage)}';

  /// Machine-readable code for API clients.
  static const String code = 'trial_limit_reached';

  Map<String, dynamic> toJson() => {
        'success': false,
        'code': code,
        'kind': kind.name,
        'limit': limit,
        'error': code,
        'message': message,
        'remaining': {
          'journalEntries': _rem(TrialState.activePolicy.maxJournalEntries,
              usage.journalEntries),
          'invoices': _rem(TrialState.activePolicy.maxInvoices, usage.invoices),
          'products': _rem(TrialState.activePolicy.maxProducts, usage.products),
        },
      };

  static int? _rem(int? max, int used) =>
      max == null ? null : (max - used).clamp(0, max);

  @override
  String toString() => message;
}

class TrialEnforcer {
  TrialEnforcer._();

  /// Set by the desktop shell: shows the «نسخة تجريبية: بلغتَ حدّ N … فعّل
  /// النظام» dialog whenever a create is refused, whatever screen/flow
  /// triggered it (the exception still propagates to the caller as well).
  static void Function(TrialLimitException e)? onLimitReached;

  /// Throws [TrialLimitException] if creating [adding] more rows of [kind]
  /// would exceed the active trial policy. No-op for activated / non-enforced
  /// builds (no query is issued).
  static Future<void> ensureRoom(
    TrialLimitKind kind,
    Future<TrialUsage> Function() usage, {
    int adding = 1,
  }) async {
    if (!TrialState.limitsActive) return;
    final p = TrialState.activePolicy;
    final limit = switch (kind) {
      TrialLimitKind.journalEntries => p.maxJournalEntries,
      TrialLimitKind.invoices => p.maxInvoices,
      TrialLimitKind.products => p.maxProducts,
    };
    if (limit == null) return;
    final u = await usage();
    if (u.usedOf(kind) + adding > limit) {
      final e = TrialLimitException(kind, limit, u);
      try {
        onLimitReached?.call(e);
      } catch (_) {/* UI hook must never mask the refusal */}
      throw e;
    }
  }
}

/// Compile-time build mode. A delivery build is TRIAL unless it is built with
/// the explicit opt-in `--dart-define=FULL_BUILD=true` (internal full build).
class TrialBuild {
  TrialBuild._();
  static const bool fullBuild =
      bool.fromEnvironment('FULL_BUILD', defaultValue: false);

  /// Startup log line required by the owner.
  static String logLine() {
    final p = TrialState.activePolicy;
    return '[TRIAL] mode=${TrialState.limitsActive ? 'trial' : 'full'} '
        'limits=${p.maxJournalEntries}/${p.maxInvoices}/${p.maxProducts}';
  }
}
