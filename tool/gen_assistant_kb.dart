// Generator of the assistant knowledge base (batch D-1).
//
// Reads the CODE at build time (plain text scan + the central permission
// registry + the pure account-purpose registry) and writes
//   assets/assistant/kb.json         the cards (generated + hand-written)
//   assets/assistant/kb_coverage.md  what is covered / not covered
// No build_runner. It never reads company data nor any database: the
// assistant's phase 1 is guidance only. Run from the repository root:
//
//   dart run tool/gen_assistant_kb.dart            -> write the files
//   dart run tool/gen_assistant_kb.dart --check    -> exit 1 if they differ
//
// Nothing is guessed: every generated sentence is built from a value that was
// extracted from the source; a source that cannot be extracted precisely is
// listed as "not covered" in the coverage report instead.
import 'dart:convert';
import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:picpos_erp/data/database/account_purposes/account_purpose_registry.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

const String kKbPath = 'assets/assistant/kb.json';
const String kCoveragePath = 'assets/assistant/kb_coverage.md';
const String kManualCardsDir = 'packages/picpos_assistant/cards';

/// Sign-off registry (م-ح-46): data file, deliberately outside the cards dir
/// so it is never loaded as a card. Copied into kb.json as signoff per card.
const String kSignoffRegistryPath =
    'packages/picpos_assistant/signoff/signoffs.json';

const String _catalogFile = 'lib/app_main_screen_catalog.dart';
const String _appScreenFile = 'lib/core/enums/app_screen.dart';
const String _screenIdFile = 'lib/core/navigation/screen_id.dart';
const String _registryFile = 'lib/core/navigation/screen_registry.dart';
const String _authFile = 'lib/data/providers/auth_providers.dart';
const String _permFile = 'packages/picpos_permissions/lib/src/perm.dart';
const String _purposeRegistryFile =
    'lib/data/database/account_purposes/account_purpose_registry.dart';
const String _purposeLabelsFile =
    'lib/presentation/accounting_picpos/account_mapping_purposes.dart';
const String _friendlyFile = 'lib/core/utils/friendly_error.dart';
const String _transferFile =
    'lib/presentation/stock_transfer_picpos/transfer_status_bar.dart';
const String _financialFile = 'lib/core/utils/financial_utils.dart';

/// Scenario links (design catalog §1.4). Ids are checked against the cards.
const Map<String, List<String>> _screenScenarios = {
  'fiscalYear': ['S01', 'S02', 'S04'],
  'trialBalance': ['S17'],
  'generalLedger': ['S17'],
  'financialStatements': ['S17'],
  'journalEntries': ['S17'],
  'accountMapping': ['S11', 'S12'],
  'stockTransfer': ['S37', 'S38', 'S39'],
  'financePerformance': ['S46'],
  'activityLog': ['S47'],
  'eInvoice': ['S25', 'S26'],
  'branches': ['S49'],
  'reports': ['S43', 'S44', 'S45'],
  'customers': ['S43'],
};
const Map<String, List<String>> _permScenarios = {
  Perm.productsCostView: ['S28'],
  Perm.rolesManage: ['S29', 'S31'],
  Perm.modifyClosedPeriod: ['S04'],
  Perm.fiscalPeriodClose: ['S01'],
  Perm.fiscalYearClose: ['S02'],
  Perm.auditView: ['S47'],
  Perm.stockAdjustApprove: ['S39'],
};
const Map<String, List<String>> _purposeScenarios = {
  'cash_rounding': ['S11', 'S18'],
  'inventory': ['S11', 'S12'],
  'goods_in_transit': ['S11', 'S12', 'S38'],
};

/// A message template: every [pieces] entry must occur verbatim in [file].
/// Neutral Arabic wording for the registry's `nonToggleableReason` notes that
/// are written as developer remarks in dialect. The value replaces the whole
/// "لا يمكن تبديلها: <reason>" clause, so no card id, anchor or keyword moves.
const Map<String, String> _neutralNonToggleable = {
  'محجوز — الخاصية ما اتبنتش':
      'هذه الصلاحية محجوزة ولا أثر لها حالياً لأن الميزة غير مبنية بعد؛ '
          'ولا يمكن تبديلها.',
  'نفس كارت dashboard_sales_today — الفرق فلتر فترة مش سطح منفصل':
      'ولا يمكن تبديلها لأن بطاقة dashboard_sales_today نفسها تغطيها؛ '
          'والفرق مجرد فلتر فترة وليس سطحاً منفصلاً.',
  'أثر داخلي جوه تعديل مرتجع الشراء (editPurchaseReturn عبر _reversePurchaseReturn)، مش فعل للمستخدم':
      'ولا يمكن تبديلها لأنها أثر داخلي ضمن تعديل مرتجع الشراء '
          '(editPurchaseReturn عبر _reversePurchaseReturn) وليست فعلاً للمستخدم.',
  'أثر داخلي جوه عكس قيد اليومية القديم عند تعديل أو إلغاء فاتورة مرحّلة (_reverseOldXJournalEntry)، مش فعل للمستخدم':
      'ولا يمكن تبديلها، ولا يفحصها أي إجراء في النظام حالياً. لا يوجد '
          'للمستخدم فعل لحذف قيد مرحّل؛ والتصحيح يكون بعكس القيد.',
};

