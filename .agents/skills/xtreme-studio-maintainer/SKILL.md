---
name: xtreme-studio-maintainer
description: "Use when working on Xtreme Studio Cast (Flutter desktop radio app) or its website, docs, videos, builds and GitHub releases. This skill covers BOTH builds: Windows (compile, verify, package, publish, checksums, web/README) and Linux (compile, test, ISA compatibility, package and upload the tar). Each agent does only its own platform; the release is published by the Windows agent from a shared draft."
whenToUse: Load before changing the app, site/, README, manual, videos, workflows, or before cutting an Xtreme Studio Cast release; and when a Windows or Linux release does not start.
---

# Xtreme Studio Cast — mantenimiento y releases

Proyecto independiente de radio para Windows y Linux. Consola multi-emisora con
Icecast2/Shoutcast, vúmetro, grabación, soundboard, actualizador y AAC+ opcional.

## Dos agentes, dos máquinas

Este skill lo usan **dos agentes**. Cada uno hace **solo su plataforma**; el
resto del conocimiento es compartido.

| | Agente Windows | Agente Linux |
|---|---|---|
| Máquina | Windows (sin WSL ni Docker) | Linux (la laptop) |
| Compila y verifica | **Windows** | **Linux** |
| Aporta a la release | `.zip` de Windows | `.tar.gz` de Linux |
| Publica la release | **Sí** (tag, checksums, publicación) | No |
| Web, README, manual | Sí | Solo si la tarea lo pide |

**Regla de convivencia:** al editar este skill o sus referencias, **agregar** una
sección propia; **no reescribir ni borrar** la del otro agente. Si hace falta
cambiar algo compartido, hacerlo mínimo y avisar en el commit.

### Agente Windows (este equipo)

- **Sí hace:** compilar, verificar y empaquetar Windows
  (`tool/build_windows.ps1`, `tool/verificar_compilacion.ps1`), tocar `lib/`,
  `site/`, `README.md` y workflows; crear el **borrador** de la release con el
  zip; verificar el tar Linux que sube el otro agente; generar `checksums.txt`;
  publicar; actualizar la web.
- **No hace:** compilar, empaquetar, ejecutar ni probar Linux o macOS. Flutter
  no compila Linux desde Windows, y macOS requiere macOS con Xcode.
- **No publica** hasta que el tar Linux esté en el borrador y verificado, salvo
  decisión explícita del usuario de publicar solo Windows.

### Agente Linux (la laptop)

- **Sí hace:** compilar con `tool/build_linux.sh`, probar el binario y el tar,
  comprobar `x86-64-baseline` con `tool/check_linux_cpu_isa.sh`, empaquetar el
  `.tar.gz` y subirlo al borrador; informar SHA-256 y tamaño.
- **No hace:** compilar, verificar ni empaquetar Windows; ni generar el
  `checksums.txt` final, ni publicar, ni taggear.
- **Regla obligatoria de entrega:** cuando haya una modificación, **no
  actualizar manualmente la instalación local del usuario ni el bundle que está
  usando**. Se publica una versión nueva con su asset Linux y sus checksums, y
  el usuario prueba la **actualización automática desde la app**. No copiar el
  tar sobre `build/linux/x64/release/bundle`, no reemplazar archivos a mano y no
  cerrar con “ya te actualicé”. Solo un reemplazo manual si el updater falló y
  el usuario lo pide expresamente.

## Antes de tocar nada

1. Leer `ESTADO.md` y el `README.md`.
2. `git status --short`; no pisar cambios locales.
3. `git fetch --tags` y mirar el último tag/release.
4. Trabajar desde la raíz del repositorio.
5. No cambiar funciones, nombres internos ni archivos ajenos si el pedido no lo
   requiere. El usuario valora cambios mínimos y verificables.

Entorno de Flutter:

```bash
# Linux (SDK compartido de solo lectura)
source .tooling/env.sh
flutter analyze lib
flutter test test/soundboard_toggle_test.dart test/donation_test.dart
```

En Windows: `flutter analyze lib`, `flutter test ...` y
`dart run tool/verify_*.dart` (ver "Verificación mínima").

## Reglas críticas

