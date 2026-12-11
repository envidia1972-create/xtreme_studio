/// Pruebas de la calidad de grabacion por emisora y de "Solo grabar".
///
/// Cubre tres cosas que no pueden quedar en promesas:
/// - un perfil viejo sin campos de grabacion hereda codec y bitrate del stream;
/// - la grabacion propia usa el codec elegido (extension incluida) y un
///   codificador separado;
/// - "Solo grabar" no enciende el codificador de stream ni deja FFmpeg vivo, y
///   el motor rechaza salir al aire mientras graba.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xtreme_studio/core/audio/broadcast_engine.dart';
import 'package:xtreme_studio/core/audio/ffmpeg_capture.dart';
import 'package:xtreme_studio/core/server_profile.dart';
import 'package:xtreme_studio/ui/broadcast_screen.dart';
import 'package:xtreme_studio/ui/theme.dart';

ServerProfile _profile({
  AudioCodec streamCodec = AudioCodec.mp3,
  int streamBitrate = 128,
  AudioCodec? recordingCodec,
  int? recordingBitrate,
}) => ServerProfile(
  id: 'grabacion',
  name: 'Radio Grabacion',
  host: '127.0.0.1',
  port: 8000,
  mount: '/directo',
  username: 'source',
  password: 'no-se-usa',
  audio: AudioSettings(
    codec: streamCodec,
    bitrateKbps: streamBitrate,
    sampleRate: 44100,
    channels: 2,
    recordingCodec: recordingCodec,
    recordingBitrateKbps: recordingBitrate,
  ),
);

/// FFmpeg falso: en papel de captura emite ceros sin fin; como codificador
/// devuelve por stdout el mismo PCM que recibe.
File _fakeFfmpeg(Directory dir) {
  final fake = File('${dir.path}${Platform.pathSeparator}ffmpeg');
  fake.writeAsStringSync(
    '#!/bin/sh\n'
    'case "\$XTREME_FFMPEG_ROLE" in\n'
    '  capture) exec cat /dev/zero ;;\n'
    '  *) exec cat ;;\n'
    'esac\n',
  );
  Process.runSync('chmod', ['755', fake.path]);
  return fake;
}

Future<bool> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (condition()) return true;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  return condition();
}

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.build(),
  home: Scaffold(backgroundColor: AppColors.background, body: child),
);

