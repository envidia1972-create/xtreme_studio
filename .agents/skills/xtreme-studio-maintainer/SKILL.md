---
name: xtreme-studio-maintainer
description: Use when working on Xtreme Studio Cast (Flutter desktop radio app) or its website, docs, videos, builds and GitHub releases. Covers safe versioning, Windows/Linux packaging, updaters, Linux CPU compatibility, the fixed AAC+ FFmpeg folder, soundboard toggle behavior, donations, branding and GitHub Pages.
whenToUse: Load before changing the app, site/, README, manual, videos, workflows, or before cutting an Xtreme Studio Cast release. Essential when a Linux release does not start or a GitHub Actions build must be republished.
---

# Xtreme Studio Cast — mantenimiento y releases

Proyecto independiente de radio para Windows y Linux. Consola multi-emisora con
Icecast2/Shoutcast, vúmetro, grabación, soundboard, actualizador y AAC+ opcional.

## Antes de tocar nada

1. Leer `ESTADO.md` y el `README.md`.
2. `git status --short`; no pisar cambios locales.
3. `git fetch --tags` y mirar el último tag/release.
4. Trabajar desde la raíz del repositorio.
5. No cambiar funciones, nombres internos ni archivos ajenos si el pedido no lo
   requiere. El usuario valora cambios mínimos y verificables.

Entorno local de Flutter (el SDK compartido es de solo lectura):

```bash
source .tooling/env.sh
flutter test test/soundboard_toggle_test.dart
flutter test test/donation_test.dart
flutter analyze lib
```

## Reglas críticas

- **Nombre visible:** `Xtreme Studio Cast`.
- **Eslogan:** `Transmite tu radio, sin límites.` (con tilde).
- **Identificadores internos que NO se renombran sin un rebrand completo:**
  `xtreme_studio` (paquete Dart y binario), `xtreme_studio.exe`,
  `~/.xtreme_studio` y `%APPDATA%\XtremeStudio`. Cambiarlos rompe updater,
  accesos directos y datos existentes.
- **Paquetes de release:** `XtremeStudioCast-<version>-windows-x64.zip` y
  `XtremeStudioCast-<version>-linux-x64.tar.gz`. El ejecutable interno sigue
  llamándose `xtreme_studio`.
- **Linux es AOT dependiente del CPU del build.** Un binario compilado en
  GitHub Actions puede fallar en otro equipo con:
  `CPU ISA level is lower than required`.
  No publicar un asset Linux de CI sin probarlo en el equipo destino. Ver
  `references/release-linux.md`.
- **Privacidad:** el correo de PayPal nunca se muestra en la app, la web, el
  README ni el manual. Usar solo el enlace permanente:
  `https://www.paypal.com/donate/?hosted_button_id=URNUVG7CSFFFQ`.
- **AAC+:** el FFmpeg nonfree se guarda fuera del portable:
  `~/.xtreme_studio/ffmpeg-aac/ffmpeg` o
  `%APPDATA%\XtremeStudio\ffmpeg-aac\ffmpeg.exe`.
- **Soundboard:** tocar un pad lo inicia; el segundo toque lo detiene. Teclas
  1–8/F1–F8 hacen lo mismo. Varios pads pueden sonar a la vez.

## Flujo de una versión

1. Subir `version:` en `pubspec.yaml` (por ejemplo `0.1.7+1`).
2. Actualizar las versiones visibles de `site/manual.html`, el fallback de
   `site/index.html`, README y la release anterior.
3. Si cambió el manual: `tool/build_manual.sh` (genera el PDF).
4. Probar:
   ```bash
   dart run tool/verify_update.dart
   dart run tool/verify_linux_updater.dart
   flutter test test/soundboard_toggle_test.dart test/donation_test.dart
   ```
5. Compilar localmente Linux con `tool/build_linux.sh`; probar el binario.
6. Commit, tag `vX.Y.Z`, push del tag. El workflow `Release build` compila
   Windows y Linux. **Para Linux, reemplazar el asset del CI por el tar local**
   si el CI exige una CPU más nueva (ver referencia).
7. Actualizar checksums, tamaños, enlaces estáticos de la web y notas de release.
8. Verificar Pages y la descarga real:
   ```bash
   curl -sS -o /dev/null -w '%{http_code}\n' https://envidia1972-create.github.io/xtreme_studio/
   ```
9. Si un asset se reemplaza, recalcular el `checksums.txt` de la release.

## Verificación mínima

- `flutter analyze lib` sin errores.
- `flutter test test/soundboard_toggle_test.dart test/donation_test.dart`.
- `dart run tool/verify_update.dart` (incluye actualizador Windows/Linux).
- `dart run tool/verify_linux_updater.dart` en Linux.
- Abrir la app localmente antes de publicar.
- Probar el tar Linux extraído, no solo el bundle de build.
- Comprobar que la web muestra la versión y el checksum nuevos.

## Referencias

- `references/release-linux.md` — causa del fallo de CPU, build local, reemplazo
  del asset y checksums.
- `references/app.md` — arquitectura Flutter, updater, AAC+, soundboard, datos
  y pruebas.
- `references/web-docs-video.md` — web, manual, videos, donaciones, eslogan y
  despliegue de Pages.
- `references/release-checklist.md` — lista corta para copiar antes de publicar.
