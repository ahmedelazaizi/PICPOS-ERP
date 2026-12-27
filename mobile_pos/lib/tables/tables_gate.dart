/// Whether the tables tab is offered: a permission of the signed-in user and
/// two answers of the main. Anything not said is "no".
library;

import 'package:picpos_api_client/picpos_api_client.dart';

import '../session/pos_session.dart';

/// [grants] is `bootstrap.policy['permissions']`; a conditional grant counts
/// (the main still decides at the action).
bool posHasGrant(Object? grants, String code) =>
    grants is List && (grants.contains(code) || grants.contains('cond:$code'));

/// The business-type setting of the main decides; a main where it was never set
/// is a restaurant only if its setup turned the tables on.
bool isRestaurantHost(Map<Object?, Object?> settings) {
  final mode = '${settings['industry_mode'] ?? ''}'.trim().toLowerCase();
  if (mode.isNotEmpty) return mode == 'restaurant' || mode == 'cafe';
  return settings['feature.pos.tables'] == 'true';
}

/// Whether the paired main serves restaurant tables to this business; null when
/// it could not be asked (try again later).
Future<bool?> hostOffersTables(PosSession session) async {
  final api = session.tablesApi;
  final client = session.client;
  if (api == null || client == null) return false;
  try {
    if (!await api.hostSupportsTables()) return false;
    final response = await client.transport.send(
      ApiRequest(
        'GET',
        '/api/settings',
        headers: client.headers.build(client.credentials),
      ),
    );
    final json = response.json;
    final settings = json is Map ? json['settings'] : null;
    return settings is Map && isRestaurantHost(settings);
  } on Object catch (e) {
    final error = e is M1PosApiError ? e.error : e;
    if (error is ApiError && !error.desktopUnavailable) {
      await session.handleCallFailure(error);
      return false;
    }
    return null;
  }
}
