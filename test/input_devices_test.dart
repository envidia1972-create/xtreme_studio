/// Pruebas de la enumeracion de dispositivos de entrada.
///
/// Linux debe listar **todas** las lineas posibles: fuentes de
/// PulseAudio/PipeWire (monitores incluidos) y PCM de ALSA, cada una con su
/// backend. El backend tiene que viajar con el dispositivo hasta el comando que
/// se muestra y hasta el motor.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xtreme_studio/core/audio/broadcast_engine.dart';
import 'package:xtreme_studio/core/audio/ffmpeg_capture.dart';
import 'package:xtreme_studio/core/profile_store.dart';
import 'package:xtreme_studio/core/server_profile.dart';
import 'package:xtreme_studio/ui/settings_screen.dart';
import 'package:xtreme_studio/ui/theme.dart';

const _pactlSample = '''
Source #37
	State: RUNNING
	Name: VBAN-In
	Description: luisnobregon-HP-Stream
	Monitor of Sink: n/a
	Properties:
		media.class = "Audio/Source"

Source #56
	State: SUSPENDED
	Name: alsa_output.pci-0000_00_1b.0.analog-stereo.monitor
	Description: Monitor of Built-in Audio
	Monitor of Sink: alsa_output.pci-0000_00_1b.0.analog-stereo
	Properties:
		media.class = "Audio/Sink"
''';

const _arecordCards = '''
**** List of CAPTURE Hardware Devices ****
card 0: PCH [HDA Intel PCH], device 0: ALC3227 Analog [ALC3227 Analog]
  Subdevices: 1/1
card 1: USB [USB Audio], device 0: USB Audio [USB Audio]
  Subdevices: 1/1
''';

const _arecordPcms = '''
null
    Discard all samples (playback) or generate zero samples (capture)
pipewire
    PipeWire Sound Server
default
    Default ALSA Output (currently PipeWire Media Server)
hw:CARD=PCH,DEV=0
    HDA Intel PCH, ALC3227 Analog
    Hardware device with all software conversions
''';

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

