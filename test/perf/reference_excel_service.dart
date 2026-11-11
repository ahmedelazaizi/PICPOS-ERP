// Frozen e1844427 reference; never used by production imports.
// ignore_for_file: avoid_dynamic_calls
import 'package:picpos_erp/core/tax/tax_rate_policy.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, kDebugMode, debugPrint, visibleForTesting;
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/branch_repository.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/domain/repositories/modifier_repository.dart';
import 'package:picpos_erp/domain/repositories/inventory_repository.dart';
import 'package:picpos_erp/data/database/database_barrel.dart' as db;
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:drift/drift.dart';
import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:picpos_erp/data/services/numeric_cell_text.dart';
import 'package:picpos_erp/data/services/excel_import_result.dart';
import 'package:picpos_erp/data/services/xlsx_sanitizer.dart';
export 'package:picpos_erp/data/services/excel_import_result.dart';

class ReferenceExcelService {
  final IProductRepository productRepo;
  final IPartiesRepository partyRepo;
  final IBranchRepository branchRepo;
  final PurchasesRepository purchasesRepo;
  final IModifierRepository? modifierRepo;
  final InventoryRepository? inventoryRepo;

  ReferenceExcelService(this.productRepo, this.partyRepo, this.branchRepo, this.purchasesRepo, {this.modifierRepo, this.inventoryRepo});

