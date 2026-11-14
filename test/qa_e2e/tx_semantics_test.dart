// tx_semantics_test.dart — هل التداخل (nested transaction) على SQLite يسبب
// deadlock / SqliteException 517؟  تحقّقٌ بالتشغيل لا بقراءة الكود.
//
// السياق: تعليقات في lib/ تقول إن وضع القيد داخل معاملة الفاتورة «يُسبّب 517 /
// database is locked» (راجع .agents/qa/tx_semantics_findings.md للقائمة بأرقام
// الأسطر). هذا الملف يقيس السلوك الفعلي:
//
//   (a) 4 مستويات متداخلة → كلها تُلتزم.
//   (b) فشل داخلي: يرجع savepoint وحده إن التقطه الخارجي، وكل شيء إن أُعيد رميه.
//   (c) الـDAO الحقيقي: createSalesInvoice + قيد البيع داخل معاملة خارجية ذرّي.
//   (d) اتصالان على الملف نفسه: هنا فقط يظهر SQLITE_BUSY (5) و517.
//   (e) «الانتظار على Future من zone آخر» و«unawaited بعد الإغلاق».
//
// يعمل على ثلاثة أنواع قواعد بيانات (نفس الكود الحقيقي AppDatabase):
//   memory        — AppDatabase.forTesting()
//   file-sync     — ملف + NativeDatabase في نفس الـisolate + إعدادات الإنتاج
//   file-isolate  — ملف + NativeDatabase.createInBackground (كما في الإنتاج
//                   connection_io.dart:66) + PRAGMAs الإنتاج (WAL, busy_timeout=60000)
//
// لا يمس lib/. DDL الوحيد: جدول مسبار `tx_probe` داخل قاعدة الاختبار فقط.
// ignore_for_file: avoid_dynamic_calls
@Tags(['qa', 'p1'])
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/accounting_post_failure.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/services/network_service.dart';

import 'qa_world.dart';

enum _Flavor { memory, fileSync, fileIsolate }

/// إعدادات الإنتاج في connection_io.dart:105-119 (بلا مفتاح SQLCipher).
void _prodPragmas(dynamic raw) {
  raw.execute('PRAGMA foreign_keys = ON;');
  raw.execute('PRAGMA journal_mode = WAL;');
  raw.execute('PRAGMA synchronous = NORMAL;');
  raw.execute('PRAGMA busy_timeout = 60000;');
}

class _Env {
  _Env(this.flavor);
  final _Flavor flavor;
  late AppDatabase db;
  Directory? dir;
  File? file;
  late int warehouseId, userId, productId, cashSafeId;

  bool get isFile => file != null;

  Future<void> open() async {
    switch (flavor) {
      case _Flavor.memory:
        db = AppDatabase.forTesting();
      case _Flavor.fileSync:
      case _Flavor.fileIsolate:
        dir = await Directory.systemTemp.createTemp('txsem_');
        file = File('${dir!.path}${Platform.pathSeparator}app.db');
        final exec = flavor == _Flavor.fileSync
            ? NativeDatabase(file!, setup: _prodPragmas)
            : NativeDatabase.createInBackground(file!, setup: _prodPragmas);
        db = AppDatabase.withExecutor(markTestExecutor(exec));
    }
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);

