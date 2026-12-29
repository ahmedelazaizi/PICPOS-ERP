// «ت5 وت8» على SQLite.
import '../helpers/lan_host_harness.dart';
import '../helpers/report_library_cases.dart';

void main() {
  late LanHost host;
  reportLibraryCases(
    boot: () async => host = await LanHost.start(),
    dispose: () => host.close(),
  );
}
