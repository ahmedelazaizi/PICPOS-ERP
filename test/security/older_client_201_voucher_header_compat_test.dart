// تجربة توافق عميل 201 مع رأس السند الجديد (مخطط 202) — W-1، «أ-6».
//
// المرجع: .agents/qa/w1_gate_analysis.md القسم (أ) «أ-5 وأ-6». نمط ملف
// older_client_200_compat_test.dart: مضيف `AppDatabase.forTesting()` أمام
// `ApiHandler(db).buildRouter()` وترويسة `x-client-schema: 201`، وعميل ثانٍ من
// أداة peer_harness (`createPeers`).
//
// «مضيف يحاكي 202»: الدالة `simulate202Voucher` أدناه (في هذا الملف وحده) تكتب
// بعبارات خام في `treasury_vouchers` و`treasury_voucher_parts` على قاعدة المضيف
// فقط (الجدولان صنفا Drift منذ توليد 202؛ والخدمة الحقيقية لم تُكتب بعد) وتطبّق
// أحد ثلاثة متغيرات على ما كتبه المسار القائم:
//   • V-old   : القيد يبقى `je-rcpt-<gid>`/`je-pmt-<gid>` (القاعدة المقترحة).
//   • V-new   : `je-tv-<H>` و`reference_type='treasury_voucher'` (تصميم v6:263).
//   • V-rowgid: يُستبدل `global_id` صف الخزنة بآخر جديد.
//
// السيناريوهات:
//   م1  : سند قبض نقدي من العميل ← `POST /api/vouchers/receipt`.
//   م3-أ: مصروف سريع (pos_expense_dialog.dart:392-423) بترتيب
//         /api/expenses ثم /api/journals ثم /api/safes/transaction.
//   م3-ب: الطلبات نفسها بترتيب /api/journals أولاً.
// ثم إعادة إرسال الطلبات نفسها (محاكاة الصندوق الصادر) ثم سحب العميل
// (`GET /api/sync/pull?table=journal_entries` ثم `safe_transactions`).
//
// V-old: اختبارات ملزمة (تثبّت ما يحدث فعلاً اليوم). V-new وV-rowgid: «توثيق
// خطر لا حارس»: تثبّت القيمة التي يُسبّبها التصميم المقترح (مثلاً العدد = 2)،
// ولا تحمي شيئاً: تُحذف أو تُقلب حارساً بعد اعتماد القاعدة وتنفيذ الخدمة الحقيقية.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';

import '../helpers/peer_harness.dart';

enum _V { old, newJe, rowGid }

const _gidSafe = 'w1-safe-gid';
const _gidParty = 'w1-party-gid';

/// ما يفعله الغلاف الجديد على المضيف بعد أن يكتب المسار القائم صفّه. عبارات خام
/// على قاعدة المضيف وحدها. تعيد false إن لم يوجد صف الخزنة بعد.
Future<bool> simulate202Voucher(AppDatabase host, _V v, String gid) async {
  // نافذة توليد 202: `treasury_vouchers` و`treasury_voucher_parts` صارا صنفَي
  // Drift حقيقيَّين (كانا يُنشآن هنا خاماً بشكلٍ مبسَّط: `total_amount` و
  // `part_no`). فالمحاكاة تكتب الآن في الجدولين الحقيقيَّين بأعمدتهما
  // (`amount`/`voucher_date`/`category` و`side`/`sort_order`)، والتأكيدات كما هي.
  final row = await host.customSelect(
    'SELECT id, transaction_type t, amount a, safe_id s FROM safe_transactions '
    'WHERE global_id = ?',
    variables: [Variable<String>(gid)],
  ).getSingleOrNull();
  if (row == null) return false;
  final h = 'tv-$gid';
  await host.customStatement(
      'INSERT OR IGNORE INTO treasury_vouchers (global_id, voucher_kind, '
      "voucher_date, category, amount) VALUES (?, ?, 0, 'other', ?)",
      [h, row.data['t'], row.data['a']]);
  final hid = (await host.customSelect(
    'SELECT id FROM treasury_vouchers WHERE global_id = ?',
    variables: [Variable<String>(h)],
  ).getSingle())
      .read<int>('id');
  var rowGid = gid;
  if (v == _V.rowGid) {
    rowGid = 'row-$gid';
    await host.customStatement(
        'UPDATE safe_transactions SET global_id = ? WHERE global_id = ?',
        [rowGid, gid]);
  }
  await host.customStatement(
      'INSERT INTO treasury_voucher_parts (voucher_id, side, sort_order, method, '
      'amount, safe_id, treasury_row_global_id) VALUES (?, ?, 1, ?, ?, ?, ?)',
      [
        hid,
        row.data['t'] == 'payment' ? 'out' : 'in',
        'cash',
        row.data['a'],
        row.data['s'],
        rowGid,
      ]);
  if (v == _V.newJe) {
    await host.customStatement(
        "UPDATE journal_entries SET global_id = 'je-tv-' || ?, "
        "reference_type = 'treasury_voucher', reference_id = ? "
        "WHERE global_id IN ('je-rcpt-' || ?, 'je-pmt-' || ?)",
        [h, hid, gid, gid]);
  }
  return true;
}

