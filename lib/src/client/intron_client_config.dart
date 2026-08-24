import '../auth/intron_token_provider.dart';

/// Configuration shared by Intron Voice API clients.
class IntronClientConfig {
  /// Creates an Intron Voice client configuration.
  IntronClientConfig({
    this.apiKey,
    this.tokenProvider,
    Uri? apiBaseUrl,
    Uri? websocketBaseUrl,
    this.connectTimeout = const Duration(seconds: 10),
    this.requestTimeout = const Duration(seconds: 30),
    this.receiveTimeout = const Duration(seconds: 30),
  })  : apiBaseUrl = apiBaseUrl ?? defaultApiBaseUrl,
        websocketBaseUrl = websocketBaseUrl ?? defaultWebSocketBaseUrl;

  /// Default REST API base URL for Intron Voice.
  static final Uri defaultApiBaseUrl = Uri.parse(
    'https://infer.voice.intron.io',
  );

  /// Default WebSocket API base URL for Intron Voice.
  static final Uri defaultWebSocketBaseUrl = Uri.parse(
    'wss://infer.voice.intron.io',
  );

  /// Static API key for development or server-side use.
  final String? apiKey;

  /// Provider for short-lived bearer tokens.
  final IntronTokenProvider? tokenProvider;

  /// Base URL for REST API calls.
  final Uri apiBaseUrl;

  /// Base URL for WebSocket API calls.
  final Uri websocketBaseUrl;

  /// Timeout used while opening network connections.
  final Duration connectTimeout;

  /// Timeout used while waiting for REST request completion.
  final Duration requestTimeout;

  /// Timeout used while waiting for response data.
  final Duration receiveTimeout;

  @override
  String toString() {
    final authMode = tokenProvider == null ? 'apiKey' : 'tokenProvider';
    return 'IntronClientConfig('
        'authMode: $authMode, '
        'apiBaseUrl: $apiBaseUrl, '
        'websocketBaseUrl: $websocketBaseUrl, '
        'connectTimeout: $connectTimeout, '
        'requestTimeout: $requestTimeout, '
        'receiveTimeout: $receiveTimeout'
        ')';
  }
}