void main() {
  group('Parseo de PulseAudio', () {
    test('marca el backend pulse y conserva los monitores', () {
      final devices = FfmpegLocator.parsePulseSources(_pactlSample);

      expect(devices, hasLength(2));
      expect(devices.every((d) => d.backend == CaptureBackend.pulse), isTrue);
      expect(devices.any((d) => d.id == 'VBAN-In' && !d.isMonitor), isTrue);
      final monitor = devices.firstWhere(
        (d) => d.id == 'alsa_output.pci-0000_00_1b.0.analog-stereo.monitor',
      );
      expect(monitor.isMonitor, isTrue);
      expect(monitor.name, contains('Monitor de Built-in Audio'));
    });
  });

  group('Parseo de ALSA', () {
    test('las tarjetas de arecord -l llevan backend alsa', () {
      final devices = FfmpegLocator.parseAlsaCards(_arecordCards);

      expect(devices, hasLength(2));
      expect(devices.every((d) => d.backend == CaptureBackend.alsa), isTrue);
      expect(devices.first.id, 'plughw:0,0');
      expect(devices.first.name, contains('HDA Intel PCH'));
    });

    test(
      'los PCM de arecord -L llevan backend alsa y descartan null/default',
      () {
        final devices = FfmpegLocator.parseAlsaPcms(_arecordPcms);

        expect(devices.every((d) => d.backend == CaptureBackend.alsa), isTrue);
        expect(devices.any((d) => d.id == 'pipewire'), isTrue);
        expect(devices.any((d) => d.id == 'hw:CARD=PCH,DEV=0'), isTrue);
        expect(devices.any((d) => d.id == 'null'), isFalse);
        expect(devices.any((d) => d.id == 'default'), isFalse);
      },
    );
  });

  group('Combinacion de dispositivos de Linux', () {
    test('incluye default, Pulse (con monitores) y ALSA', () {
      final pulse = FfmpegLocator.parsePulseSources(_pactlSample);
      final alsa = [
        ...FfmpegLocator.parseAlsaCards(_arecordCards),
        ...FfmpegLocator.parseAlsaPcms(_arecordPcms),
      ];

      final devices = FfmpegLocator.combineLinuxDevices(
        pulse: pulse,
        alsa: alsa,
        defaultBackend: CaptureBackend.pulse,
      );

      expect(devices.first.id, 'default');
      expect(devices.first.backend, CaptureBackend.pulse);
      expect(devices.any((d) => d.backend == CaptureBackend.pulse), isTrue);
      expect(devices.any((d) => d.backend == CaptureBackend.alsa), isTrue);
      // Los monitores de Pulse no se ocultan.
      expect(devices.any((d) => d.isMonitor), isTrue);
      // Los PCM virtuales de ALSA tampoco.
      expect(devices.any((d) => d.id == 'pipewire'), isTrue);
      expect(devices.any((d) => d.id == 'plughw:0,0'), isTrue);
    });

    test(
      'elimina duplicados exactos pero conserva el mismo id en otro backend',
      () {
        const duplicate = InputDevice(
          id: 'mic',
          name: 'Microfono',
          backend: CaptureBackend.pulse,
        );

        final devices = FfmpegLocator.combineLinuxDevices(
          pulse: const [duplicate, duplicate],
          alsa: const [
            InputDevice(
              id: 'mic',
              name: 'Microfono por ALSA',
              backend: CaptureBackend.alsa,
            ),
          ],
          defaultBackend: CaptureBackend.pulse,
        );

        final mics = devices.where((d) => d.id == 'mic').toList();
        expect(mics, hasLength(2), reason: 'mismo id, backends distintos');
        expect(mics.map((d) => d.backend).toSet(), {
          CaptureBackend.pulse,
          CaptureBackend.alsa,
        });
        // La igualdad historica sigue siendo por id.
        expect(duplicate, duplicate);
        expect(
          mics.first,
          mics.last,
          reason: 'InputDevice conserva la igualdad por id',
        );
        // La interfaz si las distingue.
        expect(mics.first.selectionKey, isNot(mics.last.selectionKey));
      },
    );

    test('si un backend no devolvio nada, la lista sigue con el otro', () {
      final devices = FfmpegLocator.combineLinuxDevices(
        pulse: const [],
        alsa: const [
          InputDevice(
            id: 'plughw:0,0',
            name: 'Tarjeta',
            backend: CaptureBackend.alsa,
          ),
        ],
        defaultBackend: CaptureBackend.alsa,
      );

      expect(devices, hasLength(2));
      expect(devices.last.id, 'plughw:0,0');
      expect(devices.first.backend, CaptureBackend.alsa);
    });

    test('la lista principal no mezcla Pulse y ALSA', () {
      final pulse = FfmpegLocator.parsePulseSources(_pactlSample);
      final alsa = FfmpegLocator.parseAlsaCards(_arecordCards);
      final devices = FfmpegLocator.primaryLinuxDevices(
        pulse: pulse,
        alsa: alsa,
        preferred: CaptureBackend.pulse,
      );

      expect(devices.first.id, 'default');
      expect(devices.every((d) => d.backend != CaptureBackend.alsa), isTrue);
      expect(devices.any((d) => d.backend == CaptureBackend.pulse), isTrue);
    });

    test('la lista principal usa ALSA si Pulse esta vacio', () {
      final devices = FfmpegLocator.primaryLinuxDevices(
        pulse: const [],
        alsa: const [
          InputDevice(
            id: 'plughw:0,0',
            name: 'Tarjeta',
            backend: CaptureBackend.alsa,
          ),
        ],
        preferred: CaptureBackend.pulse,
      );

      expect(devices, hasLength(2));
      expect(devices.last.backend, CaptureBackend.alsa);
    });
  });

  group('El backend viaja con el dispositivo', () {
    test('CaptureArgs usa el backend del dispositivo elegido', () {
      const alsa = InputDevice(
        id: 'plughw:0,0',
        name: 'ALSA',
        backend: CaptureBackend.alsa,
      );
      const pulse = InputDevice(
        id: 'alsa_input.pci',
        name: 'Pulse',
        backend: CaptureBackend.pulse,
      );

      final alsaCmd = CaptureArgs(
        deviceName: alsa.id,
        sampleRate: 44100,
        channels: 2,
        backend: alsa.backend,
      ).build('ffmpeg');
      final pulseCmd = CaptureArgs(
        deviceName: pulse.id,
        sampleRate: 44100,
        channels: 2,
        backend: pulse.backend,
      ).build('ffmpeg');

      final alsaFormat = alsaCmd.indexOf('-f');
      expect(alsaCmd[alsaFormat + 1], 'alsa');
      expect(alsaCmd, contains('plughw:0,0'));
      final pulseFormat = pulseCmd.indexOf('-f');
      expect(pulseCmd[pulseFormat + 1], 'pulse');
      expect(pulseCmd, contains('alsa_input.pci'));
    });

    testWidgets('Ajustes muestra el comando del backend del dispositivo', (
      tester,
    ) async {
      await _setSize(tester, const Size(1280, 1400));
      const pulse = InputDevice(
        id: 'alsa_input.pci',
        name: 'Microfono Pulse',
        backend: CaptureBackend.pulse,
      );
      const alsa = InputDevice(
        id: 'plughw:0,0',
        name: 'Microfono ALSA',
        backend: CaptureBackend.alsa,
      );
      final settings = AppSettings()..lastDeviceId = alsa.id;

      await tester.pumpWidget(
        _wrap(
          SettingsScreen(
            settings: settings,
            devices: const [pulse, alsa],
            // El capturador global es Pulse; el dispositivo elegido es ALSA.
            captureBackend: CaptureBackend.pulse,
            ffmpegPath: '/usr/bin/ffmpeg',
            onChanged: (_) async {},
            onRefreshDevices: () async {},
            onMessage: (_, {bool isError = false}) {},
          ),
        ),
      );
      await tester.pump();

      // El nombre del dispositivo y su backend estan a la vista.
      expect(find.text('Microfono ALSA'), findsOneWidget);
      expect(find.text(CaptureBackend.alsa.label), findsWidgets);

      final showCommand = find.text(
        'Ver el comando de FFmpeg (para diagnosticar)',
      );
      await tester.ensureVisible(showCommand);
      await tester.tap(showCommand);
      await tester.pump();

      expect(find.textContaining('-f alsa'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test(
      'el motor abre la entrada con el backend del dispositivo, no el global',
      () async {
        if (!Platform.isLinux) return; // El doble es un script sh.
        final dir = Directory.systemTemp.createTempSync(
          'xtreme_engine_backend_',
        );
        addTearDown(() {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        });
        final argsFile = File('${dir.path}${Platform.pathSeparator}args.txt');
        final fake = File('${dir.path}${Platform.pathSeparator}ffmpeg');
        fake.writeAsStringSync(
          '#!/bin/sh\n'
          'printf \'%s\\n\' "\$@" > "\$XTREME_TEST_ARGS"\n'
          'exec cat /dev/zero\n',
        );
        await Process.run('chmod', ['755', fake.path]);

        final profile = ServerProfile(
          id: 'backend',
          name: 'Backend',
          host: '127.0.0.1',
          password: 'x',
          inputDeviceId: 'plughw:0,0',
          audio: const AudioSettings(channels: 2),
        );

        final engine = BroadcastEngine(
          profile: profile,
          ffmpegPath: fake.path,
          deviceName: 'plughw:0,0',
          captureBackend: CaptureBackend.pulse,
          deviceBackend: CaptureBackend.alsa,
          keepScreenAwake: false,
          environment: {'XTREME_TEST_ARGS': argsFile.path},
        );
        addTearDown(engine.dispose);

        final started = await engine.startPreview();
        expect(started, isTrue);

        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (!argsFile.existsSync() && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(argsFile.existsSync(), isTrue);

        final args = argsFile.readAsLinesSync();
        final formatIndex = args.indexOf('-f');
        expect(formatIndex, greaterThanOrEqualTo(0));
        expect(args[formatIndex + 1], 'alsa');
        expect(args, contains('plughw:0,0'));
        expect(args, isNot(contains('pulse')));

        final pid = engine.capturePid;
        await engine.dispose();
        expect(engine.capturePid, isNull);
        if (pid != null) {
          // No debe quedar un FFmpeg huerfano ocupando el dispositivo.
          expect(Process.killPid(pid, ProcessSignal.sigterm), isFalse);
        }
      },
    );
  });
}
