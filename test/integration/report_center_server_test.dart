// «ت4» على SQLite.
import '../helpers/lan_host_harness.dart';
import '../helpers/report_center_server_cases.dart';

void main() {
  late LanHost host;
  reportCenterServerCases(
    boot: () async => host = await LanHost.start(),
    dispose: () => host.close(),
  );
}
