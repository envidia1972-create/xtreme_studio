import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/audio/broadcast_engine.dart';
import 'core/audio/ffmpeg_capture.dart';
import 'core/diagnostic_log.dart';
import 'core/donation.dart';
import 'core/net/stream_health.dart';
import 'core/profile_store.dart';
import 'core/server_profile.dart';
import 'core/soundboard_controller.dart';
import 'core/soundboard_store.dart';
import 'core/update/update_controller.dart';
import 'ui/broadcast_screen.dart';
import 'ui/profiles_screen.dart';
import 'ui/settings_screen.dart';
import 'ui/soundboard_screen.dart';
import 'ui/update_banner.dart';
import 'ui/theme.dart';

void main() {
  runApp(const XtremeStudioApp());
}

/// Aplicacion Xtreme Studio Cast: consola de emision multi-emisora.
class XtremeStudioApp extends StatelessWidget {
  const XtremeStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Xtreme Studio Cast',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(),
      home: const StudioHome(),
    );
  }
}

/// Estado global de la aplicacion mientras esta abierta.
///
/// Se usa un `ChangeNotifier` simple en lugar de una libreria de estado: la
/// app tiene un unico modelo de datos y evita una dependencia mas.
class StudioHome extends StatefulWidget {
  const StudioHome({super.key});

  @override
  State<StudioHome> createState() => _StudioHomeState();
}

class _StudioHomeState extends State<StudioHome> {
  final ProfileStore _store = ProfileStore();
  late final SoundboardController _soundboard;
  late final UpdateController _update;

  List<ServerProfile> _profiles = [];
  AppSettings _settings = AppSettings();
  ServerProfile? _activeProfile;

  BroadcastEngine? _engine;
  StreamSubscription<BroadcastSnapshot>? _snapshotSub;
  StreamSubscription<LogEntry>? _logSub;

  /// Monitor de senal: comprueba, como lo haria un oyente, que el servidor
  /// este sirviendo el mount. Cubre el caso en que nuestra conexion sigue viva
  /// pero nadie puede escuchar.
  StreamHealthMonitor? _signalMonitor;
  Timer? _signalTimer;
  Timer? _signalInitialCheck;
  SignalCheck? _signalCheck;
  String? _lastSignalWarning;

  BroadcastSnapshot _snapshot = const BroadcastSnapshot(
    state: BroadcastState.idle,
    peakDb: -60,
    rmsDb: -60,
    secondsOnAir: 0,
    bytesSent: 0,
    reconnectAttempt: 0,
  );
  final List<LogEntry> _log = [];

  /// Ultimo titulo escrito por el DJ. Se conserva aunque todavia no este al
  /// aire, para enviarlo al servidor en cuanto la conexion se establece.
  String _pendingTrack = '';

  List<InputDevice> _devices = [];
  CaptureBackend? _captureBackend;
  Set<AudioCodec> _availableCodecs = const {AudioCodec.mp3};

  /// Ruta de FFmpeg **efectiva** para el perfil activo. Es la que reciben la
  /// captura, el motor y el soundboard: la carpeta fija si el codec es AAC+,
  /// o el FFmpeg normal para MP3/AAC-LC. Nunca se guarda en
  /// `settings.ffmpegPath`.
  String _ffmpegPath = '';

  /// FFmpeg normal (el que el usuario eligio en Ajustes o se autodetecto).
  String _normalFfmpegPath = '';
  Set<AudioCodec> _normalCodecs = const {AudioCodec.mp3};
  Set<AudioCodec> _aacCodecs = const {};

  /// FFmpeg efectivo para la **grabacion** de la emisora activa.
  ///
  /// La calidad de grabacion puede diferir de la del stream: si graba AAC+ usa
  /// la carpeta fija y, si graba MP3/AAC-LC, el FFmpeg normal. Vacio = no se
  /// puede grabar con esa calidad.
  String _recordingFfmpegPath = '';

  /// La carpeta fija existe y su binario reporta `libfdk_aac`.
  bool _aacFfmpegUsable = false;
  bool _loading = true;
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    _soundboard = SoundboardController(
      store: SoundboardStore(_store.base),
      backend: CaptureBackend.forPlatform(),
    );
    _update = UpdateController();
    HardwareKeyboard.instance.addHandler(_handleSoundboardKey);
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    // El registro se abre antes que nada: si algo falla al arrancar, queda
    // escrito. Nunca impide que la app funcione (si no se puede escribir, se
    // desactiva en silencio).
    await DiagnosticLog.open();
    DiagnosticLog.instance?.write('app', 'iniciando Xtreme Studio Cast');

    await _soundboard.init();
    final settings = await _store.loadSettings();
    final profiles = await _store.load();

    // Versiones anteriores guardaban en `settings.ffmpegPath` la ruta fija de
    // AAC+ al arrancar. Eso hacia que MP3/AAC-LC usaran el binario nonfree y
    // que no hubiera forma de volver al FFmpeg normal. Se corrige una vez: la
    // ruta normal vuelve a ser la del FFmpeg estandar y la carpeta fija queda
    // reservada para los perfiles AAC+.
    if (settings.ffmpegPath.isNotEmpty &&
        ProfileStore.isAacFfmpegPath(settings.ffmpegPath)) {
      final normal = await ProfileStore.findNormalFfmpeg('');
      settings.ffmpegPath = normal;
      await _store.saveSettings(settings);
      DiagnosticLog.instance?.write(
        'app',
        'ruta normal corregida: la carpeta fija de AAC+ ya no se guarda como '
            'FFmpeg normal (normal="${normal.isEmpty ? "(no encontrado)" : normal}")',
      );
    }

    // Si no hay perfiles, se ofrece crear el primero en lugar de mostrar una
    // pantalla vacia sin explicacion.
    ServerProfile? active;
    if (profiles.isNotEmpty) {
      active = profiles.firstWhere(
        (p) => p.id == settings.lastProfileId,
        orElse: () => profiles.first,
      );
    }

    DiagnosticLog.instance?.write(
      'app',
      'arranque: emisoras=${profiles.length} '
          'dispositivo_guardado="${settings.lastDeviceId}"',
    );

