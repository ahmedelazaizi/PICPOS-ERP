import 'package:picpos_api_client/picpos_api_client.dart';

// The shared RC1 client ignores additive response fields; keep the adapter local.
Future<({M1PosShift? shift, bool previousDevice})> loadShiftRecoveryCurrent(
  M1PosApiClient api,
) async {
  try {
    final response = await api.transport.send(
      ApiRequest(
        'GET',
        M1Routes.shiftCurrent,
        headers: api.headers.build(api.credentials),
      ),
    );
    final fields = (response.json as Map).cast<String, Object?>();
    return (
      shift: M1PosShiftCurrent.fromJson(fields).shift,
      previousDevice: fields['recoveryState'] == 'previous_device',
    );
  } on ApiError catch (error) {
    throw M1PosApiError(error);
  }
}
