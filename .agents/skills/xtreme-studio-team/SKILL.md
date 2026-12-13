---
name: xtreme-studio-team
description: "Use when coordinating work on Xtreme Studio Cast with multiple agents: features, bugs, releases, website/docs/videos, QA, GitHub and community. Defines the lead, specialists, handoffs, approval gates and the rules that keep app, web, release and user data changes independent."
whenToUse: Load before delegating project work to subagents, starting a release, or when the user asks who does what in the Xtreme Studio team.
---

# Equipo de Xtreme Studio Cast

Este proyecto se gestiona con un **lead** que habla con el usuario y varios
especialistas que se crean por tarea. En DSH un subagente no queda encendido
esperando: se lanza con una misión concreta y devuelve un informe. Lo que
persiste es este protocolo, no un proceso.

## Estructura

```
lead (esta sesión)
├── app-engineer       Flutter, audio, UI, tests de la app
├── release-engineer   versiones, builds, updater, assets, checksums
├── qa-verifier        revisión independiente y pruebas de aceptación
├── web-engineer       web, manual, README, videos, marca
└── community-researcher  GitHub, release notes, difusión, investigación
```

El lead es el único que integra, commitea/pushea y publica, y el único que
responde al usuario. Los especialistas no se hablan entre sí: reciben una
tarjeta del lead y devuelven un informe.

## Reglas de convivencia

- Un solo escritor por archivo. `app-engineer` no toca `site/`, `web-engineer`
  no toca `lib/`, `release-engineer` no agrega funciones.
- `qa-verifier` no edita código: reproduce, mide y reporta evidencia.
- `community-researcher` no escribe en el repositorio sin autorización; entrega
  borradores.
- Nadie hace `git push`, tag, release, borra datos ni cambia pagos/marca sin el
  lead y la aprobación del usuario.
- **Las modificaciones de la app se entregan por la actualización automática.**
  El lead no reemplaza la instalación local del usuario ni el bundle que está
  usando; publica una versión nueva y deja que el usuario pruebe **Actualizar**
  desde la app. Un reemplazo manual solo se hace si el updater falló y el
  usuario lo pide.
- Nada de correos, claves, tarjetas o secretos en informes.
- Si el pedido es ambiguo, el lead pregunta antes de delegar.

## Flujo obligatorio

1. **Intake:** el lead reformula el pedido, detecta ambigüedades y revisa
   `git status`.
2. **Plan:** el lead propone alcance, archivos, versión y agentes. El usuario
   puede cambiar el plan.
3. **Tarjetas:** el lead crea una tarjeta por especialista con objetivo,
   archivos permitidos, criterios de aceptación y prohibiciones.
4. **Ejecución:** los especialistas trabajan en paralelo solo si sus archivos no
   se pisan. Usar `subagent` para contexto limpio y `subagent_fork` cuando haga
   falta el historial de esta conversación.
5. **Integración:** el lead revisa el diff completo, resuelve solapamientos y
   ejecuta las pruebas relevantes.
6. **QA:** un verificador independiente reproduce el problema o valida la
   función. No acepta “compila” como prueba de que la app abre.
7. **Aprobación:** el usuario aprueba el resultado y, si hay release, el tag y
   la publicación.
8. **Cierre:** el lead actualiza `ESTADO.md`, deja el árbol limpio y explica qué
   se hizo, qué se probó y qué queda pendiente.
9. **Actualización:** cuando haya una modificación de la app, el usuario la
   recibe con **Actualizar** desde la app. No se considera cerrada hasta probar
   el updater Linux; no reemplazar manualmente su instalación.

## Cuándo consultar al usuario

- Antes de decidir alcance de una función nueva o un rebrand.
- Antes de borrar/migrar datos, cambiar el ejecutable o el nombre interno.
- Antes de tag, push, release, publicación de video o pago.
- Antes de tocar credenciales, privacidad o cualquier información de PayPal.
- Si dos agentes necesitan editar el mismo archivo.

## Lanzamiento de especialistas

Leer `references/roles.md` y copiar el bloque del rol en el prompt. Para tareas
que dependen de esta conversación, usar `subagent_fork`; para trabajo aislado,
`subagent`. Incluir siempre:

- ruta absoluta del proyecto;
- objetivo y criterio de aceptación;
- archivos permitidos y prohibidos;
- qué pruebas ejecutar;
- formato del informe.

El límite de profundidad actual es plano: el lead lanza especialistas; si un
especialista necesita otro agente, lo pide al lead. No usar el `workflow` tool
salvo que el usuario pida una orquestación masiva.

## Referencias

- `references/roles.md` — prompts completos de cada rol.
- `references/handoffs.md` — tarjeta de tarea e informe de retorno.
- `references/workflows.md` — escenarios: bug, función, release, web, incidente.
- `../xtreme-studio-maintainer/SKILL.md` — conocimiento técnico y de release.
