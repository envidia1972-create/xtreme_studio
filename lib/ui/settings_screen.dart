import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/audio/ffmpeg_capture.dart';
import '../core/diagnostic_log.dart';
import '../core/profile_store.dart';
import '../core/update/update_controller.dart';
import 'theme.dart';

/// Ajustes: FFmpeg, dispositivo de entrada y grabacion local.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.settings,
    required this.devices,
    required this.captureBackend,
    required this.ffmpegPath,
    required this.onChanged,
    required this.onRefreshDevices,
    required this.onMessage,
    this.aacFfmpegReady = false,
    this.onRefreshAac,
    this.update,
    this.onSupport,
  });

  final AppSettings settings;
  final List<InputDevice> devices;

  /// Capturador que el motor va a usar. Se muestra en el comando de FFmpeg para
  /// que el diagnostico coincida con lo que de verdad se ejecuta.
  final CaptureBackend? captureBackend;

  final String ffmpegPath;
  final Future<void> Function(AppSettings settings) onChanged;
  final Future<void> Function() onRefreshDevices;
  final void Function(String message, {bool isError}) onMessage;

  /// La carpeta fija existe y su FFmpeg reporta `libfdk_aac`.
  ///
  /// AAC+ solo se ofrece con esta condicion; la UI lo muestra para que el DJ
  /// sepa por que no puede elegirlo.
  final bool aacFfmpegReady;

  /// Vuelve a revisar la carpeta fija (por ejemplo despues de copiar ahi una
  /// build nonfree) sin tocar la ruta normal del usuario.
  final Future<void> Function()? onRefreshAac;

  /// Controlador opcional de actualizaciones. Se omite en las pruebas de
  /// layout para no depender de la red.
  final UpdateController? update;

  /// Abre la pagina de donaciones del proyecto. Se omite en las pruebas de
  /// layout y en contextos donde no se quiere mostrar la invitacion.
  final VoidCallback? onSupport;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _ffmpegController;
  late TextEditingController _recordDirController;
  String _ffmpegVersion = '';
  bool _probing = false;

  @override
  void initState() {
    super.initState();
    _ffmpegController = TextEditingController(text: widget.settings.ffmpegPath);
    _recordDirController = TextEditingController(
      text: widget.settings.recordDirectory,
    );
    _readVersion();
  }

  @override
  void dispose() {
    _ffmpegController.dispose();
    _recordDirController.dispose();
    super.dispose();
  }

  Future<void> _readVersion() async {
    if (widget.ffmpegPath.isEmpty) return;
    final v = await FfmpegLocator(widget.ffmpegPath).version();
    if (!mounted) return;
    setState(() => _ffmpegVersion = v);
  }

  /// Prueba una ruta concreta de FFmpeg antes de guardarla, para no dejar la
  /// app en un estado donde no puede emitir.
  Future<void> _useFfmpegPath(String path) async {
    // La carpeta fija se reserva para AAC+: guardarla como ruta normal haria
    // que MP3/AAC-LC usaran el binario nonfree y que se perdiera la ruta que
    // el usuario tenia configurada.
    if (ProfileStore.isAacFfmpegPath(path)) {
      widget.onMessage(
        'Esa es la carpeta fija de AAC+. La app la usa sola para las emisoras '
        'AAC+; la ruta normal debe ser el FFmpeg estandar.',
        isError: true,
      );
      return;
    }
    setState(() => _probing = true);
    final locator = FfmpegLocator(path);
    final available = locator.isAvailable;
    final version = available ? await locator.version() : '';
    if (!mounted) return;
    setState(() {
      _probing = false;
      _ffmpegVersion = version;
    });

    if (!available) {
      widget.onMessage(
        'No se encontro un ejecutable en esa ruta',
        isError: true,
      );
      return;
    }

    final settings = widget.settings..ffmpegPath = path;
    await widget.onChanged(settings);
    await widget.onRefreshDevices();
    widget.onMessage('FFmpeg listo');
  }

  Future<void> _autodetect() async {
    // Autodetecta el FFmpeg normal: la carpeta fija de AAC+ no debe quedar
    // guardada como ruta normal.
    final found = await ProfileStore.findNormalFfmpeg('');
    if (!mounted) return;
    if (found.isEmpty) {
      widget.onMessage(
        'No se encontro FFmpeg automaticamente. Descargalo y pega la ruta '
        'completa a ${Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg'}.',
        isError: true,
      );
      return;
    }
    _ffmpegController.text = found;
    await _useFfmpegPath(found);
  }

  /// Abre la carpeta fija donde debe vivir el FFmpeg con AAC+.
  Future<void> _openAacFolder() async {
    final dir = await ProfileStore.ensureAacFfmpegDirectory();
    try {
      if (Platform.isWindows) {
        await Process.run('explorer.exe', [dir.path]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [dir.path]);
      } else {
        await Process.run('xdg-open', [dir.path]);
      }
    } catch (e) {
      widget.onMessage('No se pudo abrir la carpeta: $e', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Ajustes',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 18),

          // --- FFmpeg ---
          _card(
            title: 'Motor de audio (FFmpeg)',
            subtitle:
                'Xtreme Studio Cast usa FFmpeg para capturar el audio del equipo y '
                'codificarlo en MP3, AAC-LC o AAC+. Es la unica pieza externa '
                'que necesita.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ffmpegController,
                        decoration: InputDecoration(
                          labelText: Platform.isWindows
                              ? 'Ruta normal a ffmpeg.exe'
                              : 'Ruta normal a ffmpeg',
                          helperText:
                              'Para MP3 y AAC-LC. AAC+ usa la carpeta fija de '
                              'abajo.',
                          hintText: Platform.isWindows
                              ? r'C:\ffmpeg\bin\ffmpeg.exe'
                              : '/usr/bin/ffmpeg',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton(
                      onPressed: _probing
                          ? null
                          : () => _useFfmpegPath(_ffmpegController.text.trim()),
                      child: _probing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Comprobar'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _autodetect,
                      child: const Text('Autodetectar'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (widget.ffmpegPath.isEmpty)
                  const _StatusLine(
                    ok: false,
                    text:
                        'Sin FFmpeg normal no se puede emitir en MP3/AAC-LC. '
                        'Descargalo de ffmpeg.org y pega la ruta completa.',
                  )
                else
                  _StatusLine(
                    ok: true,
                    text: _ffmpegVersion.isEmpty
                        ? 'FFmpeg normal detectado en ${widget.ffmpegPath}'
                        : 'FFmpeg normal: $_ffmpegVersion',
                  ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceAlt.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Carpeta fija para AAC+',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'AAC+ usa siempre el FFmpeg de esta carpeta, sin cambiar '
                        'la ruta normal de arriba. MP3 y AAC-LC siguen usando el '
                        'FFmpeg normal. Si usas una build con libfdk_aac, '
                        'guardala aca: queda fuera del portable y sobrevive a '
                        'las actualizaciones:',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 11.5,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 7),
                      SelectableText(
                        ProfileStore.aacFfmpegPath,
                        style: AppTheme.mono.copyWith(
                          fontSize: 10.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 9),
                      _StatusLine(
                        ok: widget.aacFfmpegReady,
                        text: widget.aacFfmpegReady
                            ? 'FFmpeg con libfdk_aac detectado: AAC+ disponible.'
                            : 'No se detecto un FFmpeg con libfdk_aac: AAC+ no '
                                  'se puede elegir.',
                      ),
                      const SizedBox(height: 9),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _openAacFolder,
                            icon: const Icon(Icons.folder_open, size: 16),
                            label: const Text('Abrir carpeta'),
                          ),
                          if (widget.onRefreshAac != null)
                            TextButton.icon(
                              onPressed: () => widget.onRefreshAac!(),
                              icon: const Icon(Icons.refresh, size: 16),
                              label: const Text('Comprobar'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // --- Dispositivo de entrada ---
          _card(
            title: 'Entrada de audio',
            subtitle:
                'Elegi el microfono, la consola o el dispositivo de captura que '
                'usaras para salir al aire. La app no abre ninguna entrada '
                'hasta que elijas una.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: widget.devices.isEmpty
                          ? const Text(
                              'No se detectaron dispositivos de entrada. '
                              'Verifica FFmpeg y que el microfono este conectado.',
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 12.5,
                              ),
                            )
                          : Text(
                              Platform.isWindows
                                  ? 'Estos son los dispositivos que reporta '
                                        'Windows (incluye microfonos y capturas '
                                        'del sistema como Stereo Mix o CABLE '
                                        'Output):'
                                  : 'Estos son todos los dispositivos que '
                                        'reporta Linux: fuentes de '
                                        'PulseAudio/PipeWire (incluidos los '
                                        'monitores) y PCM de ALSA. El monitor '
                                        'captura lo que suena en el equipo:',
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12.5,
                                height: 1.4,
                              ),
                            ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: widget.onRefreshDevices,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Buscar de nuevo'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                RadioGroup<String>(
                  groupValue: _selectedDeviceKey(),
                  onChanged: (value) {
                    if (value == null) return;
                    for (final d in widget.devices) {
                      if (d.selectionKey == value) {
                        _selectDevice(d);
                        break;
                      }
                    }
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final d in widget.devices)
                        RadioListTile<String>(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: d.selectionKey,
                          activeColor: AppColors.accent,
                          title: Text(
                            d.name,
                            style: const TextStyle(fontSize: 13),
                          ),
                          // El backend viaja con el dispositivo: mostrarlo
                          // evita elegir una linea de ALSA creyendo que es de
                          // Pulse (o al reves) y explica el comando de abajo.
                          subtitle: d.backend == null
                              ? null
                              : Text(
                                  d.backend!.label,
                                  style: const TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                        ),
                    ],
                  ),
                ),
                if (widget.devices.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _CommandPreview(
                    deviceName: _selectedDevice()?.id ?? '',
                    backend:
                        _selectedDevice()?.backend ?? widget.captureBackend,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          // --- Grabacion ---
          _card(
            title: 'Grabacion local',
            subtitle:
                'Elige la carpeta donde se guardan las grabaciones. La calidad '
                '(codec y bitrate) se configura por emisora, en '
                'Emisoras > Calidad de grabacion. Se usa tanto para la copia '
                'local cuando estas al aire como para "Grabar sin emitir" en '
                'la pantalla de emision.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: settings.recordLocally,
                  activeThumbColor: AppColors.accent,
                  title: const Text(
                    'Grabar una copia cada vez que estoy al aire',
                    style: TextStyle(fontSize: 13.5),
                  ),
                  subtitle: const Text(
                    'La grabacion manual "Grabar sin emitir" usa esta misma '
                    'carpeta aunque este interruptor este apagado.',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  onChanged: (v) async {
                    settings.recordLocally = v;
                    await widget.onChanged(settings);
                    if (mounted) setState(() {});
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _recordDirController,
                  decoration: InputDecoration(
                    labelText: 'Carpeta de grabaciones',
                    hintText: Platform.isWindows
                        ? r'C:\Users\TuUsuario\Music\XtremeStudio'
                        : '${Platform.environment['HOME'] ?? '~'}/Música/XtremeStudio',
                  ),
                  onSubmitted: (v) async {
                    settings.recordDirectory = v.trim();
                    await widget.onChanged(settings);
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    OutlinedButton(
                      onPressed: () async {
                        settings.recordDirectory = _recordDirController.text
                            .trim();
                        await widget.onChanged(settings);
                        widget.onMessage('Carpeta guardada');
                      },
                      child: const Text('Guardar carpeta'),
                    ),
                    const SizedBox(width: 12),
                    if (settings.recordDirectory.isNotEmpty)
                      Expanded(
                        child: Text(
                          Directory(settings.recordDirectory).existsSync()
                              ? 'Carpeta valida'
                              : 'La carpeta no existe: se creara al grabar',
                          style: TextStyle(
                            fontSize: 12,
                            color:
                                Directory(
                                  settings.recordDirectory,
                                ).existsSync()
                                ? AppColors.live
                                : AppColors.warning,
                          ),
                        ),
                      ),
                  ],
                ),
                if (settings.recordDirectory.trim().isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Sin carpeta configurada no se puede grabar (ni la copia '
                      'al aire ni "Grabar sin emitir").',
                      style: TextStyle(
                        color: AppColors.warning,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // --- Pantalla y suspension ---
          if (Platform.isLinux) ...[
            _card(
              title: 'Pantalla y suspensión',
              subtitle:
                  'En Linux, cuando el escritorio bloquea la pantalla cambia a '
                  'una sesión de bloqueo: el sistema rearma los dispositivos de '
                  'audio y la captura se queda muda aunque la app siga al aire. '
                  'Con esto activo, la app le pide al escritorio que no bloquee '
                  'la pantalla ni suspenda el equipo mientras está emitiendo.',
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: settings.keepAwakeWhileLive,
                activeThumbColor: AppColors.accent,
                title: const Text(
                  'No bloquear la pantalla mientras emito',
                  style: TextStyle(fontSize: 13.5),
                ),
                subtitle: const Text(
                  'Se aplica al instante, aunque ya estés al aire.',
                  style: TextStyle(fontSize: 12),
                ),
                onChanged: (v) async {
                  settings.keepAwakeWhileLive = v;
                  await widget.onChanged(settings);
                  if (mounted) setState(() {});
                },
              ),
            ),
            const SizedBox(height: 16),
          ],

          // --- Registro de diagnostico ---
          _card(
            title: 'Registro de diagnostico',
            subtitle:
                'Si algo no funciona, este archivo tiene el detalle de lo que '
                'intento hacer la app: que dispositivo abrio, con que argumentos '
                'y que respondio el servidor. No contiene contrasenas.',
            child: Row(
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    final path = DiagnosticLog.instance?.file?.path;
                    if (path == null || !File(path).existsSync()) {
                      widget.onMessage(
                        'Todavia no hay registro. Intenta salir al aire una vez '
                        'y volve a mirar.',
                        isError: true,
                      );
                      return;
                    }
                    // Se abre el gestor de archivos con el registro a la vista.
                    // En Windows conviene seleccionar el archivo; en Linux y
                    // macOS basta con abrir la carpeta que lo contiene.
                    try {
                      if (Platform.isWindows) {
                        await Process.run('explorer.exe', ['/select,', path]);
                      } else if (Platform.isMacOS) {
                        await Process.run('open', ['-R', path]);
                      } else {
                        await Process.run('xdg-open', [File(path).parent.path]);
                      }
                    } catch (e) {
                      widget.onMessage(
                        'No se pudo abrir el registro: $e',
                        isError: true,
                      );
                    }
                  },
                  icon: const Icon(Icons.folder_open, size: 18),
                  label: const Text('Abrir el registro'),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: SelectableText(
                    DiagnosticLog.instance?.file?.path ?? '(sin registro)',
                    style: AppTheme.mono.copyWith(
                      fontSize: 11,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (widget.update != null) ...[
            const SizedBox(height: 16),
            _card(
              title: 'Actualizaciones',
              subtitle:
                  'La app comprueba si hay una version nueva al arrancar y '
                  'cada seis horas. La descarga se verifica con SHA-256.',
              child: AnimatedBuilder(
                animation: widget.update!,
                builder: (context, _) {
                  final update = widget.update!;
                  final phase = update.phase;
                  final status = switch (phase) {
                    UpdatePhase.available =>
                      'Nueva version ${update.info?.displayVersion ?? ''} disponible.',
                    UpdatePhase.downloading =>
                      'Descargando... ${(update.progress * 100).round()}%',
                    UpdatePhase.installing => 'Instalando...',
                    UpdatePhase.upToDate => 'Estas al dia.',
                    UpdatePhase.error =>
                      update.error ?? 'No se pudo comprobar.',
                    UpdatePhase.checking => 'Comprobando...',
                    UpdatePhase.idle => 'Comprobacion automatica activa.',
                  };
                  return Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Version actual: v${update.currentVersion}',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              status,
                              style: TextStyle(
                                color: phase == UpdatePhase.error
                                    ? AppColors.warning
                                    : AppColors.textMuted,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: update.isBusy ? null : () => update.check(),
                        icon: const Icon(Icons.refresh, size: 17),
                        label: const Text('Buscar ahora'),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
          if (widget.onSupport != null) ...[
            const SizedBox(height: 16),
            _supportCard(),
          ],
          const SizedBox(height: 16),

          // --- Informacion ---
          _card(
            title: 'Privacidad y seguridad',
            subtitle: '',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _Bullet(
                  'El audio va directo de tu equipo al servidor de tu '
                  'emisora. No pasa por ningun servidor intermedio ni se '
                  'almacena en la nube.',
                ),
                if (Platform.isWindows)
                  const _Bullet(
                    'Las contrasenas se cifran con la proteccion de tu '
                    'usuario de Windows (DPAPI). Copiar el archivo a otra PC '
                    'no revela nada.',
                  )
                else
                  const _Bullet(
                    'Las contrasenas se guardan en un archivo privado '
                    'con permisos 0600 (solo tu usuario). Linux no ofrece '
                    'DPAPI, asi que no hay cifrado adicional: la proteccion '
                    'depende de los permisos del sistema de archivos.',
                  ),
                const _Bullet(
                  'Al compartir un perfil, la contrasena nunca se '
                  'incluye: solo los datos del servidor.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Invitacion a sostener el proyecto. Va en Ajustes, no interrumpe la
  /// emision y no se repite como popup: quien la ve es porque entro a
  /// configurar la app.
  Widget _supportCard() {
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: AppColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: AppColors.onAir.withValues(alpha: 0.35)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.onAir.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(
                      Icons.favorite_rounded,
                      color: AppColors.onAir,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 11),
                  const Text(
                    'Apoya el proyecto',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Xtreme Studio Cast es gratis, sin anuncios y sin cuentas. Detras no '
                'hay una empresa: hay horas de desarrollo, pruebas en Windows y '
                'Linux y builds que se publican para que las uses.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Si la app te sirve para salir al aire, tu aporte ayuda a '
                'mantenerla independiente y a que siga creciendo. Cada '
                'donacion, grande o chica, cuenta. Tambien podes ayudar '
                'compartiendola con otra radio o reportando un error.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.onAir,
                  foregroundColor: Colors.white,
                ),
                onPressed: widget.onSupport,
                icon: const Icon(Icons.favorite_rounded, size: 17),
                label: const Text('Donar con PayPal'),
              ),
              const SizedBox(height: 9),
              const Text(
                'Se abre en tu navegador. La app no cobra nada ni pide datos '
                'de pago.',
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Dispositivo guardado, buscando por `id` (la seleccion persistida).
  ///
  /// Linux puede listar el mismo `id` como fuente de Pulse y como PCM de ALSA;
  /// se toma la primera coincidencia (Pulse se lista primero), que es la misma
  /// que resuelve el motor a partir de la lista.
  InputDevice? _selectedDevice() {
    final saved = widget.settings.lastDeviceId;
    if (saved.isEmpty) return null;
    for (final d in widget.devices) {
      if (d.id == saved) return d;
    }
    return null;
  }

  /// Clave unica del dispositivo elegido para los widgets de radio.
  String _selectedDeviceKey() => _selectedDevice()?.selectionKey ?? '';

  Future<void> _selectDevice(InputDevice device) async {
    widget.settings.lastDeviceId = device.id;
    await widget.onChanged(widget.settings);
    if (mounted) setState(() {});
  }

  Widget _card({
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    // Material (no un Container con color): asi los ListTile y RadioListTile
    // de la tarjeta tienen un Material real donde pintar el toque. Con un
    // DecoratedBox intermedio el efecto se pierde y Flutter lo denuncia.
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: AppColors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12.5,
                    height: 1.45,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// Muestra el comando exacto que la app le pasa a FFmpeg, para diagnostico.
///
/// Usa los valores tipicos de emision (128 kbps, 44.1 kHz, estereo) porque la
/// forma del comando es identica para cualquier calidad: lo que interesa es ver
/// el dispositivo, el capturador y las tuberias.
///
/// Ahora hay dos procesos: uno captura el microfono y otro codifica. Se
/// muestran los dos porque, si algo falla, el DJ necesita saber cual pegar en
/// una consola para ver el error real.
class _CommandPreview extends StatefulWidget {
  const _CommandPreview({required this.deviceName, required this.backend});

  final String deviceName;
  final CaptureBackend? backend;

  @override
  State<_CommandPreview> createState() => _CommandPreviewState();
}

class _CommandPreviewState extends State<_CommandPreview> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    if (widget.deviceName.trim().isEmpty) {
      return const Text(
        'Elegi una entrada de audio para ver el comando de captura.',
        style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
      );
    }
    final args = CaptureArgs(
      deviceName: widget.deviceName,
      sampleRate: 44100,
      channels: 2,
      backend: widget.backend,
    );
    const encoder = EncoderArgs(
      bitrateKbps: 128,
      sampleRate: 44100,
      channels: 2,
    );
    final commands =
        'CAPTURA (microfono -> PCM):\n${args.preview()}\n\n'
        'CODIFICADOR (PCM -> MP3):\n${encoder.preview()}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          onPressed: () => setState(() => _open = !_open),
          icon: Icon(_open ? Icons.expand_less : Icons.expand_more, size: 18),
          label: const Text('Ver el comando de FFmpeg (para diagnosticar)'),
        ),
        if (_open) ...[
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            child: SelectableText(
              commands,
              style: AppTheme.mono.copyWith(
                fontSize: 11,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: commands));
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Comando copiado')),
                  );
                },
                icon: const Icon(Icons.copy_outlined, size: 18),
                label: const Text('Copiar comando'),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Pegalos en una consola para ver el error exacto si no captura '
                  'audio o no codifica.',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.ok, required this.text});

  final bool ok;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = ok ? AppColors.live : AppColors.warning;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          ok ? Icons.check_circle_outline : Icons.warning_amber_outlined,
          size: 16,
          color: color,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: TextStyle(color: color, fontSize: 12)),
        ),
      ],
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 5, right: 8),
            child: Icon(Icons.circle, size: 6, color: AppColors.textMuted),
          ),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
