# App: arquitectura y puntos delicados

## Estructura

- `lib/main.dart` — estado global, navegación, atajos, updater y donaciones.
- `lib/core/audio/` — captura, ganancia, mezcla, grabación, FFmpeg.
- `lib/core/update/` — consulta de releases, descarga, SHA-256 e instaladores.
- `lib/core/profile_store.dart` — perfiles, ajustes, rutas de datos.
- `lib/core/soundboard_controller.dart` — pads, cue, mezcla y persistencia.
- `lib/ui/` — pantallas Flutter.
- `linux/runner/`, `windows/runner/` — títulos/ventanas nativas.
- `site/` — web independiente; no se mezcla con el bundle de la app.

## Nombres y datos

- Nombre visible: **Xtreme Studio Cast**.
- Paquete Dart/binario: `xtreme_studio` (no renombrar sin migración completa).
- Windows datos: `%APPDATA%\XtremeStudio`.
- Linux datos: `~/.xtreme_studio`.
- Credenciales: DPAPI en Windows; archivo privado en Linux.
- No se publica el correo de PayPal.

## AAC+ / FFmpeg fijo

El FFmpeg incluido es GPL y no trae `libfdk_aac`. La app busca primero:

```text
Windows: %APPDATA%\XtremeStudio\ffmpeg-aac\ffmpeg.exe
Linux:   ~/.xtreme_studio/ffmpeg-aac/ffmpeg
```

Si existe, `ProfileStore.findFfmpeg` lo usa y `main.dart` guarda esa ruta en
`settings.ffmpegPath`. La carpeta queda fuera del bundle para sobrevivir a las
actualizaciones. La UI está en **Ajustes → Carpeta fija para AAC+**.

## Soundboard

Comportamiento actual:

- Tocar la tarjeta de un pad ejecuta `SoundboardController.togglePad`.
- Si el pad está al aire o en cue, el segundo toque lo detiene.
- Las teclas 1–8/F1–F8 también usan `togglePad`.
- Varios pads pueden sonar a la vez.
- `stopAll`, cue y mezcla conservan su comportamiento anterior.

Archivo clave: `lib/core/soundboard_controller.dart`. Prueba:
`test/soundboard_toggle_test.dart`.

## Updater

- `UpdateService` consulta GitHub Releases (`envidia1972-create/xtreme_studio`).
- Descarga el asset de la plataforma y valida SHA-256.
- Windows: PowerShell, espera al PID, extrae con
  `[System.IO.Compression.ZipFile]::ExtractToDirectory` (no `Expand-Archive`),
  reemplaza el bundle y relanza.
- Linux: script `/bin/sh`, espera al PID, extrae `.tar.gz`, mueve el bundle a
  `*.update-backup`, copia el nuevo y relanza. Log:
  `~/.xtreme_studio/update.log`.
- Ambos bloquean la actualización si estás al aire.
- No cambiar el nombre interno del ejecutable: los scripts buscan
  `xtreme_studio.exe` / `xtreme_studio`.

Pruebas:

```bash
dart run tool/verify_update.dart
dart run tool/verify_linux_updater.dart
dart run tool/verify_updater_launch.dart   # solo Windows
```

## Pruebas y compilación

```bash
source .tooling/env.sh
flutter analyze lib
flutter test test/soundboard_toggle_test.dart test/donation_test.dart
tool/build_linux.sh
```

El bundle Linux queda en `build/linux/x64/release/bundle/`. Antes de publicar,
ejecutarlo y comprobar que abre; no basta con que compile.
