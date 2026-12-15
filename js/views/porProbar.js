import { api } from '../api.js';
import { getTiendas } from '../store.js';
import { openModal, closeModal, confirmDialog, choiceDialog } from '../modal.js';
import { buscarCoincidencias, renderCoincidenciasHtml, agruparPorProbar } from '../duplicados.js';
import { formatCLP, formatFecha, escapeHtml, normalizarNombre, toast, toastConAccion } from '../utils.js';

const content = document.getElementById('por-probar-content');
const searchInput = document.getElementById('buscar-por-probar');
const btnFiltroSinProbador = document.getElementById('btn-filtro-sin-probador');
const btnFiltroDestacado = document.getElementById('btn-filtro-destacado');
const btnColapsarTodo = document.getElementById('btn-colapsar-todo');

let rows = [];
let pendientesCompra = [];
let ordenTiendas = new Map(); // nombre de tienda -> posición en el catálogo (orden fijo de los grupos)
const collapsedTiendas = new Set();
let tiendasVisibles = new Set();
let searchQuery = '';
let onlySinProbador = false;
let onlyDestacado = false;

// Número asignado a cada por_probar_tienda_id la primera vez que aparece,
// para que se mantenga fijo (incluso si se cierra o recarga la app) mientras
// se va probando físicamente en la tienda, aunque otras tarjetas se eliminen
// o se muevan. Se persiste en localStorage y solo se reinicia a mano desde
// resetNumeracion() (disparado al generar el reporte de novedades).
const LS_KEY_NUMERACION = 'pp_numeracion_v1';
const numerosPorId = new Map();
const proximoNumeroPorTienda = new Map();

function cargarNumeracion() {
  try {
    const raw = localStorage.getItem(LS_KEY_NUMERACION);
    if (!raw) return;
    const data = JSON.parse(raw);
    for (const [id, num] of data.porId || []) numerosPorId.set(id, num);
    for (const [tienda, num] of data.porTienda || []) proximoNumeroPorTienda.set(tienda, num);
  } catch {
    // localStorage no disponible o datos corruptos: se arranca de cero
  }
}

function guardarNumeracion() {
  try {
    localStorage.setItem(LS_KEY_NUMERACION, JSON.stringify({
      porId: [...numerosPorId.entries()],
      porTienda: [...proximoNumeroPorTienda.entries()],
    }));
  } catch {
    // sin espacio o localStorage bloqueado: la numeración queda solo en memoria
  }
}

cargarNumeracion();

function asignarNumeros() {
  let hayNuevos = false;
  for (const r of rows) {
    if (numerosPorId.has(r.por_probar_tienda_id)) continue;
    const num = (proximoNumeroPorTienda.get(r.tienda_nombre) || 0) + 1;
    proximoNumeroPorTienda.set(r.tienda_nombre, num);
    numerosPorId.set(r.por_probar_tienda_id, num);
    hayNuevos = true;
  }
  if (hayNuevos) guardarNumeracion();
}

export function resetNumeracion() {
  numerosPorId.clear();
  proximoNumeroPorTienda.clear();
  try { localStorage.removeItem(LS_KEY_NUMERACION); } catch {}
  asignarNumeros();
  draw();
}

export async function render() {
  content.innerHTML = '<p class="empty-state">Cargando…</p>';
  const [rowsResult, contadores, pendientesResult, tiendasCatalogo] = await Promise.all([
    api.listarPorProbar(),
    api.obtenerContadores(),
    api.listarPendientes(),
    getTiendas(),
  ]);
  rows = rowsResult;
  pendientesCompra = pendientesResult;
  ordenTiendas = new Map(tiendasCatalogo.map((t, i) => [t.nombre, i]));
  asignarNumeros();
  actualizarContadores(contadores);
  draw();
}

function actualizarContadores(contadores) {
  const c = (contadores && contadores[0]) || {};
  document.getElementById('stat-por-probar').textContent = c.por_probar_count ?? '—';
  document.getElementById('stat-coleccion').textContent = c.coleccion_count ?? '—';
  document.getElementById('stat-lista-negra').textContent = c.lista_negra_count ?? '—';
}

