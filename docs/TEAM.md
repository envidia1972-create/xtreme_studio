# Equipo de Xtreme Studio Cast

Este documento explica cómo se organiza el trabajo entre agentes. La definición
que usa el agente está en `.agents/skills/xtreme-studio-team/`.

## Idea general

Hay un **lead** que habla con el usuario y varios **especialistas** que se
crean cuando hay una tarea. En DSH un subagente no queda encendido esperando:
se lanza con una misión, trabaja y devuelve un informe. Lo que permanece es el
protocolo y las plantillas.

```text
                         vos
                          │
                       lead
          ┌───────────┬───┴────┬───────────┐
          │           │        │           │
        app        release    qa         web
     (Flutter)    (builds)  (verifica)  (contenido)
                                      community
                                      (investiga)
```

## Roles, paso a paso

### Lead

Es el único que:

- interpreta el pedido y pregunta si falta algo;
- decide qué especialistas intervienen;
- revisa el diff completo;
- integra cambios y ejecuta la verificación final;
- pide aprobación antes de publicar;
- hace commit, push, tag y release;
- explica el resultado.

No delega la conversación con el usuario.

### App Engineer

Hace cambios de producto en la app Flutter:

- `lib/`, `test/`, runners de Linux/Windows;
- audio, soundboard, AAC+, updater, UI;
- ejecuta análisis y pruebas.

No toca la web, el manual, los videos ni los workflows de release. No publica.

### Release Engineer

Prepara una versión:

- versión en `pubspec.yaml`;
- builds Windows/Linux;
- assets, checksums y notas de release;
- updater y compatibilidad de CPU.

Regla clave: un Linux compilado en otra CPU puede fallar con
`CPU ISA level is lower than required`. Debe probar el binario localmente y, si
hace falta, reemplazar el asset del CI por el tar local.

No agrega funciones de producto ni publica sin aprobación.

### QA Verifier

Es el verificador independiente:

- reproduce el problema desde cero;
- ejecuta tests y builds;
- abre el binario/tar real;
- revisa checksums, enlaces, PDF y web;
- busca secretos o correos filtrados.

Es read-only: no edita, no commitea, no publica. Devuelve veredicto y evidencia.

### Web Engineer

Trabaja en:

- `site/`, `README.md`, `README.en.md`;
- manual web/PDF, videos, Open Graph y assets;
- versión, enlaces y checksums visibles.

No toca `lib/` ni los nombres internos de la app. No publica sin el lead.

### Community Researcher

Investiga GitHub, releases, comunidades y oportunidades de difusión:

- metadatos, topics, descripciones;
- borradores de textos;
- referencias y próximos pasos.

No edita el repositorio ni publica. No compra ni pide estrellas falsas.

## Flujo de trabajo

1. **Pedido:** el lead reformula y detecta dudas.
2. **Plan:** muestra alcance, archivos, versión y agentes.
3. **Tarjetas:** cada especialista recibe objetivo, archivos permitidos,
   prohibiciones y criterio de aceptación.
4. **Trabajo:** en paralelo solo si no comparten archivos.
5. **Integración:** el lead revisa el diff y corre las pruebas.
6. **QA:** verificación independiente.
7. **Aprobación:** el usuario decide si se publica.
8. **Cierre:** release/commit y explicación final.

## Tus puntos de participación

Vas a decidir en:

- alcance de una función nueva;
- eslogan, marca y textos importantes;
- versión y momento de publicar;
- cualquier cambio de datos, pagos o privacidad;
- publicación de videos o releases.

El lead puede proponer y ejecutar lo técnico, pero no publica ni cambia esas
cosas sin tu confirmación.

## Límites actuales

- La profundidad de subagentes es plana: el lead lanza especialistas. Si un
  especialista necesita otro, lo pide al lead.
- Los especialistas no se hablan entre sí; el lead es el único integrador.
- No hay agentes “encendidos” permanentemente. Se crean por tarea.
- Para que aparezcan como presets seleccionables en el menú de DSH habría que
  instalar bundles de preset en el perfil; eso se puede hacer en otra fase.

## Cómo se usa

No hace falta que escribas prompts técnicos. Pedile al lead:

```text
Necesito <resultado>. Quiero ver el plan antes de publicar.
```

El lead elige los especialistas y te muestra el plan y la evidencia.
