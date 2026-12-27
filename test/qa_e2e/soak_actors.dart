// soak_actors.dart — ممثّلو «اليوم المزدحم» (كاشيران مكتبيان، 4 هواتف، مرآة، شاشة المضيف،
// فاتورة كبيرة) فوق soak_support.dart. ليس ملف اختبار.
// ignore_for_file: avoid_dynamic_calls, avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:picpos_erp/data/database/database.dart';

import '../../tool/qa/bulk_support.dart' show pct;
import '../helpers/shift_drawer_fixture.dart';
import 'soak_support.dart';

typedef Resp = (ApiResp?, String);

class LateResend {
  LateResend(this.d, this.gid, this.path, this.body, this.extra, this.serverId);
  final SoakDevice d;
  final String gid, path;
  final Map<String, Object?> body;
  final Map<String, String> extra;
  final int? serverId;
  int age = 0;
}

class SoakRun {
  SoakRun(this.w, this.m, this.rep, {this.journal, this.shiftEverySec = 0});
  final SoakWorld w;
  final SoakMetrics m;
  final Reported rep;
  final File? journal; // وضع القتل: سجلّ «معلَّق/نجح» لكل معاملة جهاز (طابور إعادة الإرسال)
  final int shiftEverySec;
  final double resendRatio = envDouble('QA_SOAK_RESEND', 0.10);
  final pool = <SoldInvoice>[];
  final lateQueue = <LateResend>[];
  final overReturnAccepted = <String>[];
  final raceReturns = <String, int>{};
  bool stop = false;
  final shiftCycleDue = <String, bool>{};

  // ───────── سجلّ الأجهزة (وضع القتل) ─────────
  void jPending(String kind, SoakDevice d, String gid, String path, Map<String, Object?> body,
      Map<String, String> extra) {
    journal?.writeAsStringSync(
        '${jsonEncode({'t': 'pending', 'k': kind, 'dev': d.name, 'gid': gid, 'path': path, 'body': body, 'extra': extra})}\n',
        mode: FileMode.append,
        flush: true);
  }

  void jOk(String kind, String gid) {
    journal?.writeAsStringSync('${jsonEncode({'t': 'ok', 'k': kind, 'gid': gid})}\n',
        mode: FileMode.append, flush: true);
  }

  Future<Resp> call(SoakDevice d, String op, String method, String path, Object? body,
      {Map<String, String> extra = const {}}) async {
    final t0 = m.now;
    try {
      final r = await d.dev
          .transport(method, path, {...d.dev.headers(), ...extra}, body == null ? null : jsonEncode(body))
          .timeout(const Duration(seconds: 30));
      final out = classify(r);
      m.add(op, d.name, t0, out, sample: r.body);
      return (r, out);
    } on TimeoutException {
      m.add(op, d.name, t0, 'timeout_30s');
      return (null, 'timeout_30s');
    } catch (e) {
      final k = 'exc:${e.runtimeType}';
      m.add(op, d.name, t0, k, sample: '$e');
      return (null, k);
    }
  }

  static bool good(String o) => o == 'ok' || o == 'dup';
  static int? sid(ApiResp? r) => (r?.json['serverId'] as num?)?.toInt();

  Future<void> pace(Random r) => Future<void>.delayed(Duration(milliseconds: 300 + r.nextInt(1700)));

