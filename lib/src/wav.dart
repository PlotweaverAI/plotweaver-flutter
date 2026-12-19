import 'dart:typed_data';

/// The sample rate of streamed speech: 24 kHz, 16-bit, mono.
const pcmSampleRate = 24000;

/// Wraps raw 16-bit little-endian mono PCM in a WAV header.
Uint8List pcmToWav(List<int> pcm, {int sampleRate = pcmSampleRate}) {
  final header = ByteData(44);
  void ascii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      header.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  header.setUint32(4, 36 + pcm.length, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little); // PCM
  header.setUint16(22, 1, Endian.little); // mono
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, pcm.length, Endian.little);
  return Uint8List.fromList([...header.buffer.asUint8List(), ...pcm]);
}

/// Length in seconds of a PCM WAV file, or null when it can't be read.
double? wavDuration(Uint8List wav) {
  if (wav.length < 44) return null;
  final d = ByteData.sublistView(wav);
  if (String.fromCharCodes(wav.sublist(0, 4)) != 'RIFF' || String.fromCharCodes(wav.sublist(8, 12)) != 'WAVE') {
    return null;
  }
  var pos = 12;
  int? byteRate;
  while (pos + 8 <= wav.length) {
    final id = String.fromCharCodes(wav.sublist(pos, pos + 4));
    var size = d.getUint32(pos + 4, Endian.little);
    if (id == 'fmt ' && pos + 20 <= wav.length) {
      byteRate = d.getUint32(pos + 16, Endian.little);
    } else if (id == 'data') {
      if (byteRate == null || byteRate == 0) return null;
      if (size == 0 || size == 0xFFFFFFFF || pos + 8 + size > wav.length) size = wav.length - pos - 8;
      return size / byteRate;
    }
    pos += 8 + size + (size & 1);
  }
  return null;
}
