import 'dart:convert';
import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import '../helpers/lan_host_harness.dart';

void main() {
  late LanHost host;
  late LanDevice pos;
  late LanDevice viewer;
  late LanDevice branchTwoPos;
  late int branch;
  late int productId;
  late int branchTwoProductId;
  late HostFixture fixture;
  late String base;

  setUp(() async {
    host = await LanHost.start();
    fixture = await HostFixture.seed(host.db);
    branch = fixture.branch1;
    await (host.db.update(host.db.branches)..where((b) => b.id.equals(branch)))
        .write(const BranchesCompanion(code: Value('B1')));
    final warehouse = (await host.db.select(host.db.warehouses).get())
        .firstWhere((w) => w.branchId == branch);
    productId = await host.db.insertProduct(
      ProductsCompanion.insert(
        code: 'HOLD-PRICE',
        name: 'Hold price',
        salePrice: const Value(10),
        warehouseId: Value(warehouse.id),
      ),
    );
    final branchTwoWarehouse = await host.db
        .into(host.db.warehouses)
        .insert(
          WarehousesCompanion.insert(
            name: 'Holds branch two warehouse',
            branchId: Value(fixture.branch2),
          ),
        );
    branchTwoProductId = await host.db.insertProduct(
      ProductsCompanion.insert(
        code: 'HOLD-PRICE-B2',
        name: 'Hold price branch two',
        salePrice: const Value(10),
        warehouseId: Value(branchTwoWarehouse),
      ),
    );
    final permissions = await host.db.getAllPermissions();
    await host.db.setRolePermissions(
      fixture.mgrRoleId,
      permissions
          .where(
            (p) => {
              'pos_access',
              'pos_hold_order',
              'pos_manage_held_orders',
              'pos_price_edit',
              'pos_discount',
            }.contains(p.code),
          )
          .map((p) => p.id)
          .toList(),
    );
    final viewerRole = (await (host.db.select(
      host.db.roles,
    )..where((r) => r.name.equals('موظف فرع (test)'))).getSingle()).id;
    await host.db.setRolePermissions(
      viewerRole,
      permissions
          .where((p) => {'pos_access', 'pos_hold_order'}.contains(p.code))
          .map((p) => p.id)
          .toList(),
    );
    await host.db.setUserBranchAccess(fixture.outsiderId, [branch]);
    await (host.db.update(host.db.users)
          ..where((u) => u.id.equals(fixture.outsiderId)))
        .write(const UsersCompanion(forcePasswordChange: Value(false)));
    base = await host.serve();
    pos = LanDevice(host.overHttp(base), 'holds-pos', rolesFrom: host.db);
    final offer = await host.issue(kind: 'pos', branchId: branch);
    expect(
      (await pos.pair(offer.code, kind: 'pos', branchId: branch)).status,
      200,
    );
    expect((await pos.login('mgr1', HostFixture.mgrPw)).status, 200);
    viewer = LanDevice(host.overHttp(base), 'holds-viewer', rolesFrom: host.db);
    final viewerOffer = await host.issue(kind: 'pos', branchId: branch);
    expect(
      (await viewer.pair(
        viewerOffer.code,
        kind: 'pos',
        branchId: branch,
      )).status,
      200,
    );
    expect(
      (await viewer.login('outsider', HostFixture.outsiderPw)).status,
      200,
    );
    branchTwoPos = LanDevice(
      host.overHttp(base),
      'holds-branch-two',
      rolesFrom: host.db,
    );
    final branchTwoOffer = await host.issue(
      kind: 'pos',
      branchId: fixture.branch2,
    );
    expect(
      (await branchTwoPos.pair(
        branchTwoOffer.code,
        kind: 'pos',
        branchId: fixture.branch2,
      )).status,
      200,
    );
    expect((await branchTwoPos.login('mgr1', HostFixture.mgrPw)).status, 200);
  });
  tearDown(() async {
    await pos.dispose();
    await viewer.dispose();
    await branchTwoPos.dispose();
    await host.close();
  });

  test('bootstrap exposes current hold and price-edit permissions', () async {
    final managerBootstrap = await pos.get('/api/m1/pos/bootstrap');
    final viewerBootstrap = await viewer.get('/api/m1/pos/bootstrap');
    final managerPolicy = Map<String, Object?>.from(
      managerBootstrap.json['policy'] as Map,
    );
    final viewerPolicy = Map<String, Object?>.from(
      viewerBootstrap.json['policy'] as Map,
    );
    expect(managerPolicy['canManageHolds'], true);
    expect(managerPolicy['canEditPrice'], true);
    expect(viewerPolicy['canManageHolds'], false);
    expect(viewerPolicy['canEditPrice'], false);
  });

  test(
    'branch/owner identity, idempotent create, lock/version, cancel audit and no financial effects',
    () async {
      final beforeInvoices = await host.db.select(host.db.salesInvoices).get();
      final beforeMovements = await host.db
          .select(host.db.stockMovements)
          .get();
      final beforeSafes = await host.db.select(host.db.safeTransactions).get();
      final payload = {
        'globalId': 'hold-contract-1',
        'userId': 99999,
        'branchId': 99999,
        'items': [
          {'productId': productId, 'quantity': 2, 'unitPrice': 3.0},
        ],
      };
      final first = await pos.post('/api/m1/pos/holds', payload);
      expect(first.status, 201);
      expect(first.json['owner_user_id'], fixture.mgrId);
      expect(first.json['branch_id'], branch);
      expect((await pos.post('/api/m1/pos/holds', payload)).status, 200);
      for (final duplicateId in ['active-restore-1', 'active-restore-2']) {
        final activeRestore = await pos.post(
          '/api/m1/pos/holds/hold-contract-1/restore',
          {'globalId': duplicateId},
        );
        expect(activeRestore.status, 409);
        expect(activeRestore.json['error'], 'active_hold_requires_lock');
      }
      expect(
        await host.db
            .customSelect(
              "SELECT COUNT(*) AS n FROM m1_pos_holds WHERE global_id LIKE 'active-restore-%'",
            )
            .getSingle()
            .then((row) => row.data['n']),
        0,
      );
      expect(
        (await viewer.get('/api/m1/pos/holds/hold-contract-1')).status,
        404,
      );
      expect((await viewer.get('/api/m1/pos/holds')).json['holds'], isEmpty);
      expect(
        (await branchTwoPos.get('/api/m1/pos/holds/hold-contract-1')).status,
        404,
      );
      expect(
        (await branchTwoPos.get('/api/m1/pos/holds')).json['holds'],
        isEmpty,
      );
      final branchTwoCreated = await branchTwoPos.post('/api/m1/pos/holds', {
        'globalId': 'hold-branch-two',
        'branchId': branch,
        'userId': fixture.mgrId,
        'items': [
          {'productId': branchTwoProductId, 'quantity': 1, 'unitPrice': 10},
        ],
      });
      expect(branchTwoCreated.status, 201);
      expect(branchTwoCreated.json['branch_id'], fixture.branch2);
      final viewerOwnHold = await viewer.post('/api/m1/pos/holds', {
        'globalId': 'viewer-lock-hold',
        'items': [
          {'productId': productId, 'quantity': 1, 'unitPrice': 10},
        ],
      });
      expect(viewerOwnHold.status, 201);
      expect(
        (await viewer.post(
          '/api/m1/pos/holds/viewer-lock-hold/lock',
          {},
        )).status,
        200,
      );
      expect(
        (await pos.post(
          '/api/m1/pos/holds/viewer-lock-hold/lock',
          {},
        )).json['error'],
        'hold_locked',
      );
      final raceHold = await viewer.post('/api/m1/pos/holds', {
        'globalId': 'viewer-race-hold',
        'items': [
          {'productId': productId, 'quantity': 1, 'unitPrice': 10},
        ],
      });
      expect(raceHold.status, 201);
      final concurrentLocks = await Future.wait([
        viewer.post('/api/m1/pos/holds/viewer-race-hold/lock', {}),
        pos.post('/api/m1/pos/holds/viewer-race-hold/lock', {}),
      ]);
      expect(
        concurrentLocks.map((response) => response.status),
        containsAll([200, 409]),
      );
      expect(
        (await host.db
                .customSelect(
                  'SELECT COUNT(*) n FROM m1_pos_holds WHERE branch_id = ?',
                  variables: [Variable<int>(branch)],
                )
                .getSingle())
            .data['n'],
        3,
      );
      await (host.db.update(host.db.products)
            ..where((product) => product.id.equals(productId)))
          .write(const ProductsCompanion(salePrice: Value(12)));
      final locked = await pos.post(
        '/api/m1/pos/holds/hold-contract-1/lock',
        {},
      );
      expect(locked.status, 200);
      final update = {
        'version': 1,
        'lockToken': locked.json['lockToken'],
        'items': payload['items'],
      };
      final repricing = await pos.put(
        '/api/m1/pos/holds/hold-contract-1',
        update,
      );
      expect(repricing.status, 409);
      expect(repricing.json['error'], 'repricing_confirmation_required');
      update['acceptRepricing'] = true;
      update['expectedDifferences'] = repricing.json['differences'];
      final updated = await pos.put(
        '/api/m1/pos/holds/hold-contract-1',
        update,
      );
      expect(updated.status, 200);
      final updatedPayload =
          (jsonDecode(updated.json['payload_json'] as String) as Map)
              .cast<String, Object?>();
      final updatedItems = (updatedPayload['items'] as List)
          .cast<Map<String, Object?>>();
      expect(updatedItems.single['unitPrice'], 12.0);
      expect(
        (await pos.put(
          '/api/m1/pos/holds/hold-contract-1',
          update,
        )).json['error'],
        'stale_version',
      );
      expect(
        (await pos.post('/api/m1/pos/holds/hold-contract-1/cancel', {
          'version': 2,
          'reason': '  ',
        })).status,
        422,
      );
      expect(
        (await pos.post('/api/m1/pos/holds/hold-contract-1/cancel', {
          'version': 2,
          'reason': 'customer changed mind',
        })).status,
        200,
      );
      final events = await host.db
          .customSelect(
            'SELECT event_type, reason FROM m1_pos_hold_events ORDER BY id',
          )
          .get();
      expect(
        events.map((e) => e.data['event_type']),
        containsAll(['created', 'updated', 'cancelled']),
      );
      expect(events.last.data['reason'], 'customer changed mind');
      final cancelledRow = await host.db
          .customSelect(
            'SELECT status FROM m1_pos_holds WHERE global_id = ?',
            variables: [const Variable<String>('hold-contract-1')],
          )
          .getSingle();
      expect(cancelledRow.data['status'], 'cancelled');
      expect(
        (await host.db
                .customSelect(
                  'SELECT COUNT(*) n FROM m1_pos_holds WHERE branch_id = ?',
                  variables: [Variable<int>(branch)],
                )
                .getSingle())
            .data['n'],
        3,
      );
      expect(
        await host.db.select(host.db.salesInvoices).get(),
        hasLength(beforeInvoices.length),
      );
      expect(
        await host.db.select(host.db.stockMovements).get(),
        hasLength(beforeMovements.length),
      );
      expect(
        await host.db.select(host.db.safeTransactions).get(),
        hasLength(beforeSafes.length),
      );
    },
  );

  test(
    'hold line discounts follow M1 permission and cap on save and edit',
    () async {
      await host.db.saveSettings({'pos_manual_discount_cap': '5'});
      final denied = await viewer.post('/api/m1/pos/holds', {
        'globalId': 'discount-without-permission',
        'items': [
          {'productId': productId, 'quantity': 1, 'unitPrice': 10, 'discount': 2},
        ],
      });
      expect(denied.status, 403);

      final overCap = await pos.post('/api/m1/pos/holds', {
        'globalId': 'discount-over-current-cap',
        'items': [
          {'productId': productId, 'quantity': 1, 'unitPrice': 10, 'discount': 6},
        ],
      });
      expect(overCap.status, 403);
      expect(overCap.json['code'], 'price_discount_policy_violation');

      final created = await pos.post('/api/m1/pos/holds', {
        'globalId': 'discount-contract-hold',
        'discount': 0,
        'items': [
          {'productId': productId, 'quantity': 1, 'unitPrice': 10, 'discount': 2},
        ],
      });
      expect(created.status, 201);
      final source = (jsonDecode(created.json['payload_json'] as String) as Map)
          .cast<String, Object?>();
      expect((source['items'] as List).cast<Map>().single['discount'], 2);

      final lock = await pos.post(
        '/api/m1/pos/holds/discount-contract-hold/lock',
        {},
      );
      final update = {
        'version': lock.json['version'],
        'lockToken': lock.json['lockToken'],
        'discount': 0.4,
        'items': [
          {'productId': productId, 'quantity': 1, 'unitPrice': 10, 'discount': 3},
        ],
      };
      final preview = await pos.put(
        '/api/m1/pos/holds/discount-contract-hold',
        {...update, 'preview': true},
      );
      expect(preview.status, 200, reason: '${preview.json}');
      final differences = (preview.json['differences'] as List)
          .cast<Map<String, Object?>>();
      final lineChange = differences.singleWhere(
        (change) => change['productId'] == productId,
      );
      final invoiceChange = differences.singleWhere(
        (change) => change['kind'] == 'invoiceDiscount',
      );
      expect(lineChange['oldDiscount'], 2.0);
      expect(lineChange['newDiscount'], 3.0);
      expect(invoiceChange['oldDiscount'], 0.0);
      expect(invoiceChange['newDiscount'], 0.4);
      final updated = await pos.put(
        '/api/m1/pos/holds/discount-contract-hold',
        {
          ...update,
          'acceptRepricing': true,
          'expectedDifferences': differences,
        },
      );
      expect(updated.status, 200);
      final saved = (jsonDecode(updated.json['payload_json'] as String) as Map)
          .cast<String, Object?>();
      expect((saved['items'] as List).cast<Map>().single['discount'], 3.0);
      expect(saved['discount'], 0.4);
    },
  );

  test(
    'old-price override requires permission and persists its reason',
    () async {
      final managerHold = await pos.post('/api/m1/pos/holds', {
        'globalId': 'price-override-manager',
        'items': [
          {'productId': productId, 'quantity': 1, 'unitPrice': 10},
        ],
      });
      final viewerHold = await viewer.post('/api/m1/pos/holds', {
        'globalId': 'price-override-viewer',
        'items': [
          {'productId': productId, 'quantity': 1, 'unitPrice': 10},
        ],
      });
      expect(managerHold.status, 201);
      expect(viewerHold.status, 201);
      await (host.db.update(host.db.products)
            ..where((product) => product.id.equals(productId)))
          .write(const ProductsCompanion(salePrice: Value(12)));

      final managerLock = await pos.post(
        '/api/m1/pos/holds/price-override-manager/lock',
        {},
      );
      final managerUpdate = {
        'version': managerLock.json['version'],
        'lockToken': managerLock.json['lockToken'],
        'items': [
          {'productId': productId, 'quantity': 1, 'unitPrice': 10},
        ],
      };
      final preview = await pos.put(
        '/api/m1/pos/holds/price-override-manager',
        {...managerUpdate, 'preview': true},
      );
      final differences = preview.json['differences'];
      final missingReason = await pos
          .put('/api/m1/pos/holds/price-override-manager', {
            ...managerUpdate,
            'keepOldPrice': true,
            'priceReason': ' ',
            'acceptRepricing': true,
            'expectedDifferences': differences,
          });
      expect(missingReason.status, 403);
      final arbitraryPrice = await pos.put(
        '/api/m1/pos/holds/price-override-manager',
        {
          ...managerUpdate,
          'items': [
            {'productId': productId, 'quantity': 1, 'unitPrice': 11},
          ],
          'keepOldPrice': true,
          'priceReason': 'approved price exception',
          'acceptRepricing': true,
          'expectedDifferences': differences,
        },
      );
      expect(arbitraryPrice.status, 422);
      expect(arbitraryPrice.json['error'], 'source_price_mismatch');
      final kept = await pos.put('/api/m1/pos/holds/price-override-manager', {
        ...managerUpdate,
        'keepOldPrice': true,
        'priceReason': 'approved price exception',
        'acceptRepricing': true,
        'expectedDifferences': differences,
      });
      expect(kept.status, 200);
      final saved = (jsonDecode(kept.json['payload_json'] as String) as Map)
          .cast<String, Object?>();
      final savedItems = (saved['items'] as List).cast<Map<String, Object?>>();
      expect(savedItems.single['unitPrice'], 10.0);
      expect(saved['priceEditReason'], 'approved price exception');

      final viewerLock = await viewer.post(
        '/api/m1/pos/holds/price-override-viewer/lock',
        {},
      );
      final forbidden = await viewer.put(
        '/api/m1/pos/holds/price-override-viewer',
        {
          'version': viewerLock.json['version'],
          'lockToken': viewerLock.json['lockToken'],
          'items': [
            {'productId': productId, 'quantity': 1, 'unitPrice': 10},
          ],
          'keepOldPrice': true,
          'priceReason': 'has reason but no permission',
        },
      );
      expect(forbidden.status, 403);
    },
  );

  test('null-warehouse catalog products remain repricable in branch holds', () async {
    final product = await host.db.insertProduct(
      ProductsCompanion.insert(
        code: 'HOLD-NULL-WAREHOUSE',
        name: 'Shared catalog hold product',
        salePrice: const Value(10),
      ),
    );
    final created = await pos.post('/api/m1/pos/holds', {
      'globalId': 'null-warehouse-hold',
      'items': [{'productId': product, 'quantity': 1, 'unitPrice': 10}],
    });
    expect(created.status, 201);
    await host.db.customUpdate(
      'UPDATE m1_pos_holds SET expires_at = ? WHERE global_id = ?',
      variables: [
        Variable<int>(DateTime.now().millisecondsSinceEpoch - 1),
        const Variable<String>('null-warehouse-hold'),
      ],
    );
    await (host.db.update(host.db.products)
          ..where((row) => row.id.equals(product)))
        .write(const ProductsCompanion(salePrice: Value(12)));
    final preview = await pos.post(
      '/api/m1/pos/holds/null-warehouse-hold/restore',
      {'globalId': 'null-warehouse-preview', 'preview': true},
    );
    expect(preview.status, 200);
    final changes = (preview.json['differences'] as List)
        .cast<Map<String, Object?>>();
    expect(changes.single['unavailable'], false);
    expect(changes.single['newPrice'], 12.0);
  });

  test(
    'fixed 24h expiry, repricing differences and linked expired restore preserve source',
    () async {
      final viewerHold = await viewer.post('/api/m1/pos/holds', {
        'globalId': 'viewer-expired-hold',
        'items': [
          {'productId': productId, 'quantity': 1, 'unitPrice': 10},
        ],
      });
      expect(viewerHold.status, 201);
      await host.db.customUpdate(
        'UPDATE m1_pos_holds SET expires_at = ? WHERE global_id = ?',
        variables: [
          Variable<int>(DateTime.now().millisecondsSinceEpoch - 1),
          const Variable<String>('viewer-expired-hold'),
        ],
      );
      expect(
        (await viewer.post('/api/m1/pos/holds/viewer-expired-hold/restore', {
          'globalId': 'viewer-expired-restore',
        })).status,
        403,
      );
      final managerRestore = await pos.post(
        '/api/m1/pos/holds/viewer-expired-hold/restore',
        {'globalId': 'viewer-expired-restored', 'acceptRepricing': true},
      );
      expect(managerRestore.status, 201);
      expect(managerRestore.json['origin_hold_id'], viewerHold.json['id']);
      final made = await pos.post('/api/m1/pos/holds', {
        'globalId': 'hold-expired-1',
        'items': [
          {'productId': productId, 'quantity': 1, 'unitPrice': 1},
        ],
      });
      expect(made.status, 201);
      final createdAt = made.json['created_at'] as int;
      expect(
        made.json['expires_at'],
        createdAt + const Duration(hours: 24).inMilliseconds,
      );
      await (host.db.update(
        host.db.products,
      )..where((product) => product.id.equals(productId))).write(
        const ProductsCompanion(
          salePrice: Value(12),
          taxRate: Value(0.15),
          currentStock: Value(4),
        ),
      );
      await host.db.customUpdate(
        'UPDATE m1_pos_holds SET expires_at = ? WHERE global_id = ?',
        variables: [
          Variable<int>(DateTime.now().millisecondsSinceEpoch - 1),
          const Variable<String>('hold-expired-1'),
        ],
      );
      final preview = await pos.post(
        '/api/m1/pos/holds/hold-expired-1/restore',
        {'globalId': 'hold-expired-preview'},
      );
      expect(preview.status, 409);
      expect(preview.json['error'], 'repricing_confirmation_required');
      final differences = (preview.json['differences'] as List)
          .cast<Map<String, Object?>>();
      expect(differences.single['oldPrice'], 10.0);
      expect(differences.single['newPrice'], 12.0);
      // S-TAX: the stored hold line carries the EFFECTIVE rate (the product had
      // no own rate, so the company default 16 applied), not the raw rate 0.
      expect(differences.single['oldTaxRate'], 16.0);
      expect(differences.single['newTaxRate'], 0.15);
      expect(differences.single['oldStock'], 0.0);
      expect(differences.single['newStock'], 4.0);
      await (host.db.update(host.db.products)
            ..where((product) => product.id.equals(productId)))
          .write(const ProductsCompanion(salePrice: Value(13)));
      final changedPriceAttempt = await pos
          .post('/api/m1/pos/holds/hold-expired-1/restore', {
            'globalId': 'hold-expired-2',
            'acceptRepricing': true,
            'expectedDifferences': preview.json['differences'],
          });
      expect(changedPriceAttempt.json['error'], 'repricing_changed');
      final freshPreview = await pos.post(
        '/api/m1/pos/holds/hold-expired-1/restore',
        {'globalId': 'hold-expired-2'},
      );
      expect(freshPreview.status, 409);
      final restored = await pos
          .post('/api/m1/pos/holds/hold-expired-1/restore', {
            'globalId': 'hold-expired-2',
            'acceptRepricing': true,
            'expectedDifferences': freshPreview.json['differences'],
          });
      expect(restored.status, 201, reason: restored.body);
      expect(restored.json['origin_hold_id'], made.json['id']);
      final source = await host.db
          .customSelect(
            'SELECT version, expires_at, payload_json FROM m1_pos_holds WHERE global_id = ?',
            variables: [const Variable<String>('hold-expired-1')],
          )
          .getSingle();
      expect(source.data['version'], 1);
      expect(source.data['payload_json'], made.json['payload_json']);
      expect(
        source.data['expires_at'],
        lessThan(DateTime.now().millisecondsSinceEpoch),
      );
      await pos.get('/api/m1/pos/holds');
      final archived = await host.db
          .customSelect(
            'SELECT status FROM m1_pos_holds WHERE global_id = ?',
            variables: [const Variable<String>('hold-expired-1')],
          )
          .getSingle();
      expect(archived.data['status'], 'expired');
    },
  );
}