  // ───────── البيع (+ إعادة الإرسال بالـglobalId نفسه) ─────────
  Future<void> sale(SoakDevice d, Random r, String variant) async {
    final gid = '${d.name}-s${++d.seq}-${r.nextInt(1 << 30)}';
    final lines = randomLines(r, w.products, 1 + r.nextInt(6));
    final cust = variant == 'walkin' ? null : w.customers[r.nextInt(w.customers.length)];
    final body = saleBody(d, gid, lines,
        customerId: cust, credit: variant == 'credit', discountPct: variant == 'discount' ? 5 : 0);
    final phone = d.kind == 'pos';
    final path = phone ? '/api/m1/pos/sales' : '/api/sales';
    final extra = phone ? {'x-idempotency-key': 'idem-$gid'} : <String, String>{};
    final op = 'sale_${phone ? 'phone' : 'desk'}_$variant';
    final resend = r.nextDouble() < resendRatio;
    final concurrent = resend && r.nextBool();
    jPending('sale', d, gid, path, body, extra);
    final f1 = call(d, op, 'POST', path, body, extra: extra);
    final f2 = concurrent ? call(d, 'resend_concurrent', 'POST', path, body, extra: extra) : null;
    final (res, out) = await f1;
    int? id;
    if (good(out)) {
      id = sid(res);
      rep.sales.add(gid);
      jOk('sale', gid);
      rep.orderNumbers.add((serverId: id ?? 0, order: (res!.json['orderNumber'] as num?)?.toInt(), ms: m.now));
      if (variant != 'discount' && id != null) {
        pool.add(SoldInvoice(gid, id, d.branch, d.wh, cust, variant == 'credit', lines));
      }
    }
    if (f2 != null) {
      final (res2, out2) = await f2;
      if (good(out2)) {
        rep.sales.add(gid);
        jOk('sale', gid);
        if (id != null && sid(res2) != null && sid(res2) != id) {
          rep.resendBad.add('concurrent $gid ids ${sid(res2)} != $id');
        }
      }
    }
    if (resend && !concurrent) lateQueue.add(LateResend(d, gid, path, body, extra, id));
  }

  Future<void> drainLate({bool all = false}) async {
    for (final q in lateQueue) {
      q.age++;
    }
    while (lateQueue.isNotEmpty && (all || lateQueue.first.age > 3)) {
      final q = lateQueue.removeAt(0);
      final (res, out) = await call(q.d, 'resend_late', 'POST', q.path, q.body, extra: q.extra);
      if (good(out)) {
        rep.sales.add(q.gid);
        jOk('sale', q.gid);
        if (q.serverId != null && sid(res) != q.serverId) {
          rep.resendBad.add('late ${q.gid} id ${sid(res)} != ${q.serverId} ($out)');
        }
      } else if (q.serverId != null) {
        rep.resendBad.add('late ${q.gid} failed: $out');
      }
    }
  }

  // ───────── المرتجعات ─────────
  SoldInvoice? _pick(Random r, SoakDevice d, bool credit) {
    final c = pool
        .where((p) =>
            p.branch == d.branch &&
            p.credit == credit &&
            !p.busy &&
            p.lines.any((l) => (p.returned[l.pid] ?? 0) < l.qty))
        .toList();
    return c.isEmpty ? null : c[r.nextInt(c.length)];
  }

  Map<String, Object?> _returnBody(SoakDevice d, String gid, SoldInvoice? inv,
      List<({int pid, double qty, double price})> lines,
      {required bool credit, bool full = false}) {
    final total = r2(lines.fold<double>(0, (s, l) => s + l.qty * l.price));
    return {
      'globalId': gid,
      if (inv != null) 'originalInvoiceGlobalId': inv.gid,
      if (inv != null) 'originalInvoiceId': inv.serverId,
      'items': itemsJson(lines),
      'warehouseId': inv?.wh ?? d.wh,
      'userId': d.userId,
      'branchId': d.branch,
      'createdByUsername': d.username,
      if (inv?.customerId != null) 'customerId': inv!.customerId,
      'subtotal': total,
      'discount': 0,
      'tax': 0,
      'total': total,
      'paid': credit ? 0 : total,
      'paymentMethod': credit ? 'credit' : 'cash',
      'cashSafeId': d.cashSafe,
      'reason': 'soak',
      'isFullReturn': full,
    };
  }

