// MCHostKit · idioma da Central (pt-BR ou inglês).
// O texto em português no código é a chave; central/i18n/en.json diz como fica em inglês.
// Em inglês, tudo o que entra na página (texto, dica, placeholder, aria-label) é trocado ao aparecer,
// então as telas continuam escrevendo em português e o servidor também (msg/erro das APIs).
// Chaves com {1}, {2}... são modelos: "Jogando: {1}" casa com "Jogando: Ana, Bia".
// Vem no <head>, antes do corpo, para traduzir enquanto a página é montada (sem piscar em português).
(() => {
  const CHAVE = 'mchk-idioma';
  const salvo = (() => { try { return localStorage.getItem(CHAVE); } catch (e) { return null; } })();
  const lang = salvo === 'pt' || salvo === 'en' ? salvo : (/^pt/i.test(navigator.language || '') ? 'pt' : 'en');
  const EN = lang === 'en' ? (window.I18N_EN || {}) : {};
  const locale = lang === 'en' ? 'en-US' : 'pt-BR';
  document.documentElement.lang = lang === 'en' ? 'en' : 'pt-BR';

  // Modelos: "{n}" vira um grupo; o texto fixo é escapado para a expressão regular.
  const esc = s => s.replace(/[.*+?^$()|[\]\\]/g, '\\$&');
  const modelos = [];
  for (const k of Object.keys(EN)) {
    if (!/\{\d\}/.test(k)) continue;
    const ordem = [];
    const rx = esc(k).replace(/\\?\{(\d)\\?\}/g, (_, n) => { ordem.push(+n); return '([^\\n]+?)'; });
    modelos.push({ rx: new RegExp('^' + rx + '$'), ordem, en: EN[k], fixo: k.replace(/\{\d\}/g, '').length });
  }
  modelos.sort((a, b) => b.fixo - a.fixo); // o modelo mais específico ganha

  const faltam = new Set();
  // Textos já em inglês (a página repassa o que acabou de traduzir): não contam como faltando.
  const jaIngles = new Set(Object.values(EN).flatMap(v => [v, ...v.split('\n')]));
  const temPt = s => /[a-zà-ú]{3}/i.test(s) && /[ãõçáéíóúâêôà]|\b(o|a|os|as|de|do|da|em|no|na|para|com|não|um|uma|que|se|ou)\b/i.test(s);
  function exato(s) {
    if (Object.prototype.hasOwnProperty.call(EN, s)) return EN[s];
    for (const m of modelos) {
      const r = m.rx.exec(s); if (!r) continue;
      const vals = {}; m.ordem.forEach((n, i) => vals[n] = trTrecho(r[i + 1]) ?? r[i + 1]);
      // Um valor que ainda é frase em português indica que o modelo pegou texto demais ("Copiar {1}" em
      // "Copiar um convite pronto..."): melhor deixar a frase inteira para a lista do que meio traduzida.
      // Nomes próprios (mundos, jogadores) começam com maiúscula e passam.
      if (m.ordem.some((n, i) => vals[n] === r[i + 1] && /^[a-zà-ú]/.test(r[i + 1]) && /\s/.test(r[i + 1].trim()) && temPt(r[i + 1]))) continue;
      return m.en.replace(/\{(\d)\}/g, (_, n) => vals[n] ?? '');
    }
    return null;
  }
  // Um pedaço que é ele mesmo um texto conhecido (ex.: o nome de uma tarefa dentro de "Espere terminar: {1}.").
  function trTrecho(v) { return Object.prototype.hasOwnProperty.call(EN, v) ? EN[v] : null; }
  function tr(s) {
    if (lang !== 'en' || s == null) return s;
    s = String(s);
    const t = s.trim(); if (!t) return s;
    let r = exato(t);
    if (r == null && t.includes('\n')) {
      // Dica com várias linhas: cada linha é traduzida sozinha.
      // Linha sem cara de português (um caminho, um endereço) fica como está.
      const ls = t.split('\n').map(l => !l.trim() ? l : (exato(l.trim()) ?? (temPt(l) ? null : l)));
      if (ls.every(l => l != null)) r = ls.join('\n');
    }
    if (r == null) {
      // Mensagens montadas de várias frases (ex.: o servidor junta dois avisos).
      const fr = t.split(/(?<=[.!?:])\s+/);
      if (fr.length > 1) { const ts = fr.map(exato); if (ts.every(x => x != null)) r = ts.join(' '); }
    }
    if (r == null) { if (temPt(t) && !t.split('\n').every(l => !l.trim() || jaIngles.has(l.trim()))) faltam.add(t); return s; }
    return s.replace(t, r);
  }
  // Formata um texto com valores: t('Jogando: {1}', nomes). Em português só troca os {n}.
  function t(k, ...vals) {
    const base = lang === 'en' && Object.prototype.hasOwnProperty.call(EN, k) ? EN[k] : k;
    return base.replace(/\{(\d)\}/g, (_, n) => vals[n - 1] ?? '');
  }

  // ---------- troca na página ----------
  const ATRIBUTOS = ['data-dica', 'placeholder', 'aria-label', 'title', 'alt'];
  const PULAR = 'script,style,code,pre,textarea,#log,[translate="no"]';
  const pular = el => el && el.closest && el.closest(PULAR);
  function noTexto(n) {
    if (pular(n.parentElement)) return;
    const novo = tr(n.data); if (novo !== n.data) n.data = novo;
  }
  function noElemento(el) {
    if (pular(el)) return;
    for (const a of ATRIBUTOS) if (el.hasAttribute(a)) { const v = el.getAttribute(a), novo = tr(v); if (novo !== v) el.setAttribute(a, novo); }
  }
  function varrer(raiz) {
    if (raiz.nodeType === 3) { noTexto(raiz); return; }
    if (raiz.nodeType !== 1) return;
    if (pular(raiz)) return;
    noElemento(raiz);
    const w = document.createTreeWalker(raiz, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, {
      acceptNode: n => n.nodeType === 1 && n.matches(PULAR) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT });
    for (let n = w.nextNode(); n; n = w.nextNode()) n.nodeType === 3 ? noTexto(n) : noElemento(n);
  }

  if (lang === 'en') {
    new MutationObserver(ms => {
      for (const m of ms) {
        if (m.type === 'childList') m.addedNodes.forEach(varrer);
        else if (m.type === 'characterData') noTexto(m.target);
        else if (m.type === 'attributes') noElemento(m.target);
      }
    }).observe(document.documentElement, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ATRIBUTOS });
    if (document.title) document.title = tr(document.title);
    // Caixas do navegador também falam inglês.
    const conf = window.confirm.bind(window), alerta = window.alert.bind(window), perg = window.prompt.bind(window);
    window.confirm = m => conf(tr(m));
    window.alert = m => alerta(tr(m));
    window.prompt = (m, v) => perg(tr(m), v);
  }

  // Botão de idioma na barra do topo (vem pronto do servidor, com id btIdioma). Mostra o idioma atual e abre
  // um menu com os idiomas, cada um no próprio idioma; trocar recarrega a página (o menu avisa antes).
  const IDIOMAS = [['pt', 'Português (Brasil)'], ['en', 'English']];
  document.addEventListener('DOMContentLoaded', () => {
    const b = document.getElementById('btIdioma'); if (!b) return;
    b.querySelector('.rot').textContent = lang === 'en' ? 'EN' : 'PT';
    b.dataset.dica = 'Idioma · Language';
    b.setAttribute('aria-label', 'Idioma · Language');
    b.setAttribute('aria-haspopup', 'menu'); b.setAttribute('aria-expanded', 'false');
    const m = document.createElement('div');
    m.id = 'menuIdioma'; m.className = 'menu-idioma oculto'; m.setAttribute('role', 'menu'); m.setAttribute('translate', 'no');
    for (const [cod, nome] of IDIOMAS) {
      const it = document.createElement('button');
      it.type = 'button'; it.setAttribute('role', 'menuitemradio'); it.setAttribute('aria-checked', String(cod === lang));
      it.dataset.idioma = cod; it.innerHTML = '<span class="marca-idioma"></span>';
      it.append(nome);
      m.append(it);
    }
    const nota = document.createElement('p');
    nota.textContent = lang === 'en' ? 'The page reloads in the chosen language.' : 'A página recarrega no idioma escolhido.';
    m.append(nota);
    b.after(m);
    const fechar = () => { m.classList.add('oculto'); b.setAttribute('aria-expanded', 'false'); };
    b.addEventListener('click', e => {
      e.stopPropagation();
      const abrir = m.classList.contains('oculto');
      m.classList.toggle('oculto', !abrir); b.setAttribute('aria-expanded', String(abrir));
      if (abrir) m.querySelector('[aria-checked="true"]').focus();
    });
    m.addEventListener('click', e => {
      const it = e.target.closest('[data-idioma]'); if (!it) return;
      if (it.dataset.idioma === lang) { fechar(); b.focus(); return; }
      try { localStorage.setItem(CHAVE, it.dataset.idioma); } catch (er) { }
      location.reload();
    });
    document.addEventListener('click', e => { if (!m.contains(e.target)) fechar(); });
    document.addEventListener('keydown', e => { if (e.key === 'Escape' && !m.classList.contains('oculto')) { fechar(); b.focus(); } });
  });

  window.I18N = { lang, locale, tr, t, faltam };
})();