function draw() {
  if (!rows.length && !pendientesCompra.length) {
    content.innerHTML = '<p class="empty-state">No tienes perfumes por probar todavía. Toca "+ Nuevo" para agregar uno.</p>';
    return;
  }
  const q = normalizarNombre(searchQuery);
  let filtered = rows;
  if (onlySinProbador) filtered = filtered.filter((r) => r.disponibilidad === 'sin_probador');
  if (onlyDestacado) filtered = filtered.filter((r) => r.destacado);
  if (q) {
    filtered = filtered.filter((r) => normalizarNombre(r.nombre_perfume).includes(q) || normalizarNombre(r.referencia || '').includes(q));
  }

  const grupos = new Map();
  for (const r of filtered) {
    if (!grupos.has(r.tienda_nombre)) grupos.set(r.tienda_nombre, { probar: [], pendientes: [] });
    grupos.get(r.tienda_nombre).probar.push(r);
  }
  // Los pendientes de compra no tienen disponibilidad ni destacado (esos son
  // conceptos de "Por Probar"), así que esos dos toggles los ocultan del
  // todo — pero si hay texto de búsqueda, sí se les aplica (por nombre y
  // referencia), igual que a las tarjetas de Por Probar.
  // Van agrupados por donde_comprar_tienda_nombre (dónde se PIENSA comprar),
  // no por tienda_nombre (esa es donde solo se pudo probar, nunca comprar —
  // por eso el perfume terminó acá en vez de ir directo a Colección).
  if (!onlySinProbador && !onlyDestacado) {
    let pendientesFiltrados = pendientesCompra;
    if (q) {
      pendientesFiltrados = pendientesFiltrados.filter((p) => normalizarNombre(p.nombre_perfume).includes(q) || normalizarNombre(p.referencia || '').includes(q));
    }
    for (const p of pendientesFiltrados) {
      if (!p.donde_comprar_tienda_nombre) continue;
      if (!grupos.has(p.donde_comprar_tienda_nombre)) grupos.set(p.donde_comprar_tienda_nombre, { probar: [], pendientes: [] });
      grupos.get(p.donde_comprar_tienda_nombre).pendientes.push(p);
    }
  }

  tiendasVisibles = new Set(grupos.keys());
  const hayAlgunaExpandida = [...tiendasVisibles].some((t) => !collapsedTiendas.has(t));
  btnColapsarTodo.textContent = hayAlgunaExpandida ? 'Contraer todo' : 'Expandir todo';

  if (!grupos.size) {
    content.innerHTML = '<p class="empty-state">Sin resultados con ese filtro.</p>';
    return;
  }

  // Las tiendas siempre van en el mismo orden (el del catálogo, igual que
  // listar_por_probar), sin importar qué tipo de tarjeta tengan: una tienda
  // con solo pendientes de compra ocupa su lugar normal, no el final.
  const gruposOrdenados = [...grupos.entries()].sort(([a], [b]) =>
    (ordenTiendas.get(a) ?? Infinity) - (ordenTiendas.get(b) ?? Infinity) || a.localeCompare(b, 'es'));

  const html = gruposOrdenados.map(([tienda, { probar, pendientes }]) => {
    const collapsed = collapsedTiendas.has(tienda);
    return `
    <div class="store-group ${collapsed ? 'collapsed' : ''}" data-tienda="${escapeHtml(tienda)}">
      <h3>
        <span>${escapeHtml(tienda)} <span style="font-weight:400;color:var(--muted);font-size:0.85rem;">(${probar.length + pendientes.length})</span></span>
        <span class="chevron">▾</span>
      </h3>
      <div class="store-cards">${pendientes.map(cardHtmlPendienteCompra).join('')}${probar.map(cardHtml).join('')}</div>
    </div>
  `;
  }).join('');
  content.innerHTML = html;
}

function cardHtml(r) {
  const dispChip = r.disponibilidad === 'con_probador'
    ? '<span class="chip chip-ok">Con probador</span>'
    : '<span class="chip chip-warn">Sin probador</span>';
  const modChip = r.modalidad === 'comprar_aqui'
    ? '<span class="chip chip-buy">Comprar aquí</span>'
    : '<span class="chip chip-try">Solo probar</span>';
  const num = numerosPorId.get(r.por_probar_tienda_id);
  return `
    <div class="card card-clickable ${r.destacado ? 'card-destacado' : ''}" data-ppt-id="${r.por_probar_tienda_id}">
      <div class="card-title-row">
        <div class="card-title"><span class="card-num">${num}</span>${escapeHtml(r.nombre_perfume)}</div>
        <button type="button" class="star-btn ${r.destacado ? 'active' : ''}" data-action="destacado" title="Destacar">${r.destacado ? '★' : '☆'}</button>
      </div>
      ${r.es_tester ? '<div class="alert-tester">🧪 Pedir el TESTER al comprar</div>' : ''}
      ${r.referencia ? `<div class="card-ref">Ref: ${escapeHtml(r.referencia)}</div>` : ''}
      <div class="card-meta">
        <span class="chip chip-price">${formatCLP(r.precio)}</span>
        ${r.prioridad != null ? `<span class="chip chip-prioridad">🎯 ${r.prioridad}</span>` : ''}
        ${dispChip}
        ${modChip}
      </div>
      ${tambienEnHtml(r)}
      ${r.comentario ? `<div class="card-comment">${escapeHtml(r.comentario)}</div>` : ''}
      <div class="card-actions">
        <button class="btn btn-success btn-sm" data-action="me-gusto">Me gustó</button>
        <button class="btn btn-danger btn-sm" data-action="no-me-gusto">No me gustó</button>
        ${r.disponibilidad === 'con_probador' ? '<button class="btn btn-outline btn-sm" data-action="sin-probador">Sin probador</button>' : ''}
        <button class="btn btn-outline btn-sm" data-action="agregar-tienda">+ Otra tienda</button>
      </div>
    </div>
  `;
}

// Las otras tiendas donde está el mismo perfume, con su precio (derivado de
// las filas ya cargadas; sin columnas nuevas). Usa todas las filas, no las
// filtradas, así el aviso no depende de la búsqueda activa.
function tambienEnHtml(r) {
  const otras = rows.filter((x) => x.por_probar_id === r.por_probar_id && x.por_probar_tienda_id !== r.por_probar_tienda_id);
  if (!otras.length) return '';
  const partes = otras.map((x) => {
    const precio = x.precio != null ? ` ${formatCLP(x.precio)}` : '';
    const sinProbador = x.disponibilidad === 'sin_probador' ? ' (sin probador)' : '';
    return `${escapeHtml(x.tienda_nombre)}${precio}${sinProbador}`;
  });
  return `<div class="card-tambien"><span class="chip chip-try">También en</span> ${partes.join(' · ')}</div>`;
}

// Precio registrado de un pendiente de compra (el que tenía en Por Probar) como
// chip, y la referencia de precios por tienda como texto secundario. Se usa en
// la tarjeta de la pestaña Pendientes y en la tarjeta azul dentro de Por Probar.
export function chipPrecioRegistradoHtml(p) {
  return p.precio_registrado != null
    ? `<span class="chip chip-price">Precio registrado ${formatCLP(p.precio_registrado)}</span>`
    : '';
}