/// Dialect markers that must never reach a generated card body.
const List<String> _dialectMarkers = ['اتبنتش', ' مش ', 'جوه', 'كارت'];

class _MsgSpec {
  const _MsgSpec(this.id, this.file, this.pieces, this.template, this.meaning,
      this.scenarios,
      {this.risk = KbRisk.medium});
  final String id;
  final String file;
  final List<String> pieces;
  final String template;
  final String meaning;
  final List<String> scenarios;
  final KbRisk risk;
}

class KbBuild {
  KbBuild(this.cards, this.notes, this.counts);
  final List<KbCard> cards;
  final List<String> notes;
  final Map<String, int> counts;
}

class _Reader {
  _Reader(this.root);
  final String root;
  final Map<String, String> _cache = {};
  String read(String rel) => _cache.putIfAbsent(rel, () {
        final f = File('$root/$rel');
        if (!f.existsSync()) throw StateError('source missing: $rel');
        return utf8.decode(f.readAsBytesSync()).replaceAll('\r\n', '\n');
      });
  bool exists(String rel) => File('$root/$rel').existsSync();
}

String _unq(String s) => s.replaceAll(r"\'", "'");

/// Text of `const <name> = ... {` up to the closing `};`, or null.
String? _constRegion(String text, String name) {
  final m = RegExp('const\\s+$name\\s*=').firstMatch(text);
  if (m == null) return null;
  final open = text.indexOf('{', m.end);
  final close = text.indexOf('\n};', open);
  if (open < 0 || close < 0) return null;
  return text.substring(open, close);
}

final RegExp _screenPerm = RegExp(
    r"ScreenId\.(\w+):\s*(?:PermissionCodes|Perm)\.(\w+)");

