import 'package:flutter_test/flutter_test.dart';
import 'package:cashier_market_web/data/database/models.dart';

void main() {
  test('client user projection omits credential material', () {
    final user = AppUser.fromMap({
      'id': 7,
      'username': 'cashier',
      'role': 'cashier',
      'full_name': 'Cashier User',
      'is_active': true,
      'created_at': '2026-11-04T12:00:00.000Z',
      'password_hash': 'sensitive-hash',
      'password_salt': 'sensitive-salt',
    });

    final clientMap = user.toClientMap();

    expect(clientMap, containsPair('username', 'cashier'));
    expect(clientMap, isNot(contains('password_hash')));
    expect(clientMap, isNot(contains('password_salt')));
    expect(clientMap.values, isNot(contains('sensitive-hash')));
    expect(clientMap.values, isNot(contains('sensitive-salt')));
  });
}