  Future<void> salesReturn(SoakDevice d, Random r, String variant) async {
    final gid = '${d.name}-r${++d.seq}-${r.nextInt(1 << 30)}';
    if (variant == 'noinv') {
      final lines = randomLines(r, w.products, 1).map((l) => (pid: l.pid, qty: 1.0, price: l.price)).toList();
      final body = _returnBody(d, gid, null, lines, credit: false);
      jPending('return', d, gid, '/api/sales/return', body, const {});
      final (_, out) = await call(d, 'return_noinv', 'POST', '/api/sales/return', body);
      if (good(out)) {
        rep.returns.add(gid);
        jOk('return', gid);
      }
      return;
    }
    final credit = variant == 'credit';
    final inv = _pick(r, d, credit);
    if (inv == null) return sale(d, r, 'walkin');
    final avail = [
      for (final l in inv.lines)
        if ((inv.returned[l.pid] ?? 0) < l.qty) (pid: l.pid, qty: l.qty - (inv.returned[l.pid] ?? 0), price: l.price)
    ];
    if (variant == 'race') {
      // جهازان يُرجعان نفس السطر بكامل المتبقي في اللحظة نفسها: يجب أن يُقبل واحد فقط.
      final l = avail.first;
      inv.busy = true;
      final b1 = _returnBody(d, '$gid-a', inv, [l], credit: inv.credit);
      final b2 = _returnBody(d, '$gid-b', inv, [l], credit: inv.credit);
      final res = await Future.wait([
        call(d, 'return_race', 'POST', '/api/sales/return', b1),
        call(d, 'return_race', 'POST', '/api/sales/return', b2),
      ]);
      final oks = res.where((x) => good(x.$2)).length;
      raceReturns['accepted_$oks'] = (raceReturns['accepted_$oks'] ?? 0) + 1;
      if (good(res[0].$2)) rep.returns.add('$gid-a');
      if (good(res[1].$2)) rep.returns.add('$gid-b');
      if (oks >= 1) inv.returned[l.pid] = (inv.returned[l.pid] ?? 0) + l.qty;
      inv.busy = false;
      return;
    }
    List<({int pid, double qty, double price})> lines;
    if (variant == 'over') {
      final l = inv.lines.first;
      lines = [(pid: l.pid, qty: l.qty + 1, price: l.price)];
    } else if (variant == 'full' || variant == 'credit') {
      lines = avail;
    } else {
      final l = avail.first;
      lines = [(pid: l.pid, qty: 1.0, price: l.price)];
    }
    final full = variant == 'full';
    final body = _returnBody(d, gid, inv, lines, credit: credit, full: full);
    inv.busy = true;
    if (variant != 'over') jPending('return', d, gid, '/api/sales/return', body, const {});
    final (_, out) = await call(d, 'return_$variant', 'POST', '/api/sales/return', body);
    inv.busy = false;
    if (good(out)) {
      if (variant == 'over') {
        overReturnAccepted.add('$gid on ${inv.gid}');
        rep.returns.add(gid);
      } else {
        rep.returns.add(gid);
        jOk('return', gid);
        for (final l in lines) {
          inv.returned[l.pid] = (inv.returned[l.pid] ?? 0) + l.qty;
        }
      }
    }
  }

  // ───────── مصروف سريع / تحويل مخزون ─────────
  Future<void> expense(SoakDevice d, Random r) async {
    final gid = '${d.name}-e${++d.seq}-${r.nextInt(1 << 30)}';
    final body = {
      'amount': (5 + r.nextInt(46)).toDouble(),
      'category': 'مصروفات نثرية',
      'description': 'soak expense',
      'globalId': gid,
      'safeId': d.cashSafe,
      'branchId': d.branch,
      'userId': d.userId,
      'createdByUsername': d.username,
    };
    jPending('expense', d, gid, '/api/expenses', body, const {});
    final (_, out) = await call(d, 'expense', 'POST', '/api/expenses', body);
    if (good(out)) {
      rep.expenses.add(gid);
      jOk('expense', gid);
    }
  }

  Future<void> transfer(SoakDevice d, Random r) async {
    final gid = '${d.name}-t${++d.seq}-${r.nextInt(1 << 30)}';
    final fwd = r.nextBool();
    final body = {
      'fromWarehouseId': fwd ? d.wh : d.whAlt,
      'toWarehouseId': fwd ? d.whAlt : d.wh,
      'globalId': gid,
      'notes': 'soak transfer',
      'items': [
        for (final l in randomLines(r, w.products, 1 + r.nextInt(3)))
          {'productId': l.pid, 'quantity': (1 + r.nextInt(5)).toDouble()}
      ],
    };
    jPending('transfer', d, gid, '/api/inventory/transfer', body, const {});
    final (_, out) = await call(d, 'transfer', 'POST', '/api/inventory/transfer', body);
    if (good(out)) {
      rep.transfers.add(gid);
      jOk('transfer', gid);
    }
  }