- **Nombre visible:** `Xtreme Studio Cast`.
- **Eslogan:** `Transmite tu radio, sin límites.` (con tilde).
- **Identificadores internos que NO se renombran sin un rebrand completo:**
  `xtreme_studio` (paquete Dart y binario), `xtreme_studio.exe`,
  `~/.xtreme_studio` y `%APPDATA%\XtremeStudio`. Cambiarlos rompe updater,
  accesos directos y datos.
- **Paquetes de release:**
  `XtremeStudioCast-<version>-windows-x64.zip` (contenido de la carpeta Release
  en la raíz del zip: `xtreme_studio.exe` arriba) y
  `XtremeStudioCast-<version>-linux-x64.tar.gz` (con `bundle/xtreme_studio`).
  El ejecutable interno sigue llamándose `xtreme_studio`.
- **Linux es AOT dependiente del CPU del build.** Un binario compilado en
  GitHub Actions puede fallar en otro equipo con
  `CPU ISA level is lower than required`. Se compila en la laptop, se prueba y
  se exige `x86-64-baseline`. Ver `references/release-linux.md`.
- **Privacidad:** el correo de PayPal nunca se muestra en la app, la web, el
  README ni el manual. Usar solo:
  `https://www.paypal.com/donate/?hosted_button_id=URNUVG7CSFFFQ`.
- **AAC+:** el FFmpeg nonfree se guarda fuera del portable:
  `%APPDATA%\XtremeStudio\ffmpeg-aac\ffmpeg.exe` o
  `~/.xtreme_studio/ffmpeg-aac/ffmpeg`. Solo se ofrece si ese binario reporta
  `libfdk_aac`.
- **Soundboard:** tocar un pad lo inicia; el segundo toque lo detiene. Teclas
  1–8/F1–F8 hacen lo mismo. Varios pads pueden sonar a la vez. La automatización
  usa pads seleccionados, intervalo global, orden secuencial/aleatorio y arranca
  al entrar al aire.
- **Actualización automática del usuario (Linux):** el objetivo de cada release
  es que la app instalada se actualice sola desde GitHub. El agente compila y
  publica el asset, pero **no instala la nueva versión en la máquina del
  usuario**. Para construir sin pisar la instalación, usar un checkout/worktree
  separado o respaldar y restaurar el bundle; el usuario debe abrir la app
  anterior y usar **Actualizar** para que se pruebe el updater real. Informar
  el resultado de esa prueba es parte del cierre.

## Archivos de texto y codificación

Los documentos del repositorio —`README.md`, `site/*.html`, `site/manual.html`,
`SKILL.md` y sus referencias— se guardan en **UTF-8 sin BOM** y con fines de
línea LF.

**Nunca** escribirlos con una redirección de shell ni con `Set-Content` de
PowerShell 5.1:

- `cmd > archivo` / `comando > archivo` en PowerShell 5.1 graba **UTF-16 LE con
  BOM** (≈2 bytes por carácter). En Linux, `algo > archivo` normalmente está
  bien, pero `iconv` o un editor mal configurado pueden dejar lo mismo.
- `Set-Content -Encoding UTF8` en PowerShell 5.1 agrega **BOM**; el archivo
  sigue siendo UTF-8 pero con los 3 bytes `EF BB BF` al inicio.

**Síntomas** de un archivo corrupto:

- `git diff --stat` muestra `Bin 107914 -> 52920` en lugar de líneas.
- `git diff --numstat` muestra `-  -`.
- GitHub muestra el contenido con caracteres extraños o no permite verlo.
- `read` falla con "binary file".

**Cómo detectarlo** antes de commitear:

```bash
file README.md                      # debe decir "UTF-8 Unicode text"
head -c 3 README.md | xxd           # NO debe empezar con ff fe ni ef bb bf
git diff --stat                     # NO debe decir "Bin"
```

**Cómo arreglarlo:**

```bash
# Linux
iconv -f UTF-16 -t UTF-8 README.md > README.fixed && mv README.fixed README.md
sed -i '1s/^\xEF\xBB\xBF//' README.md      # quitar BOM si quedo
```

