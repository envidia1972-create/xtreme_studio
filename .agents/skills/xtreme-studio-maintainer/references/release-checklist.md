# Checklist de release

## Antes del tag

- [ ] `git status` limpio; no pisar cambios locales.
- [ ] `version:` actualizado en `pubspec.yaml`.
- [ ] Versión/eslogan/nombre en web, README y manual.
- [ ] `tool/build_manual.sh` si cambió el manual.
- [ ] `flutter analyze lib` sin errores.
- [ ] `flutter test test/soundboard_toggle_test.dart test/donation_test.dart`.
- [ ] `dart run tool/verify_update.dart`.
- [ ] `dart run tool/verify_linux_updater.dart`.
- [ ] `tool/build_linux.sh` y **probar el binario local**.
- [ ] Commit.

## Publicar

- [ ] `git tag -a vX.Y.Z -m "..."`.
- [ ] `git push origin master`.
- [ ] `git push origin vX.Y.Z`.
- [ ] Esperar `Release build`; verificar Windows y Linux.
- [ ] **Probar el tar Linux en este equipo.** Si el CI exige CPU más nueva,
      reemplazar el asset por el tar local y actualizar `checksums.txt`.
- [ ] Descargar el asset real y verificar SHA-256.
- [ ] Actualizar tamaños, hashes y enlaces estáticos en web/README.
- [ ] Editar notas de release si el asset cambió.
- [ ] Esperar Pages; verificar URL y manual PDF.

## Después

- [ ] Abrir la app publicada.
- [ ] Comprobar la versión en `Ajustes`.
- [ ] Probar soundboard: iniciar y detener el mismo pad.
- [ ] Confirmar que `~/.xtreme_studio` y `%APPDATA%\XtremeStudio` no se tocaron.
- [ ] Si se reemplazó Linux, avisar que las instalaciones rotas necesitan
      reemplazar el bundle una vez.