class _Measure {
  _Measure(this.jeWithLines, this.jeGids, this.safeRowsAll, this.safeRowsByGid,
      this.safeBalance, this.partyBalance, this.statement, this.tbDebit,
      this.tbCredit,
      {this.headers = 0, this.orphanLines = 0, this.detail = ''});
  final int headers;
  final int orphanLines;
  final String detail;
  final int jeWithLines;
  final List<String> jeGids;
  final int safeRowsAll;
  final int safeRowsByGid;
  final double safeBalance;
  final double partyBalance;
  final int statement;
  final double tbDebit;
  final double tbCredit;
  @override
  String toString() =>
      'je=$jeWithLines $jeGids safeRows=$safeRowsAll byGid=$safeRowsByGid '
      'safeBalance=$safeBalance party=$partyBalance statement=$statement '
      'tb=$tbDebit/$tbCredit headers=$headers orphanLines=$orphanLines '
      '[$detail]';
}

void main() {
  late Peers p;
  late AppDatabase host;
  late AppDatabase client;
  late int hostSafe;
  late int clientSafe;
  late int clientParty;
  late int hostParty;
  late int adminId;

  setUp(() async {
    p = await createPeers();
    host = p.host;
    client = p.client;
    adminId = 1;
    for (final d in [host, client]) {
      await d.syncDefaultAccounts();
    }
    hostSafe = (await host.getDefaultSafeByType('cash'))!.id;
    clientSafe = (await client.getDefaultSafeByType('cash'))!.id;
    for (final e in [(host, hostSafe), (client, clientSafe)]) {
      await e.$1.customStatement(
          'UPDATE safes SET global_id = ?, balance = 0 WHERE id = ?',
          [_gidSafe, e.$2]);
    }
    hostParty = await host.insertParty(PartiesCompanion.insert(
        name: 'عميل W1',
        isCustomer: const Value(true),
        globalId: const Value(_gidParty)));
    clientParty = await client.insertParty(PartiesCompanion.insert(
        name: 'عميل W1',
        isCustomer: const Value(true),
        globalId: const Value(_gidParty)));
    DeltaPullService.instance.initialize(client);
  });

  tearDown(() => p.dispose());

  // ── أدوات الاتصال بالمضيف (ترويسة 201) ───────────────────────────────────
  Future<({int status, Map<String, dynamic> body, String raw})> call(
      String method, String path,
      {Map<String, dynamic>? body}) async {
    final r = await Future.value(p.api.buildRouter().call(shelf.Request(
      method,
      Uri.parse('http://localhost$path'),
      body: body == null ? null : jsonEncode(body),
      headers: {
        'content-type': 'application/json',
        'x-client-schema': '201',
      },
      context: {ApiUserCtx.userIdKey: adminId},
    )));
    final raw = await r.readAsString();
    Map<String, dynamic> parsed = {};
    try {
      final j = jsonDecode(raw);
      if (j is Map<String, dynamic>) parsed = j;
    } catch (_) {}
    return (status: r.statusCode, body: parsed, raw: raw);
  }

  Future<void> pullAll() async {
    for (final t in const ['journal_entries', 'safe_transactions']) {
      final r = await call('GET', '/api/sync/pull?table=$t');
      expect(r.status, 200, reason: '$t: ${r.raw}');
      for (final row in (r.body['rows'] as List).cast<Map<String, dynamic>>()) {
        await DeltaPullService.instance.upsertRowForTest(t, row);
      }
    }
  }

  Future<_Measure> measure(AppDatabase d, String gid, int partyId) async {
    final jes = await d.customSelect(
      'SELECT e.global_id g FROM journal_entries e WHERE e.is_deleted = 0 '
      'AND EXISTS (SELECT 1 FROM journal_entry_lines l WHERE l.entry_id = e.id) '
      'ORDER BY e.id',
    ).get();
    final all = (await d.customSelect(
            'SELECT COUNT(*) c FROM safe_transactions').getSingle())
        .data['c'] as int;
    final byGid = (await d.customSelect(
      'SELECT COUNT(*) c FROM safe_transactions WHERE global_id IN (?, ?)',
      variables: [Variable<String>(gid), Variable<String>('row-$gid')],
    ).getSingle())
        .data['c'] as int;
    final safeId = (await d.getDefaultSafeByType('cash'))!.id;
    final tb = await d.getTrialBalance(DateTime(2000), DateTime(2100));
    final total = tb.lastWhere((r) => r['type'] == 'total');
    final hdrs = await d.customSelect(
      'SELECT e.id id, e.global_id g, e.is_deleted del, '
      '(SELECT COUNT(*) FROM journal_entry_lines l WHERE l.entry_id = e.id) n '
      'FROM journal_entries e ORDER BY e.id',
    ).get();
    final orphans = (await d.customSelect(
      'SELECT COUNT(*) c FROM journal_entry_lines l '
      'LEFT JOIN journal_entries e ON e.id = l.entry_id WHERE e.id IS NULL',
    ).getSingle())
        .data['c'] as int;
    return _Measure(
      headers: hdrs.length,
      orphanLines: orphans,
      detail: [
        for (final h in hdrs)
          '#${h.data['id']}:${h.data['g']}:lines=${h.data['n']}:del=${h.data['del']}'
      ].join(' | '),
      jes.length,
      [for (final r in jes) r.data['g'] as String? ?? '-'],
      all,
      byGid,
      (await d.getSafeById(safeId))!.balance,
      (await d.getPartyById(partyId))!.balance,
      (await d.getPartyStatement(partyId)).length,
      (total['movementDebit'] as num).toDouble(),
      (total['movementCredit'] as num).toDouble(),
    );
  }

  /// يكتب «صف الذاكرة» كما تفعل `_cacheCashReceipt`
  /// (cwi_vouchers.dart:210-255): صف خزنة بلا رصيد ولا قيد.
  Future<void> cacheCashReceipt(String gid, double amount) async {
    final safe = await client.getSafeById(clientSafe);
    await client.into(client.safeTransactions).insert(
          SafeTransactionsCompanion.insert(
            voucherNumber: 'CACHE-${gid.substring(0, 12)}',
            safeId: clientSafe,
            transactionType: 'receipt',
            category: 'customer_payment',
            amount: amount,
            balanceAfter: (safe?.balance ?? 0) + amount,
            partyId: Value(clientParty),
            description: const Value('سند قبض W1'),
            globalId: Value(gid),
          ),
        );
  }

  void log(String tag, Object? v) {
    // ignore: avoid_print
    print('[W1] $tag $v');
  }

  // ═══════════════════════════════════════════════════════════════════════
  // م1: سند قبض نقدي من العميل عبر ClientVoucherInterceptor.buildPayload
  // ═══════════════════════════════════════════════════════════════════════
  Future<_Run> runM1(_V v, String gid) async {
    final payload = await ClientVoucherInterceptor.buildPayload(
      client,
      isReceipt: true,
      transfer: false,
      globalId: gid,
      amount: 300,
      category: 'customer_payment',
      partyId: clientParty,
      safeId: clientSafe,
      userId: adminId,
    );
    final first = await call('POST', '/api/vouchers/receipt', body: payload);
    log('م1/${v.name} first', '${first.status} ${first.raw}');
    await cacheCashReceipt(gid, 300);
    final sim = await simulate202Voucher(host, v, gid);
    final afterFirst = await measure(host, gid, hostParty);
    final resend = await call('POST', '/api/vouchers/receipt', body: payload);
    log('م1/${v.name} resend', '${resend.status} ${resend.raw}');
    final afterResend = await measure(host, gid, hostParty);
    await pullAll();
    final clientAfterPull = await measure(client, gid, clientParty);
    log('م1/${v.name} sim=$sim host-first', afterFirst);
    log('م1/${v.name} host-resend', afterResend);
    log('م1/${v.name} client-pull', clientAfterPull);
    String tag(({int status, Map<String, dynamic> body, String raw}) r) =>
        'receipt=${r.status}${r.body['duplicate'] == true ? '(dup)' : ''}';
    return _Run([tag(first)], [tag(resend)], afterFirst, afterResend,
        clientAfterPull);
  }

  // ═══════════════════════════════════════════════════════════════════════
  // م3: مصروف سريع بنمط pos_expense_dialog.dart:392-423
  // ═══════════════════════════════════════════════════════════════════════
  Future<_Run> runM3(_V v, String gid,
      {required bool expensesFirst}) async {
    // الكتابة المحلية على العميل (treasuryRepo.createPaymentVoucher بالـgid المشترك).
    final txnId = await client.createPaymentVoucher(
      amount: 50,
      category: 'expense',
      description: 'مصروف سريع W1',
      safeId: clientSafe,
      userId: adminId,
      globalId: gid,
    );
    final txn = (await client.customSelect(
      'SELECT voucher_number v FROM safe_transactions WHERE id = ?',
      variables: [Variable<int>(txnId)],
    ).getSingle());
    final je = await client.customSelect(
      'SELECT id, description d, entry_date e, reference_type rt, '
      'reference_id rid, cost_center_id cc, branch_id br FROM journal_entries '
      "WHERE global_id = 'je-pmt-$gid'",
    ).getSingle();
    final lines = await client.customSelect(
      'SELECT a.code c, l.debit d, l.credit cr, l.description ld '
      'FROM journal_entry_lines l JOIN accounts a ON a.id = l.account_id '
      'WHERE l.entry_id = ?',
      variables: [Variable<int>(je.read<int>('id'))],
    ).get();
    // خريطة الحساب بالرمز على المضيف (قاعدتان مزروعتان بالطريقة نفسها).
    final hostAcc = <String, int>{
      for (final r in await host.customSelect('SELECT id, code FROM accounts').get())
        r.read<String>('code'): r.read<int>('id'),
    };
    final expensesBody = <String, dynamic>{
      'amount': 50,
      'category': 'expense',
      'description': 'مصروف سريع W1',
      'userId': adminId,
      'globalId': gid,
    };
    final journalBody = <String, dynamic>{
      'description': je.data['d'],
      'date': DateTime.fromMillisecondsSinceEpoch(
              (je.data['e'] as int) * 1000)
          .toIso8601String(),
      'referenceType': je.data['rt'],
      'referenceId': je.data['rid'],
      'isAutoPosted': false,
      'globalId': 'je-pmt-$gid',
      'lines': [
        for (final l in lines)
          {
            'accountId': hostAcc[l.data['c']],
            'debit': l.data['d'],
            'credit': l.data['cr'],
            'description': l.data['ld'],
          },
      ],
    };
    final safeTxnBody = <String, dynamic>{
      'safeId': hostSafe,
      'safeGlobalId': _gidSafe,
      'transactionType': 'payment',
      'amount': 50,
      'category': 'expense',
      'description': 'مصروف سريع W1',
      'userId': adminId,
      'referenceType': 'payment_voucher',
      'referenceId': txnId,
      'globalId': gid,
      'voucherNumber': txn.data['v'],
    };

    final sent = <String>[];
    Future<void> send(String name) async {
      final r = switch (name) {
        'expenses' => await call('POST', '/api/expenses', body: expensesBody),
        'journals' => await call('POST', '/api/journals', body: journalBody),
        _ => await call('POST', '/api/safes/transaction', body: safeTxnBody),
      };
      sent.add('$name=${r.status}${r.body['duplicate'] == true ? '(dup)' : ''}'
          '${r.status >= 400 ? ' ${r.raw}' : ''}');
    }

    final order = expensesFirst
        ? ['expenses', 'journals', 'safes']
        : ['journals', 'expenses', 'safes'];
    var sim = false;
    for (final name in order) {
      await send(name);
      if (name == 'expenses') sim = await simulate202Voucher(host, v, gid);
    }
    if (!sim) sim = await simulate202Voucher(host, v, gid);
    final afterFirst = await measure(host, gid, hostParty);
    final firstSent = List<String>.of(sent);
    sent.clear();
    for (final name in order) {
      await send(name);
    }
    final afterResend = await measure(host, gid, hostParty);
    await pullAll();
    final clientAfterPull = await measure(client, gid, clientParty);
    final clientBefore = clientAfterPull; // بعد السحب
    log('م3/${v.name}/${expensesFirst ? 'أ' : 'ب'} first requests', firstSent);
    log('م3/${v.name}/${expensesFirst ? 'أ' : 'ب'} resend requests', sent);
    log('م3/${v.name}/${expensesFirst ? 'أ' : 'ب'} sim=$sim host-first', afterFirst);
    log('م3/${v.name}/${expensesFirst ? 'أ' : 'ب'} host-resend', afterResend);
    log('م3/${v.name}/${expensesFirst ? 'أ' : 'ب'} client-pull', clientBefore);
    // الحالة تُقرأ من الرد: نخفي نص الخطأ الطويل ونُبقي الرمز فقط.
    String short(String s) => s.contains(' ') && s.contains('{')
        ? s.substring(0, s.indexOf(' '))
        : s;
    return _Run([for (final s in firstSent) short(s)],
        [for (final s in sent) short(s)], afterFirst, afterResend,
        clientAfterPull);
  }

  // ═══════════════════════════════════════════════════════════════════════
  // القيم المثبَّتة أدناه رُصدت بالتشغيل (انظر التقرير للفرق عن توقعات الوثيقة).
  // «je» = قيود المضيف/العميل ذات الأسطر؛ «headers» = كل رؤوس القيود (يشمل الجوفاء).
  group('V-old (ملزم): القيد يبقى je-rcpt/je-pmt-<gid>', () {
    test('م1 سند قبض نقدي: قيد واحد وصف خزنة واحد، وإعادة الإرسال تُعرَف مكرَّرة',
        () async {
      final r = await runM1(_V.old, 'w1-rcpt-old-0001');
      expect(r.firstReq, ['receipt=200']);
      expect(r.resendReq, ['receipt=200(dup)']);
      for (final m in [r.first, r.resend]) {
        expect(m.jeWithLines, 1);
        expect(m.safeRowsAll, 1);
        expect(m.safeBalance, closeTo(300, 0.001));
        expect(m.tbDebit, closeTo(m.tbCredit, 0.001));
        expect(m.statement, 1, reason: 'كشف الطرف بسطر واحد');
      }
      // العميل بعد السحب: صف الذاكرة يُدمج بالـgid، والقيد واحد.
      expect(r.client.jeWithLines, 1);
      expect(r.client.headers, 1);
      expect(r.client.safeRowsAll, 1, reason: 'صف الذاكرة اندمج لا تكرار');
      expect(r.client.statement, 1);
      expect(r.client.tbDebit, closeTo(300, 0.001));
      expect(r.client.orphanLines, 0);
    });

    test('م3-أ مصروف سريع (expenses ← journals ← safes): قيد واحد وصف واحد',
        () async {
      final r = await runM3(_V.old, 'w1-exp-a-old-0001', expensesFirst: true);
      expect(r.firstReq,
          ['expenses=200', 'journals=200(dup)', 'safes=200(dup)']);
      expect(r.resendReq,
          ['expenses=200(dup)', 'journals=200(dup)', 'safes=200(dup)']);
      for (final m in [r.first, r.resend, r.client]) {
        expect(m.jeWithLines, 1);
        expect(m.safeRowsAll, 1);
        expect(m.safeBalance, closeTo(-50, 0.001));
        expect(m.tbDebit, closeTo(50, 0.001));
      }
      expect(r.client.headers, 1);
    });

    test('م3-ب (journals أولاً): العيب القائم اليوم — expenses يرمي 500 '
        'بتفرّد global_id، والنتيجة النهائية قيد واحد وصف واحد', () async {
      final r = await runM3(_V.old, 'w1-exp-b-old-0001', expensesFirst: false);
      // [الوثيقة أ-3: «استنتجت، لم يُشغَّل»] تأكّد بالتشغيل: يحدث فعلاً.
      expect(r.firstReq, ['journals=200', 'expenses=500', 'safes=200'],
          reason: 'accounting_dao_writes.dart:516-537: إدراج القيد بالمعرّف '
              'نفسه يصطدم بتفرّد global_id بعد أن أدرج /api/journals القيد');
      expect(r.resendReq,
          ['journals=200(dup)', 'expenses=200(dup)', 'safes=200(dup)']);
      for (final m in [r.first, r.resend, r.client]) {
        expect(m.jeWithLines, 1);
        expect(m.safeRowsAll, 1);
        expect(m.safeBalance, closeTo(-50, 0.001));
      }
    });
  });

  group('V-new (توثيق خطر لا حارس): je-tv-<H> وreference_type=treasury_voucher',
      () {
    test('م1 توثيق خطر: بلا تكرار على المضيف ولا العميل (ك1) — يطابق الوثيقة',
        () async {
      final r = await runM1(_V.newJe, 'w1-rcpt-newJe-0001');
      expect(r.firstReq, ['receipt=200']);
      expect(r.resendReq, ['receipt=200(dup)']);
      expect(r.resend.jeWithLines, 1);
      expect(r.resend.jeGids.single, startsWith('je-tv-'));
      expect(r.client.jeWithLines, 1);
      expect(r.client.headers, 1);
      expect(r.client.safeRowsAll, 1);
    });

    test('م3-أ توثيق خطر: je-tv يكرر القيد مع عميل 201 (قيدان على المضيف)',
        () async {
      final r = await runM3(_V.newJe, 'w1-exp-a-newJe-0001', expensesFirst: true);
      expect(r.firstReq,
          ['expenses=200', 'journals=200', 'safes=200(dup)'],
          reason: '/api/journals لا يجد global_id=je-pmt-<gid> بعد إعادة التسمية '
              'فيدرج قيداً ثانياً (api_data_accounting.dart:217-234)');
      expect(r.first.jeWithLines, 2,
          reason: 'je-tv يكرر القيد مع عميل 201');
      expect(r.first.tbDebit, closeTo(100, 0.001),
          reason: 'ميزان المراجعة يضاعف المصروف 50 ⇒ 100');
      expect(r.first.safeRowsAll, 1);
      expect(r.first.safeBalance, closeTo(-50, 0.001),
          reason: 'الخزنة 50 بينما الأستاذ 100: انحراف');
      expect(r.resend.jeWithLines, 2, reason: 'إعادة الإرسال لا تزيد');
      // العميل: قيد الرأس المضيف + قيده المحلي المُعاد ترقيمه (أجوف بلا أسطر).
      expect(r.client.headers, 2,
          reason: 'رأسان على العميل: je-tv ورأس je-pmt محلي أُعيد ترقيمه');
      expect(r.client.jeWithLines, 1,
          reason: 'الوثيقة: «قيدان على العميل». الفعلي: رأسان لكن واحد بأسطر '
              '(الرأس المحلي فقد أسطره عند إعادة الترقيم) والميزان 50 لا 100');
      expect(r.client.tbDebit, closeTo(50, 0.001));
    });

    test('م3-ب توثيق خطر: إعادة إرسال /api/journals تنشئ القيد الثاني', () async {
      final r = await runM3(_V.newJe, 'w1-exp-b-newJe-0001', expensesFirst: false);
      expect(r.firstReq, ['journals=200', 'expenses=500', 'safes=200']);
      expect(r.first.jeWithLines, 1);
      expect(r.resendReq,
          ['journals=200', 'expenses=200(dup)', 'safes=200(dup)'],
          reason: 'journals لم يُعرَّف مكرَّراً: الاسم تغيّر إلى je-tv');
      expect(r.resend.jeWithLines, 2,
          reason: 'je-tv يكرر القيد مع عميل 201 عند إعادة الإرسال');
      expect(r.resend.tbDebit, closeTo(100, 0.001));
      expect(r.client.headers, 2);
    });
  });

  group('V-rowgid (توثيق خطر لا حارس): يُستبدل gid صف الخزنة', () {
    test('م1 توثيق خطر: صف ذاكرة يتيم على العميل؛ وإعادة الإرسال ترجع 500 '
        'بدل أن تُنشئ سنداً ثانياً (JE يمنع التكرار)', () async {
      final r = await runM1(_V.rowGid, 'w1-rcpt-rowGid-0001');
      expect(r.firstReq, ['receipt=200']);
      expect(r.resendReq, ['receipt=500'],
          reason: 'الوثيقة: «سند ثانٍ». الفعلي: dedup بصف الخزنة يخطئ فيحاول '
              'إنشاء سند ثانٍ فيصطدم بتفرّد global_id للقيد je-rcpt-<gid> '
              '(باقٍ بلا تغيير في هذا المتغير) فيتراجع: لا تكرار لكن 500 دائم '
              'يعلق الرسالة في الصندوق الصادر');
      expect(r.resend.safeRowsAll, 1);
      expect(r.resend.jeWithLines, 1);
      expect(r.client.safeRowsAll, 2,
          reason: 'صف الذاكرة (gid العميل) لا يندمج مع صف المضيف (gid جديد)');
      expect(r.client.statement, 2, reason: 'كشف الطرف على العميل بسطرين');
      expect(r.client.jeWithLines, 1);
    });

    test('م3-أ توثيق خطر: /api/safes/transaction يُنشئ صفاً ثانياً '
        '(الخزنة −100 والأستاذ 50)', () async {
      final r = await runM3(_V.rowGid, 'w1-exp-a-rowGid-0001', expensesFirst: true);
      expect(r.firstReq, ['expenses=200', 'journals=200(dup)', 'safes=200']);
      expect(r.first.safeRowsAll, 2, reason: 'سند ثانٍ بصف خزنة ثانٍ');
      expect(r.first.safeBalance, closeTo(-100, 0.001),
          reason: 'المال يتضاعف في الخزنة');
      expect(r.first.jeWithLines, 1);
      expect(r.first.tbDebit, closeTo(50, 0.001),
          reason: 'والأستاذ 50: انحراف خزنة−أستاذ');
      expect(r.resendReq,
          ['expenses=200(dup)', 'journals=200(dup)', 'safes=200(dup)']);
      expect(r.client.safeRowsAll, 2);
    });

    test('م3-ب توثيق خطر: إعادة الإرسال: expenses 500 وsafes يُنشئ صفاً ثانياً',
        () async {
      final r = await runM3(_V.rowGid, 'w1-exp-b-rowGid-0001', expensesFirst: false);
      expect(r.firstReq, ['journals=200', 'expenses=500', 'safes=200']);
      expect(r.first.safeRowsAll, 1);
      expect(r.resendReq, ['journals=200(dup)', 'expenses=500', 'safes=200']);
      expect(r.resend.safeRowsAll, 2);
      expect(r.resend.safeBalance, closeTo(-100, 0.001));
      expect(r.resend.jeWithLines, 1);
      expect(r.client.safeRowsAll, 2);
    });
  });
}

class _Run {
  _Run(this.firstReq, this.resendReq, this.first, this.resend, this.client);
  final List<String> firstReq;
  final List<String> resendReq;
  final _Measure first;
  final _Measure resend;
  final _Measure client;
}