```powershell
# PowerShell: leer y reescribir sin BOM
$t = [IO.File]::ReadAllText('README.md', [Text.Encoding]::Unicode)
[IO.File]::WriteAllText('README.md', $t, (New-Object Text.UTF8Encoding($false)))
```

Regla práctica: para editar estos archivos, usar el editor o la herramienta de
edición de texto, y **verificar con `git diff --stat`** que el cambio se vea
como líneas antes de commitear.

## Flujo de una versión

Los dos agentes acuerdan la versión en `pubspec.yaml`. Después van en paralelo
sobre el **mismo borrador de release**.

**1. Windows (agente Windows)**

```powershell
tool/build_windows.ps1            # compila; la app arranca al final
tool/verificar_compilacion.ps1    # 7 archivos, app.so fresco, versión incrustada
```

Empaquetar el contenido de `build/windows/x64/runner/Release` en
`XtremeStudioCast-<version>-windows-x64.zip` (entradas en la raíz) y crear el
borrador:

```powershell
gh release create "v<version>" --draft --title "Xtreme Studio Cast v<version>" `
  --notes-file notas.md "XtremeStudioCast-<version>-windows-x64.zip"
```

**2. Linux (agente Linux)**

```bash
source .tooling/env.sh
tool/build_linux.sh
tool/check_linux_cpu_isa.sh      # debe decir x86-64-baseline
DISPLAY=:0.0 GDK_BACKEND=x11 timeout 12 \
  build/linux/x64/release/bundle/xtreme_studio   # rc=124 = seguía abierta
tar -C build/linux/x64/release \
  -czf build/XtremeStudioCast-<version>-linux-x64.tar.gz bundle
sha256sum build/XtremeStudioCast-<version>-linux-x64.tar.gz
gh release upload "v<version>" \
  build/XtremeStudioCast-<version>-linux-x64.tar.gz
```

**3. Verificación cruzada (agente Windows)**

Descargar el tar del borrador y comprobarlo **sin ejecutarlo**:

- nota ELF de `bundle/xtreme_studio`: `x86-64-baseline` (no v2/v3);
- `bundle/lib/libapp.so` sin propiedad ISA y con la versión correcta;
- estructura: `xtreme_studio`, `lib/libapp.so`, `data/`, `ffmpeg`;
- SHA-256 y tamaño.

**4. Publicar (agente Windows)**

Generar `checksums.txt` con los dos hashes (formato `sha256sum`, dos espacios),
subirlo al borrador y publicar:

```powershell
gh release upload "v<version>" checksums.txt
gh release edit "v<version>" --draft=false --latest
```

**5. Web y README (agente Windows)**

Actualizar `site/index.html`, `site/manual.html` y `README.md` con versión,
tamaños, hashes y enlaces. Si cambió el manual y hay LibreOffice:
`tool/build_manual.sh`. Verificar Pages y la descarga real con `curl`.

## Verificación mínima

Común:

- `flutter analyze lib` sin errores.
- `flutter test test/soundboard_toggle_test.dart test/donation_test.dart`.
- `dart run tool/verify_update.dart`.
- `dart run tool/verify_soundboard.dart`.

Windows:

- `tool/verificar_compilacion.ps1`: los 7 archivos, `app.so` posterior al
  fuente y **la versión de `pubspec.yaml` incrustada** en el binario.
  Compilar con `flutter build` a secas deja la app creyéndose `0.1.0`.
- `dart run tool/verify_updater_launch.dart` (lanzamiento real del actualizador).
- Abrir la app antes de publicar.

Linux:

- `dart run tool/verify_linux_updater.dart`.
- `tool/check_linux_cpu_isa.sh` con `x86-64-baseline`.
- Abrir el binario real y ejecutar el tar extraído, no solo el bundle.
- Verificar `version.json`, README empaquetado, SHA-256 y tamaño.

## Referencias

- `references/release-linux.md` — CPU/ISA, build local, empaquetado, subida y
  verificación del asset Linux.
- `references/app.md` — arquitectura Flutter, updater, AAC+, soundboard, datos
  y pruebas.
- `references/web-docs-video.md` — web, manual, videos, donaciones y Pages.
- `references/release-checklist.md` — checklist antes de publicar.
