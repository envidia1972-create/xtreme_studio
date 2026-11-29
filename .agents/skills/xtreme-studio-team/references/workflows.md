# Escenarios

## Bug o función de la app

1. Lead reproduce/entiende y define archivos.
2. `app-engineer` implementa y prueba.
3. `qa-verifier` verifica en paralelo o al terminar.
4. Lead revisa diff, corre análisis y pruebas.
5. Usuario aprueba. Sin release si no se pidió.

## Release

1. Lead confirma versión y alcance con el usuario.
2. `release-engineer` prepara versión, builds y updater.
3. `app-engineer` solo si hay un fix de producto.
4. `qa-verifier` prueba Windows, Linux local, assets y checksums.
5. Lead muestra el paquete de evidencia y pide aprobación.
6. Release/tag/push solo con “publicá”.
7. Verificar Pages y descarga real.
8. Actualizar `ESTADO.md` y cerrar.

## Linux no abre después de actualizar

1. Lead lee `~/.xtreme_studio/update.log` y busca
   `CPU ISA level is lower than required`.
2. `release-engineer` recompila local, prueba el binario y prepara tar.
3. `qa-verifier` extrae el tar en un directorio limpio y lo ejecuta.
4. Lead reemplaza el asset y actualiza checksums.
5. Usuario recibe instrucciones de recuperación (no hay auto-fix si la app no
   inicia).
6. No se toca el código de la app si el problema es solo el binario.

## Web, manual o video

1. `web-engineer` edita `site/`, docs o videos.
2. `qa-verifier` comprueba enlaces, responsive, PDF y reproductor.
3. Lead despliega Pages.
4. Verificar URL pública y que la versión visible sea la correcta.

## Marca o eslogan

1. Lead presenta opciones y espera elección.
2. `web-engineer` y `app-engineer` aplican el nombre/eslogan en sus ámbitos.
3. QA busca textos viejos y metadatos.
4. No tocar nombres internos ni datos sin una decisión explícita de migración.

## Investigación de comunidad

1. `community-researcher` investiga y devuelve borradores.
2. Lead revisa que no haya afirmaciones falsas ni spam.
3. Usuario decide qué publicar.
4. Ningún agente publica en redes sin aprobación.
