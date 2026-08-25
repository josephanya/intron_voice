# Intron Voice Dart SDK

`intron_voice` is a standalone Dart package that will expose typed primitives
for the Intron Voice API. The package is designed for Flutter and server-side
Dart applications, but it does not own microphone capture, audio playback,
patient data storage, or application UI.

This repository currently includes the public package contract, typed
authentication and error primitives, injectable transport interfaces, shared HTTP
retry/cancellation behavior, and asynchronous and synchronous STT file
transcription APIs, plus WebSocket STT streaming.

## Installation

Add the package to a Dart or Flutter project once it is published, or depend on
this repository during local development.

```yaml
dependencies:
	intron_voice: ^0.0.1
```

## Basic Construction

```dart
import 'package:intron_voice/intron_voice.dart';

void main() {
	final client = IntronClient(
		config: IntronClientConfig(apiKey: 'development-api-key'),
	);

	client.dispose();
}
```

Do not ship mobile or web applications with long-lived API keys embedded in the
client. Production applications should use a backend token broker and provide
short-lived credentials with `IntronTokenProvider`.

## Authentication

`IntronClientConfig` requires either a non-empty static API key or an
`IntronTokenProvider`. Static keys are trimmed and are intended for development
or trusted server-side environments. Token providers are called each time the
client resolves authorization headers, which supports short-lived production
tokens.

The SDK always formats credentials as an exact bearer header:

```text
Authorization: Bearer <token>
```

Configuration strings, SDK exception strings, and SDK logging helpers redact
credentials before exposing diagnostics.

## Errors

HTTP failures are mapped to typed exceptions with safe metadata: status code,
server error code, retry-after duration, request identifier, and retryability.
Authentication failures, rate limits, protocol errors, timeouts, transport
failures, cancellation, and generic API errors use distinct exception types.

## HTTP Transport

`IntronHttpClient` is a transport-independent REST helper for later STT and TTS
API phases. It accepts an injected `IntronHttpTransport`, resolves bearer
authentication, sends JSON and multipart requests, maps HTTP failures into typed
exceptions, and applies bounded retry behavior for temporary failures.

Retries are limited by `IntronRetryPolicy`. Idempotent requests may retry
temporary connection failures, HTTP 408, HTTP 429, and HTTP 502/503/504.
Non-idempotent requests are not retried unless explicitly configured. Callers can
cancel retry waiting with `IntronCancellationTokenSource`.

## Asynchronous STT File Transcription

Use `uploadAudioFile` to queue a supported audio file, `getFileStatus` to read
the current server status, and `waitForTranscription` to poll until the file is
transcribed or fails. The SDK validates documented audio extensions and sends
the required multipart fields `audio_file_name` and `audio_file_blob`.

```dart
import 'package:intron_voice/intron_voice.dart';

Future<void> transcribeVisit(
	IntronHttpTransport transport,
	IntronFileUploadSource source,
) async {
	final client = IntronClient(
		config: IntronClientConfig(tokenProvider: MyTokenProvider()),
		httpTransport: transport,
	);

	final job = await client.uploadAudioFile(
		audioFile: SttAudioFile(source),
		options: const SttUploadOptions(language: 'en'),
	);

	final result = await client.waitForTranscription(
		fileId: job.fileId,
		pollingInterval: const Duration(seconds: 2),
		timeout: const Duration(minutes: 30),
	);

	print(result.transcript);
}
```

Default uploads request transcription only. Documented post-processing fields can
be enabled explicitly through `SttUploadOptions`, and status polling can request
structured post-processing results with `structuredPostProcessing: true`.

## Synchronous STT File Transcription

Use `transcribeAudioFileSync` when the source audio is 120 seconds or less and a
single request/response flow is appropriate. When the duration is known, pass it
to `SttAudioFile`; the SDK rejects values over the documented sync limit before
sending a request.

```dart
final result = await client.transcribeAudioFileSync(
	audioFile: SttAudioFile(
		source,
		duration: const Duration(seconds: 90),
	),
	options: const SttUploadOptions(
		language: 'en',
		enableDiarization: true,
	),
);

print(result.transcript);
```

If the service returns HTTP 503 after queueing the file, the SDK returns a typed
`SttResult` with `continuationFileId` set. Use that ID with `getFileStatus` or
`waitForTranscription` to continue through the asynchronous status endpoint.

## Streaming STT Transcription

Use `startStreamingTranscription` with an injected `IntronWebSocketTransport` to
stream PCM16 little-endian audio to the documented WebSocket endpoint. Audio
chunks must match the configured sample rate and channel count, and each chunk
must be between 1 KB and 32 KB.

```dart
final session = await client.startStreamingTranscription(
	audioStream: pcmAudioChunks,
	options: const SttStreamingOptions(
		sampleRate: 16000,
		bitDepth: 16,
		channels: 1,
		language: 'en',
	),
);

await for (final event in session.transcriptEvents) {
	if (event.isFinal) {
		print(event.text);
	}
}
```

The SDK waits for `SESSION_CREATED` before sending audio, assigns sequential
`ack_id` values, sends `COMMIT` when the audio stream ends, and exposes both
typed transcript events and lower-level streaming events. Dispose the session or
cancel the supplied token to close the WebSocket deterministically.

## Development

Run the local validation suite before committing changes:

```sh
dart format --set-exit-if-changed .
dart analyze
dart test
```
