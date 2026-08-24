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

## Development

Run the local validation suite before committing changes:

```sh
dart format --set-exit-if-changed .
dart analyze
dart test
```
