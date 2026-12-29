# Backlog — mejoras pendientes (no implementadas aún)

Ideas anotadas para revisar más adelante, en lugar de meterlas de inmediato.

## ~~1. "Pendientes de Compra" necesita más que una tarjeta estática~~ — Hecho (v6)

Implementado: campo `donde_comprar` (se pide opcionalmente al mover un
perfume a Pendientes de Compra desde "Me gustó", y se ve en la tarjeta
como "🛒 Comprar en: X"), tarjeta clickeable para editar nombre/
referencia/comentario/`donde_comprar`, y botón para eliminar
definitivamente. De paso, en "Pendientes por Probar" la tienda sin stock
ahora también se muestra como línea propia en la tarjeta ("📍 Sin stock
en: X"), no solo dentro del modal de "Ya volvió".

---

## ~~3. Renombrar pestaña "Importar" a "Datos" y mover ahí el backup~~ — Hecho (v8)

Implementado: la pestaña pasó a llamarse **Datos**, con dos botones
grandes arriba de todo ("⬇ Exportar backup completo (JSON)" y
"📋 Generar reporte de novedades"), y debajo sigue la importación masiva
que ya existía.

---

## ~~2. Reporte de "novedades" para pegar en el chat de seguimiento~~ — Hecho (v8)

Implementado con el enfoque de ventana de tiempo (últimas 48h por
`created_at`, no una columna "ya enviado"): botón "📋 Generar reporte de
novedades" en la pestaña Datos, abre un modal con el texto (perfumes
nuevos en Colección y en Lista Negra) y botón "Copiar" para pegarlo
directo en el chat de seguimiento.

---

## ~~4. Editar tarjetas de "Pendientes por Probar"~~ — Hecho (v8)

Implementado: tarjeta clickeable (fuera de los botones) que abre un
modal de editar nombre/referencia/comentario.

---

## ~~5. Lista Negra: poder editar y borrar~~ — Hecho (v8)

Implementado: tarjeta clickeable con modal de editar nombre/motivo/
comentario, y botón "Eliminar" con confirmación (resuelve los
duplicados de la carga inicial).

---

## ~~6. Nueva categoría "Agotado" (distinta de "Pendientes por Probar")~~ — Hecho (v9)

