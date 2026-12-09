// MCHostKit · atualização do app pela barra do topo.
// Pergunta à Central se há versão nova (ela consulta a última release do GitHub). Se houver, mostra o botão
// verde "Atualizar para vX"; o clique baixa o instalador, que fecha o app, instala e abre de novo.
(() => {
  const t = (s, ...v) => (window.I18N ? I18N.t(s, ...v) : s.replace(/\{(\d)\}/g, (_, n) => v[n - 1]));
  document.addEventListener('DOMContentLoaded', async () => {
    const b = document.getElementById('btAtualizar'); if (!b) return;
    let info;
    try { const r = await fetch('/api/atualizacao', { cache: 'no-store' }); info = await r.json(); } catch (e) { return; }
    if (!info || !info.nova) return;
    const rot = b.querySelector('.rot');
    const rotulo = () => { rot.textContent = t('Atualizar para v{1}', info.nova); };
    rotulo();
    b.dataset.dica = t('Você está na v{1}. Baixa e instala a v{2}; o servidor continua ligado.', info.atual, info.nova);
    b.classList.remove('oculto');
    b.addEventListener('click', async () => {
      if (!confirm(t('Atualizar o MCHostKit para a v{1}? O app fecha, instala e abre de novo sozinho. O servidor do Minecraft continua ligado.', info.nova))) return;
      b.disabled = true; rot.textContent = t('Baixando...');
      let j = null;
      try {
        const r = await fetch('/api/atualizar', { method: 'POST', headers: { 'Content-Type': 'application/json', 'X-Central': '1' }, body: '{}' });
        j = await r.json();
      } catch (e) { }
      if (j && j.ok) { rot.textContent = t('Instalando...'); return; }
      b.disabled = false; rotulo();
      alert(j && j.erro ? j.erro : t('A Central não respondeu.'));
    });
  });
})();