  Future<ImportResult> importProducts() async {
    try {
      final file = await _pickFile();
      if (file == null) {
        return ImportResult(success: false, message: 'لم يتم اختيار ملف');
      }

      final excel = Excel.decodeBytes(file);

      int imported = 0, updated = 0, errors = 0;
      final rowErrors = <ImportRowError>[];
      String? lastError;
      final sheet = excel.tables[excel.tables.keys.first]!;

      // Spec 136 ISS-11 — batch all local row writes in ONE transaction
      // (standalone/server) so Drift emits a single products-stream update on
      // commit instead of one per row (which made `allProductsProvider` re-map
      // the growing list every row → O(N²) → "Not Responding" on bulk import).
      // Client mode keeps per-row writes: each row does a server network call
      // that must NOT run inside a DB write transaction.
      final useTxn = !SyncInterceptor.isClientMode;
      Future<void> importRows() async {
      for (int i = 1; i < sheet.maxRows; i++) {
        try {
          final row = sheet.row(i);
          if (row.isEmpty || row[0]?.value == null) continue;

          // Parse all columns matching the new template (19 columns)
          final code = row[0]?.value.toString() ?? '';
          final name = row.length > 1 ? row[1]?.value.toString() ?? '' : '';
          final barcodeStr = row.length > 2 ? row[2]?.value?.toString().trim() : null;
          final categoryStr = row.length > 3
              ? row[3]?.value?.toString() ?? 'عام'
              : 'عام';
          final costPrice = row.length > 4 ? _parseDouble(row[4]?.value) : 0.0;
          final salePrice = row.length > 5 ? _parseDouble(row[5]?.value) : 0.0;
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
              row.length > 9 ? _parseDouble(row[9]?.value) : 0.0);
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
          final minStock = row.length > 11 ? _parseDouble(row[11]?.value) : 0.0;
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

          if (code.isEmpty || name.isEmpty) continue;

          // Get or create category
          final categoryId = await productRepo.getOrCreateCategory(categoryStr);

          final existing = await productRepo.getProductByCode(code);
          await assertBarcodeFree(productRepo, barcodeStr, existing?.id);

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
            await productRepo.updateProductFromEntity(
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
                    ? await _getWarehouseIdByName(warehouseStr)
                    : null,
                trackInventory: existing.trackInventory,
                isActive: existing.isActive,
                isLocked: existing.isLocked,
                description: existing.description,
                supplierId: existing.supplierId,
                imageData: existing.imageData,
              ),
            );
            // Import modifiers for this product
            await _importModifiersForProduct(existing.id, optionsStr, addonsStr);

            // Issue 5 (Feature 021): if the row carries an opening balance,
            // route it through the canonical adjustStock path with both
            // warehouse-presence validation and duplicate detection.
            // Idempotent: a re-import of the same file is a no-op for any
            // product+warehouse pair that already has an opening_stock row.
            if (openingBalance > 0) {
              final wId = warehouseStr != null
                  ? await _getWarehouseIdByName(warehouseStr)
                  : null;
              await _applyOpeningStock(
                productId: existing.id,
                warehouseId: wId,
                quantity: openingBalance,
                rowIndex: i,
              );
            }

            updated++;
          } else {
            final warehouseId = warehouseStr != null
                ? await _getWarehouseIdByName(warehouseStr)
                : null;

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
              debugPrint('[ExcelImport] server createProduct failed (will use local ID): $e');
            }

            await productRepo.insertProduct(
              db.ProductsCompanion.insert(
                code: code,
                name: name,
                id: serverId != null ? Value(serverId) : const Value<int>.absent(),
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
              ),
            );
            // Get ID of newly inserted product and import modifiers
            final newProduct = await productRepo.getProductByCode(code);
            if (newProduct != null) {
              await _importModifiersForProduct(newProduct.id, optionsStr, addonsStr);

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
              if (openingBalance > 0) {
                await _applyOpeningStock(
                  productId: newProduct.id,
                  warehouseId: warehouseId,
                  quantity: openingBalance,
                  rowIndex: i,
                );
              }
            }
            imported++;
          }
        } catch (e) {
          debugPrint('[ExcelImport] Row $i error: $e');
          lastError = e.toString();
          errors++;
          rowErrors.add(ImportRowError.fromRow(i + 1, sheet.row(i), e));
        }
      }
      } // importRows
      if (useTxn) {
        await productRepo.runInWriteTransaction(importRows);
      } else {
        await importRows();
      }

      // Build descriptive result message
      // Capture into a local: `lastError` is now mutated inside the importRows
      // closure, so Dart can't promote the field — read it once here.
      final String? le = lastError;
      final bool anySuccess = imported > 0 || updated > 0;
      String message;
      if (anySuccess) {
        message = 'تمت العملية: $imported جديد، $updated تحديث';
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
          final errorSnippet = le.length > 120
              ? le.substring(0, 120)
              : le;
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
      );
    } catch (e) {
      return ImportResult(success: false, message: 'خطأ أثناء الاستيراد: $e');
    }
  }

  Future<Uint8List?> _pickFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls'],
      withData: true,
    );
    return sanitizeXlsxBytes(result?.files.single.bytes);
  }

  double _parseDouble(dynamic value) => _cellToNum(value)?.toDouble() ?? 0.0;

  /// يحوّل نسبة ضريبة مكتوبة بصيغة الكسر إلى نسبة مئوية.
  ///
  /// Excel يخزّن الخلية المنسَّقة كـ Percentage بقيمتها الكسرية: خلية كتب فيها
  /// المستخدم `16%` وتعرض `16%` تُقرأ من الملف كـ `0.16`. المستورِد يقرأ القيمة
  /// الخام، فملف مملوء **صح** كان يفشل في كل سطر برسالة
  /// «نسبة الضريبة "0.16" غير مسموح بها» — بلاغ ميداني بـ ٥٢٠ سطر فاشل.
  ///
  /// الإنقاذ هنا غير ملتبس: السلّم ليس فيه أي قيمة بين 0 و 1 حصراً، فأي قيمة في
  /// المدى ده مرفوضة يقيناً كما هي. الضرب في ١٠٠ لا يمكن إلا أن يحوّل فشلاً
  /// مؤكداً إلى نسبة صحيحة، وفقط لو وقع الناتج على السلّم فعلاً؛ وأي شيء آخر
  /// يفشل كما كان وبنفس القيمة الأصلية في الرسالة.
  ///
  /// نرجّع عضو السلّم نفسه لا حاصل الضرب: `0.16 * 100` يساوي
  /// `16.000000000000002` في الفاصلة العائمة، وتخزينها يزرع قيمة قذرة في عمود
  /// تُقارَن قيمه بالتساوي في التقارير الضريبية.
  double _normalizeTaxRate(double raw, {List<double>? allowed}) {
    if (raw <= 0 || raw >= 1) return raw;
    // `activeRates` لا `defaultAllowedRates`: التحويل لازم يقيس على نفس السلّم
    // اللي `assertAllowed` هيقيس عليه بعد سطرين، وإلا تركيب ضابط سلّم مخصّص
    // (0/14 مثلاً) يحوّل 0.14 لـ 14 ثم يرفضها — أو الأسوأ، ميحوّلهاش ويرفضها.
    final ladder = allowed ?? TaxRatePolicy.activeRates;
    final asPercent = raw * 100;
    for (final r in ladder) {
      if ((r - asPercent).abs() < 1e-6) return r;
    }
    return raw;
  }

  int _parseInt(dynamic value) => _cellToNum(value)?.round() ?? 0;

  /// Robustly coerce an Excel cell into a number.
  ///
  /// Spec 136 (field 2026-06-10): bulk product import was dropping the cost of
  /// SOME rows (importing 0). The `excel` package returns typed `CellValue`s,
  /// and the old code only handled raw int/double then fell back to
  /// `double.tryParse(value.toString())`. That `tryParse` returns null — and
  /// silently became 0 — for very common Arabic-ERP cell contents:
  ///   • Arabic-Indic digits  "١٢٣٤"  (U+0660-0669) / Extended "۱۲۳"
  ///   • thousands separators "1,500" / "1٬500" and currency "1500 ج.م"
  ///   • European decimals    "12,5" / "1.234,56"
  ///   • formula cells        (the package does NOT evaluate them)
  /// Plain numeric cells already worked, which is why only some rows lost cost.
  num? _cellToNum(dynamic value) {
    if (value == null) return null;
    if (value is num) return value;
    if (value is IntCellValue) return value.value;
    if (value is DoubleCellValue) return value.value;
    if (value is BoolCellValue) return value.value ? 1 : 0;
    if (value is FormulaCellValue) {
      // The excel package does NOT evaluate formulas — it only carries the
      // formula text. We must NOT fabricate a number from it; flag the row so
      // the operator can paste-as-values and re-import.
      debugPrint('[EXCEL-IMPORT] formula cell not evaluated: "${value.formula}"');
      return null;
    }
    // TextCellValue / anything else → parse its string form.
    final raw = value.toString();
    final parsed = normalizeNumericString(raw);
    if (parsed == null && raw.trim().isNotEmpty) {
      // Non-empty but unparseable (a typo or stray text) — surface it so the
      // operator can fix that row instead of silently getting 0.
      debugPrint('[EXCEL-IMPORT] unparseable numeric cell: "$raw"');
    }
    return parsed;
  }

  /// Normalise a human-typed numeric string (Arabic digits, grouping
  /// separators, currency text, European decimals) into a Dart double.
  ///
  /// ⚠️ **الجسمُ انتقل إلى [normalizeNumericCellText]** في
  /// `numeric_cell_text.dart` كي يستعملَه محلِّلُ صفوفِ كشفِ البنك أيضاً:
  /// كان `_asAmount` هناك يجرّد الفاصلةَ بلا فحصِ موضعٍ، فـ`"1500,50"`
  /// تصير `150050` — مئةَ ضعفٍ في مبلغِ كلِّ سطرِ كشف. والواجهةُ هنا باقيةٌ
  /// كما هي: لها مُنادُوها ولها `test/unit/excel_numeric_parse_test.dart`.
  @visibleForTesting
  static num? normalizeNumericString(String input) =>
      normalizeNumericCellText(input);

  bool _parseBool(dynamic value) {
    if (value == null) return false;
    if (value is bool) return value;
    final str = value.toString().toLowerCase().trim();
    return str == 'نعم' || str == 'yes' || str == 'true' || str == '1';
  }


  String _arabicToProductType(String arabic) {
    switch (arabic) {
      case 'خامة': return 'raw_material';
      case 'منتج تام': return 'finished_goods';
      case 'خدمة': return 'service';
      default: return 'general';
    }
  }

  Future<int?> _getWarehouseIdByName(String name) async {
    return branchRepo.getWarehouseIdByName(name);
  }

  Future<void> _applyOpeningStock({
    required int productId,
    required int? warehouseId,
    required double quantity,
    required int rowIndex,
  }) async {
    if (quantity <= 0) return;
    if (warehouseId == null) {
      throw 'الصف ${rowIndex + 1}: لإدخال رصيد افتتاحي يجب تحديد المخزن '
          'في عمود "المخزن" — تم تخطي رصيد $quantity للصنف.';
    }
    if (inventoryRepo == null) {
      // Tolerated: the caller didn't wire an inventoryRepo (legacy unit
      // tests). Silently skip rather than crash.
      debugPrint('[ExcelImport] inventoryRepo missing — opening stock skipped');
      return;
    }
    final exists = await inventoryRepo!.hasOpeningStockMovement(
      productId: productId,
      warehouseId: warehouseId,
    );
    if (exists) {
      debugPrint(
          '[ExcelImport] opening_stock already exists for product=$productId '
          'warehouse=$warehouseId — skipped (idempotent re-import)');
      return;
    }
    // Fire-and-forget server sync (client mode only; no-op otherwise).
    ClientWriteInterceptor.adjustStock(
      productId: productId,
      warehouseId: warehouseId,
      quantity: quantity,
      type: 'opening_stock',
      notes: 'رصيد افتتاحى — استيراد Excel',
    ).catchError((e) {
      debugPrint('[ExcelImport] server adjustStock failed (queued): $e');
      return false;
    });
    // Local write so UI / sales see it immediately.
    try {
      await inventoryRepo!.adjustStock(
        productId: productId,
        warehouseId: warehouseId,
        quantity: quantity,
        type: 'opening_stock',
        notes: 'رصيد افتتاحى — استيراد Excel',
      );
    } catch (e) {
      debugPrint('[ExcelImport] local adjustStock failed: $e');
    }
  }

  Future<void> _importModifiersForProduct(int productId, String optionsStr, String addonsStr) async {
    if (modifierRepo == null) return;
    if (optionsStr.isEmpty && addonsStr.isEmpty) return;

    try {
      // Parse OPTIONS: "الحجم:صغير/وسط/كبير;الصوص:كاتشب/مايونيز"
      if (optionsStr.isNotEmpty) {
        final groups = optionsStr.split(';');
        for (final groupDef in groups) {
          final parts = groupDef.split(':');
          if (parts.length < 2 || parts[0].trim().isEmpty) continue;

          final groupName = parts[0].trim();
          final values = parts[1].split('/');

          // Get or create the option group
          final groupId = await modifierRepo!.getOrCreateGroupByName(
            name: groupName,
            type: 'option',
            maxSelect: values.length,
          );

          // Create items (skip duplicates)
          final existingItems = await modifierRepo!.getItems(groupId);
          final existingNames = existingItems.map((i) => i.name).toSet();
          for (final val in values) {
            final itemName = val.trim();
            if (itemName.isEmpty || existingNames.contains(itemName)) continue;
            await modifierRepo!.createItem(
              groupId: groupId,
              name: itemName,
              extraPrice: 0,
              isDefault: false,
            );
          }

          // Link group to product
          await modifierRepo!.linkModifierToProduct(
            productId: productId,
            modifierGroupId: groupId,
          );
        }
      }

      // Parse ADDONS: "الإضافات:جبنة إضافية=1.50/بيكون=2.00"
      if (addonsStr.isNotEmpty) {
        final groups = addonsStr.split(';');
        for (final groupDef in groups) {
          final parts = groupDef.split(':');
          if (parts.length < 2 || parts[0].trim().isEmpty) continue;

          final groupName = parts[0].trim();
          final itemDefs = parts[1].split('/');

          // Get or create the addon group
          final groupId = await modifierRepo!.getOrCreateGroupByName(
            name: groupName,
            type: 'addon',
            maxSelect: itemDefs.length,
          );

          // Create items (skip duplicates)
          final existingItems = await modifierRepo!.getItems(groupId);
          final existingNames = existingItems.map((i) => i.name).toSet();
          for (final itemDef in itemDefs) {
            final trimmed = itemDef.trim();
            if (trimmed.isEmpty) continue;

            String itemName;
            double extraPrice = 0;

            // Parse "اسم=سعر" or just "اسم"
            if (trimmed.contains('=')) {
              final itemParts = trimmed.split('=');
              itemName = itemParts[0].trim();
              extraPrice = double.tryParse(itemParts[1].trim()) ?? 0;
            } else {
              itemName = trimmed;
            }

            if (itemName.isEmpty || existingNames.contains(itemName)) continue;
            await modifierRepo!.createItem(
              groupId: groupId,
              name: itemName,
              extraPrice: extraPrice,
              isDefault: false,
            );
          }

          // Link group to product
          await modifierRepo!.linkModifierToProduct(
            productId: productId,
            modifierGroupId: groupId,
          );
        }
      }
    } catch (e) {
      // Silently skip modifier errors — don't fail entire product import.
      // Day-18: gate behind kDebugMode; error detail is not relevant in production.
      if (kDebugMode) {
        debugPrint('[ExcelService] Modifier import error for product $productId: $e');
      }
    }
  }

}