Implementado: nueva tabla `agotados` (`nombre_perfume`, `referencia`,
`comentario`, `fecha`). Desde una tarjeta de "Pendientes por Probar", el
botón "Agotado en general" la mueve a `agotados`. Nueva sección
"Agotados" dentro de la pestaña Pendientes (bajo "Pendientes por
Probar"), con tarjeta clickeable para editar, botón "Revisar de nuevo"
(vuelve a Por Probar, mismo patrón que "Ya volvió") y "Eliminar". Sin
recordatorio automático, como estaba definido.

---

## ~~7. Tema oscuro fijo (negro + morado) — sin toggle, sin modo claro~~ — Hecho (v9)

Implementado con la paleta exacta pedida (fondo `#0d0d0f`, tarjetas
`#1c1c1f`, texto `#f2f2f0`, badges de precio/con-probador/comprar-aquí
con sus hex definidos, botones "Me gustó"/"No me gustó" con sus verdes/
rojos apagados, outline `#3d3d40`). De paso se centralizaron en
variables CSS los colores de chips/badges (antes hardcodeados por
clase) y los de inputs/modal/toast, que antes usaban `white`/rgba
sueltos. Sin toggle ni modo claro — es el único tema ahora. Se agregó
borde sutil a las tarjetas y demás superficies para que se distingan
del fondo sin depender solo de la sombra.

---

## ~~8. Destacar visualmente las tarjetas marcadas con ★~~ — Hecho (v9)

Implementado: la tarjeta de un perfume `destacado = true` en Por Probar
ahora tiene borde dorado (`#e0a72b`, el mismo tono de la estrella
activa) y un fondo con un leve tinte dorado, además de la estrellita
llena.

---

## ~~9. Tienda "Otras" para perfumes encontrados fuera de las tiendas habituales~~ — Hecho (v12)

Implementado en su versión más simple (decidida al implementar): tienda
"Otras" sembrada por el script de esquema, sin ningún tratamiento
especial — es una tienda normal más, editable/eliminable como cualquier
otra desde la pestaña Tiendas. El detalle de dónde exactamente se
encontró el perfume se anota en el comentario de cada perfume, como ya
se podía hacer.

---

## ~~10. "Exportar tienda" — texto para pasarle a una IA antes de probar~~ — Hecho (v12)

Implementado tal cual estaba pensado: botón "🔍 Exportar tienda" en la
pestaña Datos, pide qué tienda (de las activas), y arma un texto con
los perfumes "Por Probar" de esa tienda (nombre, referencia, precio,
disponibilidad, modalidad, comentario) en un modal con botón "Copiar".
Sin RPC nueva — reusa `listar_por_probar` filtrado en el cliente.

---

## ~~11. Mostrar "Pendientes de Compra" también en la lista de su tienda (Por Probar)~~ — Hecho (v12)

Implementado: dentro de cada grupo de tienda en "Por Probar" aparecen
también los perfumes que están en "Pendientes de Compra" con esa misma
tienda (la tienda donde se probó), con borde y fondo celeste/azul
(`#3b82f6`, distinto del dorado de "destacados") y chip "Pendiente de
compra". Decisiones tomadas: esa tarjeta es solo el botón "Ya lo
compré" (sin click para editar — para eso está la pestaña Pendientes),
y se muestra siempre ahí, sin verse afectada por la búsqueda ni los
filtros de "Por Probar", para que el recordatorio no se pierda.

---

## ~~12. Buscar también por "referencia" (perfume que se imita), en todas las listas~~ — Hecho (v12)

Implementado en las tres vistas: "Por Probar" ahora busca por nombre y
referencia (Colección ya lo hacía). Para Lista Negra se decidió agregar
la columna `referencia` a la tabla (antes no existía) — se sumó a
`listar_lista_negra`, `editar_lista_negra`, `importar_lista_negra`, al
modal de editar, al formato de importación, al buscador, y de paso se
completó `no_me_gusto` y `exportar_datos` para que la referencia del
perfume rechazado se traspase automáticamente a Lista Negra (se había
quedado afuera al agregar la columna).

---

## ~~13. Completar referencias faltantes en Colección/Lista Negra con ayuda de una IA~~ — Hecho (v14)

Implementado para ambas listas en un solo flujo: botón "🧬 Exportar
referencias faltantes" en Datos genera un texto (con instrucciones para
la IA incluidas) con los perfumes de Colección y Lista Negra que tienen
`referencia` vacía, identificados por `id` y separados en dos secciones
(`# COLECCION` / `# LISTA_NEGRA`). Ese mismo texto se pega en una IA, y
su respuesta se pega de vuelta en la nueva sección "Actualizar
referencias" (debajo de los botones de Datos, antes de "Importar
datos"), que reconoce a qué tabla pertenece cada línea por la sección y
actualiza solo el campo `referencia` de esas filas ya existentes (RPCs
`actualizar_referencias_coleccion` / `actualizar_referencias_lista_negra`).
El parseo es tolerante: ignora texto suelto que la IA agregue y omite
(sin error) las líneas donde respondió "?" por no estar segura.

---

## ~~14. Botón para contraer todas las tiendas en "Por Probar"~~ — Hecho (v16)

Implementado: botón "Contraer todo" en el `filter-row` de Por Probar
que alterna a "Expandir todo" según el estado — contrae/expande todos
los grupos de tienda visibles de una sola vez.

---

## ~~15. Campo "Prioridad" en Por Probar, y ordenar las tarjetas por eso~~ — Hecho (v16)

Implementado tal cual estaba pensado: campo `prioridad` (0-10, un
decimal) en `por_probar`, cargado a mano en "+ Nuevo"/"Editar", se
comparte entre tiendas del mismo perfume. Se muestra como chip "🎯 8.5"
en la tarjeta. Las tarjetas de cada tienda ahora vienen ordenadas por
prioridad descendente desde el propio `listar_por_probar` (los sin
prioridad van al final) — la numeración fija de tarjetas sigue
funcionando bien porque usa ese mismo orden de llegada.

---

## ~~16. Checkbox "Buscar tester" — recordatorio para pedir el tester al comprar~~ — Hecho (v16)

