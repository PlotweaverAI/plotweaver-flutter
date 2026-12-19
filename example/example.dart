import 'dart:io';

import 'package:plotweaver/plotweaver.dart';

/// On your server: speak, transcribe and translate, then mint a token for your app.
Future<void> main() async {
  final client = PlotWeaver(apiKey: Platform.environment['PLOTWEAVER_API_KEY']);

  final speech = await client.speech.create(text: 'Ẹ kú àárọ̀, ẹ káàbọ̀ sí PlotWeaver.', language: 'yo');
  await File('welcome.wav').writeAsBytes(speech.data);
  print('Voice ${speech.voice} on ${speech.model}, ${speech.duration?.toStringAsFixed(1)} s');

  final transcript = await client.transcriptions.create(file: AudioFile(speech.data, filename: 'welcome.wav'));
  print('Heard (${transcript.detectedLanguage}): ${transcript.text}');

  final translation =
      await client.translations.create(text: 'How are you today?', sourceLanguage: 'en', targetLanguage: 'ha');
  print('Hausa: ${translation.translatedText}');

  final token = await client.tokens.create(scopes: ['speech', 'transcription'], ttlSeconds: 600);
  print('Token for the app, valid until ${token.expiresAt}');

  client.close();
}