  // ───────── الورديات ─────────
  /// المكتبي: الكاشير «يعدّ الدرج» = التوقّع الحالي بتعريف النظام (نظرة على قاعدة المضيف)،
  /// بينما تستمر الهواتف في البيع على الدرج نفسه ⇒ فرق صغير حقيقي محتمل.
  Future<double> _countDrawer(String gid) async {
    final s = await (w.db.select(w.db.shifts)..where((x) => x.globalId.equals(gid))).getSingleOrNull();
    if (s == null) return 0;
    return r2((await w.db.computeShiftDrawerScope(s, DateTime.now())).expectedCash);
  }

  Future<void> deskShiftOpen(SoakDevice d, Random r) async {
    await giveTill(w.db, d.userId);
    final gid = '${d.name}-shift-${DateTime.now().millisecondsSinceEpoch}-${r.nextInt(1 << 20)}';
    final (res, out) = await call(d, 'shift_open', 'POST', '/api/shifts/open',
        {'userId': d.userId, 'openingBalance': 0, 'branchId': d.branch, 'globalId': gid});
    if (out == 'ok') {
      d.shiftGid = gid;
      d.shiftId = sid(res) ?? (res!.json['shiftId'] as num?)?.toInt();
      rep.shifts.add(gid);
    } else if (out == 'dup' && res != null) {
      // للمستخدم وردية مفتوحة: نتبنّاها.
      final id = (res.json['shiftId'] as num?)?.toInt();
      final s = id == null ? null : await (w.db.select(w.db.shifts)..where((x) => x.id.equals(id))).getSingleOrNull();
      d.shiftGid = s?.globalId;
      d.shiftId = id;
    }
  }

  Future<void> deskShiftClose(SoakDevice d) async {
    final gid = d.shiftGid;
    if (gid == null) return;
    final cash = await _countDrawer(gid);
    final (_, out) = await call(d, 'shift_close', 'POST', '/api/shifts/close', {
      'shiftGlobalId': gid,
      'shiftId': d.shiftId,
      'userId': d.userId,
      'actualCash': cash,
      'closingMethod': 'normal',
      'branchId': d.branch,
    });
    if (good(out)) d.shiftGid = null;
  }

  Future<void> phoneShiftOpen(SoakDevice d, Random r) async {
    await giveTill(w.db, d.userId);
    final gid = '${d.name}-pshift-${DateTime.now().millisecondsSinceEpoch}-${r.nextInt(1 << 20)}';
    final (res, out) = await call(d, 'shift_open_phone', 'POST', '/api/m1/pos/shifts/open',
        {'globalId': gid, 'openingBalance': 0},
        extra: {'x-idempotency-key': 'open-$gid'});
    if (out == 'ok') {
      d.shiftGid = gid;
      rep.shifts.add(gid);
      return;
    }
    // 409 shift_already_open يحمل globalId الوردية المفتوحة للمستخدم (بعد إعادة تشغيل المضيف
    // يعود الهاتف إلى ورديته نفسها).
    final open = res?.json['shiftGlobalId'];
    if (open is String && open.isNotEmpty) {
      d.shiftGid = open;
      return;
    }
    final cur = await d.dev.get('/api/m1/pos/shifts/current');
    final s = cur.json['shift'];
    if (s is Map) d.shiftGid = '${s['globalId']}';
    if (d.shiftGid == null) throw StateError('phone ${d.name} has no shift: ${res?.status} ${res?.body}');
  }

  Future<void> phoneShiftClose(SoakDevice d) async {
    final gid = d.shiftGid;
    if (gid == null) return;
    final cash = await _countDrawer(gid);
    await call(d, 'shift_close_phone', 'POST', '/api/m1/pos/shifts/close',
        {'shiftGlobalId': gid, 'actualCash': cash, 'reason': 'soak count', 'closingMethod': 'normal'},
        extra: {'x-idempotency-key': 'close-$gid'});
  }

