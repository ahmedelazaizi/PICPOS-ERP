part of 'excel_service.dart';

extension _ExcelProductImport on ExcelService {
  /// The «الموقع» cell as a code: whole numbers lose the spreadsheet ".0".
  String _locationCellText(CellValue? value) {
    if (value == null) return '';
    if (value is DoubleCellValue && value.value == value.value.roundToDouble()) {
      return value.value.toInt().toString();
    }
    return value.toString().trim();
  }
  Future<Uint8List?> _pickProductFile() async {
    final selected = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls'],
      withData: true,
    );
    return selected?.files.single.bytes;
  }

  /// Import products from Excel
  Future<ImportResult> _importProductWorkbook(
    Future<Uint8List?> source, {
    ProductImportProgressCallback? onProgress,
  }) async {
    try {
      final file = await source;
      if (file == null) {
        return ImportResult(success: false, message: 'لم يتم اختيار ملف');
      }

      final sheet = await decodeProductWorkbook(file);
      if (sheet == null) {
        return ImportResult(success: false, message: 'لم يتم اختيار ملف');
      }

      final total = sheet.maxRows > 0 ? sheet.maxRows - 1 : 0;
      int imported = 0, updated = 0, errors = 0;
      final rowErrors = <ImportRowError>[];
      String? lastError;
      int lastErrorRow = -1;

      // Spec 136 ISS-11 — batch all local row writes in ONE transaction
      // (standalone/server) so Drift emits a single products-stream update on
      // commit instead of one per row (which made `allProductsProvider` re-map
      // the growing list every row → O(N²) → "Not Responding" on bulk import).
      // Client mode keeps per-row writes: each row does a server network call
      // that must NOT run inside a DB write transaction.
      final useTxn = !SyncInterceptor.isClientMode;
      final repository = productRepo;
      final session = useTxn && repository is DriftProductRepository
          ? ProductImportSession(repository)
          : null;
      final insertProduct = session?.insertProduct ?? productRepo.insertProduct;
      final updateProduct =
          session?.updateProductFromEntity ??
          productRepo.updateProductFromEntity;
      final warehouseIds = <String, int?>{};
      Future<int?> resolveWarehouse(String name) async {
        if (!warehouseIds.containsKey(name)) {
          warehouseIds[name] = await _getWarehouseIdByName(name);
        }
        return warehouseIds[name];
      }

      // WHDEF: صنفٌ جديدٌ بلا مخزنٍ في الملف يأخذ مخزنَ الإعدادات.
      late final Future<int?> fallbackWarehouse =
          defaultWarehouseId?.call() ?? Future<int?>.value();

      void rejectRow(int i, Object error) {
        if (i >= lastErrorRow) {
          lastError = error.toString();
          lastErrorRow = i;
        }
        errors++;
        final row = sheet.row(i);
        String cell(int column) =>
            row.length > column ? (row[column]?.value?.toString() ?? '') : '';
        rowErrors.add(
          ImportRowError(
            row: i + 1,
            code: cell(0),
            name: cell(1),
            reason: describeImportError(error),
          ),
        );
      }

      // Column 24 «الموقع» (index 23): a location CODE inside the row's own
      // warehouse (the same «المخزن» column opening stock uses). Resolved from
      // a per-warehouse map preloaded once; links are applied after the last
      // product is inserted so batched rows need no per-row query.
      final linker = locationLinker;
      final locationCache = <int, Map<String, int>>{};
      final pendingLinks = <_PendingLocationLink>[];
      final warnings = <ImportRowWarning>[];

      Future<void> noteLocation(
        int i,
        String code,
        String name,
        String cellText,
        int? warehouseId,
        String? warehouseName, {
        int? productId,
        bool stockPlaced = false,
        double stock = 0,
      }) async {
        if (cellText.isEmpty || linker == null) return;
        final upper = cellText.toUpperCase();
        if (upper == 'DEFAULT' || cellText == 'بدون موقع') return;
        void warn(String message) => warnings.add(
          ImportRowWarning(row: i + 1, code: code, name: name, message: message),
        );
        if (warehouseId == null) {
          warn(
            'الموقع "$cellText" يحتاج مخزناً محدداً في عمود "المخزن" — '
            'استُورد الصنف بدون موقع',
          );
          return;
        }
        final known = locationCache[warehouseId] ??= await linker
            .locationsByCode(warehouseId);
        final locationId = known[upper];
        if (locationId == null) {
          warn(
            'الموقع "$cellText" غير موجود (أو غير فعّال) في المخزن '
            '"${warehouseName ?? ''}" — استُورد الصنف بدون موقع',
          );
          return;
        }
        pendingLinks.add(
          _PendingLocationLink(
            row: i,
            code: code,
            name: name,
            warehouseId: warehouseId,
            locationId: locationId,
            productId: productId,
            placedStock: stockPlaced ? stock : 0,
          ),
        );
      }

      Future<void> applyLocationLinks() async {
        if (linker == null || pendingLinks.isEmpty) return;
        final primaries = <int, Map<int, int>>{};
        for (final link in pendingLinks) {
          try {
            final productId =
                link.productId ??
                (await (session?.productByCode(link.code) ??
                        productRepo.getProductByCode(link.code)))
                    ?.id;
            if (productId == null) continue; // the row itself was rejected
            final current = primaries[link.warehouseId] ??= await linker
                .primaryByProduct(link.warehouseId);
            if (current[productId] != link.locationId) {
              await linker.linkPrimary(
                productId: productId,
                warehouseId: link.warehouseId,
                locationId: link.locationId,
              );
              current[productId] = link.locationId;
            }
            if (link.placedStock > 0) {
              await linker.placeStock(
                productId: productId,
                warehouseId: link.warehouseId,
                locationId: link.locationId,
                quantity: link.placedStock,
              );
            }
          } catch (e) {
            warnings.add(
              ImportRowWarning(
                row: link.row + 1,
                code: link.code,
                name: link.name,
                message: 'تعذّر ربط الموقع — استُورد الصنف بدون موقع ($e)',
              ),
            );
          }
        }
      }

      Future<void> importRows() async {
        await session?.preload();
        onProgress?.call(ProductImportProgress(0, total, 0));
        for (int i = 1; i < sheet.maxRows; i++) {
          try {
            final row = sheet.row(i);
            if (row.isEmpty || row[0]?.value == null) continue;

            // Parse all columns matching the new template (19 columns)
            final code = row[0]?.value.toString() ?? '';
            final name = row.length > 1 ? row[1]?.value.toString() ?? '' : '';
            final barcodeStr = row.length > 2
                ? row[2]?.value?.toString().trim()
                : null;
            final categoryStr = row.length > 3
                ? row[3]?.value?.toString() ?? 'عام'
                : 'عام';
            final costPrice = row.length > 4
                ? _parseDouble(row[4]?.value)
                : 0.0;
            final salePrice = row.length > 5
                ? _parseDouble(row[5]?.value)
                : 0.0;
            final priceTalabat = row.length > 6
                ? _parseDouble(row[6]?.value)
                : 0.0;
            final priceCareem = row.length > 7
                ? _parseDouble(row[7]?.value)
                : 0.0;
            final priceAshyae = row.length > 8
                ? _parseDouble(row[8]?.value)
                : 0.0;
            final taxRate = _normalizeTaxRate(
              row.length > 9 ? _parseDouble(row[9]?.value) : 0.0,
            );
            // البند 4: the importer is the third unguarded ingress for the tax
            // rate (after the form and the server API). Silently storing 37.5
            // from a spreadsheet is exactly how illegal rates got in. Throwing
            // here lands in the per-row catch below → the row is counted as an
            // error and reported, instead of being imported wrong.
            try {
              TaxRatePolicy.assertAllowed(taxRate);
            } on ArgumentError catch (e) {
              throw Exception('السطر ${i + 1}: ${e.message}');
            }
            final openingBalance = row.length > 10
                ? _parseDouble(row[10]?.value)
                : 0.0;
            final minStock = row.length > 11
                ? _parseDouble(row[11]?.value)
                : 0.0;
            final trackExpiry = row.length > 12
                ? _parseBool(row[12]?.value)
                : false;
            final defaultShelfDays = row.length > 13
                ? _parseInt(row[13]?.value)
                : 0;
            final alertDaysBefore = row.length > 14
                ? _parseInt(row[14]?.value)
                : 30;
            // Parse scaleType from Arabic label
            final scaleTypeRaw = row.length > 15
                ? row[15]?.value?.toString().trim() ?? ''
                : '';
            String scaleType;
            switch (scaleTypeRaw) {
              case 'ميزان':
                scaleType = 'weight';
                break;
              case 'حبة':
                scaleType = 'weightByPiece';
                break;
              case 'عرض':
                scaleType = 'display';
                break;
              default:
                scaleType = 'count';
                break;
            }
            final isSoldByWeight =
                scaleType == 'weight' || scaleType == 'weightByPiece';
            final pricePerUnit = row.length > 16
                ? _parseDouble(row[16]?.value)
                : 0.0;
            final scalePluNumber = row.length > 17
                ? _parseInt(row[17]?.value)
                : 0;
            final allowNegativeSale = row.length > 18
                ? _parseBool(row[18]?.value)
                : false;
            // Parse productType from Arabic label
            final productTypeRaw = row.length > 19
                ? row[19]?.value?.toString().trim() ?? ''
                : '';
            final productType = _arabicToProductType(productTypeRaw);
            // Parse warehouse name
            final warehouseStr = row.length > 20
                ? row[20]?.value?.toString().trim()
                : null;
            // Parse modifiers columns (options & addons)
            final optionsStr = row.length > 21
                ? row[21]?.value?.toString().trim() ?? ''
                : '';
            final addonsStr = row.length > 22
                ? row[22]?.value?.toString().trim() ?? ''
                : '';

            final locationStr = row.length > 23
                ? _locationCellText(row[23]?.value)
                : '';

            if (code.isEmpty || name.isEmpty) continue;

            // Get or create category
            final categoryId =
                await (session?.category(categoryStr) ??
                    productRepo.getOrCreateCategory(categoryStr));

            final existing =
                await (session?.productByCode(code) ??
                    productRepo.getProductByCode(code));
            if (session != null) {
              await session.assertBarcodeFree(barcodeStr, existing?.id);
            } else {
              await assertBarcodeFree(productRepo, barcodeStr, existing?.id);
            }

            if (existing != null) {
              // Issue 5 (Feature 021): the legacy update path wrote
              // `currentStock: openingBalance` directly here, so re-importing a
              // file with a different opening balance OVERWROTE the live stock
              // (silently bypassing inventory_balances + stock_movements). The
              // import should NOT touch live stock on update — it should
              // optionally adjust opening stock via the canonical adjustStock
              // path (handled in the post-update opening-stock block below).
              // Preserve existing.currentStock to avoid the silent overwrite.
              // Entity path (targeted write): rebuilding a full db.Product reset
              // global_id to '' -> UNIQUE failure on the 2nd updated product.
              await updateProduct(
                ProductEntity(
                  id: existing.id,
                  code: code,
                  name: name,
                  barcode: barcodeStr?.isNotEmpty == true ? barcodeStr : null,
                  categoryId: categoryId,
                  costPrice: costPrice,
                  salePrice: salePrice,
                  priceTalabat: priceTalabat,
                  priceCareem: priceCareem,
                  priceAshyae: priceAshyae,
                  wholesalePrice: existing.wholesalePrice,
                  taxRate: taxRate,
                  currentStock: existing.currentStock,
                  minStock: minStock,
                  trackExpiry: trackExpiry,
                  defaultShelfDays: defaultShelfDays,
                  alertDaysBefore: alertDaysBefore,
                  isSoldByWeight: isSoldByWeight,
                  scaleType: scaleType,
                  scalePluNumber: scalePluNumber > 0 ? scalePluNumber : null,
                  pricePerUnit: pricePerUnit > 0 ? pricePerUnit : null,
                  allowNegativeSale: allowNegativeSale,
                  productType: productType,
                  warehouseId: warehouseStr != null
                      ? await resolveWarehouse(warehouseStr)
                      : null,
                  trackInventory: existing.trackInventory,
                  isActive: existing.isActive,
                  isLocked: existing.isLocked,
                  description: existing.description,
                  supplierId: existing.supplierId,
                  imageData: existing.imageData,
                  nameEn: existing.nameEn,
                  brand: existing.brand,
                  reorderPoint: existing.reorderPoint,
                ),
              );
              await session?.refresh(existing.id);
              // Import modifiers for this product
              await _importModifiersForProduct(
                existing.id,
                optionsStr,
                addonsStr,
              );

              // Issue 5 (Feature 021): if the row carries an opening balance,
              // route it through the canonical adjustStock path with both
              // warehouse-presence validation and duplicate detection.
              // Idempotent: a re-import of the same file is a no-op for any
              // product+warehouse pair that already has an opening_stock row.
              var stockPlaced = false;
              if (openingBalance > 0) {
                final wId = warehouseStr != null
                    ? await resolveWarehouse(warehouseStr)
                    : null;
                stockPlaced = await _applyOpeningStock(
                  productId: existing.id,
                  warehouseId: wId,
                  quantity: openingBalance,
                  rowIndex: i,
                );
              }

              if (openingBalance > 0) await session?.refresh(existing.id);
              await noteLocation(
                i,
                code,
                name,
                locationStr,
                warehouseStr != null ? await resolveWarehouse(warehouseStr) : null,
                warehouseStr,
                productId: existing.id,
                stockPlaced: stockPlaced,
                stock: openingBalance,
              );
              updated++;
            } else {
              final warehouseId = warehouseStr != null && warehouseStr.isNotEmpty
                  ? await resolveWarehouse(warehouseStr)
                  : await fallbackWarehouse;

              // ── CLIENT MODE: send to server FIRST ─────────────────────
              // If we're in client mode, push the product to the server
              // through the ClientWriteInterceptor before writing locally.
              // The interceptor returns the server-assigned id so we
              // persist the SAME id on both sides — critical for later
              // sales referencing this product (otherwise the server
              // rejects them with FK 23503).
              //
              // Previously the Excel import wrote ONLY to local SQLite.
              // In client mode that meant every bulk-imported product
              // stayed invisible to the server until an (impossible)
              // manual re-entry happened. This silent loss is exactly
              // what the user reported for the Excel bulk import path.
              // UUID-First (Phase 1): mint ONE global_id up-front and share it
              // between the server call and the local insert. Without this, the
              // DAO would auto-mint a *different* UUID client-side, so the two
              // rows would never map 1:1 after sync → duplicates.
              final productGlobalId = UuidV7.generate();
              int? serverId;
              try {
                // Opening stock is NOT sent via the product payload — the server
                // only writes `products.current_stock` from that field and never
                // creates an `inventory_balances` row. We send it as a separate
                // `adjustStock` call after the product exists, which is the
                // canonical path that materialises an inventory_balances row on
                // both sides. Without this split, sales fail with
                // "الصنف غير متوفر نهائياً فى المستودع".
                serverId = await ClientWriteInterceptor.createProduct(
                  code: code,
                  name: name,
                  salePrice: salePrice,
                  costPrice: costPrice,
                  categoryId: categoryId,
                  currentStock: 0,
                  barcode: barcodeStr?.isNotEmpty == true ? barcodeStr : null,
                  minStock: minStock,
                  taxRate: taxRate,
                  isSoldByWeight: isSoldByWeight,
                  allowNegativeSale: allowNegativeSale,
                  trackExpiry: trackExpiry,
                  defaultShelfDays: defaultShelfDays,
                  alertDaysBefore: alertDaysBefore,
                  pricePerUnit: pricePerUnit > 0 ? pricePerUnit : null,
                  priceTalabat: priceTalabat,
                  priceCareem: priceCareem,
                  priceAshyae: priceAshyae,
                  scaleType: scaleType,
                  scalePluNumber: scalePluNumber > 0 ? scalePluNumber : null,
                  productType: productType,
                  warehouseId: warehouseId,
                  globalId: productGlobalId,
                );
              } catch (e) {
                // Server unreachable or non-client mode — continue with
                // local insert. In client mode, `_tryOrQueue` inside the
                // interceptor will have already queued to outbox so the
                // product syncs on the next drain.
                debugPrint(
                  '[ExcelImport] server createProduct failed (will use local ID): $e',
                );
              }

              final insert = db.ProductsCompanion.insert(
                code: code,
                name: name,
                id: serverId != null
                    ? Value(serverId)
                    : const Value<int>.absent(),
                globalId: Value(productGlobalId),
                barcode: Value(
                  barcodeStr?.isNotEmpty == true ? barcodeStr : null,
                ),
                categoryId: Value(categoryId),
                costPrice: Value(costPrice),
                salePrice: Value(salePrice),
                priceTalabat: Value(priceTalabat),
                priceCareem: Value(priceCareem),
                priceAshyae: Value(priceAshyae),
                taxRate: Value(taxRate),
                // Start at 0 — the adjustStock call below populates
                // products.current_stock AND inventory_balances together.
                currentStock: const Value(0),
                minStock: Value(minStock),
                trackExpiry: Value(trackExpiry),
                defaultShelfDays: Value(defaultShelfDays),
                alertDaysBefore: Value(alertDaysBefore),
                isSoldByWeight: Value(isSoldByWeight),
                scaleType: Value(scaleType),
                scalePluNumber: Value(
                  scalePluNumber > 0 ? scalePluNumber : null,
                ),
                pricePerUnit: Value(pricePerUnit > 0 ? pricePerUnit : null),
                allowNegativeSale: Value(allowNegativeSale),
                productType: Value(productType),
                warehouseId: Value(warehouseId),
              );
              if (session != null &&
                  openingBalance <= 0 &&
                  optionsStr.isEmpty &&
                  addonsStr.isEmpty &&
                  session.canBatch(insert)) {
                session.enqueue(insert, (error) {
                  imported--;
                  rejectRow(i, error);
                });
                imported++;
                await noteLocation(
                  i,
                  code,
                  name,
                  locationStr,
                  warehouseId,
                  warehouseStr,
                );
                await session.flushIfFull();
                continue;
              }
              await session?.flush();
              await insertProduct(insert);
              // Get ID of newly inserted product and import modifiers
              final newProduct = await productRepo.getProductByCode(code);
              if (newProduct != null) {
                session?.remember(newProduct);
                await _importModifiersForProduct(
                  newProduct.id,
                  optionsStr,
                  addonsStr,
                );

                // Materialise opening stock via the canonical adjustStock path.
                // This creates:
                //   - a stock_movements row (type=opening_stock)
                //   - an inventory_balances row (quantity=openingBalance)
                //   - updates products.current_stock atomically
                // Without this, products.current_stock would exist but
                // inventory_balances would be missing → sales fail with
                // "الصنف غير متوفر نهائياً فى المستودع".
                // Issue 5 (Feature 021): unified opening-stock flow. Same
                // helper as the update path — validates warehouseId presence
                // (errors instead of silently skipping) and skips on
                // duplicate detection.
                var stockPlaced = false;
                if (openingBalance > 0) {
                  stockPlaced = await _applyOpeningStock(
                    productId: newProduct.id,
                    warehouseId: warehouseId,
                    quantity: openingBalance,
                    rowIndex: i,
                  );
                }
                if (openingBalance > 0) await session?.refresh(newProduct.id);
                await noteLocation(
                  i,
                  code,
                  name,
                  locationStr,
                  warehouseId,
                  warehouseStr,
                  productId: newProduct.id,
                  stockPlaced: stockPlaced,
                  stock: openingBalance,
                );
              }
              imported++;
            }
          } catch (e) {
            debugPrint('[ExcelImport] Row $i error: $e');
            rejectRow(i, e);
          } finally {
            if (i % 100 == 0 && i < total) {
              onProgress?.call(
                ProductImportProgress(i, total, errors),
              );
              if (onProgress != null) await Future<void>.delayed(Duration.zero);
            }
          }
        }
        await session?.flush();
        await applyLocationLinks();
      } // importRows

      if (useTxn) {
        await productRepo.runInWriteTransaction(importRows);
      } else {
        await importRows();
      }

      onProgress?.call(
        ProductImportProgress(total, total, errors),
      );
      rowErrors.sort((a, b) => a.row.compareTo(b.row));
      // Build descriptive result message
      // Capture into a local: `lastError` is now mutated inside the importRows
      // closure, so Dart can't promote the field — read it once here.
      final String? le = lastError;
      final bool anySuccess = imported > 0 || updated > 0;
      String message;
      if (anySuccess) {
        message = 'تمت العملية: $imported جديد، $updated تحديث';
        if (warnings.isNotEmpty) message += '، ${warnings.length} تنبيهات';
        if (errors > 0) {
          message += '، $errors أخطاء';
          if (le != null && le.contains('الحد الأقصى')) {
            message += ' (تم الوصول للحد الأقصى للأصناف في النسخة التجريبية)';
          }
        }
      } else if (errors > 0) {
        message = 'فشل استيراد الأصناف ($errors خطأ)';
        if (le != null) {
          // Show the actual error for diagnosis (truncate to fit toast)
          final errorSnippet = le.length > 120 ? le.substring(0, 120) : le;
          message += '\n$errorSnippet';
        }
      } else {
        message = 'لم يتم استيراد أي أصناف';
      }

      return ImportResult(
        success: anySuccess,
        message: message,
        imported: imported,
        updated: updated,
        errors: errors,
        rowErrors: rowErrors,
        warnings: warnings..sort((a, b) => a.row.compareTo(b.row)),
      );
    } catch (e) {
      return ImportResult(success: false, message: 'خطأ أثناء الاستيراد: $e');
    }
  }
}


/// An opening-stock/location link waiting for the product id (batched rows
/// are inserted after the row is parsed).
class _PendingLocationLink {
  const _PendingLocationLink({
    required this.row,
    required this.code,
    required this.name,
    required this.warehouseId,
    required this.locationId,
    this.productId,
    this.placedStock = 0,
  });

  final int row;
  final String code;
  final String name;
  final int warehouseId;
  final int locationId;
  final int? productId;
  final double placedStock;
}
