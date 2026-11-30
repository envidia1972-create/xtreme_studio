---
name: xtreme-studio-maintainer
description: "Use when working on the Linux side of Xtreme Studio Cast: Linux builds, CPU/ISA compatibility, packaging, running the app, uploading the Linux asset, and Linux-side release verification. Windows is built and verified by another agent."
whenToUse: Load before building, packaging, testing, uploading or verifying any Xtreme Studio Cast Linux release, or when a Linux build does not start. Do not use this agent to build or verify Windows.
---

# Xtreme Studio Cast — mantenimiento Linux

Proyecto independiente de radio para Windows y Linux. Consola multi-emisora con
Icecast2/Shoutcast, vúmetro, grabación, soundboard, actualizador y AAC+ opcional.

## Alcance de este agente: solo Linux

Este agente trabaja **únicamente sobre Linux**.

- **Lo que sí hace:** compilar, ejecutar, verificar, empaquetar y subir el
  `.tar.gz` Linux; comprobar la ISA; tocar `lib/`, `site/`, `README.md` y docs
  cuando la tarea lo pida; actualizar el asset Linux de un borrador.
- **Lo que NO hace:** compilar, verificar ni empaquetar Windows (`tool/build_windows.ps1`,
  `tool/verificar_compilacion.ps1`, `.exe`, `.zip`). Eso lo hace el otro agente.
- **No** generar un `checksums.txt` final ni publicar/taggear una release sin
  confirmar que el Windows definitivo ya está en el borrador. Este lado solo
  aporta el asset Linux y su hash.
- **No** aceptar “ya compilé” sin archivo: verificar el tar, la versión
  incrustada y la nota ELF.

## Antes de tocar nada

1. Leer `ESTADO.md` y el `README.md`.
2. `git status --short`; no pisar cambios locales.
3. `git fetch --tags` y mirar el último tag/release.
4. Trabajar desde la raíz del repositorio.
5. No cambiar funciones, nombres internos ni archivos ajenos si el pedido no lo
   requiere. El usuario valora cambios mínimos y verificables.

Entorno local de Flutter:

```bash
source .tooling/env.sh
flutter analyze lib
flutter test test/soundboard_toggle_test.dart test/donation_test.dart
```

## Reglas críticas

- **Nombre visible:** `Xtreme Studio Cast`.
- **Eslogan:** `Transmite tu radio, sin límites.` (con tilde).
- **Identificadores internos que NO se renombran sin un rebrand completo:**
  `xtreme_studio` (paquete Dart y binario), `~/.xtreme_studio` y
  `%APPDATA%\XtremeStudio`. Cambiarlos rompe updater, accesos directos y datos.
- **Paquete Linux:** `XtremeStudioCast-<version>-linux-x64.tar.gz`, con
  `bundle/xtreme_studio` y `bundle/data/`. El ejecutable interno sigue
  llamándose `xtreme_studio`.
- **Linux es AOT dependiente del CPU del build.** Un binario compilado en
  GitHub Actions puede fallar en otro equipo con:
  `CPU ISA level is lower than required`.
  Compilar en esta máquina, probar el binario y exigir `x86-64-baseline`.
- **Privacidad:** el correo de PayPal nunca se muestra en la app, la web, el
  README ni el manual. Usar solo:
  `https://www.paypal.com/donate/?hosted_button_id=URNUVG7CSFFFQ`.
- **AAC+:** el FFmpeg nonfree se guarda fuera del portable:
  `~/.xtreme_studio/ffmpeg-aac/ffmpeg`. AAC+ solo se ofrece si ese binario
  reporta `libfdk_aac`.
- **Soundboard:** tocar un pad lo inicia; el segundo toque lo detiene. Teclas
  1–8/F1–F8 hacen lo mismo. La automatización elegida usa pads seleccionados,
  intervalo global, orden secuencial/aleatorio y arranca al entrar al aire.

## Flujo de una versión (lado Linux)

1. Confirmar `version:` en `pubspec.yaml` y que el Windows lo esté preparando
   el otro agente.
2. Compilar y empaquetar solo Linux:
   ```bash
   source .tooling/env.sh
   tool/build_linux.sh
   ```
3. Verificar antes de subir:
   ```bash
   cat build/linux/x64/release/bundle/data/flutter_assets/version.json
   tool/check_linux_cpu_isa.sh
   DISPLAY=:0.0 GDK_BACKEND=x11 timeout 12 \
     build/linux/x64/release/bundle/xtreme_studio
   tar -C build/linux/x64/release \
     -czf build/XtremeStudioCast-<version>-linux-x64.tar.gz bundle
   sha256sum build/XtremeStudioCast-<version>-linux-x64.tar.gz
   ```
   El `timeout` debe devolver `124` (seguía abierta). La ISA debe ser
   `x86-64-baseline`.
4. Comprobar que el README empaquetado sea el de la versión actual:
   ```bash
   tar -xOf build/XtremeStudioCast-<version>-linux-x64.tar.gz bundle/README.md \
     | grep -A4 'Ultima release'
   ```
5. Subir solo el Linux al borrador existente:
   ```bash
   gh release upload "v<version>" \
     build/XtremeStudioCast-<version>-linux-x64.tar.gz --clobber
   ```
6. No crear tag, no publicar y no generar `checksums.txt` final hasta que el
   otro agente confirme el Windows definitivo. Informar el SHA-256 Linux para
   que se combine el checksum.
7. Si la tarea incluye web/manual, actualizar después de que la release esté
   publicada y verificar Pages.

## Verificación mínima Linux

- `flutter analyze lib` sin errores.
- `flutter test test/soundboard_toggle_test.dart test/donation_test.dart`
  y los tests de automatización/AAC.
- `dart run tool/verify_update.dart`.
- `dart run tool/verify_linux_updater.dart`.
- `dart run tool/verify_soundboard.dart`.
- `tool/check_linux_cpu_isa.sh` con `x86-64-baseline`.
- Abrir el binario real y extraer/ejecutar el tar, no solo confiar en el build.
- Verificar `version.json`, README empaquetado, SHA-256 y tamaño.

## Referencias

- `references/release-linux.md` — CPU/ISA, build local, empaquetado, subida y
  checksums.
- `references/app.md` — arquitectura Flutter, updater, AAC+, soundboard, datos
  y pruebas.
- `references/web-docs-video.md` — web, manual, videos, donaciones y Pages.
- `references/release-checklist.md` — checklist del lado Linux.
