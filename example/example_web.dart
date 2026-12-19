import 'package:plotweaver/plotweaver.dart';

/// In an app or browser: use a short-lived token from your backend, never the API key.
Future<void> main() async {
  final client = PlotWeaver(token: () async => 'pw_tmp_from_your_backend');
  final speech = await client.speech.create(text: 'Sannu, yaya kake?', language: 'ha');
  print('${speech.duration} s of ${speech.voice}');
}
