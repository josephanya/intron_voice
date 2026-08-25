## 0.0.1

* Scaffold the standalone Dart package contract for the Intron Voice SDK.
* Add initial public client, configuration, authentication, transport, logging,
  clock, upload-source, and typed exception primitives.
* Add CI and Phase 0 contract tests.
* Add Phase 1 configuration validation, bearer authentication resolution, URL
    normalization, safe error mapping, and redaction tests.
* Add Phase 2 shared HTTP client primitives with JSON requests, multipart
    request support, bounded retries, cancellation tokens, and disposal tests.
* Add Phase 3 asynchronous STT file upload, status polling, typed transcription
    models, processing-failure errors, and fake-transport tests.
* Add Phase 4 synchronous STT file upload with 120-second duration enforcement,
    503 continuation IDs, option encoding, and fake-transport tests.
* Add Phase 5 WebSocket STT streaming with typed session events, PCM chunk
    validation, sequential acknowledgements, cancellation, and fake-socket tests.