// La referencia por tienda se muestra si hay más de una tienda con precio, o si
// hay una sola pero no hay precio registrado (así el dato no queda invisible).
export function referenciaPreciosHtml(p) {
  const precios = Array.isArray(p.precios_tiendas) ? p.precios_tiendas : [];
  if (!precios.length || (precios.length === 1 && p.precio_registrado != null)) return '';
  const texto = precios.map((x) => `${escapeHtml(x.tienda)} ${formatCLP(x.precio)}`).join(' · ');
  return `<div class="card-precios-ref">Precios por tienda: ${texto}</div>`;
}

function cardHtmlPendienteCompra(p) {
  return `
    <div class="card card-pendiente-compra" data-id-pendiente="${p.id}">
      <div class="card-title">🛒 ${escapeHtml(p.nombre_perfume)}</div>
      ${p.es_tester ? '<div class="alert-tester">🧪 Pedir el TESTER al comprar</div>' : ''}
      ${p.referencia ? `<div class="card-ref">Ref: ${escapeHtml(p.referencia)}</div>` : ''}
      <div class="card-meta">
        <span class="chip chip-pendiente">Pendiente de compra</span>
        ${chipPrecioRegistradoHtml(p)}
      </div>
      ${referenciaPreciosHtml(p)}
      ${p.comentario ? `<div class="card-comment">${escapeHtml(p.comentario)}</div>` : ''}
      <div class="card-actions">
        <button class="btn btn-success btn-sm" data-action="ya-lo-compre">Ya lo compré</button>
      </div>
    </div>
  `;
}

function findRow(pptId) {
  return rows.find((r) => r.por_probar_tienda_id === pptId);
}

function findPendiente(id) {
  return pendientesCompra.find((p) => p.id === id);
}

searchInput.addEventListener('input', () => {
  searchQuery = searchInput.value;
  draw();
});

btnFiltroSinProbador.addEventListener('click', () => {
  onlySinProbador = !onlySinProbador;
  btnFiltroSinProbador.classList.toggle('active', onlySinProbador);
  draw();
});

btnFiltroDestacado.addEventListener('click', () => {
  onlyDestacado = !onlyDestacado;
  btnFiltroDestacado.classList.toggle('active', onlyDestacado);
  draw();
});

btnColapsarTodo.addEventListener('click', () => {
  const hayAlgunaExpandida = [...tiendasVisibles].some((t) => !collapsedTiendas.has(t));
  if (hayAlgunaExpandida) {
    tiendasVisibles.forEach((t) => collapsedTiendas.add(t));
  } else {
    collapsedTiendas.clear();
  }
  draw();
});

content.addEventListener('click', async (e) => {
  const h3 = e.target.closest('.store-group h3');
  if (h3) {
    const group = h3.closest('.store-group');
    const tienda = group.dataset.tienda;
    if (collapsedTiendas.has(tienda)) collapsedTiendas.delete(tienda);
    else collapsedTiendas.add(tienda);
    group.classList.toggle('collapsed');
    return;
  }

  const pendienteCard = e.target.closest('[data-id-pendiente]');
  if (pendienteCard) {
    const btn = e.target.closest('button[data-action="ya-lo-compre"]');
    if (!btn) return;
    const item = findPendiente(pendienteCard.dataset.idPendiente);
    if (item) handleYaLoCompre(item, render);
    return;
  }

  const card = e.target.closest('[data-ppt-id]');
  if (!card) return;
  const row = findRow(card.dataset.pptId);
  if (!row) return;

  const btn = e.target.closest('button[data-action]');
  if (btn) {
    if (btn.dataset.action === 'me-gusto') return handleMeGusto(row);
    if (btn.dataset.action === 'no-me-gusto') return handleNoMeGusto(row);
    if (btn.dataset.action === 'sin-probador') return handleSinProbador(row);
    if (btn.dataset.action === 'agregar-tienda') return handleAgregarTienda(row);
    if (btn.dataset.action === 'destacado') return handleToggleDestacado(row);
    return;
  }

  handleEditar(row);
});

async function handleToggleDestacado(row) {
  try {
    await api.toggleDestacado(row.por_probar_id, !row.destacado);
    render();
  } catch (err) {
    toast('Error: ' + err.message, true);
  }
}

