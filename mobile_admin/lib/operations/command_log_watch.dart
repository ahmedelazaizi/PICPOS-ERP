import '../admin_session.dart';

/// Reads the first page of the cloud's command log only to raise «نُفِّذ أمرك»
/// / «رُفض: السبب» in the notification center (the open app calls it with each
/// re-read). Never throws: a cloud without the log (404) or a network error
/// simply raises nothing this time.
Future<void> watchCommandLog(AdminSession session) async {
  final client = session.client;
  if (client == null || !session.loggedIn) return;
  try {
    final page = await client.commandHistory();
    await session.notifications.observeCommands(
      page.items,
      now: page.serverTime,
    );
  } on Object {
    // the next tick tries again
  }
}
