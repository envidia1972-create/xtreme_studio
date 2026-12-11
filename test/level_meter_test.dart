/// Pruebas del vumetro en estereo y en mono.
///
/// El motor alimenta el medidor con el PCM `f32le` ya mezclado. En estereo cada
/// canal se mide por separado; en mono el mismo nivel se refleja en L y R para
/// que la barra derecha no quede en -60 como si no existiera.
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:xtreme_studio/core/audio/broadcast_engine.dart';
import 'package:xtreme_studio/core/audio/ffmpeg_capture.dart';

const _db6 = -6.0206;
const _db12 = -12.0412;
const _db18 = -18.0618;

/// PCM `f32le` estereo con un valor constante por canal.
Uint8List _floatStereo(double left, double right, {int frames = 512}) {
  final data = ByteData(frames * 2 * 4);
  for (var i = 0; i < frames; i++) {
    data.setFloat32(i * 8, left, Endian.little);
    data.setFloat32(i * 8 + 4, right, Endian.little);
  }
  return data.buffer.asUint8List();
}

/// PCM `f32le` mono con un valor constante.
Uint8List _floatMono(double value, {int frames = 512}) {
  final data = ByteData(frames * 4);
  for (var i = 0; i < frames; i++) {
    data.setFloat32(i * 4, value, Endian.little);
  }
  return data.buffer.asUint8List();
}

/// PCM `s16le` estereo con un valor constante por canal.
Uint8List _int16Stereo(int left, int right, {int frames = 512}) {
  final data = ByteData(frames * 2 * 2);
  for (var i = 0; i < frames; i++) {
    data.setInt16(i * 4, left, Endian.little);
    data.setInt16(i * 4 + 2, right, Endian.little);
  }
  return data.buffer.asUint8List();
}

/// PCM `s16le` mono con un valor constante.
Uint8List _int16Mono(int value, {int frames = 512}) {
  final data = ByteData(frames * 2);
  for (var i = 0; i < frames; i++) {
    data.setInt16(i * 2, value, Endian.little);
  }
  return data.buffer.asUint8List();
}

