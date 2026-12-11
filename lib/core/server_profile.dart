/// Perfiles de servidor de streaming: el corazon del "Modo B" (multi-emisora).
///
/// Cada usuario guarda aqui las credenciales de **su** servidor. La app no
/// depende de ningun backend propio: el audio sale de la PC del DJ directo al
/// servidor de su emisora.
library;

/// Protocolo de ingesta soportado.
///
/// - [icecast2]: HTTP `PUT` con autenticacion basica al mount (Icecast 2,
///   AzuraCast, Zeno.fm y casi todo hosting moderno).
/// - [shoutcast1]: handshake con la contrasena como usuario y `#1` como
///   password; los oyentes se redirigen a un puerto +1.
/// - [shoutcast2]: handshake v2 con usuario/password reales y `sid`.
enum ServerProtocol { icecast2, shoutcast1, shoutcast2 }

extension ServerProtocolInfo on ServerProtocol {
  String get id => switch (this) {
    ServerProtocol.icecast2 => 'icecast2',
    ServerProtocol.shoutcast1 => 'shoutcast1',
    ServerProtocol.shoutcast2 => 'shoutcast2',
  };

  String get label => switch (this) {
    ServerProtocol.icecast2 => 'Icecast2',
    ServerProtocol.shoutcast1 => 'Shoutcast v1',
    ServerProtocol.shoutcast2 => 'Shoutcast v2',
  };

  String get shortLabel => switch (this) {
    ServerProtocol.icecast2 => 'Icecast2',
    ServerProtocol.shoutcast1 => 'Shoutcast v1',
    ServerProtocol.shoutcast2 => 'Shoutcast v2',
  };

  static ServerProtocol fromId(String? value) {
    for (final p in ServerProtocol.values) {
      if (p.id == value) return p;
    }
    return ServerProtocol.icecast2;
  }
}

/// Codec de salida del streaming (y de la grabacion).
enum AudioCodec {
  mp3(
    id: 'mp3',
    label: 'MP3',
    mimeType: 'audio/mpeg',
    fileExtension: 'mp3',
    encoder: 'libmp3lame',
    bitrateOptions: [64, 96, 128, 160, 192, 256, 320],
  ),
  aac(
    id: 'aac',
    label: 'AAC-LC',
    mimeType: 'audio/aac',
    fileExtension: 'aac',
    encoder: 'aac',
    bitrateOptions: [48, 64, 96, 128, 160, 192, 256],
  ),
  aacPlus(
    id: 'aac_plus',
    label: 'AAC+ (HE-AAC)',
    mimeType: 'audio/aacp',
    fileExtension: 'aac',
    encoder: 'libfdk_aac',
    bitrateOptions: [24, 32, 48, 64, 80, 96, 128],
  );

  const AudioCodec({
    required this.id,
    required this.label,
    required this.mimeType,
    required this.fileExtension,
    required this.encoder,
    required this.bitrateOptions,
  });

  final String id;
  final String label;
  final String mimeType;
  final String fileExtension;

  /// Nombre del encoder de FFmpeg que hay que comprobar/declarar.
  final String encoder;
  final List<int> bitrateOptions;

  static AudioCodec fromId(String? value) {
    for (final codec in AudioCodec.values) {
      if (codec.id == value) return codec;
    }
    return AudioCodec.mp3;
  }

  bool get isAac => this != AudioCodec.mp3;
}

/// Configuracion de audio del perfil.
class AudioSettings {
  const AudioSettings({
    this.codec = AudioCodec.mp3,
    this.bitrateKbps = 128,
    this.sampleRate = 44100,
    this.channels = 2,
    this.recordingCodec,
    this.recordingBitrateKbps,
  });

  final AudioCodec codec;

  /// Tasa de bits del streaming, en kbps.
  final int bitrateKbps;
  final int sampleRate;

  /// 1 = mono, 2 = estereo.
  final int channels;

  /// Codec de la grabacion local de esta emisora.
  ///
  /// `null` significa "el mismo que el stream": asi los perfiles guardados por
  /// versiones anteriores, que no tenian este campo, siguen grabando con el
  /// codec y el bitrate que ya usaban.
  final AudioCodec? recordingCodec;

  /// Bitrate de la grabacion local, en kbps. `null` = el del stream.
  final int? recordingBitrateKbps;

  /// Codec efectivo de la grabacion (propio o heredado del stream).
  AudioCodec get effectiveRecordingCodec => recordingCodec ?? codec;

