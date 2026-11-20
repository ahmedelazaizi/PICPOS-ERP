// عمليات مخطَّطة: جرد، تحويلات بين المستودعات، تصنيع بوصفات، رواتب، أصول وإهلاك، عروض، ولاء.
import 'package:picpos_erp/data/database/database.dart';

import 'sd_core.dart';
import 'sd_ops3.dart';
import 'sd_state.dart';
import 'sd_world.dart';

class OpsPlan {
  OpsPlan(this.adjustDays, this.transferDays, this.mfgDays, this.assetDays, this.advanceDays);
  final Set<int> adjustDays;
  final Set<int> transferDays;
  final Set<int> mfgDays;
  final Set<int> assetDays;
  final Set<int> advanceDays;
}

OpsPlan planOps(SynthState s, Rng rng, int dayCount) {
  Set<int> pick(int k, {int lo = 0}) => {for (var i = 0; i < k; i++) lo + rng.nextInt((dayCount - lo).clamp(1, 1 << 30))};
  return OpsPlan(
    pick(s.profile.stockAdjustments, lo: 10),
    pick(s.profile.transfers, lo: 5),
    pick(s.profile.productionOrders, lo: 8),
    pick(s.profile.assets, lo: 0),
    pick(s.profile.employees * 2, lo: 20),
  );
}

Future<void> seedOpsReference(SynthWorld w, SynthState s, SimCalendar cal) async {
  await seedManufacturing(w, s);
  await seedHrAndAssets(w, s);
  await seedOffersAndLoyalty(w, s);
}

Future<void> runOps(SynthWorld w, SynthState s, Rng rng, OpsPlan plan, int dayIdx, DateTime day, SimCalendar cal) async {
  if (plan.adjustDays.contains(dayIdx)) await stockAdjustment(w, s, rng);
  if (plan.transferDays.contains(dayIdx)) await warehouseTransfer(w, s, rng);
  if (plan.mfgDays.contains(dayIdx)) await produce(w, s, rng, day);
  if (plan.assetDays.contains(dayIdx) && s.assetsToBuy > 0) await buyAsset(w, s, rng, day);
  if (plan.advanceDays.contains(dayIdx)) await employeeAdvance(w, s, rng);
  final lastOfMonth = DateTime(day.year, day.month + 1, 0).day == day.day;
  if (lastOfMonth) {
    await runPayroll(w, s, rng, day);
    await runDepreciation(w, s, day);
  }
}

/// تسوية جرد: عدّ فعلي يخالف الدفتر لعدة أصناف في مستودع (عجز وفائض).
Future<void> stockAdjustment(SynthWorld w, SynthState s, Rng rng) async {
  final b = rng.pick(s.branches);
  final cands = s.products.where((p) => !p.allowNeg && (p.stock[b.warehouseId] ?? 0) > 3).toList();
  if (cands.length < 3) return;
  final n = rng.range(3, 12).clamp(1, cands.length);
  final actual = <int, double>{};
  final deltas = <SProduct, double>{};
  final seen = <int>{};
  for (var i = 0; i < n; i++) {
    final p = rng.pick(cands);
    if (!seen.add(p.id)) continue;
    final total = p.total();
    final d = rng.chance(0.65) ? -(rng.range(1, 4)).toDouble() : rng.range(1, 5).toDouble();
    final delta = d < 0 ? -((-d).clamp(0, (p.stock[b.warehouseId] ?? 0)).toDouble()) : d;
    if (delta == 0) continue;
    actual[p.id] = total + delta;
    deltas[p] = delta;
  }
  if (actual.isEmpty) return;
  try {
    await w.db.applyStockAdjustment(b.warehouseId, actual, auditNotes: 'جرد دوري (اصطناعي)');
    deltas.forEach((p, d) => p.stock[b.warehouseId] = (p.stock[b.warehouseId] ?? 0) + d);
    s.bump('stock_adjustments');
    s.bump('stock_adjustment_lines', actual.length);
  } catch (e) {
    s.fail('stock_adjustment', e);
  }
}

/// تحويل مخزني بين مستودعَي الفرعين لأصناف متوفرة.
Future<void> warehouseTransfer(SynthWorld w, SynthState s, Rng rng) async {
  final from = rng.pick(s.branches);
  final to = s.branches.firstWhere((x) => x.id != from.id);
  final cands = s.products.where((p) => (p.stock[from.warehouseId] ?? 0) >= 30).toList();
  if (cands.isEmpty) return;
  final items = <Map<String, dynamic>>[];
  final moved = <SProduct, double>{};
  for (var i = 0; i < rng.range(2, 14); i++) {
    final p = rng.pick(cands);
    if (moved.containsKey(p)) continue;
    final q = (((p.stock[from.warehouseId] ?? 0) * (0.15 + rng.nextDouble() * 0.25))).floorToDouble();
    if (q < 1) continue;
    moved[p] = q;
    items.add({'productId': p.id, 'quantity': q});
  }
  if (items.isEmpty) return;
  try {
    await w.db.transferStock(fromWarehouseId: from.warehouseId, toWarehouseId: to.warehouseId, items: items, notes: 'تحويل بين الفروع (اصطناعي)', userId: s.adminId);
    moved.forEach((p, q) {
      p.stock[from.warehouseId] = (p.stock[from.warehouseId] ?? 0) - q;
      p.stock[to.warehouseId] = (p.stock[to.warehouseId] ?? 0) + q;
    });
    s.bump('warehouse_transfers');
  } catch (e) {
    s.fail('transfer', e);
  }
}

