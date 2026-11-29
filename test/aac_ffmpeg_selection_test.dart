/// Pruebas de la seleccion automatica del FFmpeg para AAC+.
///
/// El objetivo es que AAC+ use **solo** la carpeta fija (con libfdk_aac) y que
/// MP3/AAC-LC vuelvan al FFmpeg normal del usuario sin quedar "pegados" al
/// binario nonfree. No dependen de un FFmpeg real: la deteccion de encoders se
/// prueba con un ejecutable temporal que imprime `-encoders`.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xtreme_studio/core/audio/ffmpeg_capture.dart';
import 'package:xtreme_studio/core/profile_store.dart';
import 'package:xtreme_studio/core/server_profile.dart';
import 'package:xtreme_studio/ui/profiles_screen.dart';
import 'package:xtreme_studio/ui/settings_screen.dart';
import 'package:xtreme_studio/ui/theme.dart';

const _normal = '/usr/bin/ffmpeg';
const _fixed = '/home/dj/.xtreme_studio/ffmpeg-aac/ffmpeg';

ServerProfile _profile({
  String id = 'uno',
  AudioCodec codec = AudioCodec.aacPlus,
}) => ServerProfile(
  id: id,
  name: 'Radio $id',
  host: 'radio.example.com',
  password: 'secreta',
  audio: AudioSettings(codec: codec, bitrateKbps: 64),
);

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.build(),
  home: Scaffold(backgroundColor: AppColors.background, body: child),
);

