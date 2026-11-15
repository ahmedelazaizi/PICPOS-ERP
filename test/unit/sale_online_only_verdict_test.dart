// DEFECT-056 — a sale with a loyalty redeem is online-only: when the server is
// down and the proxy's retries outlast the 3-second verdict window, the sale
// must still be REJECTED (message returned ⇒ the orchestrator saves nothing),
// not accepted locally with nothing queued.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/repositories/sale_server_verdict.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';

void main() {
  ServerRejectedException offline() => ServerRejectedException(
        statusCode: 503,
        body: '',
        code: 'loyalty_requires_online',
        message: 'استبدال النقاط يتطلب اتصالاً بالخادم',
      );

  test('online-only: a verdict slower than the 3s window is still a rejection',
      () async {
    final rejected = await submitSaleAwaitingVerdict(
      () async {
        await Future<void>.delayed(const Duration(seconds: 4));
        throw offline();
      },
      invoice: 'T-1',
      onlineOnly: true,
    );
    expect(rejected, 'استبدال النقاط يتطلب اتصالاً بالخادم');
  });

  test('online-only: an accepted sale returns null (carry on and save)',
      () async {
    final rejected = await submitSaleAwaitingVerdict(
      () async => 42,
      invoice: 'T-2',
      onlineOnly: true,
    );
    expect(rejected, isNull);
  });
}
