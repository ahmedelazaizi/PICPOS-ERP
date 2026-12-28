import '../../../../core/constants/payment_methods.dart';
import '../../../../core/i18n/tr.dart';
import '../../../../domain/reporting/reporting.dart';
import '../../engine/report_fact.dart';
import 'sales_queries.dart';

typedef _Product = ({String name, String code, int? category, int? unit});

/// أسماء السجلات المعروضة، تُقرأ مرة لكل تنفيذ داخل لقطته.
class SalesLookups {
  SalesLookups._();

  final Map<String, Map<int, String>> _names = {};
  final Map<int, _Product> _products = {};
  int? baseCurrencyId;

  static const _tables = {
    'branch': 'branches',
    'warehouse': 'warehouses',
    'cost_center': 'cost_centers',
    'customer': 'parties',
    'rep': 'employees',
    'category': 'categories',
    'unit': 'units',
    'delivery_company': 'delivery_companies',
    'courier': 'couriers',
    'table_section': 'table_sections',
    'table': 'restaurant_tables',
  };

  static Future<SalesLookups> load(SalesQueries queries) async {
    final out = SalesLookups._();
    Future<Map<int, String>> names(String sql) async => {
          for (final r in await queries.select(sql))
            SalesQueries.intOf(r['id'])!: '${r['name']}',
        };
    for (final MapEntry(:key, :value) in _tables.entries) {
      out._names[key] = await names('SELECT id, name FROM $value');
    }
    out._names['user'] =
        await names('SELECT id, display_name AS name FROM users');
    out._names['currency'] =
        await names('SELECT id, code AS name FROM currencies');
    for (final r in await queries.select(
        'SELECT id, name, code, category_id, unit_id FROM products')) {
      out._products[SalesQueries.intOf(r['id'])!] = (
        name: '${r['name']}',
        code: '${r['code']}',
        category: SalesQueries.intOf(r['category_id']),
        unit: SalesQueries.intOf(r['unit_id']),
      );
    }
    final base = await queries.select('SELECT id FROM currencies '
        'WHERE is_default = ${queries.db.sqlBool(true)} ORDER BY id LIMIT 1');
    if (base.isNotEmpty) {
      out.baseCurrencyId = SalesQueries.intOf(base.first['id']);
    }
    return out;
  }

  /// خلية سجل؛ و[none] نص ما لا سجل له.
  ReportCell entity(String field, int? id, [String? none]) =>
      ReportCell(id == null ? none : _names[field]?[id] ?? none,
          key: id ?? '-', id: id);

  ReportCell customer(int? id) => entity('customer', id, tr('عميل نقدي'));
  ReportCell branch(int? id) => entity('branch', id, tr('بلا فرع'));
  ReportCell rep(int? id) => entity('rep', id, tr('بلا مندوب'));

  int? categoryOf(int productId) => _products[productId]?.category;

  /// خلايا الصنف. الكميات بالوحدة الأساسية، فالوحدة وحدة الصنف نفسه.
  Map<String, ReportCell> product(int id, {String field = 'product'}) {
    final p = _products[id];
    return {
      field: ReportCell(p?.name, key: id, id: id),
      'product_code': ReportCell(p?.code),
      'category': entity('category', p?.category),
      'unit': entity('unit', p?.unit),
    };
  }

  Map<String, ReportCell> material(int id) {
    final p = _products[id];
    return {
      'material': ReportCell(p?.name, key: id, id: id),
      'unit': entity('unit', p?.unit),
    };
  }

  static ReportCell paymentMethod(String method) =>
      ReportCell(PaymentMethods.label(method), key: method);

  static ReportCell saleType(String type) =>
      ReportCell(type == 'default' ? tr('محلي') : type, key: type);

  /// تسمية خيار فلتر من المسجّل، فلا تتكرر التسميات.
  static ReportCell choice(String filterId, String? value) {
    final options = ReportRegistry.standard.filter(filterId)?.options;
    final label = options?.where((o) => o.value == value).firstOrNull?.label();
    return ReportCell(label ?? value, key: value ?? '-');
  }
}