ProfileStore _tempStore(WidgetTester tester) {
  final dir = Directory.systemTemp.createTempSync('xtreme_aac_test_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return ProfileStore(baseDirectory: dir);
}

Future<void> _setSize(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Abre el editor de la unica emisora y devuelve el desplegable de codec.
Future<DropdownButton<AudioCodec>> _openCodecDropdown(
  WidgetTester tester,
  ServerProfile profile,
  Set<AudioCodec> available,
) async {
  await _setSize(tester, const Size(1280, 800));
  await tester.pumpWidget(
    _wrap(
      ProfilesScreen(
        profiles: [profile],
        activeProfile: null,
        store: _tempStore(tester),
        availableCodecs: available,
        onChanged: (_, __) async {},
        onMessage: (_, {bool isError = false}) {},
      ),
    ),
  );
  await tester.pump();

  await tester.tap(find.byTooltip('Editar'));
  await tester.pumpAndSettle();

  return tester.widget<DropdownButton<AudioCodec>>(
    find.byType(DropdownButton<AudioCodec>),
  );
}

void main() {
  group('resolucion de FFmpeg por codec', () {
    test('AAC+ usa la carpeta fija cuando esta disponible', () {
      expect(
        ProfileStore.resolveFfmpegForCodec(
          codec: AudioCodec.aacPlus,
          normalPath: _normal,
          aacPath: _fixed,
          aacAvailable: true,
        ),
        _fixed,
      );
    });

    test('AAC+ no cae al FFmpeg normal si la carpeta fija falta', () {
      expect(
        ProfileStore.resolveFfmpegForCodec(
          codec: AudioCodec.aacPlus,
          normalPath: _normal,
          aacPath: _fixed,
          aacAvailable: false,
        ),
        isEmpty,
      );
    });

    test('MP3 y AAC-LC usan la ruta normal', () {
      for (final codec in [AudioCodec.mp3, AudioCodec.aac]) {
        expect(
          ProfileStore.resolveFfmpegForCodec(
            codec: codec,
            normalPath: _normal,
            aacPath: _fixed,
            aacAvailable: true,
          ),
          _normal,
        );
      }
    });
  });

  group('codecs disponibles', () {
    test('une lo del FFmpeg normal con lo de la carpeta fija', () {
      final codecs = ProfileStore.availableCodecsFor(
        normalCodecs: const {AudioCodec.mp3, AudioCodec.aac},
        fixedCodecs: const {AudioCodec.aacPlus},
        fixedAacPlus: true,
      );
      expect(codecs, {AudioCodec.mp3, AudioCodec.aac, AudioCodec.aacPlus});
    });

    test('AAC+ se oculta si la carpeta fija no reporta libfdk_aac', () {
      final codecs = ProfileStore.availableCodecsFor(
        normalCodecs: const {AudioCodec.mp3, AudioCodec.aac},
        fixedCodecs: const {AudioCodec.aac, AudioCodec.mp3},
        fixedAacPlus: false,
      );
      expect(codecs.contains(AudioCodec.aacPlus), isFalse);
      expect(codecs, containsAll([AudioCodec.mp3, AudioCodec.aac]));
    });

    test('AAC+ no se ofrece solo porque el FFmpeg normal lo soporte', () {
      final codecs = ProfileStore.availableCodecsFor(
        normalCodecs: const {AudioCodec.mp3, AudioCodec.aacPlus},
        fixedCodecs: const {},
        fixedAacPlus: false,
      );
      expect(codecs, {AudioCodec.mp3});
    });

    test('sin codecs detectados queda MP3 como minimo', () {
      expect(
        ProfileStore.availableCodecsFor(
          normalCodecs: const {},
          fixedCodecs: const {},
          fixedAacPlus: false,
        ),
        {AudioCodec.mp3},
      );
    });
  });

  group('deteccion real de libfdk_aac', () {
    test('findNormalFfmpeg conserva la ruta normal elegida', () async {
      final dir = Directory.systemTemp.createTempSync('xtreme_aac_normal_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final exe = File('${dir.path}${Platform.pathSeparator}ffmpeg')
        ..writeAsStringSync('');
      expect(await ProfileStore.findNormalFfmpeg(exe.path), exe.path);
    });

    test('FfmpegLocator distingue una build con libfdk_aac', () async {
      if (!Platform.isLinux) return; // El ejecutable falso es un script sh.
      final dir = Directory.systemTemp.createTempSync('xtreme_aac_probe_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final exe = File('${dir.path}${Platform.pathSeparator}ffmpeg');
      exe.writeAsStringSync(
        '#!/bin/sh\n'
        "printf ' Encoders:\\n'\n"
        "printf ' A....D libmp3lame libmp3lame\\n'\n"
        "printf ' A....D aac AAC\\n'\n"
        "printf ' A....D libfdk_aac libfdk_aac\\n'\n",
      );
      await Process.run('chmod', ['755', exe.path]);

      final codecs = await FfmpegLocator(exe.path).availableCodecs();
      expect(codecs, contains(AudioCodec.aacPlus));

      final available = ProfileStore.availableCodecsFor(
        normalCodecs: const {AudioCodec.mp3, AudioCodec.aac},
        fixedCodecs: codecs,
        fixedAacPlus: codecs.contains(AudioCodec.aacPlus),
      );
      expect(available, contains(AudioCodec.aacPlus));
    });
  });

  group('editor de emisora', () {
    testWidgets('sin carpeta fija AAC+ no se puede elegir', (tester) async {
      final dropdown = await _openCodecDropdown(
        tester,
        _profile(codec: AudioCodec.mp3),
        const {AudioCodec.mp3, AudioCodec.aac},
      );
      final values = dropdown.items!.map((i) => i.value).toSet();
      expect(values, containsAll([AudioCodec.mp3, AudioCodec.aac]));
      expect(values.contains(AudioCodec.aacPlus), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'un perfil AAC+ guardado conserva el codec pero no se puede reelegir',
      (tester) async {
        final dropdown = await _openCodecDropdown(tester, _profile(), const {
          AudioCodec.mp3,
          AudioCodec.aac,
        });
        final aacItem = dropdown.items!.firstWhere(
          (i) => i.value == AudioCodec.aacPlus,
        );
        expect(aacItem.enabled, isFalse);
        expect(find.textContaining('no saldra al aire'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('con libfdk_aac AAC+ aparece habilitado', (tester) async {
      final dropdown = await _openCodecDropdown(
        tester,
        _profile(codec: AudioCodec.mp3),
        const {AudioCodec.mp3, AudioCodec.aac, AudioCodec.aacPlus},
      );
      final aacItem = dropdown.items!.firstWhere(
        (i) => i.value == AudioCodec.aacPlus,
      );
      expect(aacItem.enabled, isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('Ajustes', () {
    testWidgets('explica que AAC+ usa la carpeta fija', (tester) async {
      await _setSize(tester, const Size(1280, 800));
      await tester.pumpWidget(
        _wrap(
          SettingsScreen(
            settings: AppSettings(),
            devices: const [],
            captureBackend: CaptureBackend.pulse,
            ffmpegPath: _normal,
            aacFfmpegReady: false,
            onChanged: (_) async {},
            onRefreshDevices: () async {},
            onMessage: (_, {bool isError = false}) {},
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Carpeta fija para AAC+'), findsOneWidget);
      expect(
        find.textContaining('AAC+ usa siempre el FFmpeg de esta carpeta'),
        findsOneWidget,
      );
      expect(
        find.textContaining('No se detecto un FFmpeg con libfdk_aac'),
        findsOneWidget,
      );
      expect(find.text('Usar este FFmpeg'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