void main() {
  group('Nivel estereo', () {
    test('mide L y R por separado en PCM flotante', () {
      final meter = LevelMeter(channels: 2);
      expect(meter.isStereo, isTrue);

      meter.feedFloat(_floatStereo(0.5, 0.25));

      expect(meter.peakDbLeft, closeTo(_db6, 0.2));
      expect(meter.peakDbRight, closeTo(_db12, 0.2));
      expect(meter.rmsDbLeft, closeTo(_db6, 0.2));
      expect(meter.rmsDbRight, closeTo(_db12, 0.2));
      expect(meter.peakHoldDbLeft, closeTo(_db6, 0.2));
      expect(meter.peakHoldDbRight, closeTo(_db12, 0.2));
      // Los valores generales siguen existiendo y son el mayor de los canales.
      expect(meter.peakDb, closeTo(_db6, 0.2));
      expect(meter.rmsDb, closeTo(_db6, 0.2));
      expect(meter.peakHoldDb, closeTo(_db6, 0.2));
    });

    test('un canal en silencio no apaga al otro', () {
      final meter = LevelMeter(channels: 2);
      meter.feedFloat(_floatStereo(0.5, 0.001));

      expect(meter.peakDbLeft, closeTo(_db6, 0.2));
      expect(meter.peakDbRight, lessThan(-50));
      expect(meter.isSilent, isFalse);
    });

    test('tambien separa canales en PCM entero de 16 bits', () {
      final meter = LevelMeter(channels: 2);
      meter.feed(_int16Stereo(16384, 4096));

      expect(meter.peakDbLeft, closeTo(_db6, 0.2));
      expect(meter.peakDbRight, closeTo(_db18, 0.2));
    });

    test('clearHold no borra las barras, solo los picos retenidos', () {
      final meter = LevelMeter(channels: 2);
      meter.feedFloat(_floatStereo(0.5, 0.25));
      meter.clearHold();

      expect(meter.peakHoldDbLeft, -60);
      expect(meter.peakHoldDbRight, -60);
      expect(meter.peakDbLeft, closeTo(_db6, 0.2));
      expect(meter.peakDbRight, closeTo(_db12, 0.2));
    });

    test('reset vuelve ambos canales a -60', () {
      final meter = LevelMeter(channels: 2);
      meter.feedFloat(_floatStereo(0.5, 0.25));
      meter.reset();

      expect(meter.peakDbLeft, -60);
      expect(meter.peakDbRight, -60);
      expect(meter.rmsDbLeft, -60);
      expect(meter.rmsDbRight, -60);
      expect(meter.peakHoldDbLeft, -60);
      expect(meter.peakHoldDbRight, -60);
    });
  });

  group('Nivel mono', () {
    test('duplica el mismo nivel en L y R', () {
      final meter = LevelMeter(channels: 1);
      expect(meter.isStereo, isFalse);

      meter.feedFloat(_floatMono(0.5));

      expect(meter.peakDbLeft, closeTo(_db6, 0.2));
      expect(meter.peakDbRight, closeTo(_db6, 0.2));
      expect(meter.rmsDbLeft, closeTo(_db6, 0.2));
      expect(meter.rmsDbRight, closeTo(_db6, 0.2));
      // El canal derecho no queda en -60: no existe un canal muerto real.
      expect(meter.peakDbRight, greaterThan(-40));
    });

    test('tambien duplica en PCM de 16 bits', () {
      final meter = LevelMeter(channels: 1);
      meter.feed(_int16Mono(16384));

      expect(meter.peakDbLeft, closeTo(_db6, 0.2));
      expect(meter.peakDbRight, closeTo(_db6, 0.2));
    });

    test('el silencio mono deja ambos canales abajo', () {
      final meter = LevelMeter(channels: 1);
      meter.feedFloat(_floatMono(0));

      expect(meter.peakDbLeft, -60);
      expect(meter.peakDbRight, -60);
      expect(meter.isSilent, isTrue);
    });
  });

  group('Instantanea del motor', () {
    test('los campos L/R tienen valores compatibles por defecto', () {
      const snapshot = BroadcastSnapshot(
        state: BroadcastState.idle,
        peakDb: -60,
        rmsDb: -60,
        secondsOnAir: 0,
        bytesSent: 0,
        reconnectAttempt: 0,
      );

      expect(snapshot.peakDbLeft, -60);
      expect(snapshot.peakDbRight, -60);
      expect(snapshot.rmsDbLeft, -60);
      expect(snapshot.rmsDbRight, -60);
      expect(snapshot.peakHoldDbLeft, -60);
      expect(snapshot.peakHoldDbRight, -60);
      expect(snapshot.soloRecording, isFalse);
      expect(snapshot.isRecording, isFalse);
    });

    test('copyWith conserva y cambia los niveles por canal', () {
      const snapshot = BroadcastSnapshot(
        state: BroadcastState.idle,
        peakDb: -60,
        rmsDb: -60,
        secondsOnAir: 0,
        bytesSent: 0,
        reconnectAttempt: 0,
      );

      final updated = snapshot.copyWith(
        peakDbLeft: -6,
        peakDbRight: -12,
        rmsDbLeft: -9,
        rmsDbRight: -15,
        peakHoldDbLeft: -6,
        peakHoldDbRight: -12,
      );

      expect(updated.peakDbLeft, -6);
      expect(updated.peakDbRight, -12);
      expect(updated.rmsDbLeft, -9);
      expect(updated.rmsDbRight, -15);
      expect(updated.peakHoldDbLeft, -6);
      expect(updated.peakHoldDbRight, -12);
      // Lo no indicado se conserva.
      expect(updated.peakDb, -60);
      expect(updated.state, BroadcastState.idle);
    });
  });
}
