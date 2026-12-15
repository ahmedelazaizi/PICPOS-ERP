// D05: the address in a pairing code is the computer's address at the moment
// the code is issued; private/virtual adapters (WSL, Hyper-V, Tailscale, WARP,
// Docker, VPN...) never win the first choice but are offered as `alt`; the
// payload keeps every old key with its old value and gains optional ones.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/services/api/lan_pairing_service.dart';
import 'package:picpos_erp/services/network_service.dart';

final _fp = 'ab' * 32;

LocalAdapter _a(String name, String address) => (name: name, addresses: [address]);

void main() {
  group('rankLocalAddresses', () {
    test('Wi-Fi beats wired; private adapters listed first still lose and land in alt', () {
      final ranked = rankLocalAddresses([
        _a('vEthernet (WSL (Hyper-V firewall))', '172.28.0.1'),
        _a('Tailscale', '100.101.102.103'),
        _a('CloudflareWARP', '172.16.0.2'),
        _a('Docker Desktop', '192.168.65.1'),
        _a('Ethernet', '192.168.1.5'),
        _a('Wi-Fi', '192.168.1.20'),
      ]);
      expect(ranked.primary, '192.168.1.20');
      expect(ranked.alternatives.first, '192.168.1.5', reason: 'a real adapter before any private one');
      expect(
        ranked.alternatives,
        containsAll(['100.101.102.103', '172.16.0.2', '172.28.0.1', '192.168.65.1']),
      );
      expect(ranked.alternatives, isNot(contains('192.168.1.20')));
    });

    test('a Tailscale-only machine never advertises it first', () {
      final ranked = rankLocalAddresses([_a('Tailscale', '100.64.0.9')]);
      expect(ranked.primary, 'localhost');
      expect(ranked.alternatives, ['100.64.0.9']);
    });

    test('Bluetooth and loopback adapters are not offered at all', () {
      final ranked = rankLocalAddresses([
        _a('Bluetooth Network Connection', '169.254.1.1'),
        _a('Loopback Pseudo-Interface 1', '127.0.0.1'),
        _a('Ethernet', '10.0.0.4'),
      ]);
      expect(ranked.primary, '10.0.0.4');
      expect(ranked.alternatives, isEmpty);
    });

    test('each name the plan lists is treated as private', () {
      for (final name in [
        'vEthernet (WSL)', 'Hyper-V Virtual Ethernet', 'VirtualBox Host-Only Network',
        'VMware Network Adapter VMnet8', 'OpenVPN TAP-Windows6', 'Tailscale',
        'CloudflareWARP', 'Docker Desktop', 'ZeroTier One',
      ]) {
        final ranked = rankLocalAddresses([_a(name, '10.9.9.9'), _a('Wi-Fi', '192.168.0.2')]);
        expect(ranked.primary, '192.168.0.2', reason: name);
      }
    });
  });

  group('the code follows the computer', () {
    late NetworkService network;
    late LanPairingService pairing;
    var current = '192.168.1.20';
    var alt = <String>[];

    setUp(() {
      current = '192.168.1.20';
      alt = ['100.101.102.103'];
      network = NetworkService.instance;
      pairing = LanPairingService.forTesting(installSecret: 'x' * 43);
      network.setLocalIpAddressProviderForTests(() async => current);
      network.setAlternativeAddressesProviderForTests(() async => alt);
      network.setPreferredLocalIpAddressForTests('192.168.1.20');
      network.setPairingServiceForTests(pairing, address: '192.168.1.20');
    });

    tearDown(() => network.setPairingServiceForTests(null));

    Future<Map<String, dynamic>> issue() async {
      final offer = await network.issueLanPairingCode(actorUserId: 1);
      return jsonDecode(offer!.qrPayload) as Map<String, dynamic>;
    }

    test('a new address between two issues shows in the second code', () async {
      final first = await issue();
      expect(first['url'], 'http://192.168.1.20:${first['port']}');

      current = '192.168.1.77'; // DHCP renewal
      final second = await issue();
      expect(second['url'], contains('192.168.1.77'));
      expect(second['serverHost'], '192.168.1.77', reason: 'the v1 key follows too');
      expect(second['alt'], ['100.101.102.103']);
    });

    test('an address the operator typed by hand is not overwritten', () async {
      network.setPairingServiceForTests(pairing, address: '10.9.9.9');
      current = '192.168.1.77';
      expect((await issue())['serverHost'], '10.9.9.9');
    });

    test('alt never repeats the advertised address', () async {
      alt = ['192.168.1.20', '100.101.102.103'];
      expect((await issue())['alt'], ['100.101.102.103']);
    });
  });

  group('payload compatibility', () {
    late LanPairingService service;
    setUp(() => service = LanPairingService.forTesting(installSecret: 'x' * 43));

    test('every old key keeps its old value; alt, id are new and optional', () async {
      final plain = jsonDecode((await service.issuePairingCode(
        serverHost: '192.168.1.20', port: 8080, serverFingerprint: _fp, actorUserId: 1,
      )).qrPayload) as Map<String, dynamic>;
      expect(plain.containsKey('alt'), isFalse, reason: 'optional: absent when there is nothing to say');

      final rich = jsonDecode((await service.issuePairingCode(
        serverHost: '192.168.1.20', port: 8080, serverFingerprint: _fp, actorUserId: 1,
        alternativeHosts: ['100.101.102.103'],
      )).qrPayload) as Map<String, dynamic>;

      expect(rich['v'], 2);
      expect(rich['kind'], 'lan');
      expect(rich['url'], 'https://192.168.1.20:8080');
      expect(rich['fp'], _fp);
      // The v1 keys older phones read.
      expect(rich['serverHost'], '192.168.1.20');
      expect(rich['port'], 8080);
      expect(rich['serverFingerprint'], _fp);
      expect(rich['pairingCode'], rich['code']);
      // The new ones.
      expect(rich['alt'], ['100.101.102.103']);
      expect(rich['id'], LanPairingService.officeIdFor(_fp));
      expect(rich['id'], hasLength(16));
      expect(rich['id'], isNot(contains(_fp)), reason: 'the id is derived, not the fingerprint itself');
    });

    test('the current client package reads the new payload unchanged', () async {
      final offer = await service.issuePairingCode(
        serverHost: '192.168.1.20', port: 8080, serverFingerprint: _fp, actorUserId: 1,
        alternativeHosts: ['100.101.102.103'],
      );
      final parsed = PairingPayload.parse(offer.qrPayload);
      expect(parsed.version, 2);
      expect(parsed.url.host, '192.168.1.20');
      expect(parsed.url.port, 8080);
      expect(parsed.code, offer.code);
      expect(parsed.fingerprint, _fp);
    });
  });
}
