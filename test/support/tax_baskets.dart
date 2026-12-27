// The same baskets for every door that charges money: a restaurant table, the
// quick sale and the A4 invoice. The numbers are worked out by hand, never by
// the code under test. NOT a test file.
import 'package:drift/drift.dart' show Value;
import 'package:picpos_erp/data/database/database_barrel.dart';

class TaxDish {
  const TaxDish(this.code, this.price, this.rate, {this.exempt = false});
  final String code;
  final double price;

  /// The dish's own VAT in percent; 0 means the shop's rate (16%).
  final double rate;
  final bool exempt;
}

const steak = TaxDish('tax-steak', 100, 16);
const bread = TaxDish('tax-bread', 25, 5);
const water = TaxDish('tax-water', 10, 0, exempt: true);
const salad = TaxDish('tax-salad', 20, 0);
const tea = TaxDish('tax-tea', 3.333, 16);
const cake = TaxDish('tax-cake', 7.777, 16);
const mint = TaxDish('tax-mint', 1.111, 0, exempt: true);
const coin = TaxDish('tax-coin', 3.34, 16);
const taxDishes = [steak, bread, water, salad, tea, cake, mint, coin];

typedef Money = ({double total, double tax});

class TaxBasket {
  const TaxBasket(this.name, this.lines,
      {required this.inside,
      required this.onTop,
      this.discountType,
      this.discount = 0});
  final String name;
  final Map<TaxDish, double> lines;

  /// `percent` or `amount`, on the whole order.
  final String? discountType;
  final double discount;

  /// When the prices already hold the tax, and when they do not.
  final Money inside;
  final Money onTop;

  Money due({required bool inclusive}) => inclusive ? inside : onTop;

  double get gross =>
      lines.entries.fold(0, (sum, e) => sum + e.key.price * e.value);
}

const _mixed = {steak: 1.0, bread: 2.0, water: 3.0, salad: 1.0};

const oneSteak = TaxBasket('one dish at 16%', {steak: 1},
    inside: (total: 100, tax: 13.793), onTop: (total: 116, tax: 16));
const mixed = TaxBasket('16%, 5%, exempt and the shop rate', _mixed,
    inside: (total: 200, tax: 18.933), onTop: (total: 221.7, tax: 21.7));
const mixedTenPercentOff = TaxBasket('the same, 10% off', _mixed,
    discountType: 'percent',
    discount: 10,
    inside: (total: 180, tax: 17.04),
    onTop: (total: 199.53, tax: 19.53));
const mixedSixOff = TaxBasket('the same, 6.000 off', _mixed,
    discountType: 'amount',
    discount: 6,
    inside: (total: 194, tax: 18.365),
    onTop: (total: 215.049, tax: 21.049));
const smallPrices = TaxBasket(
    'prices to the fils', {tea: 3, cake: 1, mint: 2},
    inside: (total: 19.998, tax: 2.452), onTop: (total: 22.842, tax: 2.844));
const exemptOnly = TaxBasket('exempt only', {water: 3},
    inside: (total: 30, tax: 0), onTop: (total: 30, tax: 0));

const taxBaskets = [
  oneSteak,
  mixed,
  mixedTenPercentOff,
  mixedSixOff,
  smallPrices,
  exemptOnly,
];

/// The dishes as products of [db]; `code -> id`.
Future<Map<String, int>> insertTaxDishes(AppDatabase db,
    {int? categoryId}) async {
  final ids = <String, int>{};
  for (final d in taxDishes) {
    ids[d.code] = await db.insertProduct(ProductsCompanion.insert(
      code: d.code,
      name: d.code,
      categoryId: Value(categoryId),
      salePrice: Value(d.price),
      taxRate: Value(d.rate),
      trackInventory: const Value(false),
      globalId: Value('fleet-${d.code}'),
    ));
    if (d.exempt) await db.setProductTaxExempt(ids[d.code]!, true);
  }
  return ids;
}

double fils(num v) => (v * 1000).round() / 1000;

/// What the ledger says about one invoice: its VAT, and the money that came in
/// (the asset side: safes, bank, card clearing).
Future<Money> ledgerOf(AppDatabase db, int invoiceId) async {
  Future<double> sum(String what, String where) async => ((await db
              .customSelect('SELECT COALESCE(SUM($what), 0) AS v '
                  'FROM journal_entry_lines l '
                  'JOIN journal_entries e ON e.id = l.entry_id '
                  'JOIN accounts a ON a.id = l.account_id '
                  "WHERE e.reference_type IN ('sale', 'sales_invoice') "
                  'AND e.reference_id = $invoiceId AND $where')
              .getSingle())
          .data['v'] as num)
      .toDouble();
  return (
    total: fils(await sum('l.debit - l.credit', "a.account_type = 'asset'")),
    tax: fils(await sum('l.credit - l.debit', "a.code LIKE '2121%'")),
  );
}
