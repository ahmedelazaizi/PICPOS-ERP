part of 'network_service.dart';

// Network helpers of [NetworkService] split out of network_service.dart
// (file-size ratchet). Bodies moved verbatim; the static members keep their
// public signatures and delegate here.

/// One network adapter as the address ranking sees it.
typedef LocalAdapter = ({String name, List<String> addresses});

/// Adapters whose addresses a phone on the shop network can never use first:
/// virtual switches, VPN/overlay networks and containers. Matched on the
/// adapter name (lower-cased).
const _privateAdapterMarkers = <String>[
  'vmware', 'virtualbox', 'vbox', 'host-only', 'vethernet', 'hyper-v', 'wsl',
  'vpn', 'tailscale', 'cloudflare', 'warp', 'docker', 'zerotier', 'hamachi',
  'wireguard', 'nordlynx', 'openvpn', 'tap-windows', 'vmnet', 'podman',
  'anyconnect', 'pseudo',
];

bool _isPrivateAdapter(String lowerName) =>
    _privateAdapterMarkers.any(lowerName.contains);

/// The desktop's addresses ranked for a phone: [primary] is the best Wi-Fi,
/// then wired, then any other normal adapter; [alternatives] are the rest —
/// other normal adapters first, the private/virtual ones last. Bluetooth and
/// loopback adapters are never offered.
({String primary, List<String> alternatives}) rankLocalAddresses(
  Iterable<LocalAdapter> adapters,
) {
  String? wifi, ethernet, other;
  final normal = <String>[];
  final privateOnes = <String>[];
  for (final adapter in adapters) {
    final name = adapter.name.toLowerCase();
    if (name.contains('bluetooth') || name.contains('loopback')) continue;
    final isPrivate = _isPrivateAdapter(name);
    for (final address in adapter.addresses) {
      if (isPrivate) {
        privateOnes.add(address);
        continue;
      }
      normal.add(address);
      if (name.contains('wi-fi') ||
          name.contains('wifi') ||
          name.contains('wlan')) {
        wifi ??= address;
      } else if (name.contains('ethernet') || name.contains('eth')) {
        ethernet ??= address;
      } else {
        other ??= address;
      }
    }
  }
  final primary = wifi ?? ethernet ?? other ?? 'localhost';
  final alternatives = <String>[];
  for (final address in [...normal, ...privateOnes]) {
    if (address != primary && !alternatives.contains(address)) {
      alternatives.add(address);
    }
  }
  return (primary: primary, alternatives: alternatives);
}

/// The machine's real adapters (IPv4, no link-local, no loopback address).
Future<List<LocalAdapter>> _listLocalAdapters() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLinkLocal: false,
  );
  return [
    for (final iface in interfaces)
      (
        name: iface.name,
        addresses: [
          for (final addr in iface.addresses)
            if (!addr.isLoopback) addr.address,
        ],
      ),
  ];
}

/// Implementation of [NetworkService.getLocalIpAddress].
Future<String> _detectLocalIpAddress() async {
  final ranked = rankLocalAddresses(await _listLocalAdapters());
  debugPrint(
    '[NetworkService] Detected IP: ${ranked.primary} (alt=${ranked.alternatives})',
  );
  return ranked.primary;
}

/// The other addresses of this machine, best first, for the pairing code.
Future<List<String>> _detectAlternativeAddresses() async =>
    rankLocalAddresses(await _listLocalAdapters()).alternatives;

/// Test seam for the alternative addresses of a pairing code.
extension NetworkServiceAddressTestHooks on NetworkService {
  @visibleForTesting
  void setAlternativeAddressesProviderForTests(
          Future<List<String>> Function() provider) =>
      _alternativeAddressesProvider = provider;

  @visibleForTesting
  void setPairingServiceForTests(LanPairingService? service, {String? address}) {
    _lanPairing = service;
    _serverAddress = address;
  }
}

/// D05: the address a pairing code carries is the computer's address at the
/// moment the code is issued, not the one remembered since the server started.
extension _PairingAddress on NetworkService {
  /// Re-detects the address and follows it when the stored one was the
  /// auto-detected one (an address the operator typed is left alone).
  /// Returns the other addresses a phone may try.
  Future<List<String>> _refreshAdvertisedAddress() async {
    final fresh = await _localIpAddressProvider();
    final stored = _serverAddress?.trim() ?? '';
    final wasAuto = stored.isEmpty ||
        stored == '0.0.0.0' ||
        stored == '::' ||
        stored == _preferredLocalIpAddress;
    if (fresh != 'localhost') {
      _preferredLocalIpAddress = fresh;
      if (wasAuto) _serverAddress = fresh;
    }
    final alt = await _alternativeAddressesProvider();
    final advertised = (_serverAddress ?? fresh).trim();
    return [
      for (final a in alt)
        if (a != advertised) a,
    ];
  }
}

/// Implementation of [NetworkService.isAllowedCorsOrigin].
bool _isAllowedCorsOriginImpl(String origin) {
  final host = Uri.tryParse(origin)?.host ?? '';
  if (host.isEmpty) return false;
  if (host == 'localhost' || host == '::1') return true;
  // F-SEC-1: match a full dotted-quad IPv4 LITERAL, not a string prefix.
  // A bare startsWith('10.')/('192.168.') let an attacker-registered public
  // DNS name like `10.evil.com` / `192.168.evil.com` (and an unanchored
  // 172.x check `172.16.evil.com`) pass as trusted LAN, so its Origin got
  // reflected in Access-Control-Allow-Origin. Requiring an anchored numeric
  // IPv4 rejects any hostname.
  final m = RegExp(
    r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$',
  ).firstMatch(host);
  if (m == null) return false;
  final o = [1, 2, 3, 4].map((i) => int.parse(m.group(i)!)).toList();
  if (o.any((x) => x > 255)) return false; // reject e.g. 999.x.x.x
  if (o[0] == 127) return true; // loopback 127.0.0.0/8
  if (o[0] == 10) return true; // 10.0.0.0/8
  if (o[0] == 192 && o[1] == 168) return true; // 192.168.0.0/16
  if (o[0] == 172 && o[1] >= 16 && o[1] <= 31) return true; // 172.16.0.0/12
  return false;
}