  // ───────── حلقات الممثّلين ─────────
  Future<void> deskLoop(SoakDevice d, int seed) async {
    final r = Random(seed);
    while (!stop) {
      await pace(r);
      if (stop) break;
      if (shiftCycleDue[d.name] == true) {
        shiftCycleDue[d.name] = false;
        await deskShiftClose(d);
        await deskShiftOpen(d, r);
        continue;
      }
      final x = r.nextDouble();
      if (x < .28) {
        await sale(d, r, 'walkin');
      } else if (x < .36) {
        await sale(d, r, 'registered');
      } else if (x < .48) {
        await sale(d, r, 'credit');
      } else if (x < .54) {
        await sale(d, r, 'discount');
      } else if (x < .60) {
        await salesReturn(d, r, 'partial');
      } else if (x < .64) {
        await salesReturn(d, r, 'full');
      } else if (x < .67) {
        await salesReturn(d, r, 'noinv');
      } else if (x < .71) {
        await salesReturn(d, r, 'credit');
      } else if (x < .73) {
        await salesReturn(d, r, 'race');
      } else if (x < .74) {
        await salesReturn(d, r, 'over');
      } else if (x < .80) {
        await expense(d, r);
      } else if (x < .85) {
        await transfer(d, r);
      } else {
        await sale(d, r, 'walkin');
      }
      await drainLate();
    }
  }

  Future<void> phoneLoop(SoakDevice d, int seed) async {
    final r = Random(seed);
    while (!stop) {
      await pace(r);
      if (stop) break;
      final x = r.nextDouble();
      await sale(d, r, x < .55 ? 'walkin' : x < .70 ? 'registered' : x < .85 ? 'credit' : 'discount');
    }
  }

