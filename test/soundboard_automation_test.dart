/// Pruebas de la automatizacion del soundboard.
///
/// No usan FFmpeg ni esperas reales: el reloj de los timers se controla con
/// `fake_async` y los jingles se inyectan con un `clipLoader` de prueba.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xtreme_studio/core/audio/soundboard.dart';
import 'package:xtreme_studio/core/soundboard_controller.dart';
import 'package:xtreme_studio/core/soundboard_store.dart';
import 'package:xtreme_studio/ui/soundboard_screen.dart';
import 'package:xtreme_studio/ui/theme.dart';

/// Store en memoria: evita I/O real dentro del reloj falso.
class _MemoryStore extends SoundboardStore {
  _MemoryStore(this.data) : super(Directory.systemTemp);

  SoundboardData data;

  @override
  Future<SoundboardData> load() async => data;

  @override
  Future<void> save(SoundboardData value) async {
    data = value;
  }

  @override
  Future<void> ensureDirectories() async {}
}

JingleClip _clip({int frames = 441}) => JingleClip(
  samples: Float32List(frames * 2),
  sampleRate: 44100,
  channels: 2,
);

SoundboardData _data({
  Set<String> assigned = const {'pad1', 'pad2', 'pad3'},
  Set<String> selected = const {'pad1', 'pad2', 'pad3'},
  double intervalMinutes = 5,
  SoundboardAutoOrder order = SoundboardAutoOrder.sequential,
  bool enabled = true,
}) {
  final pads = SoundboardStore.defaultPads();
  for (final pad in pads) {
    if (assigned.contains(pad.id)) pad.fileName = '${pad.id}.mp3';
  }
  return SoundboardData(
    pads: pads,
    automation: SoundboardAutomation(
      padIds: selected,
      intervalMinutes: intervalMinutes,
      order: order,
      enabled: enabled,
    ),
  );
}

SoundboardController _controller(
  FakeAsync async,
  SoundboardData data, {
  math.Random? random,
  JingleClip? clip,
}) {
  final controller = SoundboardController(
    store: _MemoryStore(data),
    random: random,
    clipLoader: (_) async => clip ?? _clip(),
  );
  controller.init();
  async.flushMicrotasks();
  return controller;
}

/// Simula el bloque de audio que consume el jingle completo.
void _finishCurrent(FakeAsync async, SoundboardController controller) {
  controller.mixer.mix(Uint8List(4800 * 2 * 4));
  async.flushMicrotasks();
}

void _dispose(FakeAsync async, SoundboardController controller) {
  controller.dispose();
  async.flushMicrotasks();
}

