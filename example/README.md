# Intron Voice Example

This directory contains a runnable offline example for the core Dart SDK. It
uses fake HTTP responses so you can see the integration shape without sending
audio to the live Intron Voice service.

Run it from the package root:

```sh
dart run example/main.dart
```

The example demonstrates:

- creating an `IntronClient` with a token provider;
- supplying an `IntronHttpTransport` implementation;
- wrapping audio bytes in an `IntronFileUploadSource`;
- uploading audio for asynchronous transcription;
- polling until a terminal transcript is returned;
- catching typed SDK exceptions.

In production, replace `ExampleHttpTransport` with an adapter for your HTTP
client and replace `ExampleUploadSource` with bytes from your file picker,
recorder, or server-side storage layer.

## Covered Workflows

1. Synchronous file transcription: use `transcribeAudioFileSync` with a
   `SttAudioFile` whose duration is 120 seconds or less.
2. Asynchronous file transcription: call `uploadAudioFile`, then
   `waitForTranscription` with a timeout and polling interval.
3. Streaming STT: pass an externally supplied `Stream<Uint8List>` of PCM16
   little-endian chunks to `startStreamingTranscription`.
4. Synchronous TTS: call `generateSpeech` with `TtsRequest` and
   `TtsVoiceConfig`.
5. Queued TTS: call `enqueueSpeech`, then `waitForSpeech`.
6. Streaming TTS: call `startStreamingSpeech`, send text chunks, fetch audio
   chunks, and consume `audioChunkEvents`.
7. Cancellation: pass an `IntronCancellationTokenSource.token` and call
   `cancel()` when the user leaves the workflow.
8. Error handling: catch `IntronApiException` or narrower subclasses.
9. Token provider usage: implement `IntronTokenProvider` with a backend token
   broker that returns short-lived bearer tokens.
10. Fake transport testing: inject fake `IntronHttpTransport` and
    `IntronWebSocketTransport` implementations and assert on recorded requests.

See the root [README](../README.md) for full code snippets and production
guidance.

Do not use long-lived API keys in mobile or web applications. Use a backend token
broker and short-lived tokens for production clients.