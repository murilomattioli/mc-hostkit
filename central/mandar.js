// MC SplitKit · "Mandar pro jogo": botão nos cards da galeria (carregado só pela Central).
(() => {
  if (typeof card !== 'function' || typeof ITENS === 'undefined') return;

  const css = document.createElement('style');
  css.textContent = `
.mandar { margin-top:auto; align-self:flex-start; font-size:12px; padding:4px 8px; }
#mjFundo { position:fixed; inset:0; background:rgba(0,0,0,.65); z-index:20; display:none; align-items:center; justify-content:center; padding:12px; }
#mjFundo.on { display:flex; }
#mj { width:min(540px, 100%); max-height:calc(100vh - 24px); overflow:hidden; background:var(--card); border:2px solid #000; box-shadow:inset 2px 2px #2c2c31, inset -2px -2px #111, 6px 6px #000; display:flex; flex-direction:column; }
#mj .mj-topo { display:flex; gap:12px; align-items:center; padding:12px 14px; border-bottom:2px solid #000; background:#1b1b1f; }
#mj .mj-capa { width:96px; height:60px; flex:none; background:#0d0d0f center/cover no-repeat; border:2px solid #000; display:grid; place-items:center; color:#3a3a40; }
#mj .mj-tit { min-width:0; flex:1; display:flex; flex-direction:column; gap:2px; }
#mj .mj-tit small { color:var(--sutil); font-size:11px; text-transform:uppercase; letter-spacing:.04em; }
#mj h2 { font-size:15px; margin:0; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; display:block; min-height:0; }
#mj .mj-fonte { color:var(--apagado); font-size:12px; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
#mj .mj-x { width:36px; height:36px; padding:0; display:grid; place-items:center; flex:none; align-self:flex-start; }
#mj .mj-corpo { overflow:auto; flex:1 1 auto; min-height:0; padding:14px; display:flex; flex-direction:column; gap:14px; }
#mj .passos { list-style:none; margin:0; padding:0; display:grid; grid-template-columns:repeat(3, minmax(0, 1fr)); gap:6px; counter-reset:p; }
#mj .passos li { counter-increment:p; background:#000; border:2px solid #3a3a40; padding:8px; font-size:12px; line-height:1.4; color:var(--apagado); display:flex; flex-direction:column; gap:4px; }
#mj .passos li::before { content:counter(p); width:20px; height:20px; display:grid; place-items:center; background:var(--verdeEsc); color:#fff; font-size:12px; }
#mj .passos b { color:#fff; font-weight:normal; }
#mj fieldset { border:0; margin:0; padding:0; display:flex; flex-direction:column; gap:10px; }
#mj legend { padding:0; margin-bottom:8px; font-size:13px; color:#fff; display:flex; align-items:center; gap:8px; }
#mj legend i.ic { color:var(--apagado); }
#mj .campo { display:flex; flex-direction:column; gap:4px; }
#mj .campo > span { color:var(--apagado); font-size:12px; }
#mj .campo > em { color:var(--sutil); font-size:11px; font-style:normal; }
#mj input[type=text], #mj select { height:36px; padding:0 10px; width:100%; }
#mj .tags { display:flex; flex-wrap:wrap; gap:4px; }
#mj .tags button { font-size:11px; height:26px; min-height:0; padding:0 8px; background:#2a2a30; box-shadow:none; border-color:#3a3a40; text-shadow:none; }
#mj .tags button[aria-pressed=true] { background:var(--verdeEsc); border-color:#000; color:#fff; }
#mj .destino { display:flex; flex-wrap:wrap; gap:6px; align-items:center; font-size:12px; color:var(--apagado); }
#mj .destino b { font-weight:normal; color:#fff; background:#000; border:2px solid #3a3a40; padding:2px 8px; }
#mj .acoes { display:flex; gap:8px; flex-wrap:wrap; align-items:center; padding:12px 14px; border-top:2px solid #000; background:#1b1b1f; }
#mj .acoes button { height:36px; min-height:0; display:inline-flex; align-items:center; gap:8px; }
#mj .status { border:2px solid #3a3a40; background:#000; padding:10px; line-height:1.45; display:none; font-size:12px; }
#mj .status.on { display:block; }
#mj .status.ok { border-color:var(--verde); }
#mj .status.erro { border-color:var(--vermelho); }
#mj .esperaAcoes { display:flex; flex-wrap:wrap; gap:8px; }
#mj .status button { margin-top:8px; height:28px; min-height:0; font-size:12px; padding:0 10px; }
@media (max-width:520px) { #mj .passos { grid-template-columns:1fr; } #mj .passos li { flex-direction:row; align-items:center; } #mj .passos li::before { flex:none; } #mj .mj-capa { display:none; } #mj .acoes button { flex:1 1 auto; justify-content:center; } }
`;
  document.head.appendChild(css);

  const fundo = document.createElement('div'); fundo.id = 'mjFundo';
  fundo.innerHTML = `<div id="mj" role="dialog" aria-modal="true" aria-labelledby="mjTitulo">
  <div class="mj-topo">
    <div class="mj-capa" id="mjCapa"><i data-ic="bloco"></i></div>
    <div class="mj-tit"><small>Adicionar ao jogo</small><h2 id="mjTitulo"></h2><span class="mj-fonte" id="mjFonte"></span></div>
    <button class="mj-x" id="mjX" aria-label="Fechar" data-dica="Fechar (Esc)"><i data-ic="fechar"></i></button>
  </div>
  <div class="mj-corpo">
    <ol class="passos" id="mjPassos" data-dica="Arquivos aceitos: .litematic, .schem, .nbt ou .zip"></ol>
    <fieldset>
      <legend><i data-ic="pasta"></i>Onde guardar no menu Construções</legend>
      <label class="campo"><span>Pasta</span>
        <select id="mjPasta"></select>
        <input type="text" id="mjNova" placeholder="nome da pasta nova (ex.: casas/medievais)" style="display:none">
      </label>
      <div class="campo"><span>Tags</span>
        <input type="text" id="mjTags" aria-label="Tags, separadas por vírgula" placeholder="ex.: casa, medieval">
        <div class="tags" id="mjSug"></div>
        <em>Clique para ligar ou desligar. Servem para achar a construção na busca do jogo.</em>
      </div>
      <label class="campo" id="mjJogRot"><span>Mostrar a prévia no jogo para</span>
        <select id="mjJog"></select>
        <em>O jogador escolhido já recebe o holograma para posicionar.</em>
      </label>
      <div class="destino" id="mjDestino"></div>
    </fieldset>
    <div class="status" id="mjStatus" role="status" aria-live="polite"></div>
    <div id="mjComo" hidden></div>
  </div>
  <div class="acoes">
    <button class="verde" id="mjIr"></button>
    <button id="mjArq" data-dica="Se você já baixou antes, escolha o arquivo no PC"><i data-ic="pasta"></i>Já tenho o arquivo</button>
  </div>
</div>`;
  document.body.appendChild(fundo);
  if (window.UI) UI.pintar(fundo);
  const $m = id => document.getElementById(id);

  async function api(acao, corpo) {
    const r = await fetch('/api/' + acao, { method:'POST', headers:{ 'Content-Type':'application/json', 'X-Central':'1' }, body:JSON.stringify(corpo || {}) });
    const j = await r.json().catch(() => ({ ok:false, erro:'Resposta inválida da Central.' }));
    if (!j.ok) throw new Error(j.erro || 'Falhou.');
    return j;
  }
  const escH = s => String(s).replace(/[&<>"]/g, c => ({ '&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;' }[c]));
  const bonita = p => p.split('/').map(x => x.replace(/-/g, ' ').replace(/^./, c => c.toUpperCase())).join(' › ');

  let it = null, timer = null;
  function status(txt, tipo) { const s = $m('mjStatus'); s.className = 'status on' + (tipo ? ' ' + tipo : ''); s.innerHTML = txt; }
  function ocupado(b) { ['mjIr', 'mjArq'].forEach(id => $m(id).disabled = b); }

  const tagsAtuais = () => $m('mjTags').value.split(',').map(x => x.trim()).filter(Boolean);
  function marcarTags() { const l = tagsAtuais(); $m('mjSug').querySelectorAll('button').forEach(b => b.setAttribute('aria-pressed', l.includes(b.textContent))); }
  function passos(esc) {
    const l = esc
      ? [['Copio', 'a construção escaneada.'], ['Guardo', 'na pasta e com as tags que você escolher.'], ['No jogo', 'tecla B → Construções.']]
      : [['Abro o site', 'e você clica em baixar.'], ['Eu pego', 'o arquivo sozinho: Downloads, Área de Trabalho, Documentos ou a pasta do navegador.'], ['No jogo', 'tecla B → Construções.']];
    $m('mjPassos').innerHTML = l.map(([a, b]) => '<li><span><b>' + a + '</b> ' + b + '</span></li>').join('');
  }

  async function abrir(item) {
    it = item; clearInterval(timer);
    const esc = item[C.fonte] === 'escaneado';
    $m('mjTitulo').textContent = item[C.titulo];
    $m('mjTitulo').title = item[C.titulo];
    $m('mjFonte').textContent = [NOMES_FONTE[item[C.fonte]] || item[C.fonte], item[C.autor] ? 'por ' + item[C.autor] : ''].filter(Boolean).join(' · ');
    const capa = $m('mjCapa');
    capa.style.backgroundImage = item[C.img] ? 'url("' + String(item[C.img]).replace(/"/g, '%22') + '")' : '';
    capa.firstElementChild.style.visibility = item[C.img] ? 'hidden' : '';
    passos(esc);
    $m('mjIr').innerHTML = esc ? '<i data-ic="baixar"></i>Guardar no jogo' : '<i data-ic="link"></i>Abrir site e baixar';
    if (window.UI) UI.pintar($m('mjIr'));
    $m('mjArq').style.display = esc ? 'none' : '';
    $m('mjStatus').className = 'status'; ocupado(false);
    $m('mjDestino').innerHTML = '';
    const sug = [...new Set([item[C.grupo], ...(item[C.tags] || [])].filter(Boolean).map(t => String(t).toLowerCase().slice(0, 32)))].slice(0, 12);
    $m('mjTags').value = sug.slice(0, 4).join(', ');
    $m('mjSug').innerHTML = sug.map(t => '<button type="button">' + escH(t) + '</button>').join('');
    $m('mjSug').querySelectorAll('button').forEach(c => c.onclick = () => {
      const l = tagsAtuais(), t = c.textContent;
      $m('mjTags').value = (l.includes(t) ? l.filter(x => x !== t) : [...l, t]).join(', ');
      marcarTags();
    });
    marcarTags();
    fundo.classList.add('on');
    try {
      const d = (await api('construcoes-info')).dados;
      const ultima = localStorage.getItem('mjPasta') || '';
      $m('mjPasta').innerHTML = '<option value="">Principal (sem pasta)</option>' + d.pastas.map(p => '<option value="' + escH(p) + '">' + escH(bonita(p)) + '</option>').join('') + '<option value="__nova">+ Criar pasta nova...</option>';
      if (d.pastas.includes(ultima)) $m('mjPasta').value = ultima;
      $m('mjNova').style.display = 'none';
      $m('mjJogRot').style.display = d.servidorLigado ? '' : 'none';
      $m('mjJog').innerHTML = '<option value="">Ninguém, só guardar</option>' + (d.jogadores || []).map(j => '<option>' + escH(j) + '</option>').join('');
      if (!d.destinos.length) { status('Ainda não há onde guardar. Crie o servidor na aba Servidor ou abra o Minecraft com o mod Companheiros uma vez.', 'erro'); $m('mjIr').disabled = true; }
      else $m('mjDestino').innerHTML = 'Vai para:' + d.destinos.map(x => '<b>' + escH(x) + '</b>').join('');
    } catch (e) { status(escH(e.message), 'erro'); }
    $m('mjIr').focus();
  }
  function fechar() { fundo.classList.remove('on'); clearInterval(timer); }

  $m('mjPasta').onchange = () => { const n = $m('mjPasta').value === '__nova'; $m('mjNova').style.display = n ? '' : 'none'; if (n) $m('mjNova').focus(); };
  $m('mjX').onclick = fechar;
  $m('mjTags').addEventListener('input', marcarTags);
  fundo.onclick = e => { if (e.target === fundo) fechar(); };
  document.addEventListener('keydown', e => { if (e.key === 'Escape' && fundo.classList.contains('on')) fechar(); });

  async function mandar(modo) {
    const pasta = $m('mjPasta').value === '__nova' ? $m('mjNova').value.trim() : $m('mjPasta').value;
    const corpo = { modo, titulo:it[C.titulo], autor:it[C.autor] || '', fonte:NOMES_FONTE[it[C.fonte]] || it[C.fonte], url:it[C.url], img:it[C.img] || '',
      tags:$m('mjTags').value.split(',').map(x => x.trim()).filter(Boolean), pasta, jogador:$m('mjJog').value };
    ocupado(true);
    try {
      const r = await api('construcao-mandar', corpo);
      if (r.msg === 'Nada escolhido.') { ocupado(false); return; }
      localStorage.setItem('mjPasta', $m('mjPasta').value === '__nova' ? '' : pasta);
      if (modo === 'site') esperando(r.msg); else status(escH(r.msg));
      clearInterval(timer); timer = setInterval(acompanhar, 1200);
    } catch (e) { status(escH(e.message), 'erro'); ocupado(false); }
  }
  // Enquanto espera o download: parar, ou escolher o arquivo à mão (salvou em outra pasta).
  function esperando(texto) {
    const t = $m('mjEsperaTxt'); if (t) { t.textContent = texto; return; }
    status('<span id="mjEsperaTxt">' + escH(texto) + '</span><span class="esperaAcoes"><button id="mjOutra">Salvei em outra pasta</button><button id="mjCancelar">Parar</button></span>');
    $m('mjCancelar').onclick = () => api('construcao-cancelar').catch(() => {});
    $m('mjOutra').onclick = async () => {
      clearInterval(timer);
      try { await api('construcao-cancelar'); } catch {}
      for (let i = 0; i < 20; i++) {
        try { const s = await (await fetch('/api/importar')).json(); if (!s.rodando) break; } catch {}
        await new Promise(r => setTimeout(r, 300));
      }
      mandar('arquivo');
    };
  }
  async function acompanhar() {
    let s; try { s = await (await fetch('/api/importar')).json(); } catch { return; }
    if (s.rodando) { if (s.texto && !/^Esperando/.test(s.texto)) status(escH(s.texto)); else if (s.texto) esperando(s.texto); return; }
    clearInterval(timer); ocupado(false);
    if (s.fase === 'pronto' && s.resultado) {
      const r = s.resultado;
      status('Pronto! Guardado em ' + escH(r.destinos.join(' e ')) + ':<br>' + r.caminhos.map(c => '• ' + escH(c)).join('<br>') +
        (r.avisos && r.avisos.length ? '<br><br>' + r.avisos.map(escH).join('<br>') : '<br><br>No jogo: tela B → Construções (ou /npc construcoes).'), 'ok');
    } else if (s.fase === 'cancelado') status('Parei de esperar.');
    else if (s.erro) status(escH(s.erro), 'erro');
  }
  $m('mjIr').onclick = () => mandar(it[C.fonte] === 'escaneado' ? 'escaneado' : 'site');
  $m('mjArq').onclick = () => mandar('arquivo');

  // Acrescenta o botão em cada card desenhado pela galeria.
  const cardOriginal = card;
  card = function (i) {
    const el = cardOriginal(i);
    const b = document.createElement('button'); b.className = 'mandar';
    b.innerHTML = '<i data-ic="mais"></i>Adicionar ao jogo';
    b.dataset.dica = 'Guarda no menu Construções do mod, para usar no jogo.\nVocê escolhe a pasta e as tags antes.';
    if (window.UI) UI.pintar(b);
    b.onclick = () => abrir(ITENS[i]);
    el.querySelector('.corpo').appendChild(b);
    return el;
  };
  render();
})();
