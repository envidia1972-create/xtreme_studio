# Release Linux: compatibilidad de CPU

## Reparto de trabajo

El agente que usa este skill corre en **Windows** y **no compila ni ejecuta
Linux**. El asset Linux de cada release lo compila y lo sube **el usuario**
desde su equipo Linux. Al agente le corresponde:

1. crear el borrador de la release con el zip de Windows;
2. pedir al usuario que suba `XtremeStudioCast-<version>-linux-x64.tar.gz` al
   mismo borrador;
3. **verificar ese tar sin ejecutarlo**: nota ELF (`baseline`, no v2/v3),
   versión incrustada en `libapp.so`, SHA-256 y estructura del bundle;
4. generar `checksums.txt` con los dos hashes y publicar.

Nunca dar por buena una release Linux porque el usuario diga que compiló: hay
que leer el archivo.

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

## Publicar un asset Linux compatible

```bash
cd /ruta/al/repo
source .tooling/env.sh
tool/build_linux.sh

VERSION="$(sed -n 's/^version:[[:space:]]*\([0-9][0-9.]*\).*/\1/p' pubspec.yaml | head -n1)"
TAR="build/XtremeStudioCast-${VERSION}-linux-x64.tar.gz"
tar -C build/linux/x64/release -czf "$TAR" bundle
sha256sum "$TAR"

gh release upload "v${VERSION}" "$TAR" --clobber
```

Después reemplazar la línea de Linux en `checksums.txt` y subirlo:

```bash
gh release download "v${VERSION}" -p checksums.txt -O build/checksums.txt
# editar la línea de Linux con el hash nuevo
gh release upload "v${VERSION}" build/checksums.txt --clobber
```

Actualizar además:

- `site/index.html`: `linux-release-meta` y enlace de descarga si cambia la
  versión.
- `README.md`: tamaño y SHA-256 de la última release.
- Notas de release (`gh release edit ... --notes-file ...`) si el paquete se
  reemplazó.
- Verificar la descarga real:
  ```bash
  curl -sSL -o build/check.tar.gz \
    "https://github.com/envidia1972-create/xtreme_studio/releases/download/v${VERSION}/XtremeStudioCast-${VERSION}-linux-x64.tar.gz"
  sha256sum build/check.tar.gz
  mkdir -p .tooling/check && tar -xzf build/check.tar.gz -C .tooling/check
  .tooling/check/bundle/xtreme_studio
  ```

## Regla para futuras releases

**No publicar el asset Linux del workflow sin probarlo.** Opciones seguras:

1. Compilar Linux en este equipo y subir ese tar a la release.
2. Usar un runner propio o un contenedor con una CPU base equivalente.
3. Si se insiste en GitHub Actions, verificar el binario en un equipo sin AVX2
   antes de publicar.

El workflow `Release build` sigue compilando Linux en la nube; si no se corrige
el problema de CPU, el asset de la próxima release puede volver a fallar.

## Intentos de arreglarlo desde CI (no funcionaron)

Probado en noviembre de 2026, con la barrera `tool/check_linux_cpu_isa.sh`
como juez. La nota del ejecutable del runner siguió siendo siempre:

```text
Properties: x86 ISA needed: x86-64-baseline, x86-64-v2, x86-64-v3
```

1. **`CFLAGS`/`CXXFLAGS` en `tool/build_linux.sh`**: no llega al compilador. El
   tool de Flutter lanza `cmake` con un entorno propio (`solo CC y CXX`), así
   que exportar esas variables no tiene efecto.
2. **`target_compile_options(-march=x86-64 -mtune=generic)` en
   `linux/CMakeLists.txt`**: sí se aplica a nuestros `.cc`, pero la nota no
   cambió ni un carácter. Por lo tanto el requisito no lo aportan
   `main.cc`, `my_application.cc` ni el registrante de plugins. No se aisló
   cuál de los demás insumos del enlace lo introduce (objetos de arranque del
   toolchain o bibliotecas del sistema); solo se comprobó que no es el código
   del proyecto.

Conclusión: **no se puede convertir el asset Linux de CI en baseline con flags
del proyecto.** La vía correcta sigue siendo compilar en el equipo destino
(que produce baseline, como se comprobó con la 0.1.7 publicada) y subir ese
tar. `linux/CMakeLists.txt` conserva el flag porque reduce lo que aportan
nuestros propios objetos, pero **no alcanza** para pasar la barrera.