async function handleEditar(row) {
  const el = openModal(`
    <h3>Editar — ${escapeHtml(row.tienda_nombre)}</h3>
    <form id="form-editar">
      <div class="form-row">
        <label>Nombre del perfume</label>
        <input type="text" name="nombre" required value="${escapeHtml(row.nombre_perfume)}" />
      </div>
      <div class="form-row">
        <label>Referencia / a qué imita</label>
        <input type="text" name="referencia" value="${escapeHtml(row.referencia || '')}" />
      </div>
      <div class="form-row">
        <label>Prioridad (0-10, la que te dio la IA)</label>
        <input type="number" name="prioridad" min="0" max="10" step="0.1" value="${row.prioridad ?? ''}" />
      </div>
      <p class="import-format">El nombre, la referencia y la prioridad se comparten si este perfume está listado en más de una tienda.</p>
      <div class="form-row">
        <label>Precio en ${escapeHtml(row.tienda_nombre)}</label>
        <input type="number" name="precio" min="0" step="1" value="${row.precio ?? ''}" />
      </div>
      <div class="form-row">
        <label>${rows.filter((r) => r.por_probar_id === row.por_probar_id).length >= 2 ? 'Comentario (compartido en todas las tiendas)' : 'Comentario'}</label>
        <textarea name="comentario" rows="2">${escapeHtml(row.comentario || '')}</textarea>
      </div>
      <div class="form-row">
        <label>Disponibilidad</label>
        <div class="radio-group">
          <label><input type="radio" name="disponibilidad" value="con_probador" ${row.disponibilidad === 'con_probador' ? 'checked' : ''} /> Con probador</label>
          <label><input type="radio" name="disponibilidad" value="sin_probador" ${row.disponibilidad === 'sin_probador' ? 'checked' : ''} /> Sin probador</label>
        </div>
      </div>
      <div class="form-row">
        <label>Modalidad</label>
        <div class="radio-group">
          <label><input type="radio" name="modalidad" value="comprar_aqui" ${row.modalidad === 'comprar_aqui' ? 'checked' : ''} /> Comprar aquí</label>
          <label><input type="radio" name="modalidad" value="solo_probar" ${row.modalidad === 'solo_probar' ? 'checked' : ''} /> Solo probar</label>
        </div>
      </div>
      <div class="form-row">
        <label><input type="checkbox" name="es_tester" ${row.es_tester ? 'checked' : ''} /> 🧪 Es tester — pedir el tester al comprar</label>
      </div>
      <div class="modal-actions" style="justify-content:space-between; flex-wrap:wrap; gap:8px;">
        <div style="display:flex; gap:8px; flex-wrap:wrap;">
          <button type="button" class="btn btn-outline btn-sm" data-action="cambiar-tienda">Cambiar tienda</button>
          <button type="button" class="btn btn-outline btn-sm" data-action="agotado">Sin stock</button>
          <button type="button" class="btn btn-danger btn-sm" data-action="eliminar">Quitar de esta tienda</button>
        </div>
        <div style="display:flex; gap:10px;">
          <button type="button" class="btn btn-secondary" data-action="cancel">Cancelar</button>
          <button type="submit" class="btn btn-primary">Guardar</button>
        </div>
      </div>
    </form>
  `);
  el.querySelector('[data-action="cancel"]').addEventListener('click', closeModal);
  el.querySelector('[data-action="cambiar-tienda"]').addEventListener('click', () => handleCambiarTienda(row));
  el.querySelector('[data-action="agotado"]').addEventListener('click', async () => {
    const otras = otrasTiendasDe(row);
    const ok = await confirmDialog({
      title: 'Marcar sin stock',
      message: otras.length
        ? `Se quitará "${escapeHtml(row.nombre_perfume)}" solo de ${escapeHtml(row.tienda_nombre)} y esa tienda quedará anotada como sin stock. Seguirá en ${escapeHtml(listaTiendas(otras.map((r) => r.tienda_nombre)))}.`
        : `"${escapeHtml(row.nombre_perfume)}" solo está listado en ${escapeHtml(row.tienda_nombre)}: pasará a "Sin Stock" para revisarlo más adelante.`,
      confirmLabel: otras.length ? 'Marcar sin stock' : 'Mover a Sin Stock',
    });
    if (!ok) return;
    try {
      const r = await api.marcarAgotado(row.por_probar_tienda_id);
      closeModal();
      avisarConDeshacer(
        r.modo === 'fila'
          ? `Quitado de ${r.tienda}. Sigue en ${listaTiendas(r.restantes)}.`
          : 'Último lugar del perfume: pasó a Sin Stock',
        r.historial_id,
      );
      render();
    } catch (err) {
      toast('Error: ' + err.message, true);
    }
  });
  el.querySelector('[data-action="eliminar"]').addEventListener('click', async () => {
    const ok = await confirmDialog({
      title: 'Quitar de esta tienda',
      message: `¿Quitar "${escapeHtml(row.nombre_perfume)}" de ${escapeHtml(row.tienda_nombre)}? No se mueve a colección ni a lista negra, solo se borra esta tienda.`,
      confirmLabel: 'Quitar',
      danger: true,
    });
    if (!ok) return;
    try {
      await api.eliminarPorProbarTienda(row.por_probar_tienda_id);
      closeModal();
      toast('Eliminado');
      render();
    } catch (err) {
      toast('Error: ' + err.message, true);
    }
  });
  el.querySelector('#form-editar').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const fd = new FormData(ev.target);
    try {
      await api.editarPorProbar({
        p_por_probar_tienda_id: row.por_probar_tienda_id,
        p_nombre_perfume: fd.get('nombre').trim(),
        p_referencia: fd.get('referencia') || null,
        p_precio: fd.get('precio') ? Number(fd.get('precio')) : null,
        p_comentario: fd.get('comentario') || null,
        p_disponibilidad: fd.get('disponibilidad'),
        p_modalidad: fd.get('modalidad'),
        p_prioridad: fd.get('prioridad') ? Number(fd.get('prioridad')) : null,
        p_es_tester: fd.get('es_tester') === 'on',
      });
      closeModal();
      toast('Guardado');
      render();
    } catch (err) {
      toast('Error: ' + err.message, true);
    }
  });
}

// Para cuando el usuario SABE dónde reapareció el perfume (a diferencia de
// "Sin stock", que es para cuando no sabe y hay que ir a buscarlo).
async function handleCambiarTienda(row) {
  const todasTiendas = await getTiendas();
  const yaListadas = new Set(rows.filter((r) => r.por_probar_id === row.por_probar_id).map((r) => r.tienda_id));
  const disponibles = todasTiendas.filter((t) => t.activa && !yaListadas.has(t.id));
  if (!disponibles.length) {
    toast('No hay otra tienda activa disponible para mover este perfume', true);
    return;
  }
  const el = openModal(`
    <h3>Cambiar tienda — ${escapeHtml(row.nombre_perfume)}</h3>
    <p class="import-format">Se mantiene el precio, comentario y modalidad; la disponibilidad vuelve a "con probador".</p>
    <form id="form-cambiar-tienda">
      <div class="form-row">
        <label>Nueva tienda</label>
        <select name="tienda_id" required>
          ${disponibles.map((t) => `<option value="${t.id}">${escapeHtml(t.nombre)}</option>`).join('')}
        </select>
      </div>
      <div class="modal-actions">
        <button type="button" class="btn btn-secondary" data-action="cancel">Cancelar</button>
        <button type="submit" class="btn btn-primary">Cambiar</button>
      </div>
    </form>
  `);
  el.querySelector('[data-action="cancel"]').addEventListener('click', closeModal);
  el.querySelector('#form-cambiar-tienda').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const fd = new FormData(ev.target);
    try {
      await api.cambiarTienda({
        p_por_probar_tienda_id: row.por_probar_tienda_id,
        p_tienda_id: fd.get('tienda_id'),
      });
      closeModal();
      toast('Tienda cambiada');
      render();
    } catch (err) {
      toast('Error: ' + err.message, true);
    }
  });
}