void main() {
  group('Modelo', () {
    test('el orden secuencial respeta el orden de los pads', () {
      final cycle = buildAutomationCycle([
        'pad3',
        'pad1',
        'pad2',
      ], SoundboardAutoOrder.sequential);
      expect(cycle, ['pad3', 'pad1', 'pad2']);
    });

    test(
      'el orden aleatorio baraja sin repetir el primero del ciclo previo',
      () {
        final rng = math.Random(7);
        String? previous;
        for (var i = 0; i < 20; i++) {
          final cycle = buildAutomationCycle(
            ['a', 'b', 'c', 'd'],
            SoundboardAutoOrder.random,
            random: rng,
            previousId: previous,
          );
          expect(cycle.toSet(), {'a', 'b', 'c', 'd'});
          if (previous != null) {
            expect(cycle.first, isNot(previous));
          }
          previous = cycle.last;
        }
      },
    );

    test(
      'el JSON viejo sin automatizacion usa los valores por defecto',
      () async {
        final dir = Directory.systemTemp.createTempSync('xtreme_auto_store_');
        addTearDown(() {
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        });
        final store = SoundboardStore(dir);
        await store.ensureDirectories();
        await store.indexFile.writeAsString('''
{
  "version": 1,
  "masterVolume": 0.5,
  "duckingDb": -12,
  "pads": [
    {"id": "pad1", "name": "Viejo", "file": "viejo.mp3", "key": "1"}
  ]
}
''');

        final data = await store.load();
        expect(data.pads.length, 8);
        expect(data.pads.first.name, 'Viejo');
        expect(data.automation.enabled, isTrue);
        expect(data.automation.intervalMinutes, 5);
        expect(data.automation.order, SoundboardAutoOrder.sequential);
        expect(data.automation.padIds, isEmpty);
      },
    );

    test('la automatizacion sobrevive a guardar y cargar', () async {
      final dir = Directory.systemTemp.createTempSync('xtreme_auto_store_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final store = SoundboardStore(dir);
      final data = _data(
        selected: {'pad1', 'pad3'},
        intervalMinutes: 7.5,
        order: SoundboardAutoOrder.random,
        enabled: false,
      );
      await store.save(data);

      final loaded = await store.load();
      expect(loaded.automation.enabled, isFalse);
      expect(loaded.automation.intervalMinutes, 7.5);
      expect(loaded.automation.order, SoundboardAutoOrder.random);
      expect(loaded.automation.padIds, {'pad1', 'pad3'});
    });
  });

  group('Controlador', () {
    test('al entrar al aire suena el primer pad y no hay solapamiento', () {
      fakeAsync((async) {
        final controller = _controller(async, _data());

        controller.setLive(true);
        async.flushMicrotasks();

        expect(controller.automationStatus, SoundboardAutomationStatus.playing);
        expect(controller.automationPlayingPad?.id, 'pad1');
        expect(controller.mixer.activePads, {'pad1'});
        expect(controller.automationNextIn, isNull);

        // Antes de terminar el jingle no arranca el siguiente.
        async.elapse(const Duration(seconds: 2));
        expect(controller.mixer.activePads, {'pad1'});
        expect(controller.automationStatus, SoundboardAutomationStatus.playing);

        _dispose(async, controller);
      });
    });

    test('el intervalo empieza al terminar el pad y respeta el orden', () {
      fakeAsync((async) {
        final controller = _controller(
          async,
          _data(selected: {'pad1', 'pad3'}),
        );
        controller.setLive(true);
        async.flushMicrotasks();
        expect(controller.automationPlayingPad?.id, 'pad1');

        _finishCurrent(async, controller);
        expect(
          controller.automationStatus,
          SoundboardAutomationStatus.waitingInterval,
        );
        expect(controller.automationNextIn, const Duration(minutes: 5));

        async.elapse(const Duration(minutes: 4));
        async.flushMicrotasks();
        expect(controller.automationNextIn, const Duration(minutes: 1));
        expect(controller.automationPlayingPad, isNull);

        async.elapse(const Duration(minutes: 1));
        async.flushMicrotasks();
        expect(controller.automationPlayingPad?.id, 'pad3');

        // Al completar el ciclo vuelve al primer pad.
        _finishCurrent(async, controller);
        async.elapse(const Duration(minutes: 5));
        async.flushMicrotasks();
        expect(controller.automationPlayingPad?.id, 'pad1');

        _dispose(async, controller);
      });
    });

    test('un pad en loop suena una sola vez en la automatizacion', () {
      fakeAsync((async) {
        final data = _data(selected: {'pad1', 'pad2'});
        data.pads.first.loop = true;
        final controller = _controller(async, data);
        controller.setLive(true);
        async.flushMicrotasks();

        expect(controller.automationPlayingPad?.id, 'pad1');
        expect(controller.mixer.activePads, {'pad1'});

        _finishCurrent(async, controller);
        expect(controller.mixer.activePads, isEmpty);
        expect(
          controller.automationStatus,
          SoundboardAutomationStatus.waitingInterval,
        );

        async.elapse(const Duration(minutes: 5));
        async.flushMicrotasks();
        expect(controller.automationPlayingPad?.id, 'pad2');

        _dispose(async, controller);
      });
    });

    test('sin pads seleccionados o asignados no arranca', () {
      fakeAsync((async) {
        final controller = _controller(
          async,
          _data(selected: {'pad9'}, assigned: {'pad1'}),
        );
        controller.setLive(true);
        async.flushMicrotasks();

        expect(controller.automationStatus, SoundboardAutomationStatus.paused);
        expect(controller.automationPlayingPad, isNull);
        expect(controller.mixer.activePads, isEmpty);

        _dispose(async, controller);
      });
    });

    test('salir y volver a entrar reinicia desde el primer pad', () {
      fakeAsync((async) {
        final controller = _controller(async, _data());
        controller.setLive(true);
        async.flushMicrotasks();
        _finishCurrent(async, controller);
        async.elapse(const Duration(minutes: 5));
        async.flushMicrotasks();
        expect(controller.automationPlayingPad?.id, 'pad2');

        controller.setLive(false);
        async.flushMicrotasks();
        expect(
          controller.automationStatus,
          SoundboardAutomationStatus.waitingForAir,
        );
        expect(controller.mixer.activePads, isEmpty);

        controller.setLive(true);
        async.flushMicrotasks();
        expect(controller.automationPlayingPad?.id, 'pad1');

        _dispose(async, controller);
      });
    });

    test('DETENER TODO frena la secuencia hasta un nuevo directo', () {
      fakeAsync((async) {
        final controller = _controller(async, _data());
        controller.setLive(true);
        async.flushMicrotasks();
        _finishCurrent(async, controller);
        expect(
          controller.automationStatus,
          SoundboardAutomationStatus.waitingInterval,
        );

        controller.stopAll();
        async.flushMicrotasks();
        expect(controller.automationStatus, SoundboardAutomationStatus.paused);
        expect(controller.automationSequenceActive, isFalse);

        // Aunque pase el intervalo, no se reprograma.
        async.elapse(const Duration(minutes: 30));
        async.flushMicrotasks();
        expect(controller.automationPlayingPad, isNull);
        expect(controller.mixer.activePads, isEmpty);

        // Un nuevo directo vuelve a arrancar desde el principio.
        controller.setLive(false);
        async.flushMicrotasks();
        expect(
          controller.automationStatus,
          SoundboardAutomationStatus.waitingForAir,
        );
        controller.setLive(true);
        async.flushMicrotasks();
        expect(controller.automationPlayingPad?.id, 'pad1');

        _dispose(async, controller);
      });
    });

    test('pausar y reactivar la automatizacion', () {
      fakeAsync((async) {
        final controller = _controller(async, _data());
        controller.setLive(true);
        async.flushMicrotasks();
        expect(controller.automationPlayingPad?.id, 'pad1');

        controller.setAutomationEnabled(false);
        async.flushMicrotasks();
        expect(controller.automationStatus, SoundboardAutomationStatus.paused);
        expect(controller.mixer.activePads, isEmpty);

        async.elapse(const Duration(minutes: 10));
        async.flushMicrotasks();
        expect(controller.automationPlayingPad, isNull);

        controller.setAutomationEnabled(true);
        async.flushMicrotasks();
        expect(controller.automationPlayingPad?.id, 'pad1');

        _dispose(async, controller);
      });
    });

    test(
      'el modo aleatorio usa un ciclo completo y no repite de inmediato',
      () {
        fakeAsync((async) {
          final controller = _controller(
            async,
            _data(order: SoundboardAutoOrder.random),
            random: math.Random(3),
            clip: _clip(frames: 441),
          );
          controller.setLive(true);
          async.flushMicrotasks();

          final played = <String>[];
          for (var i = 0; i < 8; i++) {
            final pad = controller.automationPlayingPad;
            expect(pad, isNotNull);
            played.add(pad!.id);
            _finishCurrent(async, controller);
            async.elapse(const Duration(minutes: 5));
            async.flushMicrotasks();
          }
          // Cada bloque de tres contiene los tres pads.
          for (var i = 0; i + 2 < played.length; i += 3) {
            expect(played.sublist(i, i + 3).toSet(), {'pad1', 'pad2', 'pad3'});
          }
          for (var i = 1; i < played.length; i++) {
            expect(played[i], isNot(played[i - 1]));
          }

          _dispose(async, controller);
        });
      },
    );

    test('cambiar la seleccion mientras espera usa la nueva lista', () {
      fakeAsync((async) {
        final controller = _controller(
          async,
          _data(selected: {'pad1', 'pad2'}),
        );
        controller.setLive(true);
        async.flushMicrotasks();
        _finishCurrent(async, controller);

        controller.setAutomationPadSelected('pad2', false);
        controller.setAutomationPadSelected('pad3', true);
        async.flushMicrotasks();
        expect(controller.automationEligiblePads.map((p) => p.id), [
          'pad1',
          'pad3',
        ]);

        // Al cambiar la seleccion el ciclo se rearma: pad1 vuelve primero y
        // pad3 entra en la vuelta siguiente; pad2 ya no aparece.
        async.elapse(const Duration(minutes: 5));
        async.flushMicrotasks();
        expect(controller.automationPlayingPad?.id, 'pad1');
        _finishCurrent(async, controller);
        async.elapse(const Duration(minutes: 5));
        async.flushMicrotasks();
        expect(controller.automationPlayingPad?.id, 'pad3');

        _dispose(async, controller);
      });
    });
  });

  group('Pantalla', () {
    for (final size in const [Size(960, 640), Size(400, 800)]) {
      testWidgets('el panel de automatizacion se ve sin desbordes en '
          '${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final data = _data(assigned: {'pad1'}, selected: {'pad1'});
        final controller = SoundboardController(store: _MemoryStore(data));
        addTearDown(controller.dispose);
        await controller.init();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(),
            home: Scaffold(
              backgroundColor: AppColors.background,
              body: SoundboardScreen(
                controller: controller,
                live: false,
                onMessage: (_, {bool isError = false}) {},
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Automatización'), findsOneWidget);
        expect(find.text('Esperando al aire'), findsOneWidget);
        expect(find.text('Intervalo entre pads'), findsOneWidget);
        expect(find.text('Secuencial'), findsOneWidget);
        expect(find.text('Aleatorio'), findsOneWidget);
        expect(find.text('Activar automatización'), findsOneWidget);
        expect(find.byType(Checkbox), findsNWidgets(8));

        final boxes = tester
            .widgetList<Checkbox>(find.byType(Checkbox))
            .toList();
        // Solo el pad asignado se puede marcar.
        expect(boxes.first.onChanged, isNotNull);
        expect(boxes.skip(1).every((box) => box.onChanged == null), isTrue);
        expect(boxes.first.value, isTrue);
        expect(tester.takeException(), isNull);

        // Deja que el guardado diferido se complete.
        await tester.pump(const Duration(milliseconds: 350));
      });
    }
  });
}
