# Tarjetas e informes

## Tarjeta de tarea (lead → especialista)

```text
Rol: <app-engineer | release-engineer | qa-verifier | web-engineer | community-researcher>
Proyecto: /media/lobregon/PROYECTOS/xtreme_studio
Objetivo: <resultado observable>
Contexto: <qué pasó, versión, enlaces, errores>
Archivos permitidos: <lista exacta>
Archivos prohibidos: <lista exacta>
Criterio de aceptación: <prueba concreta>
Pruebas obligatorias: <comandos>
Entrega: <formato y límite>
No hagas: <commit/push/tag/deploy/borrar/datos/pagos>
```

## Informe de retorno (especialista → lead)

```text
Resultado: <hecho | parcial | bloqueado>
Resumen: <2-5 líneas>
Archivos: <rutas y qué cambió>
Pruebas: <comando → resultado>
Evidencia: <enlaces, hashes, capturas, salida relevante>
Riesgos: <qué puede romper>
Pendientes: <qué falta y quién decide>
No hice: <cosas deliberadamente no tocadas>
```

## Aprobaciones del usuario

### Plan
El lead muestra alcance, archivos, versión, agentes y pruebas. El usuario puede
quitar o agregar alcance antes de que se edite nada.

### Antes de publicar
El lead muestra:

- diff resumido;
- versión y tag propuestos;
- pruebas y resultado de QA;
- assets y hashes;
- riesgos y rollback.

El usuario responde explícitamente “publicá” o “no publiques”. Sin eso, no hay
tag, push, release, video ni deploy.

### Cambios sensibles
Siempre requieren aprobación aparte:

- renombrar ejecutable, paquete o carpeta de datos;
- migrar/borrar datos de usuario;
- cambiar pagos, PayPal o privacidad;
- cambiar la marca o el eslogan;
- publicar un video o una release.

## Conflicto entre agentes

Si dos necesitan el mismo archivo, el lead elige un dueño y convierte al otro en
revisor. Nunca se dejan dos escritores simultáneos sobre `lib/`, `site/` o
`pubspec.yaml`.