    final roleId = await db
        .into(db.roles)
        .insert(RolesCompanion.insert(name: 'كاشير', isSystemRole: const Value(false)));
    userId = await db.createUser(
      username: 'tx_${flavor.name}',
      password: 'test123',
      displayName: 'Tx Tester',
      roleId: roleId,
    );
    warehouseId = (await db.getDefaultWarehouse())!.id;
    cashSafeId = (await db.getDefaultSafeByType('cash'))!.id;
    productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'TX-01',
      name: 'منتج معاملات',
      salePrice: const Value(100.0),
      costPrice: const Value(60.0),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
      productId: productId,
      warehouseId: warehouseId,
      quantity: 100.0,
      type: 'adjustment',
    );
    await db.customStatement(
        'CREATE TABLE tx_probe (id INTEGER PRIMARY KEY AUTOINCREMENT, lvl TEXT NOT NULL)');
    // مرحلة الإقلاع المؤجلة (microtask) تنتهي قبل القياس.
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }

  Future<void> close() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    await db.close();
    if (dir != null) {
      try {
        await dir!.delete(recursive: true);
      } catch (_) {/* ملفات ويندوز قد تتأخر — لا تؤثر على النتيجة */}
    }
  }

  Future<void> probe(String tag) =>
      db.customStatement("INSERT INTO tx_probe(lvl) VALUES ('$tag')");

  Future<List<String>> probes() async => [
        for (final r in await db.customSelect('SELECT lvl FROM tx_probe ORDER BY id').get())
          r.data['lvl'] as String
      ];

  // ───── مساعدات المبيعات ─────
  Future<int> sale(String number,
      {bool defer = false, double qty = 3, double price = 100}) {
    final total = qty * price;
    return db.createSalesInvoice(
      invoiceNumber: number,
      warehouseId: warehouseId,
      userId: userId,
      subtotal: total,
      discount: 0.0,
      tax: 0.0,
      total: total,
      paid: total,
      paymentMethod: 'cash',
      deferAutoPost: defer,
      items: [
        SalesInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: productId,
          quantity: qty,
          unitPrice: price,
          total: total,
        ),
      ],
    );
  }

  Future<int> count(String sql) async =>
      (await db.customSelect(sql).getSingle()).data.values.first as int;

  Future<int> invoicesLike(String n) =>
      count("SELECT COUNT(*) FROM sales_invoices WHERE invoice_number = '$n'");
  Future<int> saleJes() =>
      count("SELECT COUNT(*) FROM journal_entries WHERE reference_type = 'sale'");
  Future<int> failedAutoposts() => count('SELECT COUNT(*) FROM failed_autoposts');
  Future<double> stock() async => (await db.getProductById(productId))!.currentStock;
  Future<double> cash() async => (await db.getDefaultSafeByType('cash'))!.balance;

  /// يفعل «التسميم» الذي يستعمله test/unit/void_sales_invoice_atomicity_test.dart:
  /// يقلب حساباً في قيد بيعٍ مرجعيّ إلى `view` فيرفض createJournalEntry الترحيل.
  /// يعيد دالة الإلغاء.
  Future<Future<void> Function()> poisonSaleJeAccount() async {
    final ctrl = await sale('CTRL-${DateTime.now().microsecondsSinceEpoch}', qty: 1);
    final je = await (db.select(db.journalEntries)
          ..where((e) => e.referenceType.equals('sale') & e.referenceId.equals(ctrl))
          ..limit(1))
        .getSingle();
    final line = await (db.select(db.journalEntryLines)
          ..where((l) => l.entryId.equals(je.id))
          ..limit(1))
        .getSingle();
    final acc = await (db.select(db.accounts)..where((a) => a.id.equals(line.accountId)))
        .getSingle();
    await (db.update(db.accounts)..where((a) => a.id.equals(acc.id)))
        .write(const AccountsCompanion(accountNature: Value('view')));
    return () => (db.update(db.accounts)..where((a) => a.id.equals(acc.id)))
        .write(AccountsCompanion(accountNature: Value(acc.accountNature)));
  }
}

/// اتصال ثانٍ مستقل بنفس ملف SQLite (نفس isolate الاختبار، اتصال sqlite مختلف).
/// `schemaVersion` يطابق التطبيق وإلا كتب drift `user_version` فوق الملف.
class _Raw extends GeneratedDatabase {
  _Raw(File f, this._ver, {int busyMs = 0})
      : super(NativeDatabase(f, setup: (d) => d.execute('PRAGMA busy_timeout = $busyMs;')));
  final int _ver;
  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];
  @override
  int get schemaVersion => _ver;
}

String _errText(Object e) => e.toString();