Future<void> _setSize(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

BroadcastSnapshot _snapshot({
  bool soloRecording = false,
  String? recordingPath,
}) => BroadcastSnapshot(
  state: BroadcastState.idle,
  peakDb: -60,
  rmsDb: -60,
  secondsOnAir: 0,
  bytesSent: 0,
  reconnectAttempt: 0,
  recordingPath: recordingPath,
  soloRecording: soloRecording,
);

void main() {
  group('Calidad de grabacion del perfil', () {
    test('un perfil viejo sin campos usa la calidad del stream', () {
      final audio = AudioSettings.fromJson({
        'codec': 'aac_plus',
        'bitrateKbps': 64,
        'sampleRate': 44100,
        'channels': 2,
      });

      expect(audio.usesStreamRecordingQuality, isTrue);
      expect(audio.effectiveRecordingCodec, AudioCodec.aacPlus);
      expect(audio.effectiveRecordingBitrateKbps, 64);
    });

    test('un perfil con calidad propia la conserva al guardar y cargar', () {
      final audio = AudioSettings.fromJson({
        'codec': 'mp3',
        'bitrateKbps': 128,
        'sampleRate': 44100,
        'channels': 2,
        'recordingCodec': 'aac',
        'recordingBitrateKbps': 96,
      });

      expect(audio.usesStreamRecordingQuality, isFalse);
      expect(audio.effectiveRecordingCodec, AudioCodec.aac);
      expect(audio.effectiveRecordingBitrateKbps, 96);

      final roundTrip = AudioSettings.fromJson(audio.toJson());
      expect(roundTrip.effectiveRecordingCodec, AudioCodec.aac);
      expect(roundTrip.effectiveRecordingBitrateKbps, 96);
      expect(roundTrip.usesStreamRecordingQuality, isFalse);
    });

    test('la calidad heredada no se serializa como si fuera propia', () {
      const audio = AudioSettings(codec: AudioCodec.aac, bitrateKbps: 64);
      final json = audio.toJson();

      expect(json.containsKey('recordingCodec'), isFalse);
      expect(json.containsKey('recordingBitrateKbps'), isFalse);
      expect(AudioSettings.fromJson(json).usesStreamRecordingQuality, isTrue);
    });

    test('un bitrate de grabacion fuera de las opciones se corrige', () {
      final audio = AudioSettings.fromJson({
        'codec': 'mp3',
        'bitrateKbps': 128,
        'recordingCodec': 'aac',
        'recordingBitrateKbps': 123,
      });

      expect(audio.effectiveRecordingCodec, AudioCodec.aac);
      expect(
        audio.effectiveRecordingCodec.bitrateOptions,
        contains(audio.effectiveRecordingBitrateKbps),
      );
    });

    test('validate rechaza un bitrate de grabacion invalido', () {
      final profile = ServerProfile(
        id: 'x',
        name: 'Radio',
        host: 'radio.example.com',
        password: 'clave',
        audio: const AudioSettings(
          codec: AudioCodec.mp3,
          bitrateKbps: 128,
          recordingCodec: AudioCodec.aac,
          recordingBitrateKbps: 320, // AAC no admite 320.
        ),
      );

      expect(
        profile.validate().any((p) => p.contains('grabacion')),
        isTrue,
        reason: profile.validate().join(' | '),
      );
    });

    test('duplicar la emisora conserva su calidad de grabacion', () {
      final profile = _profile(
        streamCodec: AudioCodec.mp3,
        recordingCodec: AudioCodec.aac,
        recordingBitrate: 96,
      );
      final copy = profile.duplicate(newId: 'copia');

      expect(copy.audio.effectiveRecordingCodec, AudioCodec.aac);
      expect(copy.audio.effectiveRecordingBitrateKbps, 96);
    });
  });

  group('Solo grabar (motor)', () {
    test('graba con el codec propio, sin codificador de stream, y se detiene limpio', () async {
      if (!Platform.isLinux) return; // Los dobles son scripts sh.
      final dir = Directory.systemTemp.createTempSync('xtreme_solo_record_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final recDir = Directory('${dir.path}${Platform.pathSeparator}rec')
        ..createSync();
      final fake = _fakeFfmpeg(dir);

      final engine = BroadcastEngine(
        profile: _profile(
          streamCodec: AudioCodec.mp3,
          streamBitrate: 128,
          recordingCodec: AudioCodec.aac,
          recordingBitrate: 96,
        ),
        ffmpegPath: fake.path,
        deviceName: 'fake',
        captureBackend: CaptureBackend.pulse,
        recordingFfmpegPath: fake.path,
        recordLocally: false, // "Solo grabar" es manual.
        recordDirectory: recDir.path,
        keepScreenAwake: false,
      );
      addTearDown(engine.dispose);

      final started = await engine.startSoloRecording();
      expect(started, isTrue, reason: engine.snapshot.lastError);
      expect(engine.snapshot.soloRecording, isTrue);
      expect(engine.snapshot.isRecording, isTrue);
      expect(engine.snapshot.recordingPath, endsWith('.aac'));
      // No hay codificador de stream: no se abrio ningun socket.
      expect(engine.isEncoding, isFalse);
      expect(engine.encoderPid, isNull);
      expect(engine.recordingEncoderPid, isNotNull);
      expect(engine.isCapturing, isTrue);

      final file = File(engine.snapshot.recordingPath!);
      final wrote = await _waitFor(() => file.existsSync() && file.lengthSync() > 1000);
      expect(wrote, isTrue, reason: 'el archivo de grabacion debe crecer');

      // Con "Solo grabar" activo el motor rechaza salir al aire.
      final live = await engine.goLive();
      expect(live, isFalse);
      expect(engine.snapshot.soloRecording, isTrue);
      expect(engine.snapshot.lastError, contains('grabando sin emitir'));

      final recordingPid = engine.recordingEncoderPid;
      await engine.stopSoloRecording();
      expect(engine.snapshot.soloRecording, isFalse);
      expect(engine.snapshot.isRecording, isFalse);
      expect(engine.recordingEncoderPid, isNull);
      // La captura queda viva para el preview normal.
      expect(engine.isCapturing, isTrue);
      if (recordingPid != null) {
        expect(Process.killPid(recordingPid, ProcessSignal.sigterm), isFalse);
      }
      expect(file.lengthSync(), greaterThan(0));

      final capturePid = engine.capturePid;
      await engine.dispose();
      expect(engine.capturePid, isNull);
      if (capturePid != null) {
        expect(Process.killPid(capturePid, ProcessSignal.sigterm), isFalse);
      }
    });

    test('sin carpeta configurada no arranca y lo explica', () async {
      final engine = BroadcastEngine(
        profile: _profile(),
        ffmpegPath: '',
        deviceName: 'fake',
        captureBackend: CaptureBackend.pulse,
        recordLocally: false,
        recordDirectory: '',
        keepScreenAwake: false,
      );
      addTearDown(engine.dispose);

      final started = await engine.startSoloRecording();
      expect(started, isFalse);
      expect(engine.snapshot.soloRecording, isFalse);
      expect(engine.snapshot.lastError, contains('carpeta'));
      expect(engine.isCapturing, isFalse);
    });
  });

  group('Solo grabar (pantalla principal)', () {
    testWidgets('fuera del aire ofrece GRABAR SIN EMITIR', (tester) async {
      await _setSize(tester, const Size(1280, 687));
      var started = 0;
      await tester.pumpWidget(
        _wrap(
          BroadcastScreen(
            profile: _profile(),
            snapshot: _snapshot(),
            log: const [],
            devices: const [],
            ffmpegReady: true,
            signalCheck: null,
            onGoLive: () async {},
            onGoOffAir: () async {},
            onTrackChanged: (_) {},
            onGainChanged: (_) {},
            onOpenProfiles: () {},
            onStartRecording: () async => started++,
            onStopRecording: () async {},
          ),
        ),
      );
      await tester.pump();

      expect(find.text('GRABAR SIN EMITIR'), findsOneWidget);
      expect(find.text('DETENER GRABACIÓN'), findsNothing);
      await tester.tap(find.text('GRABAR SIN EMITIR'));
      await tester.pumpAndSettle();
      expect(started, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('mientras graba el boton cambia y no deja entrar al aire', (
      tester,
    ) async {
      await _setSize(tester, const Size(960, 600));
      var stopped = 0;
      await tester.pumpWidget(
        _wrap(
          BroadcastScreen(
            profile: _profile(),
            snapshot: _snapshot(
              soloRecording: true,
              recordingPath: '/home/dj/Musica/xtreme_2026.mp3',
            ),
            log: const [],
            devices: const [],
            ffmpegReady: true,
            signalCheck: null,
            onGoLive: () async {},
            onGoOffAir: () async {},
            onTrackChanged: (_) {},
            onGainChanged: (_) {},
            onOpenProfiles: () {},
            onStartRecording: () async {},
            onStopRecording: () async => stopped++,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('DETENER GRABACIÓN'), findsOneWidget);
      expect(find.text('GRABAR SIN EMITIR'), findsNothing);
      expect(find.textContaining('Grabando sin emitir'), findsWidgets);
      // Entrar al aire queda bloqueado.
      final liveButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'ENTRAR AL AIRE'),
      );
      expect(liveButton.onPressed, isNull);

      await tester.tap(find.text('DETENER GRABACIÓN'));
      await tester.pumpAndSettle();
      expect(stopped, 1);
      expect(tester.takeException(), isNull);
    });
  });
}
