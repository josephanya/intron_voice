# Release Checklist

## 0.0.1

Phase 10 release preparation completed for the initial Intron Voice Dart SDK
release.

Validation commands:

- `dart format --set-exit-if-changed .`
- `dart analyze`
- `dart test`
- `dart pub publish --dry-run`

Contract coverage:

- STT streaming client sends `message_type`, `INPUT_AUDIO_CHUNK`,
  `audio_base_64`, sequential `ack_id` values, and `COMMIT`.
- TTS streaming client sends `INPUT_TEXT_CHUNK`, `FETCH_AUDIO_CHUNK`, and
  `COMMIT`.
- STT file upload sends `audio_file_name` and `audio_file_blob` multipart
  fields.
- Authorization is sent as a Bearer token.
- Rate-limit metadata is retained on typed responses.
- `Retry-After` is respected by the retry policy.

Public API review:

- No concrete HTTP, WebSocket, microphone, audio playback, or Flutter UI
  implementation is bundled in the core package.
- Public APIs expose typed request, response, event, error, cancellation, and
  transport primitives.
- Raw server payload maps are retained only as optional event metadata for
  diagnostics alongside typed fields.
- Secrets are redacted from logs and exception strings.
- Streaming sessions and owned transports expose deterministic disposal.
- Streaming rollover occurs before documented session lifetime limits.
- Retry behavior is bounded and disabled for non-idempotent requests unless
  explicitly configured.
- Timeout and cancellation behavior is covered by fake-clock tests.

Live smoke tests:

- `test/live_smoke_test.dart` is skipped by default.
- It requires both `INTRON_RUN_LIVE_TESTS=true` and `INTRON_API_KEY`.
- It does not print secrets.
- It does not send patient, personal, or recorded audio fixtures.