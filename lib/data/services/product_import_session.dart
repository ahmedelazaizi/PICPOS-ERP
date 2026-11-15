import 'dart:collection';

import 'package:drift/drift.dart';

import '../../core/trial/trial_state.dart';
import '../../core/utils/arabic_utils.dart';
import '../../core/utils/uuid_v7.dart';
import '../../domain/entities/product_entity.dart';
import '../database/database_barrel.dart' as db;
import '../repositories/drift_product_repository.dart';

/// Import-local identity maps. Never retained across imports or transactions.
class ProductImportSession {
  ProductImportSession(this.repository);

  final DriftProductRepository repository;
  db.AppDatabase get database => repository.importDatabase;
  final _byCode = <String, ProductEntity>{};
  final _byId = <int, ProductEntity>{};
  final _primary = <String, Map<int, ProductEntity>>{};
  final _secondary = <String, List<int>>{};
  final _categories = <String, int>{};
  final _pending =
      <({db.ProductsCompanion product, void Function(Object) reject})>[];
  final _pendingCodes = <String>{};
  int _temporaryId = -1;

  Future<void> preload() async {
    final products = await database.select(database.products).get();
    // Bound parameter lists for SQLite as well as PostgreSQL.
    for (var start = 0; start < products.length; start += 500) {
      final end = (start + 500).clamp(0, products.length);
      for (final product in await repository.getProductsByIds(
        products.sublist(start, end).map((p) => p.id).toList(),
      )) {
        remember(product);
      }
    }
    for (final barcode in await repository.getAllProductBarcodes()) {
      (_secondary[barcode.barcode] ??= []).add(barcode.productId);
    }
    for (final owners in _secondary.values) {
      owners.sort();
    }
    for (final category in await repository.getCategories()) {
      if (category.isActive) {
        _categories.putIfAbsent(category.name, () => category.id);
      }
    }
  }

  Future<int> category(String name) async {
    final key = name.trim();
    return _categories[key] ??= await database.transaction(
      () => repository.getOrCreateCategory(name),
      requireNew: true,
    );
  }

  Future<ProductEntity?> productByCode(String code) async {
    if (_pendingCodes.contains(code)) await flush();
    return _byCode[code];
  }

  Future<void> assertBarcodeFree(String? barcode, int? selfId) async {
    if (barcode == null || barcode.isEmpty) return;
    var owner = _barcodeOwner(barcode);
    if (owner != null && owner.id < 0) {
      // The owner is only queued (not yet in the DB): it may still be rejected
      // by the database, which would free the barcode. Settle it first so the
      // verdict equals the sequential row-by-row import.
      await flush();
      owner = _barcodeOwner(barcode);
    }
    if (owner != null && owner.id != selfId) {
      throw Exception(
        'الباركود "$barcode" مستخدم للصنف "${owner.name}" (${owner.code})',
      );
    }
  }

  ProductEntity? _barcodeOwner(String barcode) {
    ProductEntity? owner;
    final primary = _primary[barcode];
    if (primary != null && primary.isNotEmpty) owner = primary.values.first;
    if (owner == null) {
      for (final id in _secondary[barcode] ?? <int>[]) {
        final candidate = _byId[id];
        if (candidate != null && candidate.isActive) {
          owner = candidate;
          break;
        }
      }
    }
    return owner;
  }

  void remember(ProductEntity product) {
    final previous = _byId[product.id];
    if (previous != null) {
      _primary[previous.barcode]?.remove(previous.id);
      if (_byCode[previous.code]?.id == previous.id)
        _byCode.remove(previous.code);
    }
    _byId[product.id] = product;
    _byCode.putIfAbsent(product.code, () => product);
    if (product.isActive &&
        product.barcode != null &&
        product.barcode!.isNotEmpty) {
      (_primary[product.barcode!] ??=
              SplayTreeMap<int, ProductEntity>())[product.id] =
          product;
    }
  }

  /// Complex/invalid/demo rows retain canonical validation and side effects.
  bool canBatch(db.ProductsCompanion product) =>
      !TrialState.limitsActive &&
      [
        product.salePrice,
        product.costPrice,
        product.priceTalabat,
        product.priceCareem,
        product.priceAshyae,
        product.pricePerUnit,
      ].every(
        (price) => !price.present || price.value == null || price.value! >= 0,
      );

  void enqueue(db.ProductsCompanion product, void Function(Object) reject) {
    final prepared = product.copyWith(
      globalId: product.globalId.present
          ? product.globalId
          : Value(UuidV7.generate()),
      searchName: Value(ArabicUtils.normalize(product.name.value)),
    );
    database.products
        .validateIntegrity(prepared, isInserting: true)
        .throwIfInvalid(prepared);
    _pending.add((product: prepared, reject: reject));
    _pendingCodes.add(product.code.value);
    // Reserve barcodes immediately, before a batch has assigned actual IDs.
    remember(
      ProductEntity(
        id: _temporaryId--,
        code: product.code.value,
        name: product.name.value,
        barcode: product.barcode.value,
        salePrice: product.salePrice.value,
        costPrice: product.costPrice.value,
        currentStock: 0,
        minStock: 0,
      ),
    );
  }

  Future<int> insertProduct(db.ProductsCompanion product) => database
      .transaction(() => repository.insertProduct(product), requireNew: true);

  Future<bool> updateProductFromEntity(ProductEntity product) =>
      database.transaction(
        () => repository.updateProductFromEntity(product),
        requireNew: true,
      );

  Future<void> refresh(int id) async {
    final product = await repository.getProductById(id);
    if (product != null) remember(product);
  }

  Future<void> flushIfFull() async {
    if (_pending.length >= 500) await flush();
  }

  Future<void> flush() async {
    if (_pending.isEmpty) return;
    final chunk = List.of(_pending);
    _pending.clear();
    _pendingCodes.clear();
    try {
      await database.transaction(
        () => database.batch((batch) {
          batch.insertAll(
            database.products,
            chunk.map((entry) => entry.product),
          );
        }),
        requireNew: true,
      );
    } catch (_) {
      // Roll back only the failed chunk, then isolate the actual bad rows.
      for (final entry in chunk) {
        try {
          await database.transaction(
            () => repository.insertProduct(entry.product),
            requireNew: true,
          );
        } catch (error) {
          entry.reject(error);
        }
      }
    }
    final codes = chunk.map((entry) => entry.product.code.value).toSet();
    final temporary = _byId.values
        .where((p) => p.id < 0 && codes.contains(p.code))
        .toList();
    for (final product in temporary) {
      _byId.remove(product.id);
      _byCode.remove(product.code);
      _primary[product.barcode]?.remove(product.id);
    }
    final inserted = await (database.select(
      database.products,
    )..where((p) => p.code.isIn(codes))).get();
    for (final product in await repository.getProductsByIds(
      inserted.map((p) => p.id).toList(),
    )) {
      remember(product);
    }
    database.invalidateProductCache();
  }
}

