// «ت12-ب» على SQLite.
import '../helpers/lan_host_harness.dart';
import '../helpers/report_share_cases.dart';

void main() {
  late LanHost host;
  reportShareCases(
    boot: () async => host = await LanHost.start(),
    dispose: () => host.close(),
  );
}
