# Web, manual, videos y donaciones

## Web

- Directorio: `site/`.
- `site/index.html` — portada, descarga dinámica de la última release, demo,
  tutoriales, cambios, YouTube, comunidad, donaciones, acerca y FAQ.
- `site/manual.html` — manual web; fuente del PDF.
- `site/assets/` — iconos, capturas, OG, manual PDF y videos.
- `site/styles.css`, `site/app.js` — sin dependencias externas.
- Publicación: `.github/workflows/pages.yml`, GitHub Pages
  `https://envidia1972-create.github.io/xtreme_studio/`.

El JS consulta la API de GitHub y actualiza versión, tamaño, checksum y enlaces.
Los enlaces estáticos de respaldo deben actualizarse igual al publicar una
versión nueva. Si un asset se reemplaza, actualizar el checksum estático.

## Marca

- Nombre: **Xtreme Studio Cast**.
- Eslogan: **Transmite tu radio, sin límites.**
- El logotipo/imagen OG: `site/assets/og.png`.
- Mantener el tono directo y profesional; no comparar con otros productos.
- El nombre interno `xtreme_studio` y las URLs del repositorio no cambian.

## Manual

Generar desde `site/manual.html`:

```bash
tool/build_manual.sh
```

Requiere Chrome/Chromium. El PDF queda en
`site/assets/xtreme-studio-manual.pdf`. Actualizar versión y enlaces dentro de
`manual.html` antes de regenerar.

## Video horizontal y vertical

Archivos y generadores:

- `docs/video/xtreme-studio-demo-1080p.mp4` y `tool/build_demo_video.py`.
- `docs/video/xtreme-studio-vertical-60s.mp4` y
  `tool/build_vertical_video.py`.
- Guiones: `docs/video/guion-voz-en-off.md`,
  `docs/video/guion-vertical-60s.md`.
- Subtítulos: `.srt`; la web usa `.vtt`.
- Miniaturas: `docs/video/thumbnail-youtube.png`,
  `docs/video/thumbnail-vertical.png`.

Los scripts usan TTS de Google Translate; si no hay red, se pueden regenerar
los visuales pero no el audio. Copiar el resultado también a `site/assets/` si
se publica en la web. El video vertical debe ser 1080×1920 y durar 60 s.

## Donaciones

Enlace permanente único:

```text
https://www.paypal.com/donate/?hosted_button_id=URNUVG7CSFFFQ
```

No mostrar el correo de la cuenta. La app y la web usan el mismo enlace.

## Verificación web

```bash
curl -sS -o /dev/null -w '%{http_code}\n' \
  https://envidia1972-create.github.io/xtreme_studio/
curl -sS -o /dev/null -w '%{http_code}\n' \
  https://envidia1972-create.github.io/xtreme_studio/assets/xtreme-studio-manual.pdf
```

Comprobar que la página muestra la versión nueva y que los enlaces de descarga
apuntan al asset correcto.