void main() {
  for (final flavor in _Flavor.values) {
    group('[TX-${flavor.name}]', () {
      late _Env env;
      setUp(() async {
        env = _Env(flavor);
        await env.open();
      });
      tearDown(() => env.close());

      // ───────────────────────── (a) ─────────────────────────
      test('(a) transaction متداخلة 4 مستويات: كل المستويات تُلتزم (SAVEPOINT على اتصال واحد)',
          () async {
        final db = env.db;
        final seenInTx = <bool>[];
        await db.transaction(() async {
          await env.probe('L1-start');
          seenInTx.add(db.isInTransaction);
          await db.transaction(() async {
            await env.probe('L2-start');
            await db.transaction(() async {
              await env.probe('L3-start');
              await db.transaction(() async {
                await env.probe('L4');
                seenInTx.add(db.isInTransaction);
              });
              await env.probe('L3-end');
            });
            await env.probe('L2-end');
          });
          await env.probe('L1-end');
        });
        expect(seenInTx, [true, true]);
        expect(db.isInTransaction, isFalse, reason: 'العدّاد يعود لصفر بعد الخارجية');
        expect(await env.probes(),
            ['L1-start', 'L2-start', 'L3-start', 'L4', 'L3-end', 'L2-end', 'L1-end']);

        if (env.isFile) {
          // الالتزام فعلي على القرص: اتصال ثانٍ مستقل يراها.
          final raw = _Raw(env.file!, db.schemaVersion);
          addTearDown(raw.close);
          final rows = await raw.customSelect('SELECT COUNT(*) c FROM tx_probe').getSingle();
          expect(rows.data['c'], 7);
        }
      });

      // ───────────────────────── (b) ─────────────────────────
      test('(b1) فشل المستوى الداخلي والخارجي يلتقطه ⇒ يُرجَع الـsavepoint وحده',
          () async {
        final db = env.db;
        await db.transaction(() async {
          await env.probe('outer-before');
          Object? caught;
          try {
            await db.transaction(() async {
              await env.probe('inner-lost');
              throw StateError('boom-inner');
            });
          } on StateError catch (e) {
            caught = e;
          }
          expect(caught, isA<StateError>(), reason: 'inner transaction rethrows the original error');
          // المعاملة الخارجية ما زالت صالحة للقراءة والكتابة.
          expect(await env.probes(), ['outer-before'],
              reason: 'سطر inner-lost رُجع فوراً (ROLLBACK TO SAVEPOINT)');
          await env.probe('outer-after');
        });
        expect(await env.probes(), ['outer-before', 'outer-after']);
      });

      test('(b2) فشل في المستوى 4 يلتقطه المستوى 3 ⇒ يسقط المستوى 4 وحده', () async {
        final db = env.db;
        await db.transaction(() async {
          await env.probe('L1');
          await db.transaction(() async {
            await env.probe('L2');
            await db.transaction(() async {
              await env.probe('L3');
              try {
                await db.transaction(() async {
                  await env.probe('L4-lost');
                  throw StateError('L4 failed');
                });
              } on StateError {
                // مبتلع عمداً
              }
              await env.probe('L3-after');
            });
          });
        });
        expect(await env.probes(), ['L1', 'L2', 'L3', 'L3-after']);
      });

      test('(b3) فشل داخلي يُعاد رميه حتى الخارجية ⇒ يُرجَع كل شيء بما فيه الأخوات المكتملة',
          () async {
        final db = env.db;
        await expectLater(
          db.transaction(() async {
            await env.probe('outer');
            await db.transaction(() async => env.probe('sibling-A-completed'));
            await db.transaction(() async {
              await env.probe('sibling-B');
              throw StateError('B failed');
            });
          }),
          throwsA(isA<StateError>()),
        );
        expect(await env.probes(), isEmpty,
            reason: 'RELEASE SAVEPOINT لا يلتزم؛ الالتزام الحقيقي عند COMMIT الخارجية فقط');
      });

      test('(b4) فشل الخارجية بعد نجاح الداخلية يُرجع الداخلية أيضاً', () async {
        final db = env.db;
        await expectLater(
          db.transaction(() async {
            await db.transaction(() async => env.probe('inner-ok'));
            throw StateError('outer failed late');
          }),
          throwsA(isA<StateError>()),
        );
        expect(await env.probes(), isEmpty);
      });

      test('(b5) خطأ SQL (قيد UNIQUE) داخل مستوى متداخل لا يسمّم المعاملة على SQLite',
          () async {
        final db = env.db;
        await db.customStatement('CREATE UNIQUE INDEX tx_probe_u ON tx_probe(lvl)');
        await db.transaction(() async {
          await env.probe('dup');
          try {
            await db.transaction(() async => env.probe('dup'));
          } catch (_) {/* UNIQUE */}
          // ابتلاع الخطأ بلا savepoint خاص: على SQLite تبقى المعاملة صالحة.
          try {
            await env.probe('dup');
          } catch (_) {/* UNIQUE مباشر داخل نفس المستوى */}
          await env.probe('after');
        });
        expect(await env.probes(), ['dup', 'after']);
      });

      // ───────────────────────── (c) ─────────────────────────
      test('(c1) createSalesInvoice(deferAutoPost:true) + dispatchSaleAutoPost داخل معاملة خارجية: '
          'فاتورة + قيد + مخزون + خزنة تُلتزم معاً', () async {
        final db = env.db;
        final stock0 = await env.stock();
        final cash0 = await env.cash();
        late int id;
        await db.transaction(() async {
          id = await env.sale('C1-INV', defer: true);
          // قبل القيد: لا قيد بعد (deferAutoPost يؤجله)
          expect(await env.saleJes(), 0);
          final sale = (await db.getSalesInvoiceById(id))!;
          final jeId = await db.dispatchSaleAutoPost(sale);
          expect(jeId, isNotNull);
        });
        expect(await env.invoicesLike('C1-INV'), 1);
        expect(await env.saleJes(), 1);
        expect(await env.stock(), stock0 - 3);
        expect(await env.cash(), cash0 + 300);
        final lines = await env.count(
            "SELECT COUNT(*) FROM journal_entry_lines l JOIN journal_entries e ON e.id=l.entry_id "
            "WHERE e.reference_type='sale' AND e.reference_id=$id");
        expect(lines, greaterThanOrEqualTo(2));
        expect(await env.failedAutoposts(), 0);
      });

      test('(c2) deferAutoPost:false داخل معاملة خارجية: قيد Phase 8 على 4 مستويات يعمل بلا 517/deadlock',
          () async {
        final db = env.db;
        await db.transaction(() async {
          // outer(1) → createSalesInvoice(2) → [Phase 8 بعد إغلاق 2 لكن داخل 1]
          // autoPostCashSale(2) → createJournalEntry(3)
          await env.sale('C2-INV', defer: false);
        });
        expect(await env.invoicesLike('C2-INV'), 1);
        expect(await env.saleJes(), 1);
        expect(await env.failedAutoposts(), 0);
      });

      test('(c3) فشل بعد إدراج الفاتورة وقبل كتابة القيد ⇒ لا فاتورة ولا قيد ولا مخزون ولا خزنة',
          () async {
        final db = env.db;
        final stock0 = await env.stock();
        final cash0 = await env.cash();
        final jes0 = await env.saleJes();
        await expectLater(
          db.transaction(() async {
            await env.sale('C3-INV', defer: true);
            throw StateError('crash before journal');
          }),
          throwsA(isA<StateError>()),
        );
        expect(await env.invoicesLike('C3-INV'), 0);
        expect(await env.saleJes(), jes0);
        expect(await env.stock(), stock0);
        expect(await env.cash(), cash0);
      });

      test('(c4) فشل بعد كتابة القيد ⇒ يُرجَع القيد مع الفاتورة (القيد ضمن نفس المعاملة)',
          () async {
        final db = env.db;
        final stock0 = await env.stock();
        final jes0 = await env.saleJes();
        await expectLater(
          db.transaction(() async {
            final id = await env.sale('C4-INV', defer: true);
            final sale = (await db.getSalesInvoiceById(id))!;
            expect(await db.dispatchSaleAutoPost(sale), isNotNull);
            expect(await env.saleJes(), jes0 + 1, reason: 'القيد مرئي داخل المعاملة');
            throw StateError('crash after journal');
          }),
          throwsA(isA<StateError>()),
        );
        expect(await env.invoicesLike('C4-INV'), 0);
        expect(await env.saleJes(), jes0, reason: 'القيد رُجع مع الفاتورة');
        expect(await env.stock(), stock0);
      });

      test('(c5) فشل كتابة القيد نفسها (مسار deferAutoPost:true + dispatch) ⇒ لا فاتورة تبقى',
          () async {
        final db = env.db;
        final unpoison = await env.poisonSaleJeAccount();
        addTearDown(() async {
          try {
            await unpoison();
          } catch (_) {}
        });
        final stock0 = await env.stock();
        final cash0 = await env.cash();
        final jes0 = await env.saleJes();
        await expectLater(
          db.transaction(() async {
            final id = await env.sale('C5-INV', defer: true);
            final sale = (await db.getSalesInvoiceById(id))!;
            await db.dispatchSaleAutoPost(sale); // يرمي (حساب view)
          }),
          throwsA(anything),
        );
        expect(await env.invoicesLike('C5-INV'), 0);
        expect(await env.saleJes(), jes0);
        expect(await env.stock(), stock0);
        expect(await env.cash(), cash0);
        expect(await env.failedAutoposts(), 0);
      });

      // R5 / DEFECT-019 — behaviour CHANGED DELIBERATELY. c6/c7 used to PIN the
      // old defect (Phase 8 of createSalesInvoice swallowed a journal failure and
      // left an invoice WITHOUT a journal entry plus a failed_autoposts row; the
      // 150ms retry ran in a closed transaction zone and never posted). The
      // sale and its entry are now ONE unit: the failure propagates as
      // AccountingPostFailedException and everything rolls back.
      test('(c6) deferAutoPost:false بلا معاملة خارجية: فشل القيد يُسقط الفاتورة كلها '
          '(accounting_post_failed) — لا فاتورة ولا مخزون ولا خزنة ولا failed_autoposts', () async {
        final unpoison = await env.poisonSaleJeAccount();
        addTearDown(() async {
          try {
            await unpoison();
          } catch (_) {}
        });
        final jes0 = await env.saleJes();
        final stock0 = await env.stock();
        final cash0 = await env.cash();
        final moves0 = await env.count('SELECT COUNT(*) FROM safe_transactions');
        final stockMoves0 = await env.count('SELECT COUNT(*) FROM stock_movements');
        await expectLater(
          env.sale('C6-INV', defer: false),
          throwsA(isA<AccountingPostFailedException>()
              .having((e) => e.toString(), 'text', contains(kAccountingPostFailedCode))),
        );
        expect(await env.invoicesLike('C6-INV'), 0, reason: 'لا فاتورة بلا قيد');
        expect(await env.saleJes(), jes0);
        expect(await env.stock(), stock0);
        expect(await env.cash(), cash0);
        expect(await env.count('SELECT COUNT(*) FROM safe_transactions'), moves0);
        expect(await env.count('SELECT COUNT(*) FROM stock_movements'), stockMoves0);
        expect(await env.failedAutoposts(), 0,
            reason: 'لا صف إصلاح: لا مستند يتيم أصلاً');
      });

      test('(c7) deferAutoPost:false داخل معاملة خارجية: الفشل يتصاعد إلى الخارجية فتُرجَع كلها، '
          'ولا إعادة محاولة خلفية بعد الإغلاق', () async {
        final db = env.db;
        final unpoison = await env.poisonSaleJeAccount();
        addTearDown(() async {
          try {
            await unpoison();
          } catch (_) {}
        });
        final jes0 = await env.saleJes();
        final stock0 = await env.stock();
        await expectLater(
          db.transaction(() async {
            await env.sale('C7-INV', defer: false);
          }),
          throwsA(isA<AccountingPostFailedException>()),
        );
        expect(await env.invoicesLike('C7-INV'), 0);
        expect(await env.saleJes(), jes0);
        expect(await env.stock(), stock0);
        expect(await env.failedAutoposts(), 0);

        // لا Future.delayed يلمس القاعدة بعد الإغلاق: نرفع التسميم وننتظر أطول من 150ms
        // القديمة؛ يجب ألّا يظهر أي أثر متأخر (لا فاتورة ولا قيد).
        await unpoison();
        await Future<void>.delayed(const Duration(milliseconds: 700));
        expect(await env.invoicesLike('C7-INV'), 0);
        expect(await env.saleJes(), jes0);
      });

      test('(c8) إعادة المحاولة بعد الفشل (نفس globalId) تُنشئ فاتورة واحدة وقيداً واحداً بالضبط',
          () async {
        final db = env.db;
        final unpoison = await env.poisonSaleJeAccount();
        final jes0 = await env.saleJes();
        Future<int> attempt() => db.createSalesInvoice(
              globalId: 'c8-fixed-global-id',
              invoiceNumber: 'C8-INV',
              warehouseId: env.warehouseId,
              userId: env.userId,
              subtotal: 300,
              discount: 0.0,
              tax: 0.0,
              total: 300,
              paid: 300,
              paymentMethod: 'cash',
              items: [
                SalesInvoiceItemsCompanion.insert(
                  invoiceId: 0,
                  productId: env.productId,
                  quantity: 3,
                  unitPrice: 100,
                  total: 300,
                ),
              ],
            );
        final stock0 = await env.stock();
        await expectLater(attempt(), throwsA(isA<AccountingPostFailedException>()));
        expect(await env.invoicesLike('C8-INV'), 0);
        await unpoison(); // سبب الفشل زال (مثلاً أُصلح ربط الحساب)
        final id1 = await attempt();
        expect(await env.invoicesLike('C8-INV'), 1);
        expect(await env.saleJes(), jes0 + 1);
        expect(await env.stock(), stock0 - 3, reason: 'خصم مخزون واحد فقط');
        // ونداءٌ ثالث بنفس المعرّف لا يضيف قيداً ثانياً (حارس dedup).
        final sale = (await db.getSalesInvoiceById(id1))!;
        await db.dispatchSaleAutoPost(sale);
        expect(await env.saleJes(), jes0 + 1);
      });


      // ───────────────────────── (e) ─────────────────────────
      test('(e1) await على Future من zone آخر داخل معاملة ⇒ يعلق (انتظار القفل الداخلي) '
          'ولا ينتج 517 ويُفرج عنه بعد الالتزام', () async {
        final db = env.db;
        late Future<int> outsider;
        TimeoutException? timedOut;
        await db.transaction(() async {
          await env.probe('inside');
          outsider = Zone.root.run(() => db
              .customSelect('SELECT COUNT(*) c FROM tx_probe')
              .getSingle()
              .then((r) => r.data['c'] as int));
          try {
            await outsider.timeout(const Duration(milliseconds: 700));
          } on TimeoutException catch (e) {
            timedOut = e;
          }
        });
        expect(timedOut, isNotNull,
            reason: 'استعلام من خارج zone المعاملة ينتظر انتهاءها (deadlock لو انتظرته المعاملة)');
        // بعد الالتزام يكتمل ويرى السطر الملتزَم.
        expect(await outsider.timeout(const Duration(seconds: 5)), 1);
      });

      test('(e2) unawaited(Future.delayed(...)) أُنشئ داخل المعاملة ويعمل بعد إغلاقها: '
          'يستعمل Transaction منتهية ⇒ يرمي', () async {
        final db = env.db;
        final done = Completer<Object?>();
        await db.transaction(() async {
          await env.probe('x');
          unawaited(Future<void>.delayed(const Duration(milliseconds: 100), () async {
            try {
              await db.customSelect('SELECT 1').get();
              done.complete(null);
            } catch (e) {
              done.complete(e);
            }
          }));
        });
        final err = await done.future.timeout(const Duration(seconds: 5));
        // مقيس: memory/file-sync: "Bad state: A transaction was used after being closed";
        // file-isolate: assertion "Transaction used after it was closed".
        expect(err, isNotNull, reason: 'closed-zone use must fail, not silently succeed');
        expect(err.toString().toLowerCase(), contains('transaction'));
        expect(err.toString().toLowerCase(), contains('closed'));
        expect(err.toString(), isNot(contains('517')));
        expect(err.toString(), isNot(contains('database is locked')));
      });
    });
  }

  // ───────────────────────── (d) اتصالان على الملف ─────────────────────────
  for (final flavor in [_Flavor.fileIsolate, _Flavor.fileSync]) {
    group('[TX-2CONN-${flavor.name}]', () {
      late _Env env;
      setUp(() async {
        env = _Env(flavor);
        await env.open();
      });
      tearDown(() => env.close());

      test('(d1) اتصال ثانٍ يكتب أثناء معاملة كتابة مفتوحة للتطبيق ⇒ SQLITE_BUSY(5) '
          '"database is locked" فوراً (busy_timeout=0) — والقراءة لا تُحجب (WAL)', () async {
        final db = env.db;
        final raw = _Raw(env.file!, db.schemaVersion, busyMs: 0);
        addTearDown(raw.close);
        final inTx = Completer<void>(), release = Completer<void>();
        final appTx = db.transaction(() async {
          await env.probe('app-write');
          inTx.complete();
          await release.future;
        });
        await inTx.future;

        final readDuring =
            await raw.customSelect('SELECT COUNT(*) c FROM tx_probe').getSingle();
        expect(readDuring.data['c'], 0, reason: 'WAL: القارئ لا يُحجب ولا يرى غير الملتزَم');

        Object? err;
        try {
          await raw.customStatement("INSERT INTO tx_probe(lvl) VALUES ('raw-blocked')");
        } catch (e) {
          err = e;
        }
        expect(err, isNotNull, reason: 'كاتب ثانٍ أثناء كتابة مفتوحة لا بد أن يفشل بلا انتظار');
        expect(_errText(err!), contains('database is locked'));
        expect(_errText(err), isNot(contains('517')), reason: 'هذا SQLITE_BUSY(5) لا BUSY_SNAPSHOT(517)');

        release.complete();
        await appTx;
        await raw.customStatement("INSERT INTO tx_probe(lvl) VALUES ('raw-after')");
        expect(await env.probes(), ['app-write', 'raw-after']);
      });

      test('(d2) BUSY_SNAPSHOT(517): معاملة التطبيق تبدأ بقراءة، اتصال ثانٍ يلتزم، ثم يكتب التطبيق ⇒ '
          '517 فوراً رغم busy_timeout (اتصالان — لا SAVEPOINT)', () async {
        final db = env.db;
        final raw = _Raw(env.file!, db.schemaVersion, busyMs: 0);
        addTearDown(raw.close);
        final readDone = Completer<void>(), rawDone = Completer<void>();
        final sw = Stopwatch()..start();
        final appResult = () async {
          try {
            await db.transaction(() async {
              await db.customSelect('SELECT COUNT(*) c FROM tx_probe').get(); // لقطة قراءة
              readDone.complete();
              await rawDone.future;
              await env.probe('app-late'); // ترقية قراءة→كتابة بعد التزام اتصال آخر
            });
            return null;
          } catch (e) {
            return e;
          }
        }();
        await readDone.future;
        await raw.customStatement("INSERT INTO tx_probe(lvl) VALUES ('raw-first')");
        rawDone.complete();
        final err = await appResult.timeout(const Duration(seconds: 20));
        sw.stop();
        expect(err, isNotNull);
        expect(_errText(err!), contains('517'));
        expect(_errText(err), contains('database is locked'));
        expect(sw.elapsed, lessThan(const Duration(seconds: 15)),
            reason: '517 يُرجَع فوراً ولا ينتظر busy_timeout=60000');
        expect(await env.probes(), ['raw-first'], reason: 'app-late رُجعت');
      });

      test('(d3) الضابط: نفس التسلسل على اتصال واحد (قراءة ثم كتابة في 4 مستويات) لا يعطي أي خطأ',
          () async {
        final db = env.db;
        await db.transaction(() async {
          await db.customSelect('SELECT COUNT(*) c FROM tx_probe').get();
          await db.transaction(() async {
            await db.customSelect('SELECT COUNT(*) c FROM tx_probe').get();
            await db.transaction(() async {
              await db.transaction(() async => env.probe('deep'));
            });
          });
        });
        expect(await env.probes(), ['deep']);
      });

      test('(d4) كتابة-أولاً في معاملة التطبيق: الاتصال الثاني يحصل على BUSY(5) لا 517 '
          'والتطبيق يلتزم بسلام', () async {
        final db = env.db;
        final raw = _Raw(env.file!, db.schemaVersion, busyMs: 0);
        addTearDown(raw.close);
        final wrote = Completer<void>(), release = Completer<void>();
        final app = db.transaction(() async {
          await env.probe('app-first'); // كتابة أولاً ⇒ قفل الكتابة فوراً
          wrote.complete();
          await release.future;
          await db.customSelect('SELECT COUNT(*) c FROM tx_probe').get();
          await env.probe('app-second');
        });
        await wrote.future;
        Object? err;
        try {
          await raw.customStatement("INSERT INTO tx_probe(lvl) VALUES ('raw')");
        } catch (e) {
          err = e;
        }
        expect(err, isNotNull);
        expect(_errText(err!), isNot(contains('517')));
        release.complete();
        await app; // لا استثناء
        expect(await env.probes(), ['app-first', 'app-second']);
      });

      test('(d5) busy_timeout الفعلي: كاتب ثانٍ بـ busy_timeout=400ms ينتظر ~400ms ثم يفشل (5)',
          () async {
        if (flavor == _Flavor.fileSync) {
          // نفس الـisolate: الانتظار المتزامن يجمّد المعاملة المالكة نفسها — اختبار الإنتاج فقط.
          return;
        }
        final db = env.db;
        final raw = _Raw(env.file!, db.schemaVersion, busyMs: 400);
        addTearDown(raw.close);
        final inTx = Completer<void>(), release = Completer<void>();
        final appTx = db.transaction(() async {
          await env.probe('hold');
          inTx.complete();
          await release.future;
        });
        await inTx.future;
        final sw = Stopwatch()..start();
        Object? err;
        try {
          await raw.customStatement("INSERT INTO tx_probe(lvl) VALUES ('raw')");
        } catch (e) {
          err = e;
        }
        sw.stop();
        release.complete();
        await appTx;
        expect(err, isNotNull);
        expect(_errText(err!), contains('database is locked'));
        expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(300));
      });
    });
  }

  // ───────────────────────── (c) عبر المنسّق الحقيقي ─────────────────────────
  group('[TX-orchestrator] SalesTransactionOrchestrator يضع القيد داخل معاملة الفاتورة', () {
    test('بيع ناجح عبر completeSalesTransaction: فاتورة + قيد + خزنة، والقيد متوازن', () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      final cat = await q.seedCatalog();
      final u = await q.user(QaRole.cashier);
      await q.openShift(u);
      final id = await q.sell(u, [q.line(cat.a, 2, 100)]);
      final je = await q.db
          .customSelect("SELECT COUNT(*) c FROM journal_entries WHERE reference_id=$id AND "
              "reference_type IN ('sale','sales_invoice')")
          .getSingle();
      expect(je.data['c'], 1);
      await q.journalBalanced();
      expect(await q.stockOf(cat.a), 48);
    });

    test('فشل كتابة القيد داخل المنسّق ⇒ لا أثر على الإطلاق (فاتورة/مخزون/خزنة/حركات/قيود)',
        () async {
      final q = await QaWorld.create();
      addTearDown(q.dispose);
      final cat = await q.seedCatalog();
      final u = await q.user(QaRole.cashier);
      await q.openShift(u);
      final ctrl = await q.sell(u, [q.line(cat.a, 1, 100)]);
      final je = await (q.db.select(q.db.journalEntries)
            ..where((e) => e.referenceId.equals(ctrl) &
                (e.referenceType.equals('sale') | e.referenceType.equals('sales_invoice')))
            ..limit(1))
          .getSingle();
      final line = await (q.db.select(q.db.journalEntryLines)
            ..where((l) => l.entryId.equals(je.id))
            ..limit(1))
          .getSingle();
      await (q.db.update(q.db.accounts)..where((a) => a.id.equals(line.accountId)))
          .write(const AccountsCompanion(accountNature: Value('view')));

      final before = await q.snapshot();
      SaleResult? result;
      Object? thrown;
      try {
        result = await q.sellRaw(u, [q.line(cat.a, 2, 100)]);
      } catch (e) {
        thrown = e;
      }
      expect(result?.isSuccess == true, isFalse,
          reason: 'البيع يجب أن يفشل: result=${result?.errorMessage} thrown=$thrown');
      await q.expectNoEffect(before,
          why: 'القيد داخل معاملة الفاتورة ⇒ فشله يُرجع الفاتورة والمخزون والخزنة');
    });
  });
}
