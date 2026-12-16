import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:test/test.dart';

class _Refusing implements ApiTransport {
  _Refusing(this.status, this.body, [this.headers = const {}]);
  final int status;
  final String body;
  final Map<String, String> headers;
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://office.test');
  @override
  Future<ApiResponse> send(ApiRequest request) async =>
      throw ApiError.fromResponse(status, body, headers);
}

M1PosApiClient _api(ApiTransport t) => M1PosApiClient(
      transport: t,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(deviceId: 'd', deviceToken: 't', sessionToken: 's'),
    );

Future<M1PosApiError> _grant(ApiTransport t) async {
  try {
    await _api(t).grantApproval(permission: 'pos_expense', username: 'm', password: 'x');
  } on M1PosApiError catch (e) {
    return e;
  }
  fail('expected a refusal');
}

void main() {
  test('grantApproval surfaces the machine code of {error:text, code:x}', () async {
    final e = await _grant(_Refusing(403, '{"error":"You cannot approve your own action","code":"self_approval"}'));
    expect(e.code, 'self_approval');
    expect(e.error.message, 'You cannot approve your own action');
    expect(e.error.status, 403);
    expect(e.kind, ApiErrorKind.forbidden);
  });

  test('429 locked_out exposes retryAfterSeconds; absent field -> null', () async {
    final a = await _grant(_Refusing(429,
        '{"error":"Too many attempts, try again later","code":"locked_out","retryAfterSeconds":840}'));
    expect([a.code, a.retryAfterSeconds, a.kind], ['locked_out', 840, ApiErrorKind.rateLimited]);
    final old = await _grant(_Refusing(429, '{"error":"Too many attempts, try again later","code":"locked_out"}'));
    expect([old.code, old.retryAfterSeconds], ['locked_out', null]);
    final header = await _grant(_Refusing(429, '{"error":"x","code":"locked_out"}', {'retry-after': '30'}));
    expect(header.retryAfterSeconds, 30);
  });

  test('other calls keep the legacy ApiError.code (error text) untouched', () {
    final e = ApiError.fromResponse(403, '{"error":"Approver lacks authority","code":"approver_not_authorised"}');
    expect(e.code, 'Approver lacks authority');
    expect(e.bodyCode, 'approver_not_authorised');
    final cloud = ApiError.fromResponse(409, '{"error":"stale","message":"m"}');
    expect([cloud.code, cloud.bodyCode], ['stale', null]);
    final nested = ApiError.fromResponse(422, '{"error":{"code":"validation_failed","message":"m"}}');
    expect([nested.code, nested.bodyCode], ['validation_failed', null]);
  });

  test('a 200 reply still returns the proof', () async {
    final api = _api(_Ok());
    expect(await api.grantApproval(permission: 'p', username: 'u', password: 'x'), 'proof-1');
  });
}

class _Ok implements ApiTransport {
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://office.test');
  @override
  Future<ApiResponse> send(ApiRequest request) async => const ApiResponse(200, '{"proof":"proof-1"}');
}