  /// Bitrate efectivo de la grabacion (propio o heredado del stream).
  int get effectiveRecordingBitrateKbps => recordingBitrateKbps ?? bitrateKbps;

  /// `true` si la emisora usa la calidad del stream tal cual.
  ///
  /// Es el caso de los perfiles viejos y el valor por defecto del editor.
  bool get usesStreamRecordingQuality =>
      recordingCodec == null && recordingBitrateKbps == null;

  static const List<int> bitrateOptions = [64, 96, 128, 160, 192, 256, 320];
  static const List<int> sampleRateOptions = [22050, 32000, 44100, 48000];

  AudioSettings copyWith({
    AudioCodec? codec,
    int? bitrateKbps,
    int? sampleRate,
    int? channels,
    AudioCodec? recordingCodec,
    int? recordingBitrateKbps,
    bool inheritStreamQuality = false,
  }) => AudioSettings(
    codec: codec ?? this.codec,
    bitrateKbps: bitrateKbps ?? this.bitrateKbps,
    sampleRate: sampleRate ?? this.sampleRate,
    channels: channels ?? this.channels,
    recordingCodec: inheritStreamQuality
        ? null
        : (recordingCodec ?? this.recordingCodec),
    recordingBitrateKbps: inheritStreamQuality
        ? null
        : (recordingBitrateKbps ?? this.recordingBitrateKbps),
  );

  Map<String, dynamic> toJson() => {
    'codec': codec.id,
    'bitrateKbps': bitrateKbps,
    'sampleRate': sampleRate,
    'channels': channels,
    // Solo se guardan cuando la emisora tiene una calidad propia. Si faltan,
    // el perfil hereda la del stream (compatibilidad con versiones viejas).
    if (recordingCodec != null) 'recordingCodec': recordingCodec!.id,
    if (recordingBitrateKbps != null)
      'recordingBitrateKbps': recordingBitrateKbps,
  };

  factory AudioSettings.fromJson(Map<String, dynamic> json) {
    final codec = AudioCodec.fromId(json['codec'] as String?);
    final bitrate = (json['bitrateKbps'] as num?)?.toInt() ?? 128;
    final rawRecording = json['recordingCodec'] as String?;
    final recordingCodec = rawRecording == null || rawRecording.isEmpty
        ? null
        : AudioCodec.fromId(rawRecording);
    var recordingBitrate = (json['recordingBitrateKbps'] as num?)?.toInt();
    if (recordingCodec != null) {
      // Un bitrate guardado fuera de las opciones del codec (por ejemplo, tras
      // editar el JSON a mano) se corrige al valor tipico mas cercano.
      if (recordingBitrate == null ||
          !recordingCodec.bitrateOptions.contains(recordingBitrate)) {
        recordingBitrate = recordingCodec.bitrateOptions.contains(128)
            ? 128
            : recordingCodec.bitrateOptions.first;
      }
    } else {
      // Sin codec de grabacion no se guarda un bitrate suelto: se hereda.
      recordingBitrate = null;
    }
    return AudioSettings(
      codec: codec,
      bitrateKbps: bitrate,
      sampleRate: (json['sampleRate'] as num?)?.toInt() ?? 44100,
      channels: (json['channels'] as num?)?.toInt() ?? 2,
      recordingCodec: recordingCodec,
      recordingBitrateKbps: recordingBitrate,
    );
  }
}

/// Un perfil de emisora: a donde y como se transmite.
///
/// La contrasena **no** se serializa aqui. Se guarda cifrada aparte y se
/// inyecta en [password] al cargar; ver `secret_store.dart`.
class ServerProfile {
  ServerProfile({
    required this.id,
    required this.name,
    required this.host,
    this.port = 8000,
    this.mount = '/stream',
    this.username = 'source',
    this.password = '',
    this.protocol = ServerProtocol.icecast2,
    this.useTls = false,
    this.allowBadCertificate = false,
    this.publicUrl = '',
    this.stationName = '',
    this.genre = '',
    this.description = '',
    this.audio = const AudioSettings(),
    this.inputDeviceId = '',
    this.gainDb = 0.0,
    this.autoReconnect = true,
    this.recordLocally = false,
    this.recordDirectory = '',
    this.adminUsername = '',
    this.adminPassword = '',
  });

