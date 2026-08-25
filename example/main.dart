import 'package:intron_voice/intron_voice.dart';

Future<void> main() async {
  final client = IntronClient(
    config: IntronClientConfig(tokenProvider: _ExampleTokenProvider()),
  );

  final voice = TtsVoiceConfig.fromCatalog(
    language: IntronLanguage.english,
    accent: TtsVoiceAccent.swahili,
    gender: TtsVoiceGender.female,
  );

  final sttOptions = SttStreamingOptions.forLanguage(IntronLanguage.english);

  print('Configured ${voice.language}/${voice.accent}.');
  print('Streaming STT language: ${sttOptions.language}.');

  await client.dispose();
}

final class _ExampleTokenProvider implements IntronTokenProvider {
  @override
  Future<String> resolveToken() async {
    return 'short-lived-token-from-your-backend';
  }
}