/// Screens that NO PicPos package reaches, read as text from
/// `screen_registry.dart` (the generator cannot import `lib/` navigation: it
/// pulls Flutter). A reference to such a screen is a dead "open screen" button,
/// because the package scope is checked before the permission
/// (`screen_access_selectors.dart:77`). Three sources, all in the registry:
///  * replaced: `withPicposPartyScreens` / `withPicposRepDistribution` /
///    `withPicposHr` swap the screen for its successors (`if (screen ==
///    ScreenId.X) ...[ ... ] else screen`);
///  * retired: `picposRetired`, compared by navigation index
///    (`cycleCounting` and `fieldAudit` share index 42);
///  * never listed: a screen no profile list or `with*` function names.
/// `assistant_screenrefs_reachable_test.dart` pins this result against the
/// real `ScreenRegistry`, so the text scan cannot drift silently.
Set<String> picposUnreachableScreens(String registryText, String screenIdText) {
  final enumStart = screenIdText.indexOf('enum ScreenId {');
  final enumBody = screenIdText.substring(
      enumStart, screenIdText.indexOf(';', enumStart));
  final index = <String, int>{
    for (final m
        in RegExp(r'^\s*(\w+)\((\d+)\)', multiLine: true).allMatches(enumBody))
      m.group(1)!: int.parse(m.group(2)!),
  };
  final code = registryText.replaceAll(RegExp(r'//[^\n]*'), '');
  final mentioned = <String>{
    for (final m in RegExp(r'ScreenId\.(\w+)').allMatches(code)) m.group(1)!,
  };
  final replaced = <String>{
    for (final m in RegExp(
            r'if \(screen == ScreenId\.(\w+)\) \.\.\.\[[^\]]*\]\s*else\s+screen')
        .allMatches(code))
      m.group(1)!,
  };
  final retiredRegion = RegExp(r'picposRetired\s*=\s*<ScreenId>\{([^}]*)\}')
      .firstMatch(code)
      ?.group(1);
  if (retiredRegion == null) {
    throw StateError('picposRetired not found in $_registryFile');
  }
  final retiredIdx = <int>{
    for (final m in RegExp(r'ScreenId\.(\w+)').allMatches(retiredRegion))
      index[m.group(1)!]!,
  };
  return {
    for (final e in index.entries)
      if (!mentioned.contains(e.key) ||
          replaced.contains(e.key) ||
          retiredIdx.contains(e.value))
        e.key,
  };
}
KbBuild buildCards({String root = '.'}) {
  final src = _Reader(root);
  final notes = <String>[];
  final cards = <KbCard>[];
  final byDart = {
    for (final e in PermissionRegistry.all)
      if (e.dartName != null) e.dartName!: e,
  };
  final byLegacy = {for (final e in PermissionRegistry.all) e.legacyCode: e};

  // ---- screens ----------------------------------------------------------
  final catalog = src.read(_catalogFile);
  final appScreenText = src.read(_appScreenFile);
  final enumBody = appScreenText.substring(
      appScreenText.indexOf('enum AppScreen {'),
      appScreenText.indexOf(';', appScreenText.indexOf('enum AppScreen {')));
  final screenNumber = {
    for (final m in RegExp(r'^\s*(\w+)\((\d+)\)', multiLine: true)
        .allMatches(enumBody))
      m.group(1)!: int.parse(m.group(2)!),
  };

  // ScreenId -> (permission dart name, source file, matched text).
  final screenPerm = <String, (String, String, String)>{};
  void collect(String file, String constName, Set<String> seen) {
    if (!seen.add(constName)) return;
    final text = src.read(file);
    final region = _constRegion(text, constName);
    if (region == null) {
      notes.add('خريطة الصلاحيات $constName: لم تُستخرج من $file');
      return;
    }
    for (final m in _screenPerm.allMatches(region)) {
      screenPerm[m.group(1)!] = (m.group(2)!, file, m.group(0)!);
    }
    for (final m in RegExp(r'\.\.\.(k\w+),').allMatches(region)) {
      final spread = m.group(1)!;
      String? where;
      for (final f in Directory('$root/lib/data/providers').listSync()) {
        if (f is File && f.path.endsWith('.dart')) {
          final rel = 'lib/data/providers/${f.uri.pathSegments.last}';
          if (RegExp('const\\s+$spread\\s*=').hasMatch(src.read(rel))) {
            where = rel;
            break;
          }
        }
      }
      if (where == null) {
        notes.add('خريطة الصلاحيات المضمَّنة $spread: لم يُعثر على تعريفها');
      } else {
        collect(where, spread, seen);
      }
    }
  }

  collect(_authFile, 'screenPermissionMap', <String>{});

  final unreachable =
      picposUnreachableScreens(src.read(_registryFile), src.read(_screenIdFile));
  final skippedUnreachable = <String>[];
  final screenNames = <String>[];
  var screensWithoutPerm = 0;
  for (final block in catalog.split('ScreenConfig(').skip(1)) {
    final name =
        RegExp(r'appScreen:\s*AppScreen\.(\w+)').firstMatch(block)?.group(1);
    final lm = RegExp(
            r"label:\s*(?:tr\('((?:[^'\\]|\\.)*)'\)|'((?:[^'\\]|\\.)*)')")
        .firstMatch(block);
    String? label = lm == null ? null : _unq(lm.group(1) ?? lm.group(2)!);
    if (name != null && label == null) {
      // A shared label getter: `String get xScreenLabel => tr('...')`.
      final id = RegExp(r'label:\s*(\w+)\s*,').firstMatch(block)?.group(1);
      final g = id == null
          ? null
          : RegExp("String get $id\\s*=>\\s*tr\\('((?:[^'\\\\]|\\\\.)*)'\\)")
              .firstMatch(src.read(_screenIdFile));
      if (g != null) label = _unq(g.group(1)!);
    }
    if (name == null || label == null) {
      notes.add('شاشة في الكتالوج لم يُستخرج اسمها أو تسميتها بدقة: ${name ?? '?'}');
      continue;
    }
    screenNames.add(name);
    // No PicPos package reaches it: a card would send the user to a refused
    // open-screen button, so none is generated (see picposUnreachableScreens).
    if (unreachable.contains(name)) {
      skippedUnreachable.add(name);
      continue;
    }
    if (!RegExp(r'[\u0600-\u06FF]').hasMatch(label)) {
      notes.add('الشاشة $name: التسمية في الكتالوج "$label" ليست عربية');
    }
    final number = screenNumber[name];
    final perm = screenPerm[name];
    final entry = perm == null ? null : byDart[perm.$1];
    if (perm != null && entry == null) {
      notes.add('الشاشة $name: رمز ${perm.$1} غير موجود في السجل المركزي');
    }
    if (entry == null) screensWithoutPerm++;
    final b = StringBuffer('«$label»: شاشة من شاشات PicPos (معرّفها $name');
    if (number != null) b.write('، رقمها $number');
    b.write('). ');
    if (entry != null) {
      b.write('تظهر وتُفتح لمن يملك صلاحية «${entry.nameAr}» (${entry.legacyCode}).');
    } else {
      b.write('ليست لها صلاحية في خريطة صلاحيات الشاشات.');
    }
    cards.add(KbCard(
      id: 'screen.$name',
      kind: KbKind.screen,
      title: label,
      body: b.toString(),
      keywords: [label, name],
      requiresPermission: entry?.legacyCode,
      screenRef: name,
      anchors: [
        KbAnchor(file: _catalogFile, value: 'AppScreen.$name,'),
        if (number != null)
          KbAnchor(file: _appScreenFile, value: '$name($number)'),
        if (perm != null && entry != null)
          KbAnchor(file: perm.$2, value: perm.$3),
      ],
      risk: KbRisk.low,
      phase: 1,
      source: KbSource.generated,
      scenarios: _screenScenarios[name] ?? const [],
    ));
  }
  if (skippedUnreachable.isNotEmpty) {
    notes.add('شاشات الكتالوج بلا بطاقة لأن لا باقة PicPos تبلغها '
        '(مستبدَلة أو متقاعدة في screen_registry.dart): ${skippedUnreachable.join('، ')}');
  }
  final unmappedScreens =
      screenPerm.keys.where((k) => !screenNames.contains(k)).length;
  for (final k in _screenScenarios.keys) {
    if (!screenNames.contains(k)) {
      throw StateError('scenario table names a screen not in the catalog: $k');
    }
  }

  // ---- permissions ------------------------------------------------------
  final permText = src.read(_permFile);
  for (final e in PermissionRegistry.all) {
    final cat = PermissionRegistry.categoryNames[e.category] ?? e.category;
    final b = StringBuffer(
        'صلاحية «${e.nameAr}» (الرمز ${e.legacyCode}؛ بالإنجليزية: ${e.nameEn}؛ الفئة: $cat).');
    if (e.isMapped) {
      b.write(' رقمها في مصفوفة الصلاحيات ${e.key}.');
    } else if (e.suggestedRef != null) {
      b.write(' رقم مقترح لها في المصفوفة ${e.suggestedRef} (يحتاج قراراً).');
    }
    if (e.critical) {
      b.write(' من العمليات المالية الحرجة: لا تُمنح تلقائياً حتى لمدير النظام.');
    }
    final reason = e.nonToggleableReason;
    if (reason != null) {
      final neutral = _neutralNonToggleable[reason];
      b.write(neutral != null ? ' $neutral' : ' لا يمكن تبديلها: $reason');
      for (final marker in _dialectMarkers) {
        if (b.toString().contains(marker)) {
          throw StateError(
              'perm.${e.legacyCode}: dialect note "$marker" needs an entry in _neutralNonToggleable');
        }
      }
    }
    if (!permText.contains("'${e.legacyCode}'")) {
      throw StateError('Perm constants do not hold ${e.legacyCode}');
    }
    cards.add(KbCard(
      id: 'perm.${e.legacyCode}',
      kind: KbKind.permission,
      title: e.nameAr,
      body: b.toString(),
      keywords: [e.nameAr, e.nameEn, e.legacyCode, cat],
      requiresPermission: null,
      screenRef: null,
      anchors: [KbAnchor(file: _permFile, value: "'${e.legacyCode}'")],
      risk: e.critical ? KbRisk.high : KbRisk.low,
      phase: 1,
      source: KbSource.generated,
      scenarios: _permScenarios[e.legacyCode] ?? const [],
    ));
  }
  for (final k in _permScenarios.keys) {
    if (!byLegacy.containsKey(k)) {
      throw StateError('scenario table names an unknown permission: $k');
    }
  }

  // ---- account purposes -------------------------------------------------
  final regText = src.read(_purposeRegistryFile);
  final labelText = src.read(_purposeLabelsFile);
  final labels = <String, (String, String)>{
    for (final m in RegExp(
            r"AccountMappingPurpose\('(\w+)',\s*tr\('((?:[^'\\]|\\.)*)'\),\s*'\w+',\s*tr\('((?:[^'\\]|\\.)*)'\)\)")
        .allMatches(labelText))
      m.group(1)!: (_unq(m.group(2)!), _unq(m.group(3)!)),
  };
  var unlabeledPurposes = 0;
  for (final p in kAccountPurposeRegistry) {
    final label = labels[p.key];
    if (label == null) unlabeledPurposes++;
    final name = label?.$1 ?? p.key;
    final b = StringBuffer('«$name»: غرض ربط محاسبي (المفتاح ${p.key}).');
    if (label != null) b.write(' ${label.$2}.');
    if (p.defaultCode != null) {
      b.write(' الحساب الافتراضي في الدليل المزروع: ${p.defaultCode}.');
    }
    if (p.needsNewAccount) b.write(' لا حساب مزروعاً له بعد.');
    if (!p.inDaoMap) b.write(' غرض مقترح لم يُربط بالترحيل بعد.');
    if (p.mandatory) {
      b.write(' إلزامي دائماً.');
    } else if (p.requiredWhen != null) {
      b.write(' يلزم عندما: ${p.requiredWhen}.');
    } else {
      b.write(' غير إلزامي في السجل.');
    }
    if (p.documents.isNotEmpty) {
      b.write(' المستندات التي تستعمله: ${p.documents.join('، ')}.');
    }
    if (p.note != null) b.write(' ملاحظة: ${p.note}');
    final regAnchor = "key: '${p.key}'";
    if (!regText.contains(regAnchor)) {
      throw StateError('purpose ${p.key} not found in the registry text');
    }
    cards.add(KbCard(
      id: 'purpose.${p.key}',
      kind: KbKind.purpose,
      title: name,
      body: b.toString(),
      keywords: [name, p.key, if (p.defaultCode != null) p.defaultCode!],
      requiresPermission: null,
      screenRef: label == null ? null : 'accountMapping',
      anchors: [
        KbAnchor(file: _purposeRegistryFile, value: regAnchor),
        if (label != null)
          KbAnchor(
              file: _purposeLabelsFile,
              value: "AccountMappingPurpose('${p.key}',"),
      ],
      risk: KbRisk.low,
      phase: 1,
      source: KbSource.generated,
      scenarios: [
        'S11',
        ...?_purposeScenarios[p.key],
      ].toSet().toList()
        ..sort(),
    ));
  }

  // ---- messages ---------------------------------------------------------
  final friendly = src.read(_friendlyFile);
  var friendlyCount = 0;
  for (final m in RegExp(r"if \(((?:.|\n)*?)\) \{\s*return '([^']*)';")
      .allMatches(friendly)) {
    final tokens = [
      for (final t in RegExp(r"contains\('([^']*)'\)").allMatches(m.group(1)!))
        t.group(1)!,
    ];
    if (tokens.isEmpty) continue;
    final slug = tokens.first.replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    final text = m.group(2)!;
    cards.add(KbCard(
      id: 'msg.friendly_$slug',
      kind: KbKind.message,
      title: text,
      body: 'رسالة عامة يعرضها النظام بدل نص الخطأ التقني. تُختار عندما '
          'يحتوي نص الخطأ التقني (بالإنجليزية) على أحد المقاطع: '
          '${tokens.join('، ')}.',
      keywords: [text, ...tokens],
      requiresPermission: null,
      screenRef: null,
      anchors: [KbAnchor(file: _friendlyFile, value: text)],
      risk: KbRisk.low,
      phase: 1,
      source: KbSource.generated,
      scenarios: const [],
    ));
    friendlyCount++;
  }
  final fallback =
      RegExp(r"\n  return '([^']*)';").firstMatch(friendly)?.group(1);
  if (fallback != null) {
    cards.add(KbCard(
      id: 'msg.friendly_fallback',
      kind: KbKind.message,
      title: fallback,
      body: 'الرسالة العامة التي تظهر عندما لا ينطبق أي تصنيف آخر على الخطأ.',
      keywords: [fallback],
      requiresPermission: null,
      screenRef: null,
      anchors: [KbAnchor(file: _friendlyFile, value: fallback)],
      risk: KbRisk.low,
      phase: 1,
      source: KbSource.generated,
      scenarios: const [],
    ));
    friendlyCount++;
  }
  if (friendlyCount == 0) notes.add('friendlyError: لم تُستخرج رسائل');

  final tol = RegExp(r'balanceToleranceMinorUnits\s*=\s*(\d+)')
      .firstMatch(src.read(_financialFile))
      ?.group(1);
  if (tol == null) {
    throw StateError('balanceToleranceMinorUnits not found');
  }
  final tolText = tol == '0'
      ? 'التسامح صفر: يُرفض القيد ولو بوحدة صغرى واحدة'
      : 'التسامح $tol وحدة صغرى';
  final specs = <_MsgSpec>[
    _MsgSpec(
      'msg.journal_unbalanced',
      'lib/data/database/daos/accounting_dao_writes.dart',
      const [
        'خطأ في قيد اليومية: المدين (',
        ') لا يساوي الدائن (',
        'المرجع: ',
        'الباقي بالوحدات الصغرى: ',
      ],
      'خطأ في قيد اليومية: المدين ({مجموع المدين}) لا يساوي الدائن ({مجموع الدائن}) — المرجع: {نوع المرجع}، الباقي بالوحدات الصغرى: {الباقي}',
      'يُرفض حفظ القيد عندما يختلف مجموع المدين عن مجموع الدائن بعد تقريب '
          'كل سطر؛ $tolText (FinancialUtils.balanceToleranceMinorUnits). '
          'الباقي = مجموع المدين ناقص مجموع الدائن بالوحدات الصغرى. وبحسب '
          'تعليق الكود فمولِّدو القيود يوازنونها بالبناء، فأي باقٍ هنا خلل '
          'في تكوين القيد لا تقريب مقبول. وفي المزامنة تُصنَّف أي رسالة '
          'تحوي «خطأ في قيد اليومية» أو «لا يساوي الدائن» (يكفي أحدهما) فشلاً دائماً '
          'فلا تُعاد المحاولة تلقائياً.',
      ['S09', 'S10'],
      risk: KbRisk.high,
    ),
    _MsgSpec(
      'msg.period_close_sequence',
      'lib/data/database/daos/accounting_fiscal_dao.dart',
      const [
        'لا يمكن إقفال الفترة ',
        ' قبل الأسبق منها (الإقفال بالتسلسل ',
        'الزمني). أقفل أولاً: ',
      ],
      'لا يمكن إقفال الفترة {اسم الفترة} قبل الأسبق منها (الإقفال بالتسلسل الزمني). أقفل أولاً: {اسم الفترة الأقدم المفتوحة}',
      'تُرفض الفترة إذا وُجدت فترة أقدم منها (بتاريخ البداية) غير محذوفة '
          'ومفتوحة في أي سنة مالية، إلا إذا كان تاريخ نهاية تلك الفترة '
          'الأقدم قبل أول نشاط للشركة (أقدم قيد مرحَّل أو حركة مخزون أو '
          'سند/دفعة). وأول نشاط يُحسب بتاريخ القيد المرحَّل، وبتاريخ إنشاء سجل '
          'حركة المخزون، وبتاريخ الدفعة؛ وإن لم يوجد أي نشاط فلا تمنع أي فترة '
          'أقدم. الرسالة تسمّي أقدم فترة مفتوحة تمنع الإقفال.',
      ['S01', 'S03'],
      risk: KbRisk.high,
    ),
    _MsgSpec(
      'msg.period_reopen_sequence',
      'lib/data/database/daos/accounting_fiscal_dao.dart',
      const [
        'لا يمكن إعادة فتح الفترة ',
        ' وفترة لاحقة مقفلة ',
        '(إعادة الفتح بالتسلسل العكسي). أعد فتح ',
        ' أولاً',
      ],
      'لا يمكن إعادة فتح الفترة {اسم الفترة} وفترة لاحقة مقفلة (إعادة الفتح بالتسلسل العكسي). أعد فتح {اسم أحدث فترة مقفلة} أولاً',
      'تُرفض إعادة فتح فترة إذا وُجدت فترة لاحقة لها (بتاريخ البداية) غير '
          'محذوفة ومقفلة. الرسالة تسمّي أحدث فترة مقفلة، فهي أول ما يلزم '
          'فتحه.',
      ['S03', 'S04'],
      risk: KbRisk.high,
    ),
    _MsgSpec(
      'msg.period_reopen_year_closed',
      'lib/data/database/daos/accounting_fiscal_dao.dart',
      const [
        'لا يمكن إعادة فتح فترة في سنة مالية مقفلة. يرجى إعادة فتح السنة المالية أولاً.',
      ],
      'لا يمكن إعادة فتح فترة في سنة مالية مقفلة. يرجى إعادة فتح السنة المالية أولاً.',
      'تُرفض إعادة فتح أي فترة تتبع سنة مالية مقفلة. نص الرسالة يطلب إعادة '
          'فتح السنة أولاً، لكن هذا الإجراء غير موجود في هذه النسخة: لا زر ولا '
          'وظيفة لإعادة فتح سنة مالية مقفلة، وزر إعادة فتح الفترة مخفي أصلاً '
          'في السنة المقفلة في شاشة «السنوات المالية»؛ فالسنة المقفلة تبقى '
          'مقفلة ولا حلّ لهذه الرسالة من الشاشة.',
      ['S04'],
      risk: KbRisk.high,
    ),
    _MsgSpec(
      'msg.period_close_year_closed',
      'lib/data/database/daos/accounting_fiscal_dao.dart',
      const ['لا يمكن إقفال فترة في سنة مالية مقفلة بالفعل'],
      'لا يمكن إقفال فترة في سنة مالية مقفلة بالفعل',
      'تُرفض محاولة إقفال فترة تتبع سنة مالية مقفلة أصلاً.',
      ['S03'],
    ),
    _MsgSpec(
      'msg.year_close_sequence',
      'lib/data/database/daos/accounting_fiscal_dao.dart',
      const [
        'لا يمكن إقفال السنة المالية ',
        ' والأسبق منها ',
        'مفتوحة. أقفل أولاً: ',
      ],
      'لا يمكن إقفال السنة المالية {اسم السنة} والأسبق منها مفتوحة. أقفل أولاً: {اسم السنة الأقدم}',
      'تُرفض السنة المالية إذا وُجدت سنة أقدم منها غير محذوفة وغير مقفلة، '
          'إلا إذا انتهت قبل أول نشاط للشركة.',
      ['S02'],
      risk: KbRisk.high,
    ),
    _MsgSpec(
      'msg.year_close_open_periods',
      'lib/data/database/daos/accounting_fiscal_dao.dart',
      const ['لا يمكن إقفال السنة المالية — فترات شهرية مفتوحة: '],
      'لا يمكن إقفال السنة المالية — فترات شهرية مفتوحة: {أسماء الفترات}',
      'يرفض النظام إقفال السنة المالية إذا بقيت فترات شهرية مفتوحة في '
          'السنوات التقويمية التي تمتد عليها السنة المالية (الفحص بالسنة '
          'التقويمية لا بمعرّف السنة المالية)؛ الرسالة تعدّد الفترات المفتوحة.',
      ['S02'],
      risk: KbRisk.high,
    ),
    _MsgSpec(
      'msg.reopen_permission_denied',
      'lib/presentation/screens/fiscal_year_screen_periods.dart',
      const ['ليس لديك صلاحية إعادة فتح فترة مقفلة'],
      'ليس لديك صلاحية إعادة فتح فترة مقفلة',
      'إعادة فتح فترة مقفلة تتطلب صلاحية modify_closed_period ممنوحة '
          'صراحة لدور المستخدم؛ بحسب الكود لا يوجد تجاوز إداري لها حتى لمدير '
          'النظام، ولا تُقبل موافقة مدير بديلاً عنها.',
      ['S04'],
      risk: KbRisk.high,
    ),
  ];
  for (final s in specs) {
    final text = src.read(s.file);
    for (final p in s.pieces) {
      if (!text.contains(p)) {
        throw StateError('${s.id}: "$p" not found in ${s.file}');
      }
    }
    cards.add(KbCard(
      id: s.id,
      kind: KbKind.message,
      title: s.template,
      body: 'قالب رسالة (بلا قيم): ${s.template}. ${s.meaning}',
      keywords: [s.template, ...s.pieces],
      requiresPermission: null,
      screenRef: null,
      anchors: [
        for (final p in s.pieces) KbAnchor(file: s.file, value: p),
        if (s.id == 'msg.journal_unbalanced')
          const KbAnchor(
              file: 'lib/services/offline_sync_worker/offline_sync_worker_drain.dart',
              value: "errorStr.contains('لا يساوي الدائن')"),
      ],
      risk: s.risk,
      phase: 1,
      source: KbSource.generated,
      scenarios: s.scenarios,
    ));
  }

  // ---- statuses (transfer document states) -------------------------------
  final transfer = src.read(_transferFile);
  final labelRegion = transfer.substring(
      transfer.indexOf('String transferStateLabel'),
      transfer.indexOf('int transferStepOf'));
  final stepRegion = transfer.substring(transfer.indexOf('int transferStepOf'),
      transfer.indexOf('/// «'));
  final stepOf = <String, int>{
    for (final m in RegExp(r"((?:'\w+'\s*\|\|\s*)*'\w+')\s*=>\s*(-?\d+)")
        .allMatches(stepRegion))
      for (final s in RegExp(r"'(\w+)'").allMatches(m.group(1)!))
        s.group(1)!: int.parse(m.group(2)!),
  };
  final bar = RegExp(r'/// («[^»]*»)').firstMatch(transfer)?.group(1);
  var statuses = 0;
  for (final m in RegExp(r"'(\w+)' => tr\('((?:[^'\\]|\\.)*)'\)")
      .allMatches(labelRegion)) {
    final state = m.group(1)!;
    final label = _unq(m.group(2)!);
    final step = stepOf[state];
    final b = StringBuffer(
        'حالة مستند التحويل المخزني «$label» (القيمة $state).');
    if (step != null && step >= 0) {
      b.write(' موضعها في شريط الحالة: الخطوة ${step + 1} من 5');
      if (bar != null) b.write(' في الشريط $bar');
      b.write('.');
    } else {
      b.write(' ليس لها موضع على شريط الحالة الخماسي.');
    }
    cards.add(KbCard(
      id: 'status.transfer.$state',
      kind: KbKind.status,
      title: label,
      body: b.toString(),
      keywords: [label, state],
      requiresPermission: null,
      screenRef: 'stockTransfer',
      anchors: [
        KbAnchor(file: _transferFile, value: "'$state' => tr('${m.group(2)}')"),
      ],
      risk: KbRisk.low,
      phase: 1,
      source: KbSource.generated,
      scenarios: const ['S37', 'S38'],
    ));
    statuses++;
  }
  if (statuses == 0) notes.add('حالات التحويل: لم تُستخرج');

  // ---- hand-written cards -------------------------------------------------
  final dir = Directory('$root/$kManualCardsDir');
  final files = dir.existsSync()
      ? (dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path)))
      : <File>[];
  var manual = 0;
  for (final f in files) {
    final card = KbCard.fromJson(jsonDecode(utf8.decode(f.readAsBytesSync())));
    if (card.source != KbSource.manual) {
      throw StateError('${f.path}: cards/*.json must have source=manual');
    }
    if (card.signoff != null) {
      throw StateError('${f.path}: sign-off lives only in $kSignoffRegistryPath');
    }
    // A hand-written file with the id of a generated card pins that card's
    // text (an accountant-signed wording) and replaces the generated one. A
    // second hand-written card with the same id is still an error.
    final at = cards.indexWhere((c) => c.id == card.id);
    if (at >= 0) {
      if (cards[at].source != KbSource.generated) {
        throw StateError('${f.path}: duplicate card id ${card.id}');
      }
      cards.removeAt(at);
    }
    cards.add(card);
    manual++;
  }

  final registry = File('$root/$kSignoffRegistryPath');
  if (!registry.existsSync()) {
    throw StateError('missing sign-off registry $kSignoffRegistryPath');
  }
  final signoffs =
      parseSignoffRegistry(utf8.decode(registry.readAsBytesSync()));
  final known = {for (final c in cards) c.id};
  for (final id in signoffs.keys) {
    if (!known.contains(id)) {
      throw StateError('sign-off registry names an unknown card: $id');
    }
  }
  for (var i = 0; i < cards.length; i++) {
    final s = signoffs[cards[i].id];
    if (s != null) cards[i] = cards[i].withSignoff(s);
  }

  cards.sort((a, b) => a.id.compareTo(b.id));
  // Strict self-check: the document must load.
  KbIndex.parse(encodeKb(cards));

  final counts = <String, int>{
    for (final k in KbKind.values)
      k.name: cards.where((c) => c.kind == k).length,
    'generated': cards.length - manual,
    'manual': manual,
    'screens_in_permission_map_not_in_catalog': unmappedScreens,
    'catalog_screens_without_permission': screensWithoutPerm,
    'purposes_without_arabic_label': unlabeledPurposes,
  };
  return KbBuild(cards, notes, counts);
}