  /// Identificador estable del perfil. No cambia al editar.
  String id;
  String name;
  String host;
  int port;
  String mount;
  String username;
  String password;
  ServerProtocol protocol;
  bool useTls;

  /// Acepta certificados TLS que no validan (autofirmados, cadena incompleta).
  ///
  /// Muchas emisoras pequenas publican por HTTPS con un certificado
  /// autofirmado. Rechazarlo impide emitir aunque el DJ confie en ese servidor,
  /// asi que se permite activarlo **por emisora** y nunca de forma global.
  /// La interfaz lo advierte: al aceptarlo, un atacante en la red podria
  /// hacerse pasar por el servidor.
  bool allowBadCertificate;

  /// URL publica de escucha, para el boton "abrir mi radio".
  String publicUrl;

  /// Metadatos que se anuncian al servidor al conectar.
  String stationName;
  String genre;
  String description;

  AudioSettings audio;

  /// Identificador del dispositivo de entrada.
  ///
  /// Windows: nombre dshow. Linux: fuente de PulseAudio/PipeWire o PCM de ALSA.
  /// Vacio = el primero disponible (o `default`).
  String inputDeviceId;

  /// Ganancia de entrada en dB, para igualar el nivel del microfono.
  ///
  /// Se guarda por perfil porque cada emisora puede usar un equipo distinto:
  /// un locutor que sale desde su casa con otro microfono necesita otro ajuste.
  /// Rango util: -12 a +12 dB. Se aplica como filtro en FFmpeg, asi que un
  /// valor alto sube el ruido de fondo ademas de la voz.
  double gainDb;

  bool autoReconnect;
  bool recordLocally;
  String recordDirectory;

  /// Credenciales del panel de administracion (Icecast `admin`), opcionales.
  ///
  /// Todavia no se usan: estan previstas para la integracion con la API de
  /// administracion (expulsar a un DJ, consultar quien esta al aire). Se
  /// guardan desde ahora para no perderlas cuando esa fase se implemente.
  String adminUsername;
  String adminPassword;

  /// Puerto base del perfil: el que usan los oyentes y el panel del hosting.
  ///
  /// En Shoutcast la publicacion va al puerto base **+ 1**; ese calculo se
  /// hace en [sourcePort]. La interfaz y la vista del oyente muestran [port].
  int get effectivePort => port;

  /// Puerto TCP donde se publica la fuente.
  ///
  /// SHOUTcast v1 y v2 usan el puerto de servicio = puerto base + 1. BUTT y
  /// los DSP clasicos funcionan asi. Conectar al puerto base hace que el
  /// servidor de oyentes reciba una linea de source y responda
  /// `HTTP 500 Invalid request`, que parece un error de contrasena.
  int get sourcePort => isShoutcast ? port + 1 : port;

  /// Ruta de ingesta HTTP para Icecast: `/mount`.
  String get normalizedMount {
    var m = mount.trim();
    if (m.isEmpty) return '/stream';
    if (!m.startsWith('/')) m = '/$m';
    // Un mount no debe terminar en '/' salvo que sea la raiz.
    if (m.length > 1 && m.endsWith('/')) m = m.substring(0, m.length - 1);
    return m;
  }

  /// El usuario no se usa en Shoutcast: el handshake es solo la contrasena.
  /// Se conserva el campo por compatibilidad con perfiles viejos.
  bool get isShoutcast =>
      protocol == ServerProtocol.shoutcast1 ||
      protocol == ServerProtocol.shoutcast2;

  /// Descripcion corta para la lista de perfiles.
  String get summary {
    final tls = useTls ? 's' : '';
    return 'http$tls://$host:$port$normalizedMount';
  }

  ServerProfile duplicate({String? newId, String? newName}) {
    final copy = ServerProfile(
      id: newId ?? id,
      name: newName ?? '$name (copia)',
      host: host,
      port: port,
      mount: mount,
      username: username,
      password: password,
      protocol: protocol,
      useTls: useTls,
      allowBadCertificate: allowBadCertificate,
      publicUrl: publicUrl,
      stationName: stationName,
      genre: genre,
      description: description,
      audio: audio,
      inputDeviceId: inputDeviceId,
      gainDb: gainDb,
      autoReconnect: autoReconnect,
      recordLocally: recordLocally,
      recordDirectory: recordDirectory,
      adminUsername: adminUsername,
      adminPassword: adminPassword,
    );
    return copy;
  }

