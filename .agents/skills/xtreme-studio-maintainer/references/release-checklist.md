# Checklist de release — lado Linux

## Antes de empaquetar

- [ ] `git status` limpio; no pisar cambios locales.
- [ ] `version:` confirmado en `pubspec.yaml`.
- [ ] No hay cambios de Windows en curso que este agente deba tocar.
- [ ] `tool/build_linux.sh` terminó sin errores.
- [ ] `flutter analyze lib` sin errores.
- [ ] `flutter test test/soundboard_toggle_test.dart test/donation_test.dart`
      y los tests de automatización/AAC.
- [ ] `dart run tool/verify_update.dart`.
- [ ] `dart run tool/verify_linux_updater.dart`.
- [ ] `dart run tool/verify_soundboard.dart`.

## Antes de subir

- [ ] `version.json` del bundle dice la versión correcta.
- [ ] `tool/check_linux_cpu_isa.sh` devuelve `x86-64-baseline`.
- [ ] El binario abre y el `timeout` devuelve `124`.
- [ ] El tar extraído abre y tiene `bundle/xtreme_studio` + `bundle/data`.
- [ ] El README dentro del tar dice la versión actual.
- [ ] SHA-256 y tamaño calculados.

## Subida

- [ ] `gh release upload vX.Y.Z XtremeStudioCast-X.Y.Z-linux-x64.tar.gz --clobber`.
- [ ] Confirmar que el asset aparece en el borrador.
- [ ] Informar hash/tamaño al lead.
- [ ] **No** crear tag.
- [ ] **No** publicar la release.
- [ ] **No** generar `checksums.txt` final sin el Windows definitivo.

## Después, solo si corresponde

- [ ] Actualizar `site/index.html`, `site/manual.html` y PDF.
- [ ] Verificar Pages y el enlace de descarga Linux.
- [ ] Confirmar que `~/.xtreme_studio` no se tocó.

## Regla de actualización automática

- [ ] No actualizar manualmente la instalación local del usuario.
- [ ] Construir en un checkout/worktree separado o respaldar el bundle instalado.
- [ ] Publicar el asset Linux y los checksums en el borrador.
- [ ] Dejar que el usuario pruebe **Actualizar** desde la app anterior.
- [ ] No cerrar como terminado hasta que el updater Linux haya funcionado.