String buildCoverage(KbBuild b) {
  final out = StringBuffer()
    ..writeln('# تغطية قاعدة معرفة المساعد (مولَّد: لا تعدّله يدوياً)')
    ..writeln()
    ..writeln('مولَّد بـ`dart run tool/gen_assistant_kb.dart`.')
    ..writeln()
    ..writeln('## العدّ')
    ..writeln()
    ..writeln('- إجمالي البطاقات: ${b.cards.length}')
    ..writeln('- مولَّدة: ${b.counts['generated']}، يدوية: ${b.counts['manual']}');
  for (final k in KbKind.values) {
    out.writeln('- نوع ${k.name}: ${b.counts[k.name]}');
  }
  out
    ..writeln()
    ..writeln('## المصادر المغطاة')
    ..writeln()
    ..writeln('- الشاشات: `lib/app_main_screen_catalog.dart` (الاسم والمعرّف) + '
        '`lib/core/enums/app_screen.dart` (الرقم) + خرائط صلاحيات الشاشات '
        'في `lib/data/providers/` (الصلاحية المطلوبة).')
    ..writeln('- الصلاحيات: السجل المركزي `packages/picpos_permissions` (الاسمان، الفئة، رقم المصفوفة أو المقترح، الحرجة).')
    ..writeln('- أغراض الحسابات: `account_purpose_registry.dart` + أسماؤها العربية من `account_mapping_purposes.dart`.')
    ..writeln('- الرسائل: `friendly_error.dart` (كل التصنيفات) وثماني رسائل رفض مسمّاة (قيد غير متوازن، تسلسل الإقفال وإعادة الفتح) بقوالبها بلا قيم، كل جزء منها مفحوص حرفياً في مصدره عند التوليد.')
    ..writeln('- الحالات: حالات مستند التحويل المخزني من `transfer_status_bar.dart`.')
    ..writeln()
    ..writeln('## غير مغطى (وسببه)')
    ..writeln()
    ..writeln('- مسار الشاشة في القوائم ومجموعة القائمة: تركيب القوائم موزَّع على ملفات ديناميكية (ترتيب/إخفاء بحسب النشاط)؛ لا استخراج نصي آمن.')
    ..writeln('- من يملك الصلاحية افتراضياً بحسب الدور: `RoleGrantMatrix` يستعمل ثوابت `Perm` وتوسعات وملف v201 داخل `lib/`؛ لا يُستورد من المولِّد ولا يُحلَّل نصياً بأمان. يُترك الحقل فارغاً ولا يُخترع.')
    ..writeln('- رسائل `assets/i18n/en.json` الآلاف وربطها بشاشتها (`catalog_ar.json`): لم تُصنَّف الرسائل الدالة على المنع بلا تخمين؛ تأتي في دفعة لاحقة بقائمة صريحة.')
    ..writeln('- بنود كتالوج التقارير (`reports_picpos_catalog_*`): لم تُحلَّل في د-1.')
    ..writeln('- حالات الفوترة الإلكترونية، مسارات التشغيل الأول، سلّم الضريبة، حالات الدفع: لا تعريفات مركزية تحققتُ من أمان استخراجها.')
    ..writeln('- رسائل DAO الأخرى غير المترجمة (نصوص رُميت من الـDAO): غير مغطاة عدا ما ذُكر.')
    ..writeln('- الشاشات في خرائط الصلاحيات وليست في الكتالوج (مسارات فرعية): ${b.counts['screens_in_permission_map_not_in_catalog']} معرّفاً؛ لا بطاقة لها.')
    ..writeln('- شاشات الكتالوج بلا صلاحية في الخرائط: ${b.counts['catalog_screens_without_permission']}.')
    ..writeln('- أغراض بلا اسم عربي في شاشة الربط: ${b.counts['purposes_without_arabic_label']} (تُعرض بمفتاحها).');
  if (b.notes.isNotEmpty) {
    out
      ..writeln()
      ..writeln('## ملاحظات التوليد');
    for (final n in b.notes) {
      out.writeln('- $n');
    }
  }
  out
    ..writeln()
    ..writeln('## السيناريوهات وبطاقاتها (كتالوج التصميم §1)')
    ..writeln();
  for (var i = 1; i <= 60; i++) {
    final s = 'S${i.toString().padLeft(2, '0')}';
    final ids = [
      for (final c in b.cards)
        if (c.scenarios.contains(s)) c.id,
    ];
    out.writeln(
        '- $s: ${ids.isEmpty ? '— (لا بطاقة بعد)' : '${ids.length} بطاقة: ${ids.take(6).join('، ')}${ids.length > 6 ? '، …' : ''}'}');
  }
  return out.toString();
}

/// Every generated file: repository-relative path -> content (LF endings).
Map<String, String> buildAssistantFiles({String root = '.'}) {
  final b = buildCards(root: root);
  return {kKbPath: encodeKb(b.cards), kCoveragePath: buildCoverage(b)};
}

void main(List<String> args) {
  final files = buildAssistantFiles();
  final check = args.contains('--check');
  var diff = false;
  for (final e in files.entries) {
    final f = File(e.key);
    final current = f.existsSync()
        ? utf8.decode(f.readAsBytesSync()).replaceAll('\r\n', '\n')
        : null;
    if (current == e.value) continue;
    diff = true;
    if (check) {
      stderr.writeln('${e.key} differs from the generator output');
    } else {
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(utf8.encode(e.value));
      stdout.writeln('wrote ${e.key}');
    }
  }
  if (check && diff) exit(1);
}