Implementado en `por_probar_tienda` (por tienda, como estaba pensado),
con checkbox en "+ Nuevo", "+ Otra tienda" y "Editar". Se decidió
mostrar el aviso — un banner magenta bien visible, no un chip chico —
en las tres instancias donde puede aparecer la tarjeta: Por Probar, el
cruce de Pendientes dentro de Por Probar, y Pendientes de Compra (se
traspasa automáticamente vía `me_gusto`).

---

## ~~17. Exportar el listado de "Agotados" y "Pendientes por Probar" como texto~~ — Hecho (v16)

Implementado con un botón "🔍 Exportar listado" en cada sección, mismo
patrón modal + "Copiar" que el resto de las exportaciones. Se decidió
solo el nombre del perfume, sin referencia, uno por línea.

---

## ~~18. Exportar "Por Probar" de una o más tiendas (solo nombres) para pedir recomendación a una IA~~ — Hecho (v17)

Implementado como un cambio directo sobre "Exportar tienda" (no un
botón aparte): el selector pasó de un `<select>` de una sola tienda a
una lista de checkboxes (una o varias), y el texto generado ahora
incluye **solo el nombre completo** de cada perfume — se sacaron
referencia/precio/disponibilidad/modalidad/comentario, que quedan para
que la IA los investigue. Con varias tiendas elegidas, el texto las
agrupa por tienda con su propio encabezado (`# Nombre tienda`), y
arranca con una instrucción para la IA pidiendo que identifique a qué
se parece cada perfume y qué tan recomendable es probarlo.

---

## ~~19. Sumar "Sin Stock" y "Agotados" al final de "Exportar tienda"~~ — Hecho (v22)

Implementado tal cual estaba pensado: al generar el texto de "Exportar
tienda" se agregan al final (si no están vacías) dos secciones más,
`# Sin Stock` y `# Agotados`, con los nombres completos de esas listas
— sin filtrar por tienda. Se decidió sin checkbox: van siempre
incluidas cuando tienen contenido, y se omiten directamente si están
vacías (igual que ya hacía el resto de los exports).

---

## ~~20. Buscador global (todas las listas a la vez)~~ — Hecho (v22)

Implementado como un botón "🔍" en el header (no una pestaña aparte, para
no competir con la tabbar) que abre un modal con un campo de búsqueda;
busca por nombre/referencia en las 7 listas a la vez con una sola RPC
nueva (`buscar_global`, un `UNION ALL`), y muestra los resultados
agrupados con un chip indicando la lista de origen. Tocar un resultado
cierra el modal y lleva directo a esa pestaña (no a la tarjeta exacta —
para eso ya está el buscador propio de cada lista).

---

## ~~21. Historial de tiendas descartadas en "Sin Probador" / "Sin Stock"~~ — Hecho (v22)

Implementado con una tabla nueva `tiendas_descartadas` (nombre_perfume +
tienda + motivo + fecha, identificada por nombre y no por FK, porque
`pendientes_probar`/`por_probar` se borran y recrean en cada ciclo) que
`marcar_agotado` y `marcar_sin_probador` van alimentando. En el selector
de tienda de "Ya volvió"/"Ya tiene probador" (RPC `listar_tiendas_descartadas`),
las tiendas ya descartadas para ese perfume aparecen deshabilitadas con
el motivo y la fecha — salvo la tienda preseleccionada (la actual), que
queda seleccionable igual por si se la quiere confirmar de nuevo ahí
mismo. No se agregó el historial visible en la tarjeta (se decidió que
alcanza con resolverlo en el selector, que es donde se puede repetir el
error).

---

## ~~22. El precio se pierde al marcar "Sin Stock" / "Sin Probador"~~ — Hecho (v22)

Implementado tal cual estaba pensado: columna `precio` agregada a
`pendientes_probar`, traspasada automáticamente por `marcar_agotado` y
`marcar_sin_probador` desde la tienda donde estaba el perfume. Se
muestra como chip en la tarjeta de Sin Stock/Sin Probador, y queda
pre-cargado (editable) en el formulario de "Ya volvió"/"Ya tiene
probador" al elegir la nueva tienda.

---

## ~~23. Registrar la repisa donde está guardado cada perfume de Colección~~ — Hecho (v23)

