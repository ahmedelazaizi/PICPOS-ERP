// أسعارُ الدينار بثلاث خانات في ملف الميزان وباركود السعر، دون تغيير ملفٍّ كان
// صحيحاً ولا إعدادٍ محفوظ.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/pos/services/scale_barcode_handler.dart';
import 'package:picpos_erp/services/label_scale_service.dart';

class _Settings implements ScaleBarcodeDataSource {
  _Settings(this.values);
  final Map<String, String> values;

  @override
  Future<String?> getSettingValue(String key) async => values[key];
  @override
  Future<ProductEntity?> getProductByScalePlu(int pluNumber) async => null;
  @override
  Future<ProductEntity?> getProductByCode(String code) async => null;
  @override
  Future<ProductEntity?> getProductByBarcode(String barcode) async => null;
}

String _filePrice(double unitPrice) => LabelScaleService.instance
    .generatePLUCsv([
      ScalePLUItem(pluNumber: 1, name: 'x', unitPrice: unitPrice),
    ])
    .split('\t')[5];

Future<String> _priceDivider(Map<String, String> saved) async =>
    (await ScaleBarcodeHandler.readConfig(_Settings(saved))).priceDivider;

void main() {
  tearDown(() => AppConstants.setCurrency('JOD'));

  test('a dinar price reaches the scale file with its fils', () {
    AppConstants.setCurrency('JOD');
    expect(_filePrice(1.255), '1.255');
    expect(_filePrice(0.005), '0.005');
  });

  test('a price that two decimals already carried is written as before', () {
    AppConstants.setCurrency('JOD');
    expect(_filePrice(25.5), '25.50');
    expect(_filePrice(1.25), '1.25');
    expect(_filePrice(3), '3.00');
  });

  test('a two-decimal currency keeps two decimals', () {
    AppConstants.setCurrency('EGP');
    expect(_filePrice(1.255), 1.255.toStringAsFixed(2));
  });

  test('a price barcode never configured defaults to fils', () async {
    AppConstants.setCurrency('JOD');
    expect(await _priceDivider({}), '1000');
    AppConstants.setCurrency('EGP');
    expect(await _priceDivider({}), '100');
  });

  test('a saved price setup keeps the divider it was read with', () async {
    AppConstants.setCurrency('JOD');
    expect(await _priceDivider({'scale_price_prefix': '20'}), '100');
    expect(await _priceDivider({'scale_price_enabled': 'true'}), '100');
    expect(await _priceDivider({'scale_qty_prefix': '20'}), '100');
    expect(await _priceDivider({'scale_price_divider': '100'}), '100');
    expect(await _priceDivider({'scale_qty_divider': '10'}), '10');
  });
}
