# Intron Voice Dart SDK

`intron_voice` is a standalone Dart package that will expose typed primitives
for the Intron Voice API. The package is designed for Flutter and server-side
Dart applications, but it does not own microphone capture, audio playback,
patient data storage, or application UI.

This repository is currently at Phase 0 of the SDK implementation plan. It
contains the public package contract, injectable transport interfaces, typed
exceptions, logger redaction primitives, tests, and CI. API endpoint behavior
will be implemented in later phases.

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

## Development

Run the local validation suite before committing changes:

```sh
dart format --set-exit-if-changed .
dart analyze
dart test
```