// Las otras filas (tiendas) del mismo perfume en Por Probar.
function otrasTiendasDe(row) {
  return rows.filter((r) => r.por_probar_id === row.por_probar_id && r.por_probar_tienda_id !== row.por_probar_tienda_id);
}

// ['A'] -> 'A'; ['A', 'B'] -> 'A y B'; ['A', 'B', 'C'] -> 'A, B y C'
function listaTiendas(nombres) {
  if (nombres.length <= 1) return nombres.join('');
  return `${nombres.slice(0, -1).join(', ')} y ${nombres[nombres.length - 1]}`;
}

// Solo actúa sobre esta tienda: si el perfume tiene otra tienda con probador,
// únicamente cambia el estado de esta fila; si no (es la única, o las demás
// ya estaban sin probador), el perfume pasa a la sección "Sin Probador".
async function handleSinProbador(row) {
  const otras = otrasTiendasDe(row);
  const hayOtraConProbador = otras.some((r) => r.disponibilidad === 'con_probador');
  const nombre = escapeHtml(row.nombre_perfume);
  const tienda = escapeHtml(row.tienda_nombre);
  let message;
  if (hayOtraConProbador) {
    message = `Se marcará sin probador solo en ${tienda}: "${nombre}" sigue visible ahí con su precio y las otras tiendas no cambian.`;
  } else if (otras.length) {
    message = `Las otras tiendas de "${nombre}" ya estaban sin probador, así que este es su último lugar: pasará a "Sin Probador" para buscarlo en otra tienda.`;
  } else {
    message = `"${nombre}" solo está listado en ${tienda}: pasará a "Sin Probador" para buscarlo en otra tienda (vuelve a Por Probar apenas consiga probador).`;
  }
  const ok = await confirmDialog({
    title: 'Marcar sin probador',
    message,
    confirmLabel: hayOtraConProbador ? 'Marcar sin probador' : 'Mover a Sin Probador',
  });
  if (!ok) return;
  try {
    const r = await api.marcarSinProbador(row.por_probar_tienda_id);
    avisarConDeshacer(
      r.modo === 'fila'
        ? `Sin probador en ${r.tienda}. Las otras tiendas no cambian.`
        : 'Último lugar del perfume: pasó a Sin Probador',
      r.historial_id,
    );
    render();
  } catch (err) {
    toast('Error: ' + err.message, true);
  }
}

async function handleMeGusto(row) {
  const esCompra = row.modalidad === 'comprar_aqui';
  const tiendas = esCompra ? [] : await getTiendas();
  const el = openModal(`
    <h3>Me gustó — ${escapeHtml(row.nombre_perfume)}</h3>
    ${esCompra
      ? `<p>Se moverá a tu <strong>Colección</strong>. Confirma el precio final de compra.</p>
         <form id="form-me-gusto">
           <div class="form-row">
             <label>Precio final</label>
             <input type="number" name="precio" min="0" step="1" value="${row.precio ?? ''}" required />
           </div>
           <div class="modal-actions">
             <button type="button" class="btn btn-secondary" data-action="cancel">Cancelar</button>
             <button type="submit" class="btn btn-success">Mover a Colección</button>
           </div>
         </form>`
      : `<p>Se moverá a <strong>Pendientes de Compra</strong> (modalidad "solo probar" en ${escapeHtml(row.tienda_nombre)}, no se puede comprar ahí).</p>
         <form id="form-me-gusto-pendiente">
           <div class="form-row">
             <label>¿Dónde piensas comprarlo? (opcional, se puede editar después)</label>
             <select name="donde_comprar_tienda_id">
               <option value="">Otro / tienda online (especifica abajo)</option>
               ${tiendas.map((t) => `<option value="${t.id}">${escapeHtml(t.nombre)}</option>`).join('')}
             </select>
           </div>
           <div class="form-row">
             <label>Canal (si no es una tienda del catálogo)</label>
             <input type="text" name="donde_comprar" placeholder="Ej: AliExpress, Falabella online..." />
           </div>
           <div class="modal-actions">
             <button type="button" class="btn btn-secondary" data-action="cancel">Cancelar</button>
             <button type="submit" class="btn btn-success">Mover a Pendientes</button>
           </div>
         </form>`}
  `);
  el.querySelector('[data-action="cancel"]').addEventListener('click', closeModal);
  if (esCompra) {
    el.querySelector('#form-me-gusto').addEventListener('submit', async (ev) => {
      ev.preventDefault();
      const precio = Number(new FormData(ev.target).get('precio'));
      try {
        const historialId = await api.meGusto(row.por_probar_tienda_id, precio, null, null);
        closeModal();
        avisarConDeshacer('Movido a Colección 🎉', historialId);
        render();
      } catch (err) {
        toast('Error: ' + err.message, true);
      }
    });
  } else {
    el.querySelector('#form-me-gusto-pendiente').addEventListener('submit', async (ev) => {
      ev.preventDefault();
      const fd = new FormData(ev.target);
      try {
        const historialId = await api.meGusto(row.por_probar_tienda_id, null, fd.get('donde_comprar') || null, fd.get('donde_comprar_tienda_id') || null);
        closeModal();
        avisarConDeshacer('Movido a Pendientes de Compra', historialId);
        render();
      } catch (err) {
        toast('Error: ' + err.message, true);
      }
    });
  }
}