  /// Serializa **sin** secretos: las contrasenas van al almacen cifrado.
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'host': host,
    'port': port,
    'mount': mount,
    'username': username,
    'protocol': protocol.id,
    'useTls': useTls,
    'allowBadCertificate': allowBadCertificate,
    'publicUrl': publicUrl,
    'stationName': stationName,
    'genre': genre,
    'description': description,
    'audio': audio.toJson(),
    'inputDeviceId': inputDeviceId,
    'gainDb': gainDb,
    'autoReconnect': autoReconnect,
    'recordLocally': recordLocally,
    'recordDirectory': recordDirectory,
    'adminUsername': adminUsername,
  };

  factory ServerProfile.fromJson(Map<String, dynamic> json) => ServerProfile(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? 'Emisora',
    host: json['host'] as String? ?? '',
    port: (json['port'] as num?)?.toInt() ?? 8000,
    mount: json['mount'] as String? ?? '/stream',
    username: json['username'] as String? ?? 'source',
    protocol: ServerProtocolInfo.fromId(json['protocol'] as String?),
    useTls: json['useTls'] as bool? ?? false,
    allowBadCertificate: json['allowBadCertificate'] as bool? ?? false,
    publicUrl: json['publicUrl'] as String? ?? '',
    stationName: json['stationName'] as String? ?? '',
    genre: json['genre'] as String? ?? '',
    description: json['description'] as String? ?? '',
    audio: AudioSettings.fromJson(
      (json['audio'] as Map?)?.cast<String, dynamic>() ?? const {},
    ),
    inputDeviceId: json['inputDeviceId'] as String? ?? '',
    gainDb: (json['gainDb'] as num?)?.toDouble() ?? 0.0,
    autoReconnect: json['autoReconnect'] as bool? ?? true,
    recordLocally: json['recordLocally'] as bool? ?? false,
    recordDirectory: json['recordDirectory'] as String? ?? '',
    adminUsername: json['adminUsername'] as String? ?? '',
  );

  /// Validacion previa al guardado. Devuelve la lista de problemas; vacia = OK.
  ///
  /// [requirePassword] se desactiva al importar un perfil exportado: ese archivo
  /// nunca lleva la contrasena (es deliberado), asi que exigirla haria que la
  /// importacion fallara siempre. En ese caso se guarda el resto y se le pide al
  /// DJ que escriba la clave.
  List<String> validate({bool requirePassword = true}) {
    final problems = <String>[];
    if (name.trim().isEmpty) {
      problems.add('El nombre del perfil es obligatorio');
    }
    if (host.trim().isEmpty) problems.add('El servidor (host) es obligatorio');
    if (port <= 0 || port > 65535) {
      problems.add('El puerto debe estar entre 1 y 65535');
    } else if (isShoutcast && port >= 65535) {
      problems.add(
        'En Shoutcast el puerto de publicacion es el puerto base + 1; '
        'elegi un puerto menor a 65535.',
      );
    }
    // El usuario nunca bloquea el guardado: en Shoutcast v1 se ignora, en v2
    // y en Icecast se usa `source` cuando queda vacio. Cada protocolo resuelve
    // ese valor al conectar (ver los clientes de red).
    if (requirePassword && password.isEmpty) {
      problems.add('La contrasena es obligatoria');
    }
    if (!audio.codec.bitrateOptions.contains(audio.bitrateKbps)) {
      problems.add(
        '${audio.codec.label} admite estos bitrates: '
        '${audio.codec.bitrateOptions.join(', ')} kbps',
      );
    }
    final recordingCodec = audio.effectiveRecordingCodec;
    if (!recordingCodec.bitrateOptions.contains(
      audio.effectiveRecordingBitrateKbps,
    )) {
      problems.add(
        'La grabacion con ${recordingCodec.label} admite estos bitrates: '
        '${recordingCodec.bitrateOptions.join(', ')} kbps',
      );
    }
    if (protocol == ServerProtocol.shoutcast1 &&
        audio.codec != AudioCodec.mp3) {
      problems.add(
        'Shoutcast v1 solo transporta MP3. Elegi MP3 o cambia a Shoutcast v2.',
      );
    }
    if (gainDb < -24 || gainDb > 24) {
      problems.add(
        'La ganancia debe estar entre -24 y +24 dB '
        '(un valor mayor solo amplifica el ruido de fondo)',
      );
    }
    return problems;
  }
}