    if (!mounted) return;
    setState(() {
      _settings = settings;
      _profiles = profiles;
      _activeProfile = active;
    });

    // Detecta el FFmpeg normal, la carpeta fija y los codecs de cada uno, y
    // deja la ruta efectiva del perfil activo ya resuelta.
    await _refreshFfmpegRouting(
      active: active,
      redetectNormal: true,
      redetectAac: true,
    );
    if (!mounted) return;
    setState(() => _loading = false);

    if (_ffmpegPath.isNotEmpty || _normalFfmpegPath.isNotEmpty) {
      await refreshDevices();
    }
    // Reparacion de datos: versiones anteriores guardaban el nombre del
    // dispositivo mal codificado (`Mezcla estÃ©reo` en lugar de `Mezcla estéreo`)
    // y ese nombre ya no existe en el sistema, asi que la captura fallaba sin
    // explicacion.
    final repaired = repairDeviceName(settings.lastDeviceId);
    if (repaired != settings.lastDeviceId) {
      DiagnosticLog.instance?.write(
        'audio',
        'nombre de dispositivo guardado corrupto: "${settings.lastDeviceId}" '
            '-> corregido a "$repaired"',
      );
      settings.lastDeviceId = repaired;
      await _store.saveSettings(settings);
    }

    // Si el dispositivo guardado ya no existe entre los detectados, se borra
    // para que el DJ tenga que elegir uno de la lista real en lugar de arrastrar
    // un nombre invalido.
    if (_devices.isNotEmpty &&
        settings.lastDeviceId.isNotEmpty &&
        !_devices.any((d) => d.id == settings.lastDeviceId)) {
      DiagnosticLog.instance?.write(
        'audio',
        'el dispositivo guardado "${settings.lastDeviceId}" ya no esta '
            'disponible entre los ${_devices.length} detectados: se pedira '
            'elegir de nuevo',
      );
      settings.lastDeviceId = '';
      await _store.saveSettings(settings);
    }