Implementado tal cual estaba pensado: catálogo fijo `repisas` (modal
"🗄 Repisas" en Colección, listar + agregar) + `repisa_id` en
`coleccion`, filtro por repisa y chip en la tarjeta. La carga inicial se
resolvió junto con el item 24, ver ahí.

---

## ~~24. Nota (1-7) de cada perfume de Colección~~ — Hecho (v23)

Implementado: columna `nota` (1-7, con check de rango) en `coleccion`,
primera edición habilitada para Colección (tarjeta clickeable → modal
con nombre/referencia/comentario/repisa/nota), chip "⭐ N" en la
tarjeta, y tercer modo "Ordenar: Nota" en el botón de orden. La carga
inicial de los 170+ perfumes se combinó con la de repisas en un solo
ciclo: botón "📦 Exportar para asignar repisas y notas" en Datos arma
`id|nombre`, se le pide a la IA el formato `id|nombre|repisa|nota`, y se
pega en una sola sección "Actualizar repisas y notas" que actualiza
ambos campos en lote (cualquiera de los dos puede venir "?" para
omitirlo en esa línea). Se decidió que si la IA escribe una repisa que
todavía no existe en el catálogo, se crea automáticamente la primera
vez que aparece (en vez de exigir crearlas todas a mano antes).

---

## ~~25. Filtrar Colección por nota (selección múltiple), combinable con repisa~~ — Hecho (v25)

Implementado como una fila de checkboxes del 1 al 7 (mismo patrón visual
que la selección de tiendas en "Exportar tienda") bajo los filtros de
Colección, con multiselección y sin nada marcado = muestra todo. Como la
nota admite medios puntos, el filtro redondea hacia abajo (6,5 cuenta
como 6) y lo indica en un texto de ayuda. Se combina con repisa,
"⏳ Pendientes", búsqueda por nombre y el orden Nombre/Fecha/Nota; es un
filtro del lado del cliente sobre los datos ya cargados.

---

## ~~26. Exportar combinado: Sin Stock + Sin Probador + Agotados~~ — Hecho (v25)

Implementado como botón "🔍 Exportar sin stock, sin probador y agotados"
en Datos: un solo texto con tres secciones (`# Sin Stock`,
`# Sin Probador`, `# Agotados`), un nombre por línea (el mismo formato
que usan los exportadores individuales) y "(vacío)" si alguna sección no
tiene perfumes. Los exportadores individuales no se tocaron.

---

## ~~27. Aviso de duplicados con tercera salida~~ — Hecho (v25)

Cuando alguna coincidencia del aviso al crear un perfume está en Por
Probar, el aviso ahora muestra el nombre completo del perfume existente
junto a lo que escribió el usuario, con sus tiendas y precios, y suma un
tercer botón "Es el mismo: agregar como otra tienda" que abre el flujo
de "+ Otra tienda" sobre el perfume existente con la tienda y el precio
ya cargados (sin crear un perfume nuevo). Si la tienda elegida ya está
registrada para ese perfume, lo rechaza con un mensaje y deja al
usuario en el aviso. Si la coincidencia es de Colección, Lista Negra o
Pendientes, el aviso funciona como antes. Sin cambios de schema ni de la
detección de similitud.

---

## ~~28. Comentario compartido entre las tiendas de un perfume + badge "También en"~~ — Hecho (v27)

Implementado tal cual el diseño decidido, sin columnas nuevas ni
migración de datos (pero con funciones SQL cambiadas, así que esta
versión lleva schema).

- *Sincronización*: `editar_por_probar` aplica el comentario a todas las
  filas del perfume en la misma transacción. Se decidió que solo
  sincroniza si el comentario realmente cambió (comparando sin
  distinguir `\r\n` de `\n`, que es como lo manda un textarea): si el
  usuario guarda la tarjeta cambiando solo el precio o la disponibilidad,
  los comentarios viejos de las otras tiendas no se pisan — se unifican
  cuando el usuario edita el comentario de ese perfume una vez.
  `agregar_tienda_a_por_probar` recibe un parámetro nuevo
  `p_sincronizar_comentario` (por defecto false, así una app vieja en
  caché sigue funcionando); el cliente lo manda en true solo si el
  usuario editó el comentario al agregar la tienda. "+ Otra tienda" y
  "Es el mismo: agregar como otra tienda" precargan el comentario del
  perfume existente (si el perfume no tenía ninguno y el usuario ya había
  escrito uno al crearlo, se usa ese y se sincroniza). Crear perfume
  nuevo, importación masiva, los movimientos entre listas, "Deshacer" y
  los exportadores no cambiaron. La etiqueta del modal de editar pasa a
  "Comentario (compartido en todas las tiendas)" cuando el perfume está
  en dos o más tiendas.
