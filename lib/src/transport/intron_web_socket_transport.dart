import 'dart:typed_data';

/// WebSocket connection request.
class IntronWebSocketRequest {
  /// Creates a WebSocket connection request.
  const IntronWebSocketRequest({
    required this.url,
    this.headers = const <String, String>{},
  });

  /// Fully resolved WebSocket URL.
  final Uri url;

  /// WebSocket request headers.
  final Map<String, String> headers;
}

/// Active WebSocket connection used by streaming APIs.
abstract interface class IntronWebSocketConnection {
  /// Stream of messages received from the server.
  Stream<Object> get messages;

  /// Sends a text message.
  void addText(String message);

  /// Sends a binary message.
  void addBytes(Uint8List bytes);

  /// Closes the WebSocket connection.
  Future<void> close([int? closeCode, String? closeReason]);
}

/// Injectable WebSocket transport used by streaming API implementations.
abstract interface class IntronWebSocketTransport {
  /// Opens a WebSocket connection for [request].
  Future<IntronWebSocketConnection> connect(IntronWebSocketRequest request);
}