  /// «شاشة» المرآة: قراءة HTTP كل 500ms بالتناوب على القوائم.
  Future<void> mirrorLoop(SoakDevice d) async {
    const paths = [
      '/api/sales',
      '/api/products',
      '/api/parties',
      '/api/shifts',
      '/api/safe-transactions',
      '/api/inventory-balances',
    ];
    var i = 0;
    while (!stop) {
      final p = paths[i++ % paths.length];
      await call(d, 'read_mirror${p.replaceAll('/api', '')}', 'GET', p, null);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  /// شاشة المضيف نفسه (واجهة سطح المكتب على اتصال القاعدة): قائمة فواتير + أصناف + تقرير.
  Future<void> hostScreenLoop() async {
    final db = w.db;
    while (!stop) {
      final t0 = m.now;
      try {
        await db
            .customSelect('SELECT id, invoice_number, total, paid, created_at FROM sales_invoices '
                'ORDER BY id DESC LIMIT 50')
            .get();
        await db.customSelect('SELECT id, name, current_stock, sale_price FROM products ORDER BY id LIMIT 100').get();
        await db
            .customSelect('SELECT payment_method, sale_type, COUNT(*) AS n, SUM(total) AS t, SUM(paid) AS p '
                'FROM sales_invoices WHERE NOT is_deleted GROUP BY payment_method, sale_type')
            .get();
        m.add('read_host_screen', 'host', t0, 'ok');
      } catch (e) {
        m.add('read_host_screen', 'host', t0, 'exc:${dbCodesIn('$e')}', sample: '$e');
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  Future<void> walLoop() async {
    while (!stop) {
      final b = w.walBytes;
      if (b > m.walMax) m.walMax = b;
      m.walSamples.add(b);
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  /// فاتورة كبيرة على جهاز مستقل بينما الباقون يعملون. يعيد نوافذها [t0,t1].
  final bigWindows = <({int t0, int t1, String outcome})>[];
  Future<void> bigLoop(SoakDevice d, {required int lines, required int atSec, required int everySec,
      required int count}) async {
    for (var k = 0; k < count && !stop; k++) {
      final due = (atSec + k * everySec) * 1000;
      while (!stop && m.now < due) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      if (stop) break;
      final ls = [
        for (var i = 0; i < lines; i++)
          (pid: w.products[i % w.products.length].id, qty: 1.0, price: w.products[i % w.products.length].price)
      ];
      final gid = 'big-${k + 1}-${DateTime.now().microsecondsSinceEpoch}';
      final body = saleBody(d, gid, ls);
      final t0 = m.now;
      final (_, out) = await call(d, 'sale_big_${lines}_lines', 'POST', '/api/sales', body);
      bigWindows.add((t0: t0, t1: m.now, outcome: out));
      if (good(out)) rep.sales.add(gid);
    }
  }

  /// أقصى ما لحق الآخرين أثناء نوافذ الفاتورة الكبيرة مقابل خارجها.
  Map<String, Object?> bigImpact() {
    if (bigWindows.isEmpty) return {};
    bool overlaps(OpRec r) => bigWindows.any((b) => r.t0 < b.t1 && r.t1 > b.t0);
    final inside = <String, List<int>>{}, outside = <String, List<int>>{};
    for (final r in m.recs) {
      if (r.op.startsWith('sale_big')) continue;
      final g = r.op.startsWith('read_') ? r.op : r.op.split('_').take(2).join('_');
      ((overlaps(r) ? inside : outside)[g] ??= []).add(r.ms);
    }
    return {
      'windows': [for (final b in bigWindows) {'t0': b.t0, 'ms': b.t1 - b.t0, 'outcome': b.outcome}],
      'by_group': {
        for (final k in {...inside.keys, ...outside.keys})
          k: {
            'inside_n': inside[k]?.length ?? 0,
            'inside_max': pct(inside[k] ?? const [], 1),
            'inside_p95': pct(inside[k] ?? const [], .95),
            'outside_p95': pct(outside[k] ?? const [], .95),
            'outside_max': pct(outside[k] ?? const [], 1),
          }
      },
    };
  }
}

/// ينشئ الأجهزة: كاشير مكتبي + هاتفان لكل فرع، ومرآة، وجهاز الفاتورة الكبيرة.
Future<Map<String, SoakDevice>> connectFleet(SoakWorld w, {bool big = false}) async {
  final b1 = w.id('b1'), b2 = w.id('b2');
  final w1 = w.id('w1'), w2 = w.id('w2'), w1b = w.id('w1b'), w2b = w.id('w2b');
  final s1 = w.id('s1'), s2 = w.id('s2');
  final list = [
    SoakDevice('desk-A', 'client', 'cash_a', b1, w1, w1b, s1, '127.0.0.11'),
    SoakDevice('desk-B', 'client', 'cash_b', b2, w2, w2b, s2, '127.0.0.12'),
    SoakDevice('phone-1', 'pos', 'ph_1', b1, w1, w1b, s1, '127.0.0.21'),
    SoakDevice('phone-2', 'pos', 'ph_2', b1, w1, w1b, s1, '127.0.0.22'),
    SoakDevice('phone-3', 'pos', 'ph_3', b2, w2, w2b, s2, '127.0.0.23'),
    SoakDevice('phone-4', 'pos', 'ph_4', b2, w2, w2b, s2, '127.0.0.24'),
    SoakDevice('mirror', 'mirror', 'mirror_mgr', b1, w1, w1b, s1, '127.0.0.31'),
    if (big) SoakDevice('big-pos', 'client', 'big_pos', b1, w1, w1b, s1, '127.0.0.41'),
  ];
  final out = <String, SoakDevice>{};
  for (final d in list) {
    try {
      await d.connect(w);
    } catch (e) {
      if (d.kind != 'mirror') rethrow;
      // المرآة: إن رُفض نوع mirror للإقران نستعمل client بالقراءة فقط (يُسجَّل).
      w.setupNotes['mirror_pair_fallback'] = '$e';
      final c = SoakDevice('mirror', 'client', 'mirror_mgr', b1, w1, w1b, s1, '127.0.0.31');
      await c.connect(w);
      out[c.name] = c;
      continue;
    }
    out[d.name] = d;
  }
  return out;
}

/// ملخص الأرقام الأساسية لطباعة سطر واحد في السجل.
String oneLine(SoakMetrics m) {
  final s = m.summarize();
  return [
    for (final e in s.entries)
      '${e.key}: n=${(e.value as Map)['n']} p95=${(e.value as Map)['p95']} max=${(e.value as Map)['max']}'
  ].join(' | ');
}

/// كل الفواتير بالترتيب (مساعد لتقارير الترقيم).
Future<List<SalesInvoiceData>> allInvoices(AppDatabase db) =>
    (db.select(db.salesInvoices)..orderBy([(s) => OrderingTerm.asc(s.id)])).get();
