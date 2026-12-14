import { api } from './api.js';
import { esNombreSimilar, formatCLP, formatFecha, escapeHtml } from './utils.js';

const FUENTE_LABEL = {
  coleccion: 'tu colección',
  lista_negra: 'tu lista negra',
  pendientes_compra: 'pendientes de compra',
  por_probar: 'por probar',
};

export async function buscarCoincidencias(nombre) {
  if (!nombre || !nombre.trim()) return [];
  const candidatos = await api.listarCandidatosDuplicado();
  return candidatos.filter((c) => esNombreSimilar(c.nombre_perfume, nombre));
}

// Agrupa las coincidencias de "por probar" por perfume existente (una
// coincidencia por tienda en el RPC), con sus tiendas y precios, usando las
// filas de listar_por_probar que la vista ya tiene cargadas.
export function agruparPorProbar(matches, rows) {
  const nombres = new Set(matches.filter((m) => m.fuente === 'por_probar').map((m) => m.nombre_perfume));
  const grupos = new Map();
  for (const r of rows) {
    if (!nombres.has(r.nombre_perfume)) continue;
    if (!grupos.has(r.por_probar_id)) {
      grupos.set(r.por_probar_id, { por_probar_id: r.por_probar_id, nombre_perfume: r.nombre_perfume, tiendas: [] });
    }
    grupos.get(r.por_probar_id).tiendas.push({ tienda_id: r.tienda_id, tienda_nombre: r.tienda_nombre, precio: r.precio });
  }
  return [...grupos.values()];
}

// Con gruposPorProbar + nombreIngresado, las coincidencias de "por probar"
// se muestran una vez por perfume existente (nombre completo junto a lo que
// escribió el usuario, tiendas y precios) en vez de una línea por tienda.
export function renderCoincidenciasHtml(matches, { nombreIngresado = '', gruposPorProbar = [] } = {}) {
  if (!matches.length) return '';
  const agrupados = new Set(gruposPorProbar.map((g) => g.nombre_perfume));
  const items = matches
    .filter((m) => !(m.fuente === 'por_probar' && agrupados.has(m.nombre_perfume)))
    .map((m) => {
      const fuente = FUENTE_LABEL[m.fuente] || m.fuente;
      let detalle = `Ya está en ${fuente}`;
      if (m.fuente === 'coleccion') detalle += ` (comprado el ${formatFecha(m.fecha)})`;
      if (m.fuente === 'lista_negra') detalle += ` — rechazado el ${formatFecha(m.fecha)} por: ${escapeHtml(m.motivo || '')}`;
      if (m.fuente === 'pendientes_compra') detalle += ` (probado en ${escapeHtml(m.tienda_nombre || '—')} el ${formatFecha(m.fecha)})`;
      if (m.fuente === 'por_probar') detalle += ` (listado en ${escapeHtml(m.tienda_nombre || '—')})`;
      return `<li><strong>${escapeHtml(m.nombre_perfume)}</strong>: ${detalle}</li>`;
    });
  const itemsGrupos = gruposPorProbar.map((g) => {
    const tiendas = g.tiendas
      .map((t) => `${escapeHtml(t.tienda_nombre || '—')} (${t.precio != null ? formatCLP(t.precio) : 'sin precio'})`)
      .join(', ');
    const escribiste = nombreIngresado ? ` — escribiste «${escapeHtml(nombreIngresado)}»` : '';
    return `<li><strong>${escapeHtml(g.nombre_perfume)}</strong>${escribiste}: Ya está en por probar en ${tiendas}</li>`;
  });
  return `<div class="warning-box"><strong>⚠ Posibles coincidencias encontradas:</strong><ul>${[...itemsGrupos, ...items].join('')}</ul></div>`;
}