- *Badge "También en"*: línea bajo los chips de cada tarjeta de Por
  Probar con las otras tiendas del perfume y su precio (sin precio, solo
  el nombre; "(sin probador)" si corresponde). Es solo cliente: se
  deriva de las filas ya cargadas, sin tocar la numeración de tarjetas.

---

## ~~29. Bug: "Sin probador" y "Sin stock" sacaban el perfume de todas las tiendas~~ — Hecho (v28)

Corregido: ambos botones ahora actúan solo sobre la fila de la tienda de
la tarjeta, y el perfume solo sale de Por Probar cuando se queda sin
otro lugar donde estar.

- *Sin stock en X*: si el perfume está en otras tiendas, se borra solo la
  fila de X y X queda en el historial de tiendas descartadas (sin
  stock); las otras siguen con su precio y comentario. Si X era la única,
  pasa a la sección Sin Stock como antes (precio, comentario, referencia
  e historial).
- *Sin probador en X*: si hay otra tienda con probador, solo cambia el
  estado de esa fila a "sin probador" (no se mueve nada ni se registra
  como descartada). Si es la única, o todas las demás ya estaban sin
  probador, pasa a la sección Sin Probador usando la tienda de la
  tarjeta donde se pulsó.
- *Deshacer (48 h)*: las dos acciones ahora quedan en "Movimientos
  recientes" (antes no se podían deshacer en ningún caso), también cuando
  solo cambia una fila; cada una se restaura exactamente (la fila con su
  precio y comentario, o el estado anterior de disponibilidad) y el
  historial de descartadas vuelve a como estaba. Deshacer funciona en
  cualquier orden, aunque el perfume se haya recreado por otro Deshacer.
  Para registrarlas hubo que ampliar el CHECK de `historial_movimientos.
  tipo` (con 4 tipos nuevos), único cambio de schema, aprobado antes de
  aplicarlo.