// alDeshacer: qué vista refrescar al deshacer (por defecto Por Probar; "Ya lo
// compré" también se lanza desde la pestaña Pendientes y pasa la suya).
function avisarConDeshacer(mensaje, historialId, alDeshacer = render) {
  if (!historialId) {
    toast(mensaje);
    return;
  }
  toastConAccion(mensaje, 'Deshacer', async () => {
    try {
      await api.deshacerMovimiento(historialId);
      toast('Movimiento deshecho');
      alDeshacer();
    } catch (err) {
      toast('Error: ' + err.message, true);
    }
  });
}

async function handleNoMeGusto(row) {
  const el = openModal(`
    <h3>No me gustó — ${escapeHtml(row.nombre_perfume)}</h3>
    <p>Se moverá a la <strong>Lista Negra</strong> y se quitará de todas las tiendas donde estaba listado.</p>
    <form id="form-no-me-gusto">
      <div class="form-row">
        <label>Motivo (obligatorio)</label>
        <textarea name="motivo" rows="3" required></textarea>
      </div>
      <div class="modal-actions">
        <button type="button" class="btn btn-secondary" data-action="cancel">Cancelar</button>
        <button type="submit" class="btn btn-danger">Mover a Lista Negra</button>
      </div>
    </form>
  `);
  el.querySelector('[data-action="cancel"]').addEventListener('click', closeModal);
  el.querySelector('#form-no-me-gusto').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const motivo = new FormData(ev.target).get('motivo').trim();
    if (!motivo) return;
    try {
      const historialId = await api.noMeGusto(row.por_probar_tienda_id, motivo);
      closeModal();
      avisarConDeshacer('Movido a Lista Negra', historialId);
      render();
    } catch (err) {
      toast('Error: ' + err.message, true);
    }
  });
}

async function handleAgregarTienda(row, preset = {}) {
  const todasTiendas = await getTiendas();
  const filasPerfume = rows.filter((r) => r.por_probar_id === row.por_probar_id);
  const yaListadas = new Set(filasPerfume.map((r) => r.tienda_id));
  const disponibles = todasTiendas.filter((t) => t.activa && !yaListadas.has(t.id));
  if (!disponibles.length) {
    toast('Ya está listado en todas las tiendas activas', true);
    return;
  }
  // El comentario es del perfume: se precarga el que ya tiene (de la tarjeta
  // tocada o, si esa no tiene, de cualquiera de sus filas). Si el perfume no
  // tiene ninguno y el usuario ya había escrito uno (aviso de duplicados), se
  // usa ese.
  const comentarioActual = row.comentario || (filasPerfume.find((r) => r.comentario) || {}).comentario || '';
  const el = openModal(`
    <h3>Agregar tienda — ${escapeHtml(row.nombre_perfume)}</h3>
    <form id="form-agregar-tienda">
      ${storeAndPriceFieldsHtml(disponibles, { ...preset, comentario: comentarioActual || preset.comentario || '' }, true)}
      <p class="import-format">El comentario es del perfume: si lo cambias aquí, se actualiza en todas sus tiendas.</p>
      <div class="modal-actions">
        <button type="button" class="btn btn-secondary" data-action="cancel">Cancelar</button>
        <button type="submit" class="btn btn-primary">Agregar</button>
      </div>
    </form>
  `);
  el.querySelector('[data-action="cancel"]').addEventListener('click', closeModal);
  el.querySelector('#form-agregar-tienda').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const fd = new FormData(ev.target);
    const normalizar = (t) => (t || '').replace(/\r\n/g, '\n').trim();
    try {
      await api.agregarTiendaAPorProbar({
        p_por_probar_id: row.por_probar_id,
        p_tienda_id: fd.get('tienda_id'),
        p_precio: fd.get('precio') ? Number(fd.get('precio')) : null,
        p_comentario: fd.get('comentario') || null,
        p_disponibilidad: fd.get('disponibilidad'),
        p_modalidad: fd.get('modalidad'),
        p_es_tester: fd.get('es_tester') === 'on',
        p_sincronizar_comentario: normalizar(fd.get('comentario')) !== normalizar(comentarioActual),
      });
      closeModal();
      toast('Tienda agregada');
      render();
    } catch (err) {
      toast('Error: ' + err.message, true);
    }
  });
}

