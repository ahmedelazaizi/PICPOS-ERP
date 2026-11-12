// Quick-sale/returns report item 1 — «حذف التصنيفات»: the controller must turn
// DAO blocks into clear Arabic reasons (with counts) and never orphan products.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/products/providers/categories_controller.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer c;

  Future<int> cat(String name,
          {int? parentId, bool isSystemDefault = false}) =>
      db.into(db.categories).insert(CategoriesCompanion.insert(
            name: name,
            parentId: Value(parentId),
            isSystemDefault: Value(isSystemDefault),
            globalId: Value('gid-$name'),
          ));
  Future<int> prod(String code, int categoryId) =>
      db.into(db.products).insert(ProductsCompanion.insert(
            code: code,
            name: code,
            categoryId: Value(categoryId),
            globalId: Value('gid-prod-$code'),
          ));
  Future<Category> row(int id) =>
      (db.select(db.categories)..where((x) => x.id.equals(id))).getSingle();
  Future<Product> pr(int id) =>
      (db.select(db.products)..where((x) => x.id.equals(id))).getSingle();

  setUp(() {
    db = AppDatabase.forTesting();
    c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
  });
  tearDown(() async {
    c.dispose();
    await db.close();
  });

  CategoriesNotifier n() => c.read(categoriesControllerProvider.notifier);

  test('تصنيف فارغ بلا أبناء يُحذف (ناعماً)', () async {
    final a = await cat('A');
    expect(await n().deleteCategory(a, 'A'), isTrue);
    final r = await row(a);
    expect(r.isActive, isFalse);
    expect(r.deletedAt, isNotNull);
  });

  test('له أبناء ⇒ رفض برسالة عربية بالعدد', () async {
    final a = await cat('A');
    await cat('A1', parentId: a);
    expect(await n().deleteCategory(a, 'A'), isFalse);
    final err = c.read(categoriesControllerProvider).error!;
    expect(err, contains('تصنيف فرعي'));
    expect(err, contains('1'));
    expect((await row(a)).isActive, isTrue);
  });

  test('التصنيف الافتراضي مرفوض', () async {
    final a = await cat('Sys', isSystemDefault: true);
    expect(await n().deleteCategory(a, 'Sys'), isFalse);
    expect(c.read(categoriesControllerProvider).error, contains('الافتراضي'));
  });

  test('أصناف بلا وجهة ⇒ تُنقل إلى «عام» ولا تُترك يتيمة', () async {
    // The test DB already seeds the default «عام» category.
    final general = (await (db.select(db.categories)
              ..where((x) => x.name.equals('عام') & x.isActive.equals(true)))
            .getSingle())
        .id;
    final a = await cat('A');
    final p = await prod('P1', a);
    expect(await n().deleteCategory(a, 'A'), isTrue);
    expect((await pr(p)).categoryId, general);
  });

  test('أصناف وبلا «عام» ⇒ رفض مع العدد', () async {
    await (db.update(db.categories)
          ..where((x) => x.name.equals('عام') | x.isSystemDefault.equals(true)))
        .write(const CategoriesCompanion(isActive: Value(false)));
    final a = await cat('A');
    final p = await prod('P1', a);
    await prod('P2', a);
    expect(await n().deleteCategory(a, 'A'), isFalse);
    expect(c.read(categoriesControllerProvider).error, contains('2'));
    expect((await pr(p)).categoryId, a);
  });

  test('نقل صريح ثم حذف', () async {
    final dest = await cat('Dest');
    final a = await cat('A');
    final p = await prod('P1', a);
    expect(await n().deleteCategory(a, 'A', moveToCategoryId: dest), isTrue);
    expect((await pr(p)).categoryId, dest);
    expect((await row(a)).isActive, isFalse);
  });
}
