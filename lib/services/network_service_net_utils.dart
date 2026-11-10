part of 'network_service.dart';

// Network helpers of [NetworkService] split out of network_service.dart
// (file-size ratchet). Bodies moved verbatim; the static members keep their
// public signatures and delegate here.

/// Implementation of [NetworkService.getLocalIpAddress].
Future<String> _detectLocalIpAddress() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLinkLocal: false,
  );

  String? wifiIp, ethernetIp, fallbackIp;
  for (final iface in interfaces) {
    final name = iface.name.toLowerCase();
    // Skip virtual, Bluetooth, VPN adapters
    if (name.contains('bluetooth') ||
        name.contains('vmware') ||
        name.contains('virtualbox') ||
        name.contains('vethernet') ||
        name.contains('loopback') ||
        name.contains('vpn')) {
      continue;
    }

    for (final addr in iface.addresses) {
      if (addr.isLoopback) continue;
      if (name.contains('wi-fi') ||
          name.contains('wifi') ||
          name.contains('wlan')) {
        wifiIp ??= addr.address;
      } else if (name.contains('ethernet') || name.contains('eth')) {
        ethernetIp ??= addr.address;
      } else {
        fallbackIp ??= addr.address;
      }
    }
  }
  final result = wifiIp ?? ethernetIp ?? fallbackIp ?? 'localhost';
  debugPrint(
    '[NetworkService] Detected IP: $result (wifi=$wifiIp, eth=$ethernetIp, fallback=$fallbackIp)',
  );
  return result;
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
