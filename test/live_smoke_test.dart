import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';

import 'package:intron_voice/intron_voice.dart';

void main() {
  final runLiveTests = Platform.environment['INTRON_RUN_LIVE_TESTS'] == 'true';
  final apiKey = Platform.environment['INTRON_API_KEY'];
  final shouldRun = runLiveTests && apiKey != null && apiKey.trim().isNotEmpty;

  group('live smoke tests', skip: shouldRun ? null : _skipReason, () {
    late IntronClient client;
    late _IoIntronHttpTransport transport;

    setUp(() {
      transport = _IoIntronHttpTransport();
      client = IntronClient(
        config: IntronClientConfig(apiKey: apiKey!),
        httpTransport: transport,
      );
    });

    tearDown(() async {
      await transport.close();
    });

    test('TTS status request reaches the live service without printing secrets',
        () async {
      await expectLater(
        client.getTtsStatus('intron-voice-sdk-live-smoke-test'),
        throwsA(isA<IntronApiException>()),
      );
    });
  });
}

const _skipReason =
    'Set INTRON_RUN_LIVE_TESTS=true with INTRON_API_KEY to run.';

final class _IoIntronHttpTransport implements IntronHttpTransport {
  final HttpClient _client = HttpClient();

  @override
  Future<void> close() async {
    _client.close(force: true);
  }

  @override
  Future<IntronHttpResponse> send(IntronHttpRequest request) async {
    if (request.multipartFields.isNotEmpty ||
        request.multipartFiles.isNotEmpty) {
      throw const IntronProtocolException(
        'Live smoke transport does not send audio fixtures.',
      );
    }

    final ioRequest =
        await _client.openUrl(_methodName(request.method), request.url);
    request.headers.forEach(ioRequest.headers.set);
    final body = request.body;
    if (body != null) {
      ioRequest.add(body);
    }

    final response = await ioRequest.close();
    final responseBody = await response.expand((chunk) => chunk).toList();
    final headers = <String, String>{};
    response.headers.forEach((name, values) {
      headers[name] = values.join(',');
    });

    return IntronHttpResponse(
      statusCode: response.statusCode,
      headers: headers,
      body: Uint8List.fromList(responseBody),
    );
  }
}

String _methodName(IntronHttpMethod method) {
  return switch (method) {
    IntronHttpMethod.get => 'GET',
    IntronHttpMethod.post => 'POST',
    IntronHttpMethod.put => 'PUT',
    IntronHttpMethod.patch => 'PATCH',
    IntronHttpMethod.delete => 'DELETE',
  };
}
