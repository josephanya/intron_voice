import '../logging/intron_logger.dart';
import '../transport/intron_http_transport.dart';
import '../transport/intron_web_socket_transport.dart';
import '../utilities/intron_clock.dart';
import 'intron_client_config.dart';

/// Entry point for using the Intron Voice SDK.
class IntronClient {
  /// Creates an Intron Voice client with injectable dependencies.
  IntronClient({
    required this.config,
    this.httpTransport,
    this.webSocketTransport,
    IntronClock? clock,
    IntronLogger? logger,
  })  : clock = clock ?? const SystemIntronClock(),
        logger = logger == null ? null : RedactingIntronLogger(logger);

  /// Client configuration.
  final IntronClientConfig config;

  /// HTTP transport used by REST APIs.
  final IntronHttpTransport? httpTransport;

  /// WebSocket transport used by streaming APIs.
  final IntronWebSocketTransport? webSocketTransport;

  /// Clock used for time-sensitive behavior.
  final IntronClock clock;

  /// Optional logger with secret redaction applied.
  final IntronLogger? logger;

  /// Releases resources owned by this client.
  Future<void> dispose() async {}
}