- Los diálogos de confirmación explican qué va a pasar según el caso, y
  el aviso posterior dice qué pasó (ej. "Quitado de Sairam. Sigue en
  Yauras y Elite Perfumes." / "Último lugar del perfume: pasó a Sin
  Stock") con el botón Deshacer. "Me gustó", "No me gustó", "Quitar de
  esta tienda", "Ya volvió"/"Ya tiene probador", "Agotado en general" y
  "Revisar de nuevo" no cambiaron.

---

## ~~30. Precio registrado en Pendientes de Compra + orden fijo de tiendas en Por Probar~~ — Hecho (v29)

**Punto 1 — el precio ya no desaparece al pasar a Pendientes de Compra.**
Dos columnas nuevas nullable en `pendientes_compra` (SQL aprobado antes de
aplicarlo): `precios_tiendas` (jsonb con `{tienda_id, tienda, precio}` de
cada tienda que tenía precio) y `precio_registrado` (editable).
`me_gusto` (modalidad "solo probar") conserva los precios por tienda y, si
ya se eligió dónde comprarlo y ahí tenía precio, parte con ese como precio
registrado. La tarjeta (pestaña Pendientes y tarjeta azul dentro de la
tienda en Por Probar) muestra "Precio registrado $X" y, debajo en texto
secundario, "Precios por tienda: …" (si hay más de una tienda, o una sola
sin precio registrado). El formulario de edición tiene el campo "Precio
registrado": al elegir una tienda del catálogo se precarga con el precio
que el perfume tenía ahí (vacío si no tenía; "Otro / online" no pisa lo
escrito), y se puede corregir. "Ya lo compré" precarga el precio de compra
con el registrado. "Deshacer" no necesitó cambios (el snapshot ya guarda los
precios y los campos nuevos viven en la fila que se borra); se probó con un
movimiento anterior al cambio. Los pendientes que ya existían quedan con los
campos vacíos, sin proceso de recuperación. `editar_pendiente_compra` recibe
`p_actualizar_precio` (por defecto false) para que una app anterior en caché
no borre el precio al editar otras cosas.

**Punto 2 — las tiendas mantienen su lugar.** Los grupos de Por Probar se
ordenan siempre por el orden del catálogo de tiendas (el mismo de
`listar_por_probar`), así una tienda con solo "por comprar" ya no cae al
final; el conteo junto al nombre suma ambos tipos de tarjeta; una tienda
sin tarjetas, o que queda vacía por un filtro, se oculta. Contraer/expandir
y la numeración fija no cambiaron.

---

## ~~31. "Ya lo compré" no avisaba ni se podía deshacer bien~~ — Hecho (v30)

La causa real: "Ya lo compré" nunca registraba la compra como movimiento. El
movimiento que aparecía en "Movimientos recientes" era el "Me gustó" anterior,
y deshacerlo recreaba el perfume en Por Probar dejándolo también en
Colección. Ahora "Ya lo compré" registra la compra (tipo nuevo
`pendiente_a_coleccion`, distinto de `compra`, que es Por Probar → Colección),
muestra el aviso "Compra registrada en Colección" con botón Deshacer (desde la
pestaña Pendientes y desde la tarjeta azul en Por Probar), y Deshacer restaura
el Pendiente de Compra exactamente como estaba (mismo registro, precio
registrado y precios por tienda incluidos), borra la fila de Colección y no
crea nada en Por Probar. Si se intenta deshacer el "Me gustó" original estando
ya comprado, se avisa que primero hay que deshacer la compra. Los movimientos
hechos antes de este arreglo no dan error y se comportan como antes (los
"Me gustó" viejos ya comprados siguen recreando el perfume en Por Probar y
dejando la fila en Colección; queda pendiente decidir si se ocultan). Requirió
ampliar el CHECK de `historial_movimientos.tipo`.

---

## 32. Cerrar acceso público a dos funciones internas de sesión (opcional, riesgo bajo)

`token_valido` y `check_token` solo las usan otras funciones internas y el
frontend no las llama; hoy cualquiera con la clave pública puede preguntar si
un token de sesión es válido (son UUID aleatorios, riesgo mínimo). Se pueden
cerrar con un cambio de permisos cuando se decida. (Lo demás de este tema ya
está hecho en v30: `armar_snapshot_por_probar` cerrada y auditoría de las 55
funciones.)

**Descartado por decisión del usuario (no volver a proponer):** bloqueo del
login tras varios intentos fallidos del PIN.

---

## 33. Varias tiendas de compra en un Pendiente de Compra

**Problema**: al dejar un perfume en Pendientes de Compra solo se puede
indicar una tienda donde comprarlo (más un canal de texto libre). Si el
perfume se consigue en varias tiendas, la tarjeta azul aparece solo en una
y, para que salga en otra, hoy habría que crear otro perfume duplicado solo
por una limitación del sistema. Lo que se quiere: que el perfume aparezca en
cada tienda donde se podría comprar, para verlo el día que se va a esa tienda.

**Idea de solución**: poder elegir una o más tiendas de compra en un
Pendiente de Compra (al pasarlo desde "Me gustó" y al editarlo). La tarjeta
azul aparece dentro de cada una de esas tiendas en Por Probar (y suma al
conteo de cada tienda), mostrando el precio registrado de esa tienda cuando
lo hay (viene de la referencia de precios por tienda de v29). "Ya lo compré"
pregunta dónde se compró, con la tienda desde la que se pulsó ya
preseleccionada. Debe ser compatible con los pendientes que hoy tienen una
sola tienda.

**Por aclarar antes de implementar**: el mensaje menciona que pasa lo mismo
"con los perfumes por probar". En Por Probar propiamente dicho ya se pueden
agregar varias tiendas ("+ Otra tienda"), así que lo que tiene una sola
tienda hoy son Pendientes de Compra y las secciones Sin Stock / Sin Probador
(antes "Pendientes por Probar"), que recuerdan una única tienda. Confirmar si
también se quiere varias tiendas en Sin Stock / Sin Probador.

---

*(Agregar más ideas acá abajo a medida que surjan, en el mismo formato.)*
