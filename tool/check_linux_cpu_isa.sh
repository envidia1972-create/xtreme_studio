#!/usr/bin/env bash
# Barrera de compatibilidad de CPU para el binario Linux de Xtreme Studio Cast.
#
# Flutter Linux compila AOT: un binario generado en un runner moderno puede
# exigir x86-64-v2/v3/v4 y fallar en equipos mas antiguos con:
#   ./xtreme_studio: CPU ISA level is lower than required
#
# Este script lee la nota .note.gnu.property con `readelf -n` y falla si la ISA
# requerida supera x86-64-baseline. Se usa en CI antes de subir el artifact y
# antes de publicar la release; tambien sirve para revisar un tar local.
#
# Uso:
#   tool/check_linux_cpu_isa.sh [bundle|ejecutable]
#
# Sin argumentos revisa build/linux/x64/release/bundle/xtreme_studio.
#
# Codigos de salida:
#   0  binario compatible (ISA baseline) o sin nota ISA (se avisa)
#   1  binario incompatible, ausente o ilegible: NO publicar
#   2  falta una herramienta del entorno (readelf)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEFAULT_BUNDLE="$ROOT/build/linux/x64/release/bundle"
TARGET="${1:-$DEFAULT_BUNDLE}"

if [[ -d "$TARGET" ]]; then
  EXE="$TARGET/xtreme_studio"
else
  EXE="$TARGET"
fi

fail_missing() {
  echo "[FALLA] No se encontro el ejecutable Linux: $EXE" >&2
  echo "        El bundle no se genero, la ruta es incorrecta o el empaquetado" >&2
  echo "        no incluyo 'xtreme_studio'. No se puede verificar la CPU." >&2
  echo "        Compila con tool/build_linux.sh y vuelve a intentar." >&2
  exit 1
}

if [[ ! -e "$EXE" ]]; then
  fail_missing
fi
if [[ ! -f "$EXE" ]]; then
  fail_missing
fi
if [[ ! -x "$EXE" ]]; then
  echo "[FALLA] El ejecutable no tiene permiso de ejecucion: $EXE" >&2
  echo "        Revisa el empaquetado (chmod +x) antes de publicar." >&2
  exit 1
fi

if ! command -v readelf >/dev/null 2>&1; then
  echo "[FALLA] Falta 'readelf' (paquete binutils)." >&2
  echo "        Instalalo (sudo apt-get install -y binutils) y repite la" >&2
  echo "        verificacion; sin readelf no se puede descartar una ISA alta." >&2
  exit 2
fi

# LC_ALL=C evita que la traduccion del sistema cambie el formato de readelf.
# Si readelf falla (archivo truncado, no ELF) el chequeo tambien falla.
if ! NOTES="$(LC_ALL=C readelf -n "$EXE" 2>&1)"; then
  echo "[FALLA] readelf no pudo leer $EXE:" >&2
  printf '%s\n' "$NOTES" >&2
  echo "        El ejecutable esta danado o no es un ELF valido." >&2
  exit 1
fi

# Formato de Ubuntu (binutils): la propiedad aparece en una sola linea, por
# ejemplo "x86 ISA needed: x86-64-v3". No dependemos del texto que la rodea
# (esta localizado), solo del token de nivel de ISA.
ISA_LINE="$(printf '%s\n' "$NOTES" | grep -iE 'ISA[[:space:]]+needed' | head -n1 | sed -e 's/^[[:space:]]*//' || true)"
LEVELS="$(printf '%s\n' "$NOTES" \
  | grep -oiE 'x86-64-v[0-9]+' \
  | sed -E 's/.*-v([0-9]+)$/\1/' \
  | sort -un || true)"

# Se queda con el nivel mas alto encontrado: si la nota lista "v2, v3", el
# requisito efectivo es v3.
BAD_LEVEL=0
while IFS= read -r level; do
  [[ -n "$level" ]] || continue
  if (( level >= 2 && level > BAD_LEVEL )); then
    BAD_LEVEL="$level"
  fi
done <<< "$LEVELS"

if (( BAD_LEVEL >= 2 )); then
  {
    echo "[FALLA] El binario Linux requiere una CPU x86-64-v${BAD_LEVEL}, mas"
    echo "        nueva que la baseline. Falla en equipos con CPU antigua con:"
    echo "          ./xtreme_studio: CPU ISA level is lower than required"
    echo
    echo "        Ejecutable: $EXE"
    if [[ -n "$ISA_LINE" ]]; then
      echo "        Nota ELF : ${ISA_LINE}"
    fi
    echo
    echo "        No subas este artifact ni publiques el asset Linux del CI."
    echo "        Opciones seguras:"
    echo "          1) Compilar en un entorno baseline (runner/VM con CPU sin"
    echo "             AVX2, o flags -march=x86-64) y volver a empaquetar."
    echo "          2) Compilar en este equipo con tool/build_linux.sh,"
    echo "             reemplazar el asset de la release por ese tar local y"
    echo "             recalcular checksums.txt."
  } >&2
  exit 1
fi

if [[ -z "$ISA_LINE" && -z "$LEVELS" ]]; then
  echo "[AVISO] No se encontro la nota 'x86 ISA needed' en $EXE." >&2
  echo "        Se asume compatibilidad baseline; verifica en un equipo sin AVX2." >&2
fi

echo "[ok] ISA compatible: ${ISA_LINE:-x86-64-baseline (sin nota explicita)}"
echo "     Ejecutable: $EXE"
exit 0