export function storeAndPriceFieldsHtml(tiendas, selected = {}, mostrarTester = false, descartadasPorTienda = new Map()) {
  const sel = {
    tienda_id: selected.tienda_id || '',
    precio: selected.precio ?? '',
    comentario: selected.comentario || '',
    disponibilidad: selected.disponibilidad || 'con_probador',
    modalidad: selected.modalidad || 'comprar_aqui',
    es_tester: selected.es_tester || false,
  };
  return `
    <div class="form-row">
      <label>Tienda</label>
      <select name="tienda_id" required>
        ${tiendas.map((t) => {
          const descarte = descartadasPorTienda.get(t.id);
          if (!descarte) return `<option value="${t.id}" ${t.id === sel.tienda_id ? 'selected' : ''}>${escapeHtml(t.nombre)}</option>`;
          const motivoLabel = descarte.motivo === 'sin_probador' ? 'sin probador' : 'sin stock';
          return `<option value="${t.id}" disabled>${escapeHtml(t.nombre)} — ya descartada (${motivoLabel}, ${formatFecha(descarte.fecha)})</option>`;
        }).join('')}
      </select>
    </div>
    <div class="form-row-inline">
      <div class="form-row">
        <label>Precio</label>
        <input type="number" name="precio" min="0" step="1" value="${escapeHtml(sel.precio)}" />
      </div>
    </div>
    <div class="form-row">
      <label>Comentario</label>
      <textarea name="comentario" rows="2">${escapeHtml(sel.comentario)}</textarea>
    </div>
    <div class="form-row">
      <label>Disponibilidad</label>
      <div class="radio-group">
        <label><input type="radio" name="disponibilidad" value="con_probador" ${sel.disponibilidad === 'con_probador' ? 'checked' : ''} /> Con probador</label>
        <label><input type="radio" name="disponibilidad" value="sin_probador" ${sel.disponibilidad === 'sin_probador' ? 'checked' : ''} /> Sin probador</label>
      </div>
    </div>
    <div class="form-row">
      <label>Modalidad</label>
      <div class="radio-group">
        <label><input type="radio" name="modalidad" value="comprar_aqui" ${sel.modalidad === 'comprar_aqui' ? 'checked' : ''} /> Comprar aquí</label>
        <label><input type="radio" name="modalidad" value="solo_probar" ${sel.modalidad === 'solo_probar' ? 'checked' : ''} /> Solo probar</label>
      </div>
    </div>
    ${mostrarTester ? `
    <div class="form-row">
      <label><input type="checkbox" name="es_tester" ${sel.es_tester ? 'checked' : ''} /> 🧪 Es tester — pedir el tester al comprar</label>
    </div>` : ''}
  `;
}

// ---------------- Nuevo perfume ----------------

document.getElementById('btn-nuevo-perfume').addEventListener('click', async () => {
  const tiendas = (await getTiendas()).filter((t) => t.activa);
  if (!tiendas.length) {
    toast('Primero agrega al menos una tienda activa en la pestaña Tiendas', true);
    return;
  }
  const el = openModal(`
    <h3>Nuevo perfume por probar</h3>
    <form id="form-nuevo-perfume">
      <div class="form-row">
        <label>Nombre del perfume</label>
        <input type="text" name="nombre" required autofocus />
      </div>
      <div class="form-row">
        <label>Referencia / a qué imita (opcional)</label>
        <input type="text" name="referencia" />
      </div>
      <div class="form-row">
        <label>Prioridad (0-10, opcional, la que te dio la IA)</label>
        <input type="number" name="prioridad" min="0" max="10" step="0.1" />
      </div>
      ${storeAndPriceFieldsHtml(tiendas, {}, true)}
      <div class="modal-actions">
        <button type="button" class="btn btn-secondary" data-action="cancel">Cancelar</button>
        <button type="submit" class="btn btn-primary">Guardar</button>
      </div>
    </form>
  `);
  el.querySelector('[data-action="cancel"]').addEventListener('click', closeModal);

  const form = el.querySelector('#form-nuevo-perfume');

  form.addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const fd = new FormData(form);
    const nombre = fd.get('nombre').trim();
    if (!nombre) return;

    const matches = await buscarCoincidencias(nombre);
    if (matches.length) {
      const grupos = agruparPorProbar(matches, rows);
      // confirmDialog/choiceDialog reutilizan el mismo overlay, así que
      // reemplazan el formulario en pantalla; si el usuario confirma, ya
      // tenemos los datos capturados en fd y podemos guardar directamente.
      let decision;
      if (grupos.length) {
        decision = await dialogoDuplicadoPorProbar(matches, grupos, nombre, fd.get('tienda_id'));
      } else {
        const proceed = await confirmDialog({
          title: 'Posible duplicado',
          message: renderCoincidenciasHtml(matches) + '¿Deseas agregarlo de todas formas?',
          confirmLabel: 'Continuar de todas formas',
        });
        decision = proceed ? 'crear' : 'cancelar';
      }
      if (decision === 'cancelar') {
        reopenNuevoPerfumeModal(nombre, fd);
        return;
      }
      if (decision.startsWith('mismo:')) {
        const porProbarId = decision.slice('mismo:'.length);
        const existente = rows.find((r) => r.por_probar_id === porProbarId);
        handleAgregarTienda(existente, {
          tienda_id: fd.get('tienda_id'),
          precio: fd.get('precio'),
          comentario: fd.get('comentario'),
          disponibilidad: fd.get('disponibilidad'),
          modalidad: fd.get('modalidad'),
          es_tester: fd.get('es_tester') === 'on',
        });
        return;
      }
    }

    try {
      const submitBtn = form.querySelector('button[type=submit]');
      submitBtn.disabled = true;
      await api.crearPorProbar({
        p_nombre: nombre,
        p_referencia: fd.get('referencia') || null,
        p_tienda_id: fd.get('tienda_id'),
        p_precio: fd.get('precio') ? Number(fd.get('precio')) : null,
        p_comentario: fd.get('comentario') || null,
        p_disponibilidad: fd.get('disponibilidad'),
        p_modalidad: fd.get('modalidad'),
        p_prioridad: fd.get('prioridad') ? Number(fd.get('prioridad')) : null,
        p_es_tester: fd.get('es_tester') === 'on',
      });
      closeModal();
      toast('Perfume agregado');
      render();
    } catch (err) {
      toast('Error: ' + err.message, true);
    }
  });
});

