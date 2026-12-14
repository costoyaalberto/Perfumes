const overlay = document.getElementById('modal-overlay');
const box = document.getElementById('modal-box');

export function openModal(html) {
  box.innerHTML = html;
  overlay.classList.remove('hidden');
  return box;
}

export function closeModal() {
  overlay.classList.add('hidden');
  box.innerHTML = '';
}

overlay.addEventListener('click', (e) => {
  if (e.target === overlay) closeModal();
});

// Diálogo con N salidas. opciones: [{ label, value, className }]; resuelve con
// el value de la opción tocada. validar(value) puede devolver un texto de
// error: en ese caso el diálogo sigue abierto y lo muestra ahí mismo.
export function choiceDialog({ title, message, opciones, validar }) {
  return new Promise((resolve) => {
    const el = openModal(`
      <h3>${title}</h3>
      <div>${message}</div>
      <p class="error-text" data-role="error" style="display:none; margin-top:10px;"></p>
      <div class="modal-actions" style="flex-wrap:wrap;">
        ${opciones.map((o, i) => `<button type="button" class="btn ${o.className || 'btn-secondary'}" data-opcion="${i}">${o.label}</button>`).join('')}
      </div>
    `);
    const errorEl = el.querySelector('[data-role="error"]');
    el.querySelectorAll('[data-opcion]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const { value } = opciones[Number(btn.dataset.opcion)];
        const error = validar ? validar(value) : null;
        if (error) {
          errorEl.textContent = error;
          errorEl.style.display = '';
          return;
        }
        closeModal();
        resolve(value);
      });
    });
  });
}

export function confirmDialog({ title, message, confirmLabel = 'Confirmar', danger = false }) {
  return new Promise((resolve) => {
    const el = openModal(`
      <h3>${title}</h3>
      <p>${message}</p>
      <div class="modal-actions">
        <button type="button" class="btn btn-secondary" data-action="cancel">Cancelar</button>
        <button type="button" class="btn ${danger ? 'btn-danger' : 'btn-primary'}" data-action="ok">${confirmLabel}</button>
      </div>
    `);
    el.querySelector('[data-action="cancel"]').addEventListener('click', () => {
      closeModal();
      resolve(false);
    });
    el.querySelector('[data-action="ok"]').addEventListener('click', () => {
      closeModal();
      resolve(true);
    });
  });
}