    // La actualizacion se comprueba despues de que la app ya esta usable; no
    // bloquea el arranque ni la captura.
    _update.startAutoCheck();
  }

  /// Recalcula el FFmpeg normal, la carpeta fija y los codecs disponibles.
  ///
  /// [active] decide la ruta efectiva: AAC+ -> carpeta fija; MP3/AAC-LC ->
  /// `_normalFfmpegPath`. La ruta normal del usuario nunca se reemplaza por la
  /// fija: solo se usa para los codecs que no son AAC+.
  Future<void> _refreshFfmpegRouting({
    required ServerProfile? active,
    bool redetectNormal = false,
    bool redetectAac = true,
  }) async {
    if (redetectNormal) {
      _normalFfmpegPath = await ProfileStore.findNormalFfmpeg(
        _settings.ffmpegPath,
      );
      _normalCodecs = _normalFfmpegPath.isEmpty
          ? const {AudioCodec.mp3}
          : await FfmpegLocator(_normalFfmpegPath).availableCodecs();
    }

    if (redetectAac) {
      final fixed = ProfileStore.aacFfmpegPath;
      final exists = File(fixed).existsSync();
      _aacCodecs = exists
          ? await FfmpegLocator(fixed).availableCodecs()
          : const <AudioCodec>{};
      // AAC+ solo cuenta si el binario fijo reporta libfdk_aac: una build
      // comun en esa carpeta no debe habilitar una promesa que fallara al
      // codificar.
      _aacFfmpegUsable = exists && _aacCodecs.contains(AudioCodec.aacPlus);
    }

    final codecs = ProfileStore.availableCodecsFor(
      normalCodecs: _normalCodecs,
      fixedCodecs: _aacCodecs,
      fixedAacPlus: _aacFfmpegUsable,
    );
    final effective = ProfileStore.resolveFfmpegForCodec(
      codec: active?.audio.codec ?? AudioCodec.mp3,
      normalPath: _normalFfmpegPath,
      aacPath: ProfileStore.aacFfmpegPath,
      aacAvailable: _aacFfmpegUsable,
    );
    // La grabacion puede tener otro codec (y por lo tanto otro FFmpeg): se
    // resuelve por separado para que el motor no codifique con el binario
    // equivocado.
    final recordingEffective = ProfileStore.resolveFfmpegForCodec(
      codec: active?.audio.effectiveRecordingCodec ?? AudioCodec.mp3,
      normalPath: _normalFfmpegPath,
      aacPath: ProfileStore.aacFfmpegPath,
      aacAvailable: _aacFfmpegUsable,
    );

    if (!mounted) return;
    setState(() {
      _availableCodecs = codecs;
      _ffmpegPath = effective;
      _recordingFfmpegPath = recordingEffective;
    });
    await _configureSoundboard(active);

    DiagnosticLog.instance?.write(
      'app',
      'audio: codec=${active?.audio.codec.label ?? "(sin emisora)"} '
          'ffmpeg_normal="${_normalFfmpegPath.isEmpty ? "(no encontrado)" : _normalFfmpegPath}" '
          'ffmpeg_efectivo="${effective.isEmpty ? "(no encontrado)" : effective}" '
          'grabacion=${active?.audio.effectiveRecordingCodec.label ?? "(sin emisora)"} '
          'ffmpeg_grabacion="${recordingEffective.isEmpty ? "(no encontrado)" : recordingEffective}" '
          'aac+_disponible=$_aacFfmpegUsable',
    );
  }

  /// Deja el soundboard/cue con la misma ruta que la emision cuando hay una.
  ///
  /// Si un perfil AAC+ no tiene su FFmpeg fijo, la emision se bloquea en
  /// [_goLive]; para el soundboard se conserva el FFmpeg normal, que no
  /// interviene en el stream ni hace pasar AAC+ por valido.
  Future<void> _configureSoundboard(
    ServerProfile? active, {
    CaptureBackend? backend,
  }) {
    final path = _ffmpegPath.isNotEmpty ? _ffmpegPath : _normalFfmpegPath;
    return _soundboard.configure(
      ffmpegPath: path,
      // El soundboard captura con el mismo backend que la entrada elegida: en
      // Linux puede ser ALSA aunque el capturador global sea Pulse.
      backend:
          _chosenDeviceBackend() ??
          backend ??
          _captureBackend ??
          CaptureBackend.forPlatform(),
      sampleRate: active?.audio.sampleRate ?? 44100,
      channels: active?.audio.channels ?? 2,
    );
  }

  /// Relee la lista de dispositivos de entrada.
  Future<void> refreshDevices() async {
    // Para listar dispositivos alcanza el FFmpeg normal aunque el perfil
    // activo sea AAC+ y su carpeta fija falte: asi el DJ puede seguir
    // eligiendo entrada aunque la emision este bloqueada.
    final discoveryPath = _ffmpegPath.isNotEmpty
        ? _ffmpegPath
        : _normalFfmpegPath;
    if (discoveryPath.isEmpty) return;
    final locator = FfmpegLocator(discoveryPath);
    // El capturador se decide con la build real de FFmpeg y con el servidor de
    // audio que este corriendo (PulseAudio/PipeWire o ALSA). No se asume por
    // sistema operativo.
    final backend = await locator.resolveBackend();
    final devices = await locator.listAudioDevices(backend: backend);
    DiagnosticLog.instance?.write(
      'audio',
      'capturador=${backend.label}; dispositivos detectados: ${devices.length}'
          '${devices.isEmpty ? "" : " -> ${devices.map((d) => d.name).join(" | ")}"}',
    );

    if (!mounted) return;
    setState(() {
      _devices = devices;
      _captureBackend = backend;
    });
    unawaited(_configureSoundboard(_activeProfile, backend: backend));

    // Se limpia el dispositivo guardado si no esta entre los reales.
    await _clearStaleDeviceSelection();
    await _startPreview();
  }

  /// Dispositivo que se usara para monitorear o salir al aire.
  ///
  /// Solo cuenta una eleccion explicita: el microfono asignado a la emisora o
  /// el elegido en Ajustes. Si no hay ninguno, no se abre ninguna entrada.
  String _chosenDeviceId() {
    final profile = _activeProfile;
    final saved = profile?.inputDeviceId.isNotEmpty == true
        ? profile!.inputDeviceId
        : _settings.lastDeviceId;
    if (saved.isNotEmpty) return repairDeviceName(saved);
    // Sin eleccion explicita no se abre ninguna entrada: el DJ tiene que
    // elegirla en Ajustes. Asi la app no activa un microfono por su cuenta.
    return '';
  }

  /// Backend del dispositivo elegido, si la lista lo conoce.
  ///
  /// Linux mezcla fuentes de Pulse y PCM de ALSA: el motor tiene que abrir la
  /// entrada con el capturador de **ese** dispositivo. Cuando no hay dato (el
  /// dispositivo desaparecio o es el `default` historico) se devuelve `null` y
  /// el motor usa el capturador global.
  CaptureBackend? _chosenDeviceBackend() {
    final id = _chosenDeviceId();
    if (id.isEmpty) return null;
    for (final device in _devices) {
      if (device.id == id) return device.backend;
    }
    return null;
  }

  /// Crea el motor si hace falta y lo deja capturando para el vumetro.
  ///
  /// El motor es el unico dueno del microfono: fuera del aire solo mide, y al
  /// entrar al aire reutiliza exactamente la misma captura. De ahi que el
  /// vumetro sea uno solo y que mover la ganancia no corte nada.
  Future<BroadcastEngine?> _prepareEngine() async {
    final profile = _activeProfile;
    if (profile == null || _ffmpegPath.isEmpty) return null;

    final device = _chosenDeviceId();
    if (device.isEmpty) {
      // Sin una entrada elegida no se abre el microfono por defecto: el DJ
      // tiene que elegirla en Ajustes.
      await _disposeEngine();
      return null;
    }
    final backend = _captureBackend;
    final deviceBackend = _chosenDeviceBackend();
    var engine = _engine;

    final reusable =
        engine != null &&
        identical(engine.profile, profile) &&
        engine.deviceName == device &&
        engine.captureBackend == backend &&
        engine.deviceBackend == deviceBackend &&
        engine.ffmpegPath == _ffmpegPath;

    if (!reusable) {
      await _disposeEngine();
      if (!mounted) return null;

      engine = BroadcastEngine(
        profile: profile,
        ffmpegPath: _ffmpegPath,
        gainDb: profile.gainDb,
        deviceName: device,
        captureBackend: backend,
        deviceBackend: deviceBackend,
        recordingFfmpegPath: _recordingFfmpegPath,
        soundboard: _soundboard.mixer,
        // La grabacion es un ajuste global de la app (Ajustes), no del perfil.
        recordLocally: _settings.recordLocally,
        recordDirectory: _settings.recordDirectory,
        // Evita que el bloqueo de pantalla corte el audio de la emision.
        keepScreenAwake: _settings.keepAwakeWhileLive,
      );
      _log.clear();
      _attachEngine(engine);
      setState(() => _engine = engine);
    } else {
      // El perfil y los ajustes pueden cambiar sin que haga falta reabrir el
      // microfono (por ejemplo, la ganancia, la carpeta o la calidad de
      // grabacion).
      if (engine.gainDb != profile.gainDb) {
        await engine.setGain(profile.gainDb);
      }
      engine.recordLocally = _settings.recordLocally;
      engine.recordDirectory = _settings.recordDirectory;
      engine.recordingFfmpegPath = _recordingFfmpegPath;
      engine.keepScreenAwake = _settings.keepAwakeWhileLive;
    }
    return engine;
  }

  void _attachEngine(BroadcastEngine engine) {
    _snapshotSub = engine.snapshots.listen((s) {
      if (!mounted) return;
      setState(() => _snapshot = s);
      _reactToCaptureFailure(s);
    });
    _logSub = engine.logs.listen((entry) {
      if (!mounted) return;
      setState(() {
        _log.insert(0, entry);
        if (_log.length > 300) _log.removeLast();
      });
    });
  }

  /// Arranca (o mantiene) la captura que alimenta el vumetro fuera del aire.
  Future<void> _startPreview() async {
    if (_ffmpegPath.isEmpty) return;
    if (_snapshot.state == BroadcastState.live ||
        _snapshot.state == BroadcastState.starting ||
        _snapshot.state == BroadcastState.reconnecting) {
      return;
    }

    final engine = await _prepareEngine();
    if (engine == null || !mounted) return;

    final ok = await engine.startPreview();
    if (!ok && mounted) {
      final message =
          engine.snapshot.lastError ?? 'No se pudo monitorear la entrada';
      DiagnosticLog.instance?.write('audio', message);
      _logSignal(message, 'warn');
    }
  }

  /// Borra el dispositivo guardado si ya no existe en el sistema.
  Future<void> _clearStaleDeviceSelection() async {
    final saved = _settings.lastDeviceId;
    if (saved.isEmpty || _devices.isEmpty) return;
    if (_devices.any((d) => d.id == saved)) return;

    DiagnosticLog.instance?.write(
      'audio',
      'el dispositivo guardado "$saved" no esta entre los detectados: '
          'se descarta para no intentar abrir uno inexistente',
    );
    setState(() => _settings.lastDeviceId = '');
    await _store.saveSettings(_settings);
  }

  /// Persiste la seleccion de emisora y los ajustes.
  ///
  /// No se vuelven a guardar todos los perfiles: `ProfilesScreen` ya guarda el
  /// que cambio. Reescribirlos todos obligaba a descifrar y volver a cifrar cada
  /// contrasena en cada cambio, y si alguna no se podia descifrar se borraba su
  /// archivo de secreto.
  Future<void> _saveProfiles() async {
    await _store.saveSettings(_settings);
  }

  Future<void> _saveSettings() async {
    await _store.saveSettings(_settings);
    // La ruta normal puede haber cambiado: se vuelve a detectar y se recalcula
    // la ruta efectiva del perfil activo (sin pisar la ruta del usuario con la
    // carpeta fija de AAC+).
    await _refreshFfmpegRouting(
      active: _activeProfile,
      redetectNormal: true,
      redetectAac: true,
    );
    await refreshDevices();
  }

  /// Entra al aire con el perfil activo.
  Future<void> _goLive() async {
    final profile = _activeProfile;
    if (profile == null) {
      _showMessage('Primero agrega y elegi una emisora');
      return;
    }
    // "Solo grabar" y "al aire" son excluyentes. El boton ya esta deshabilitado
    // en esa pantalla; el motor tambien lo rechaza, pero se avisa aca para que
    // el DJ sepa que hacer.
    if (_snapshot.soloRecording || _engine?.isSoloRecording == true) {
      _showMessage(
        'Estas grabando sin emitir. Detene la grabacion antes de salir al aire.',
        isError: true,
      );
      return;
    }
    final problems = profile.validate();
    if (problems.isNotEmpty) {
      _showMessage(problems.first);
      return;
    }

    // Se vuelve a resolver la ruta justo antes de emitir: el binario fijo pudo
    // desaparecer (o cambiar) desde el arranque, y un perfil AAC+ guardado no
    // debe caer en silencio al FFmpeg normal.
    await _refreshFfmpegRouting(
      active: profile,
      redetectNormal:
          _normalFfmpegPath.isEmpty || !File(_normalFfmpegPath).existsSync(),
      redetectAac: profile.audio.codec == AudioCodec.aacPlus,
    );

    if (profile.audio.codec == AudioCodec.aacPlus && !_aacFfmpegUsable) {
      _showMessage(
        '${profile.audio.codec.label} usa el FFmpeg fijo de '
        '${ProfileStore.aacFfmpegPath}, pero ahi no hay un binario con '
        'libfdk_aac. Copia una build nonfree en esa carpeta o elegi MP3/AAC-LC '
        'en la emisora. No se usara el FFmpeg normal para AAC+.',
        isError: true,
      );
      return;
    }
    if (_ffmpegPath.isEmpty) {
      _showMessage(
        'No se encontro FFmpeg. Indica la ruta del ejecutable en Ajustes.',
      );
      return;
    }
    if (!_availableCodecs.contains(profile.audio.codec)) {
      _showMessage(
        'El FFmpeg instalado no puede codificar ${profile.audio.codec.label}. '
        'Elegi otro codec en la emisora o instala una build con '
        '${profile.audio.codec.encoder}.',
        isError: true,
      );
      return;
    }
    // La copia local puede tener otra calidad. Si el codec elegido no existe en
    // el FFmpeg que le corresponde, se avisa; salir al aire no se bloquea
    // porque el stream debe poder seguir sin la copia local.
    final recordingCodec = profile.audio.effectiveRecordingCodec;
    if (_settings.recordLocally &&
        _settings.recordDirectory.trim().isNotEmpty &&
        !_availableCodecs.contains(recordingCodec)) {
      _showMessage(
        'La grabacion local usa ${recordingCodec.label}, que este FFmpeg no '
        'puede codificar: se emitira sin copia en disco. Cambia la calidad de '
        'grabacion en la emisora o instala una build con '
        '${recordingCodec.encoder}.',
        isError: true,
      );
    }
    if (_chosenDeviceId().isEmpty) {
      _showMessage(
        'Elegi un dispositivo de entrada en Ajustes antes de salir al aire.',
        isError: true,
      );
      return;
    }

    // Cada intento de salir al aire puede volver a necesitar el aviso por falta
    // de dispositivo: si no se reinicia, solo se mostraria la primera vez.
    _deviceRecoveryShown = false;

    // Si ya hay una emision en curso no se hace nada.
    if (_snapshot.isLive ||
        _snapshot.state == BroadcastState.starting ||
        _snapshot.state == BroadcastState.reconnecting) {
      return;
    }

    // El motor (y su captura) se crea una sola vez y se reutiliza: entrar al
    // aire engancha el codificador a la captura que ya mueve el vumetro.
    final engine = await _prepareEngine();
    if (engine == null) return;

    // El dispositivo elegido puede haber desaparecido (microfono desconectado,
    // cascos cambiados). Si se pasa un nombre que ya no existe, FFmpeg falla y
    // el DJ veria "no captura audio" sin saber por que: mejor decirlo claro.
    // Orden de preferencia: el microfono asignado a esta emisora, luego el
    // elegido en Ajustes y, por ultimo, el primero disponible. Asi una radio
    // concreta puede usar su propio equipo sin cambiar el ajuste global.
    final chosen = _chosenDeviceId();

    if (_devices.isNotEmpty && chosen.isNotEmpty) {
      // Se repara por si quedo un nombre mal codificado de una version anterior.
      final fixed = repairDeviceName(chosen);
      final stillThere =
          _devices.any((d) => d.id == chosen) ||
          _devices.any((d) => d.id == fixed);
      if (!stillThere) {
        _showMessage(
          'El dispositivo de audio "$chosen" ya no esta disponible. '
          'Elegi otro en Ajustes o conectalo de nuevo.',
          isError: true,
        );
        return;
      }
    }

    final ok = await engine.goLive();
    if (ok) {
      _soundboard.setLive(true);
      // El "suena ahora" escrito antes de salir al aire se instala ahora.
      if (_pendingTrack.isNotEmpty) await engine.setTrack(_pendingTrack);
      if (!mounted) return;
      _startSignalMonitoring(profile);
      return;
    }

    // El mount ya tiene otro DJ. Antes de desplazarlo se pregunta: en una
    // emisora donde varios locutores comparten clave, entrar sin avisar deja
    // al otro fuera del aire sin enterarse.
    if (mounted &&
        BroadcastEngine.isMountOccupiedError(engine.lastConnectStatusCode)) {
      final confirmed = await _confirmDisplaceOtherDj(profile);
      if (confirmed) {
        final forced = await engine.goLive(force: true);
        if (forced) {
          _soundboard.setLive(true);
          if (_pendingTrack.isNotEmpty) await engine.setTrack(_pendingTrack);
          if (mounted) _startSignalMonitoring(profile);
          return;
        }
        if (mounted) {
          _showMessage(
            engine.snapshot.lastError ?? 'No se pudo entrar al aire',
            isError: true,
          );
        }
      }
    } else if (mounted) {
      // El motor ya dejo el motivo en el snapshot; se muestra destacado.
      final error = engine.snapshot.lastError;
      if (error != null) _showMessage(error, isError: true);
    }

    // Intento terminado sin emision: el motor sigue vivo para que el vumetro no
    // se apague y el DJ pueda reintentar sin volver a abrir el microfono.
    await _startPreview();
  }

  /// Cancela las escuchas y libera el motor actual.
  Future<void> _disposeEngine() async {
    final engine = _engine;
    _engine = null;
    await _snapshotSub?.cancel();
    _snapshotSub = null;
    await _logSub?.cancel();
    _logSub = null;
    await engine?.dispose();
    if (mounted) {
      setState(
        () => _snapshot = const BroadcastSnapshot(
          state: BroadcastState.idle,
          peakDb: -60,
          rmsDb: -60,
          secondsOnAir: 0,
          bytesSent: 0,
          reconnectAttempt: 0,
        ),
      );
    }
  }

  /// Pregunta si se debe desplazar al DJ que ya ocupa el mount.
  ///
  /// Devuelve `true` solo si el DJ confirma explicitamente. El texto intenta ser
  /// concreto sobre la consecuencia, porque "forzar" no explica nada a quien no
  /// conoce Icecast.
  Future<bool> _confirmDisplaceOtherDj(ServerProfile profile) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.warning),
            SizedBox(width: 10),
            Text('Ese mount ya esta ocupado'),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'El servidor rechazo la conexion porque ya hay una fuente '
                'transmitiendo en ${profile.normalizedMount}. '
                'Puede ser otro locutor de tu emisora.',
                style: const TextStyle(height: 1.45),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.onAirDark.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppColors.onAir.withValues(alpha: 0.5),
                  ),
                ),
                child: const Text(
                  'Si continuas, tu emision reemplaza a la que esta al aire: '
                  'el otro locutor sale sin aviso y sus oyentes pasan a '
                  'escucharte a vos. Coordina antes por telefono o WhatsApp.',
                  style: TextStyle(fontSize: 12.5, height: 1.45),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Mejor no, espero'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.onAir),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('SI, SALIR AL AIRE IGUAL'),
          ),
        ],
      ),
    );
    return result == true;
  }

  /// Arranca la comprobacion periodica de la senal publicada.
  void _startSignalMonitoring(ServerProfile profile) {
    _stopSignalMonitoring();
    _lastSignalWarning = null;
    _signalMonitor = StreamHealthMonitor(profile: profile);
    // Primera comprobacion en cuanto haya un momento: el servidor necesita unos
    // segundos para publicar la fuente recien conectada.
    _signalInitialCheck = Timer(const Duration(seconds: 3), _checkSignal);
    // Y despues cada 30 s, para detectar que el servidor deje de servir el
    // mount aunque nuestra conexion siga en pie.
    _signalTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _checkSignal();
    });
  }

  Future<void> _checkSignal() async {
    final monitor = _signalMonitor;
    if (monitor == null) return;
    final result = await monitor.check();
    if (!mounted) return;
    setState(() => _signalCheck = result);

    // Solo se avisa cuando el estado empeora. Un 404 persistente no debe
    // repetirse cada 30 s y tapar el resto del registro.
    if (result.status.isProblem) {
      if (result.message != _lastSignalWarning) {
        _lastSignalWarning = result.message;
        _logSignal(result.message, 'warn');
      }
    } else {
      _lastSignalWarning = null;
    }
  }

  /// Anade una linea al registro de actividad.
  void _logSignal(String message, String level) {
    if (!mounted) return;
    setState(() {
      _log.insert(0, LogEntry(level, message));
      if (_log.length > 300) _log.removeLast();
    });
  }

  void _stopSignalMonitoring() {
    _signalTimer?.cancel();
    _signalTimer = null;
    _signalInitialCheck?.cancel();
    _signalInitialCheck = null;
    _signalMonitor?.dispose();
    _signalMonitor = null;
    _lastSignalWarning = null;
  }

  /// Sale del aire y vuelve al modo monitor.
  ///
  /// El motor y su captura siguen vivos: el vumetro no se apaga y el proximo
  /// "entrar al aire" engancha el codificador sin reabrir el microfono.
  Future<void> _goOffAir() async {
    _soundboard.setLive(false);
    // Si el motor esta en "Solo grabar", el boton de salir no aplica: se cierra
    // la grabacion y se vuelve al preview.
    if (_snapshot.soloRecording || _engine?.isSoloRecording == true) {
      await _stopSoloRecording();
      return;
    }
    final engine = _engine;
    if (engine == null) return;
    _stopSignalMonitoring();
    await engine.goOffAir();
    if (!mounted) return;
    setState(() => _signalCheck = null);
  }

  /// Graba sin conectarse al servidor, usando la misma captura y el soundboard.
  ///
  /// La carpeta es la de Ajustes. Si no esta configurada no se arranca: un
  /// archivo sin destino seria un fallo silencioso.
  Future<void> _startSoloRecording() async {
    final profile = _activeProfile;
    if (profile == null) {
      _showMessage('Primero agrega y elegi una emisora');
      return;
    }
    if (_settings.recordDirectory.trim().isEmpty) {
      _showMessage(
        'Configura la carpeta de grabaciones en Ajustes antes de grabar sin '
        'emitir.',
        isError: true,
      );
      return;
    }

    // La calidad de grabacion es por emisora y puede usar otro FFmpeg (AAC+
    // vive en la carpeta fija). Se resuelve antes de abrir la captura.
    final recordingCodec = profile.audio.effectiveRecordingCodec;
    await _refreshFfmpegRouting(
      active: profile,
      redetectNormal:
          _normalFfmpegPath.isEmpty || !File(_normalFfmpegPath).existsSync(),
      redetectAac:
          recordingCodec == AudioCodec.aacPlus ||
          profile.audio.codec == AudioCodec.aacPlus,
    );
    if (_recordingFfmpegPath.isEmpty) {
      _showMessage(
        'No hay un FFmpeg disponible para grabar en '
        '${recordingCodec.label}. Revisa la ruta en Ajustes'
        '${recordingCodec == AudioCodec.aacPlus ? ' o copia una build con libfdk_aac en ${ProfileStore.aacFfmpegPath}' : ''}.',
        isError: true,
      );
      return;
    }
    if (!_availableCodecs.contains(recordingCodec)) {
      _showMessage(
        'El FFmpeg instalado no puede codificar ${recordingCodec.label} para '
        'la grabacion. Elegi otro codec en la emisora o instala una build con '
        '${recordingCodec.encoder}.',
        isError: true,
      );
      return;
    }
    if (_chosenDeviceId().isEmpty) {
      _showMessage(
        'Elegi un dispositivo de entrada en Ajustes antes de grabar.',
        isError: true,
      );
      return;
    }

    final engine = await _prepareEngine();
    if (engine == null) {
      _showMessage(
        'No se pudo preparar el motor de audio. Revisa FFmpeg y el '
        'dispositivo de entrada en Ajustes.',
        isError: true,
      );
      return;
    }
    if (engine.snapshot.isLive) {
      _showMessage(
        'Ya estas al aire: usa la grabacion de la emision (Ajustes > '
        'Grabacion local).',
        isError: true,
      );
      return;
    }

    final ok = await engine.startSoloRecording();
    if (!ok && mounted) {
      _showMessage(
        engine.snapshot.lastError ??
            'No se pudo iniciar la grabacion sin emitir.',
        isError: true,
      );
    }
  }

  /// Detiene la grabacion sin emitir y deja el preview normal.
  Future<void> _stopSoloRecording() async {
    final engine = _engine;
    if (engine == null) return;
    await engine.stopSoloRecording();
    if (!mounted) return;
    // La captura sigue viva, pero se asegura que el preview se reenganche si
    // el motor se detuvo por un fallo.
    if (!engine.isCapturing) await _startPreview();
  }

  /// Reacciona cuando la captura se detiene por falta de dispositivo.
  ///
  /// Es el caso de la app abierta antes de conectar el microfono: la lista de
  /// dispositivos quedo vacia y el motor no puede abrir nada. En vez de dejar
  /// al DJ con un mensaje y sin salida, se vuelve a buscar dispositivos y se
  /// avisa que hay que elegir uno.
  void _reactToCaptureFailure(BroadcastSnapshot snapshot) {
    if (snapshot.state != BroadcastState.stopped) return;
    _soundboard.setLive(false);
    final error = snapshot.lastError ?? '';
    if (error.isEmpty) return;
    if (!error.contains('dispositivo')) return;
    if (_deviceRecoveryShown) return;

    _deviceRecoveryShown = true;
    unawaited(_recoverDevices());
  }

  bool _deviceRecoveryShown = false;

  /// Vuelve a buscar dispositivos de entrada y lo informa.
  Future<void> _recoverDevices() async {
    final before = _devices.length;
    await refreshDevices();
    if (!mounted) return;

    final after = _devices.length;
    if (after == 0) {
      _showMessage(
        'No se detecta ningun dispositivo de audio. Conecta un microfono y '
        'pulsa "Buscar de nuevo" en Ajustes.',
        isError: true,
      );
    } else if (after != before) {
      _showMessage(
        'Se encontraron $after dispositivos de audio. Elegi uno en Ajustes y '
        'volve a salir al aire.',
      );
      setState(() => _tabIndex = 2);
    } else {
      _showMessage(
        'El dispositivo de audio no esta disponible. Revisa Ajustes.',
        isError: true,
      );
      setState(() => _tabIndex = 2);
    }
  }

  /// Recuerda el "suena ahora" y lo envia si ya estamos al aire.
  Future<void> _setTrack(String track) async {
    _pendingTrack = track;
    final engine = _engine;
    if (engine == null || !engine.snapshot.isLive) {
      _showMessage('El titulo se enviara al salir al aire');
      return;
    }
    final ok = await engine.setTrack(track);
    if (!mounted) return;
    if (ok) {
      _showMessage('Suena ahora actualizado');
    } else {
      _showMessage('El servidor no acepto el cambio de titulo', isError: true);
    }
  }

  /// Ajusta la ganancia de entrada y la guarda en el perfil activo.
  ///
  /// Se aplica en vivo sobre la misma captura: no reinicia FFmpeg, no corta la
  /// emision y el vumetro refleja el cambio en el siguiente bloque de audio.
  Future<void> _changeGain(double db) async {
    final profile = _activeProfile;
    if (profile == null) return;
    DiagnosticLog.instance?.write(
      'audio',
      'ganancia ajustada a ${db.toStringAsFixed(1)} dB',
    );

    profile.gainDb = db;
    await _store.save(profile);
    if (!mounted) return;

    final engine = _engine;
    if (engine != null) {
      await engine.setGain(db);
      if (!mounted) return;
      if (engine.snapshot.isLive) {
        _showMessage(
          'Ganancia ajustada a ${db >= 0 ? '+' : ''}'
          '${db.toStringAsFixed(1)} dB (sin cortar la emision)',
        );
      }
    }
  }

  /// Abre la pagina de donaciones desde la barra lateral o desde Ajustes.
  Future<void> _openDonation() async {
    final opened = await openDonationPage();
    if (!mounted) return;
    if (!opened) {
      _showMessage(
        'No se pudo abrir el navegador. Visita '
        'paypal.com/donate/?hosted_button_id=URNUVG7CSFFFQ',
        isError: true,
      );
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.onAirDark : null,
        duration: Duration(seconds: isError ? 6 : 3),
      ),
    );
  }

  /// Cierra captura, codificador y soundboard antes de que el actualizador
  /// reemplace los archivos. Sin esto, ffmpeg.exe podria quedar bloqueado.
  Future<void> _prepareForUpdate() async {
    _stopSignalMonitoring();
    await _engine?.dispose();
    _engine = null;
    _soundboard.dispose();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleSoundboardKey);
    _stopSignalMonitoring();
    _snapshotSub?.cancel();
    _logSub?.cancel();
    _engine?.dispose();
    _soundboard.dispose();
    _update.dispose();
    super.dispose();
  }

  static final Map<String, LogicalKeyboardKey> _padKeys = {
    '1': LogicalKeyboardKey.digit1,
    '2': LogicalKeyboardKey.digit2,
    '3': LogicalKeyboardKey.digit3,
    '4': LogicalKeyboardKey.digit4,
    '5': LogicalKeyboardKey.digit5,
    '6': LogicalKeyboardKey.digit6,
    '7': LogicalKeyboardKey.digit7,
    '8': LogicalKeyboardKey.digit8,
    'F1': LogicalKeyboardKey.f1,
    'F2': LogicalKeyboardKey.f2,
    'F3': LogicalKeyboardKey.f3,
    'F4': LogicalKeyboardKey.f4,
    'F5': LogicalKeyboardKey.f5,
    'F6': LogicalKeyboardKey.f6,
    'F7': LogicalKeyboardKey.f7,
    'F8': LogicalKeyboardKey.f8,
  };

  static final Map<String, LogicalKeyboardKey> _numpadKeys = {
    '1': LogicalKeyboardKey.numpad1,
    '2': LogicalKeyboardKey.numpad2,
    '3': LogicalKeyboardKey.numpad3,
    '4': LogicalKeyboardKey.numpad4,
    '5': LogicalKeyboardKey.numpad5,
    '6': LogicalKeyboardKey.numpad6,
    '7': LogicalKeyboardKey.numpad7,
    '8': LogicalKeyboardKey.numpad8,
  };

  bool _isEditingText() {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    if (context.widget is EditableText) return true;
    return context.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// Atajos del soundboard: 1-8, F1-F8 y el teclado numerico.
  ///
  /// Se instala en `HardwareKeyboard` para que funcione en cualquier pantalla
  /// mientras la app tenga el foco. Si el foco esta en un campo de texto se
  /// devuelve `false` y la tecla sigue su curso normal (escribir).
  bool _handleSoundboardKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (_loading || _soundboard.pads.isEmpty) return false;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return false;
    }
    if (_isEditingText()) return false;

    for (final pad in _soundboard.pads) {
      if (!pad.assigned || pad.keyLabel.isEmpty) continue;
      final target = _padKeys[pad.keyLabel.toUpperCase()];
      if (target == null) continue;
      final numpad = _numpadKeys[pad.keyLabel];
      if (event.logicalKey == target ||
          (numpad != null && event.logicalKey == numpad)) {
        unawaited(_soundboard.togglePad(pad));
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final isLive =
        _snapshot.isLive ||
        _snapshot.state == BroadcastState.starting ||
        _snapshot.state == BroadcastState.reconnecting;

    return Scaffold(
      body: Column(
        children: [
          _TopBar(
            profile: _activeProfile,
            snapshot: _snapshot,
            ffmpegReady: _ffmpegPath.isNotEmpty,
          ),
          UpdateBanner(
            controller: _update,
            live: isLive,
            liveNow: () =>
                _snapshot.isLive ||
                _snapshot.state == BroadcastState.starting ||
                _snapshot.state == BroadcastState.reconnecting,
            beforeRestart: _prepareForUpdate,
            onMessage: _showMessage,
          ),
          Expanded(
            child: Row(
              children: [
                _SideNav(
                  index: _tabIndex,
                  locked: isLive,
                  onSelect: (i) => setState(() => _tabIndex = i),
                  onSupport: _openDonation,
                ),
                Expanded(
                  child: IndexedStack(
                    index: _tabIndex,
                    children: [
                      BroadcastScreen(
                        profile: _activeProfile,
                        snapshot: _snapshot,
                        log: _log,
                        devices: _devices,
                        ffmpegReady: _ffmpegPath.isNotEmpty,
                        signalCheck: _signalCheck,
                        onGoLive: _goLive,
                        onGoOffAir: _goOffAir,
                        onTrackChanged: _setTrack,
                        onGainChanged: _changeGain,
                        onOpenProfiles: () => setState(() => _tabIndex = 1),
                        onStartRecording: _startSoloRecording,
                        onStopRecording: _stopSoloRecording,
                      ),
                      ProfilesScreen(
                        profiles: _profiles,
                        activeProfile: _activeProfile,
                        store: _store,
                        devices: _devices,
                        availableCodecs: _availableCodecs,
                        onChanged: (profiles, active) async {
                          setState(() {
                            _profiles = profiles;
                            _activeProfile = active;
                            _settings.lastProfileId = active?.id ?? '';
                          });
                          await _saveProfiles();
                          // Al cambiar de emisora se vuelve a resolver el
                          // FFmpeg: AAC+ usa la carpeta fija y MP3/AAC-LC
                          // regresan al FFmpeg normal del usuario.
                          await _refreshFfmpegRouting(
                            active: active,
                            redetectNormal: false,
                            redetectAac: true,
                          );
                          await _startPreview();
                        },
                        onMessage: _showMessage,
                      ),
                      SettingsScreen(
                        settings: _settings,
                        devices: _devices,
                        captureBackend: _captureBackend,
                        // Ajustes edita y muestra la ruta NORMAL. La carpeta
                        // fija de AAC+ tiene su propio estado en la misma
                        // pantalla y nunca reemplaza este campo.
                        ffmpegPath: _normalFfmpegPath,
                        aacFfmpegReady: _aacFfmpegUsable,
                        onRefreshAac: () => _refreshFfmpegRouting(
                          active: _activeProfile,
                          redetectNormal: false,
                          redetectAac: true,
                        ),
                        onChanged: (s) async {
                          setState(() => _settings = s);
                          // Se aplica al instante si ya se esta al aire.
                          _engine?.keepScreenAwake = s.keepAwakeWhileLive;
                          await _saveSettings();
                        },
                        onRefreshDevices: refreshDevices,
                        onMessage: _showMessage,
                        update: _update,
                        onSupport: _openDonation,
                      ),
                      SoundboardScreen(
                        controller: _soundboard,
                        live: isLive,
                        onMessage: _showMessage,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Barra superior con el estado siempre visible.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.profile,
    required this.snapshot,
    required this.ffmpegReady,
  });

  final ServerProfile? profile;
  final BroadcastSnapshot snapshot;
  final bool ffmpegReady;

  @override
  Widget build(BuildContext context) {
    final status = switch (snapshot.state) {
      BroadcastState.live => (AppColors.live, 'AL AIRE'),
      BroadcastState.starting => (AppColors.warning, 'PREPARANDO'),
      BroadcastState.reconnecting => (AppColors.warning, 'RECONECTANDO'),
      BroadcastState.stopped => (AppColors.onAir, 'DETENIDO'),
      BroadcastState.idle => (AppColors.textMuted, 'FUERA DEL AIRE'),
    };

    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: status.$1,
              shape: BoxShape.circle,
              boxShadow: snapshot.isLive
                  ? [
                      BoxShadow(
                        color: status.$1.withValues(alpha: 0.6),
                        blurRadius: 8,
                        spreadRadius: 2,
                      ),
                    ]
                  : null,
            ),
          ),
          const SizedBox(width: 12),
          const Text(
            'XTREME STUDIO CAST',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
              fontSize: 15,
            ),
          ),
          const SizedBox(width: 10),
          const Text(
            'Modo multi-emisora',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
          const Spacer(),
          if (!ffmpegReady)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              margin: const EdgeInsets.only(right: 12),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.4),
                ),
              ),
              child: const Text(
                'FFmpeg no detectado',
                style: TextStyle(color: AppColors.warning, fontSize: 12),
              ),
            ),
          if (snapshot.soloRecording)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              margin: const EdgeInsets.only(right: 12),
              decoration: BoxDecoration(
                color: AppColors.onAir.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: AppColors.onAir.withValues(alpha: 0.5),
                ),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.fiber_manual_record,
                    size: 12,
                    color: AppColors.onAir,
                  ),
                  SizedBox(width: 5),
                  Text(
                    'GRABANDO SIN EMITIR',
                    style: TextStyle(
                      color: AppColors.onAir,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                ],
              ),
            ),
          if (profile != null)
            Text(
              profile!.name,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: status.$1.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: status.$1.withValues(alpha: 0.5)),
            ),
            child: Text(
              status.$2,
              style: TextStyle(
                color: status.$1,
                fontWeight: FontWeight.w700,
                fontSize: 12,
                letterSpacing: 0.8,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Navegacion lateral. Se bloquea cambiar de seccion mientras se transmite,
/// para que nadie desconfigure la emision por accidente.
class _SideNav extends StatelessWidget {
  const _SideNav({
    required this.index,
    required this.locked,
    required this.onSelect,
    required this.onSupport,
  });

  final int index;
  final bool locked;
  final ValueChanged<int> onSelect;
  final VoidCallback onSupport;

  @override
  Widget build(BuildContext context) {
    final items = <(IconData, String)>[
      (Icons.podcasts, 'Emision'),
      (Icons.dns_outlined, 'Emisoras'),
      (Icons.settings_outlined, 'Ajustes'),
      (Icons.library_music, 'Soundboard'),
    ];

    return Container(
      width: 210,
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          for (var i = 0; i < items.length; i++)
            _NavItem(
              icon: items[i].$1,
              label: items[i].$2,
              selected: index == i,
              enabled: !locked || i == 0 || i == 3,
              onTap: () => onSelect(i),
            ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            child: Material(
              color: AppColors.surfaceAlt.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                onTap: onSupport,
                borderRadius: BorderRadius.circular(10),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  child: Row(
                    children: [
                      Icon(
                        Icons.favorite_rounded,
                        color: AppColors.onAir,
                        size: 18,
                      ),
                      SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Apoyar el proyecto',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(height: 1),
                            Text(
                              'Mantenela gratis',
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text(
              'El audio va directo de tu PC a tu servidor. '
              'Xtreme Studio Cast no lo reenvia ni lo almacena.',
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.surfaceAlt : Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: selected ? AppColors.accent : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: !enabled
                    ? AppColors.textMuted.withValues(alpha: 0.4)
                    : selected
                    ? AppColors.accent
                    : AppColors.textSecondary,
              ),
              const SizedBox(width: 12),
              Text(
                label,
                style: TextStyle(
                  color: !enabled
                      ? AppColors.textMuted.withValues(alpha: 0.4)
                      : selected
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  fontSize: 13.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
