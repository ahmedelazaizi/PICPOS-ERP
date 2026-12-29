// «ت10 وت11» على SQLite.
import '../helpers/lan_host_harness.dart';
import '../helpers/report_schedule_cases.dart';

void main() {
  late LanHost host;
  reportScheduleCases(
    boot: () async => host = await LanHost.start(),
    dispose: () => host.close(),
  );
}
