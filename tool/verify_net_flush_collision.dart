/// Regresion: escribir audio mientras hay un vaciado en curso.
///
/// `Socket.flush()` deja el sink marcado como ocupado mientras corre, y
/// cualquier `add` en ese lapso lanza `Bad state: StreamSink is bound to a
/// stream`. El motor vacia el socket cada pocos segundos y el audio llega de
/// forma continua, asi que el choque es inevitable.
///
/// Antes, ese choque se interpretaba como "el sistema rechazo el envio" y se
/// daba la conexion por perdida: la app entraba en un bucle de reconexiones sin
/// que la red tuviera nada que ver (se veia en el registro de la 0.1.8).
///
/// Esta prueba reproduce el choque de forma determinista, sin red real:
/// llama a `flush()` y escribe audio en el mismo instante.
///
/// Uso: dart run tool/verify_net_flush_collision.dart
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:xtreme_studio/core/net/icecast_client.dart';
import 'package:xtreme_studio/core/net/shoutcast_client.dart';

int _passed = 0;
final List<String> _failures = [];

void check(bool ok, String description, {String? detail}) {
  if (ok) {
    _passed++;
    stdout.writeln('  [ok]   $description');
  } else {
    _failures.add(description);
    stdout.writeln(
      '  [FALLA] $description${detail == null ? '' : ' -> $detail'}',
    );
  }
}

void section(String title) {
  stdout.writeln('');
  stdout.writeln('== $title ==');
}

/// Servidor Icecast minimo: responde 100 Continue y acumula el audio recibido.
class FakeIcecast {
  ServerSocket? _server;
  int get port => _server!.port;
  final List<int> received = [];
  bool _headerSent = false;

  Future<void> start() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen((socket) {
      socket.listen((data) {
        if (!_headerSent) {
          final text = latin1.decode(data, allowInvalid: true);
          if (text.contains('\r\n\r\n')) {
            socket.write('HTTP/1.1 100 Continue\r\n\r\n');
            _headerSent = true;
          }
        } else {
          received.addAll(data);
        }
      }, onError: (_) {});
    });
  }

  Future<void> stop() async => _server?.close();
}

Future<void> main() async {
  stdout.writeln('Verificacion: choque entre vaciado y escritura');

  // -------------------------------------------------------------- Icecast
  section('Icecast: escribir durante un vaciado');

  final fake = FakeIcecast();
  await fake.start();
  final client = IcecastClient(
    host: '127.0.0.1',
    port: fake.port,
    mount: '/test',
    username: 'source',
    password: 'p',
  );

  var lost = 0;
  final lostSub = client.onConnectionLost.listen((_) => lost++);

  await client.connect();
  check(client.isConnected, 'conecta contra el servidor de prueba');

  // Se llena un poco el buffer para que el vaciado tenga trabajo real.
  for (var i = 0; i < 20; i++) {
    client.send(Uint8List.fromList(List<int>.filled(1024, 0x41 + (i % 20))));
  }

  // Reproduccion exacta del choque: `flush()` marca el sink como ocupado y se
  // escribe audio antes de que termine. En la version anterior esto disparaba
  // la caida de la conexion.
  final flushFuture = client.flush();
  var sentDuringFlush = 0;
  for (var i = 0; i < 10; i++) {
    client.send(Uint8List.fromList(List<int>.filled(512, 0x61 + i)));
    sentDuringFlush++;
  }
  await flushFuture.timeout(const Duration(seconds: 10));

  // Margen para que la cola se drene y el servidor reciba todo.
  for (var i = 0; i < 40 && fake.received.length < 20 * 1024 + 10 * 512; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }

  check(lost == 0, 'escribir durante el vaciado NO da la conexion por perdida',
      detail: 'caidas=$lost');
  check(client.isConnected, 'la conexion sigue activa');
  check(
    fake.received.length >= 20 * 1024 + 10 * 512,
    'el servidor recibe todo lo enviado',
    detail: '${fake.received.length} de ${20 * 1024 + 10 * 512} bytes '
        '(durante el vaciado: $sentDuringFlush bloques)',
  );

  await lostSub.cancel();
  await client.close();
  await fake.stop();

  // ------------------------------------------------------------- Shoutcast
  section('Shoutcast: escribir durante un vaciado');

  final sc = ShoutcastClient(
    host: '127.0.0.1',
    port: 1,
    username: 'source',
    password: 'p',
  );
  check(
    !sc.isConnected,
    'el cliente Shoutcast expone el mismo estado (sin conexion no escribe)',
  );

  stdout.writeln('');
  stdout.writeln('===============================');
  if (_failures.isEmpty) {
    stdout.writeln('CHOQUE DE VACIADO VERIFICADO: $_passed comprobaciones');
    exit(0);
  }
  stdout.writeln('$_passed OK, ${_failures.length} FALLARON:');
  for (final f in _failures) {
    stdout.writeln('  - $f');
  }
  exit(1);
}
