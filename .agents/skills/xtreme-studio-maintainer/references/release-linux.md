# Release Linux: build, empaquetado y compatibilidad de CPU

## Reparto de trabajo

Este agente corre en **Linux** y es el responsable del asset Linux:

1. compilar con `tool/build_linux.sh`;
2. probar el binario y el tar extraído;
3. verificar `x86-64-baseline` con `tool/check_linux_cpu_isa.sh`;
4. empaquetar `XtremeStudioCast-<version>-linux-x64.tar.gz`;
5. subir el tar al borrador de la release;
6. informar el SHA-256 y el tamaño.

**No** compila ni verifica Windows. El `.zip` de Windows y el `checksums.txt`
final los maneja el otro agente. No crear tag, no publicar y no generar el
checksum combinado sin confirmar que el Windows definitivo está en el borrador.

## Síntoma

La app no abre después de actualizar. En la terminal:

```text
./xtreme_studio: CPU ISA level is lower than required
```

El log `~/.xtreme_studio/update.log` muestra que la actualización se copió, pero
al relanzar aparece ese mensaje. No es un problema de permisos ni del updater.

## Causa

Flutter Linux usa AOT y el binario generado en GitHub Actions puede requerir
instrucciones de CPU (por ejemplo AVX2) que el equipo destino no tiene. El
runner de GitHub compila en un CPU más nuevo. El bundle local compilado en el
equipo del usuario sí funciona.

No alcanza con que `flutter build linux` termine: hay que probar el binario en
el equipo donde se va a usar.

## Recuperar el equipo

Si el bundle local fue reemplazado por el binario roto:

```bash
source .tooling/env.sh
tool/build_linux.sh
build/linux/x64/release/bundle/xtreme_studio
```

El script recompila el runner, la app AOT, copia FFmpeg y deja el bundle listo.
Probar con un `timeout` corto; un `rc=124` significa que quedó abierto.

## Empaquetar y subir el asset Linux

```bash
cd /media/lobregon/PROYECTOS/xtreme_studio
source .tooling/env.sh
tool/build_linux.sh

VERSION="$(sed -n 's/^version:[[:space:]]*\([0-9][0-9.]*\).*/\1/p' pubspec.yaml | head -n1)"
TAR="build/XtremeStudioCast-${VERSION}-linux-x64.tar.gz"
tar -C build/linux/x64/release -czf "$TAR" bundle
sha256sum "$TAR"
stat -c '%s' "$TAR"

# Verificar el paquete, no solo el build:
rm -rf .tooling/linux-check
mkdir -p .tooling/linux-check
tar -xzf "$TAR" -C .tooling/linux-check
cat .tooling/linux-check/bundle/data/flutter_assets/version.json
tool/check_linux_cpu_isa.sh .tooling/linux-check/bundle
DISPLAY=:0.0 GDK_BACKEND=x11 timeout 12 \
  .tooling/linux-check/bundle/xtreme_studio
```

El `timeout` debe devolver `124`. La ISA debe ser `x86-64-baseline`, nunca
`x86-64-v2`, `v3` o `v4`.

Subir solo el Linux al borrador existente:

```bash
gh release upload "v${VERSION}" "$TAR" --clobber
```

El README **dentro** del tar debe decir la versión actual. Si no, copiar el
README actualizado al bundle y volver a empaquetar antes de subir.

## Después de subir

- Informar nombre, tamaño y SHA-256.
- No editar `checksums.txt` final ni publicar la release; eso requiere el
  Windows definitivo del otro agente.
- Si la tarea incluye web/manual, actualizar `site/index.html`,
  `site/manual.html` y el PDF **después** de que la release esté publicada.
- Nunca tocar `~/.xtreme_studio` del usuario para “probar” una actualización.

## Intentos de arreglar la ISA desde CI (no funcionaron)

Probado en noviembre de 2026, usando `tool/check_linux_cpu_isa.sh` como juez.
La nota del ejecutable que produce GitHub Actions siguió siendo siempre la
misma:

```text
Properties: x86 ISA needed: x86-64-baseline, x86-64-v2, x86-64-v3
```

1. **`CFLAGS`/`CXXFLAGS` en `tool/build_linux.sh`**: no llegan al compilador.
   El tool de Flutter lanza `cmake` con un entorno propio (solo `CC` y `CXX`),
   así que exportar esas variables no tiene efecto.
2. **`target_compile_options(-march=x86-64 -mtune=generic)` en
   `linux/CMakeLists.txt`**: se aplica a nuestros `.cc`, pero la nota no cambió
   ni un carácter. Por lo tanto el requisito no lo aportan `main.cc`,
   `my_application.cc` ni el registrante de plugins. No se aisló cuál de los
   demás insumos del enlace lo introduce (objetos de arranque del toolchain o
   bibliotecas del sistema).

Conclusión: **no se puede convertir el asset Linux de CI en baseline con flags
del proyecto.** Por eso el asset Linux se compila en la laptop. Esto coincide
con lo que se comprobó en la 0.1.7 y la 0.1.8 publicadas: sus notas son
`baseline`.

## Verificación del tar desde Windows (agente Windows)

El agente Windows **no ejecuta** el tar; lo inspecciona:

1. Descargar el asset del borrador (`gh release download`).
2. Calcular SHA-256 y comparar con el tamaño informado.
3. Extraer y leer la nota ELF del runner: la propiedad
   `GNU_PROPERTY_X86_ISA_1_NEEDED` (`0xC0008002`) debe valer `0x1` (baseline).
   Si no hay nota, es aceptable, pero **nunca** `0x4` (v3/AVX2) ni `0x8`.
4. Comprobar que `bundle/lib/libapp.so` contenga la versión esperada.
5. Verificar la estructura del bundle antes de publicar.



## Entrega obligatoria por el actualizador

Una modificación de la app **no se entrega reemplazando el bundle instalado**.
El usuario quiere comprobar que la actualización automática de Linux funciona.

1. Construir/empaquetar en un checkout o worktree separado, o respaldar el
   bundle instalado antes de compilar. No dejar la instalación del usuario ya
   actualizada por una copia manual.
2. Publicar la versión nueva con el asset Linux y sus checksums en el borrador.
3. Dejar que el usuario abra la app **anterior** y use **Actualizar** desde la
   interfaz.
4. No copiar el tar sobre `build/linux/x64/release/bundle` ni sobre
   `~/.local/opt/...`; no reemplazar archivos a mano.
5. Solo restaurar/reemplazar manualmente si el updater falla y el usuario lo
   pide expresamente; en ese caso documentar el fallo y el paso manual.