// Aviso de duplicado cuando alguna coincidencia está en Por Probar: además de
// cancelar / crear igual, permite sumar la tienda al perfume que ya existe.
function dialogoDuplicadoPorProbar(matches, grupos, nombreIngresado, tiendaIdIngresada) {
  const unico = grupos.length === 1;
  return choiceDialog({
    title: 'Posible duplicado',
    message: renderCoincidenciasHtml(matches, { nombreIngresado, gruposPorProbar: grupos }),
    opciones: [
      { label: 'Cancelar', value: 'cancelar', className: 'btn-secondary' },
      ...grupos.map((g) => ({
        label: unico ? 'Es el mismo: agregar como otra tienda' : `Es «${escapeHtml(g.nombre_perfume)}»: agregar como otra tienda`,
        value: `mismo:${g.por_probar_id}`,
        className: 'btn-success',
      })),
      { label: 'Continuar de todas formas', value: 'crear', className: 'btn-primary' },
    ],
    validar: (value) => {
      if (!value.startsWith('mismo:')) return null;
      const grupo = grupos.find((g) => g.por_probar_id === value.slice('mismo:'.length));
      const yaRegistrada = grupo && grupo.tiendas.find((t) => t.tienda_id === tiendaIdIngresada);
      return yaRegistrada
        ? `«${grupo.nombre_perfume}» ya está registrado en ${yaRegistrada.tienda_nombre}. Cancela y elige otra tienda en el formulario, o continúa de todas formas.`
        : null;
    },
  });
}

async function reopenNuevoPerfumeModal(nombre, fd) {
  // El usuario canceló el aviso de duplicado: reabre el formulario con
  // los mismos valores para que pueda corregir el nombre si quiere.
  const tiendas = (await getTiendas()).filter((t) => t.activa);
  const el = openModal(`
    <h3>Nuevo perfume por probar</h3>
    <form id="form-nuevo-perfume">
      <div class="form-row">
        <label>Nombre del perfume</label>
        <input type="text" name="nombre" required value="${escapeHtml(nombre)}" />
      </div>
      <div class="form-row">
        <label>Referencia / a qué imita (opcional)</label>
        <input type="text" name="referencia" value="${escapeHtml(fd.get('referencia') || '')}" />
      </div>
      <div class="form-row">
        <label>Prioridad (0-10, opcional, la que te dio la IA)</label>
        <input type="number" name="prioridad" min="0" max="10" step="0.1" value="${escapeHtml(fd.get('prioridad') || '')}" />
      </div>
      ${storeAndPriceFieldsHtml(tiendas, {
        tienda_id: fd.get('tienda_id'),
        precio: fd.get('precio'),
        comentario: fd.get('comentario'),
        disponibilidad: fd.get('disponibilidad'),
        modalidad: fd.get('modalidad'),
        es_tester: fd.get('es_tester') === 'on',
      }, true)}
      <div class="modal-actions">
        <button type="button" class="btn btn-secondary" data-action="cancel">Cancelar</button>
        <button type="submit" class="btn btn-primary">Guardar de todas formas</button>
      </div>
    </form>
  `);
  el.querySelector('[data-action="cancel"]').addEventListener('click', closeModal);
  el.querySelector('#form-nuevo-perfume').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const fd2 = new FormData(ev.target);
    try {
      await api.crearPorProbar({
        p_nombre: fd2.get('nombre').trim(),
        p_referencia: fd2.get('referencia') || null,
        p_tienda_id: fd2.get('tienda_id'),
        p_precio: fd2.get('precio') ? Number(fd2.get('precio')) : null,
        p_comentario: fd2.get('comentario') || null,
        p_disponibilidad: fd2.get('disponibilidad'),
        p_modalidad: fd2.get('modalidad'),
        p_prioridad: fd2.get('prioridad') ? Number(fd2.get('prioridad')) : null,
        p_es_tester: fd2.get('es_tester') === 'on',
      });
      closeModal();
      toast('Perfume agregado');
      render();
    } catch (err) {
      toast('Error: ' + err.message, true);
    }
  });
}

// Compartido con pendientes.js (Pendientes de Compra) — recibe onDone en vez
// de llamar a un render() fijo, porque puede dispararse desde esa vista o
// desde acá (tarjeta "Pendiente de compra" dentro de Por Probar).
export async function handleYaLoCompre(item, onDone) {
  const tiendas = await getTiendas();
  const el = openModal(`
    <h3>Ya lo compré — ${escapeHtml(item.nombre_perfume)}</h3>
    <form id="form-ya-lo-compre">
      <div class="form-row">
        <label>¿Dónde lo compraste?</label>
        <select name="tienda_id">
          <option value="">Otro / tienda online (especifica abajo)</option>
          ${tiendas.map((t) => `<option value="${t.id}" ${t.id === item.donde_comprar_tienda_id ? 'selected' : ''}>${escapeHtml(t.nombre)}</option>`).join('')}
        </select>
      </div>
      <div class="form-row">
        <label>Canal (si no es una tienda del catálogo)</label>
        <input type="text" name="canal_compra" placeholder="Ej: AliExpress, Falabella online..." value="${escapeHtml(item.donde_comprar || '')}" />
      </div>
      <div class="form-row">
        <label>Precio</label>
        <input type="number" name="precio" min="0" step="1" value="${item.precio_registrado ?? ''}" required />
      </div>
      <div class="modal-actions">
        <button type="button" class="btn btn-secondary" data-action="cancel">Cancelar</button>
        <button type="submit" class="btn btn-success">Mover a Colección</button>
      </div>
    </form>
  `);
  el.querySelector('[data-action="cancel"]').addEventListener('click', closeModal);
  el.querySelector('#form-ya-lo-compre').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const fd = new FormData(ev.target);
    try {
      const historialId = await api.yaLoCompre({
        p_pendiente_id: item.id,
        p_tienda_compra_id: fd.get('tienda_id') || null,
        p_canal_compra: fd.get('canal_compra') || null,
        p_precio: Number(fd.get('precio')),
      });
      closeModal();
      avisarConDeshacer('Compra registrada en Colección', historialId, onDone);
      onDone();
    } catch (err) {
      toast('Error: ' + err.message, true);
    }
  });
}
