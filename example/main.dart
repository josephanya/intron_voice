import 'package:intron_voice/intron_voice.dart';

Future<void> main() async {
  final client = IntronClient(
    config: IntronClientConfig(apiKey: 'development-api-key'),
  );

  await client.dispose();
}
