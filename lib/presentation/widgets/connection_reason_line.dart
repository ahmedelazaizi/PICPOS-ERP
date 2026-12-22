import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../services/websocket_sync_client.dart';
import '../../services/ws_connection_recovery.dart';

/// Shows WHY the live link to the server is down (TLS mismatch, certificate
/// change, server unreachable). Renders nothing while the link is healthy.
class ConnectionReasonLine extends StatelessWidget {
  const ConnectionReasonLine({super.key, this.status});

  /// Injected in tests; defaults to the live WebSocket client's status.
  final ValueListenable<ConnectionStatus>? status;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ConnectionStatus>(
      valueListenable: status ?? WebSocketSyncClient.instance.connectionStatus,
      builder: (context, s, _) {
        if (s.issue == ConnectionIssue.none || s.message.isEmpty) {
          return const SizedBox.shrink();
        }
        final attempt = s.attempt > 0 ? '  (#${s.attempt})' : '';
        return Text(
          '${tr(s.message)}$attempt',
          key: const ValueKey('connection-reason'),
          textDirection: TextDirection.rtl,
          style: TextStyle(
            color: Colors.red.shade800,
            fontSize: FontScale.caption,
          ),
        );
      },
    );
  }
}
