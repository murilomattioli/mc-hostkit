// MCHostKit · ícones em pixel art e dicas flutuantes no estilo do jogo (mesmo padrão do HUD do MC SplitKit).
// Uso: <i data-ic="copiar"></i> vira o ícone; qualquer elemento com data-dica (ou title) ganha a dica ao parar o mouse.
(() => {
  // '#' = cor do texto, 'o' = meio-tom da mesma cor, '.' = vazio. 1 célula = 2 px.
  const MAPAS = {
    play: ['#.....', '##....', '###...', '####..', '####..', '###...', '##....', '#.....'],
    pasta: ['###.....', '#oo#....', '#oo#####', '#oooooo#', '#oooooo#', '#oooooo#', '########'],
    salvar: ['#######.', '#.####.#', '#.####.#', '#......#', '#.####.#', '#.#oo#.#', '########'],
    atualizar: ['..####..', '.#....##', '#....###', '#.......', '.......#', '###....#', '##....#.', '..####..'],
    mais: ['..##..', '..##..', '######', '######', '..##..', '..##..'],
    lixeira: ['..####..', '########', '........', '.#o##o#.', '.#o##o#.', '.#o##o#.', '..####..'],
    baixar: ['...##...', '...##...', '...##...', '.######.', '..####..', '...##...', '........', '########'],
    bloco: ['########', '########', '#o#oo#o#', '#oooooo#', '#oooooo#', '#oooooo#', '########'],
    disco: ['########', '#oooooo#', '#oooooo#', '########', '#oooo#.#', '########'],
    servidor: ['########', '#oooo#.#', '########', '#oooo#.#', '########', '#oooo#.#', '########'],
    engrenagem: ['...##...', '.#.##.#.', '..####..', '###..###', '###..###', '..####..', '.#.##.#.', '...##...'],
    perfil: ['########', '#oooooo#', '#o#oo#o#', '#oooooo#', '#oo##oo#', '#oooooo#', '########'],
    copiar: ['..######', '..#oooo#', '######o#', '#oooo#o#', '#oooo#o#', '#oooo###', '#oooo#..', '######..'],
    coroa: ['#..##..#', '##.##.##', '########', '#oooooo#', '########'],
    fechar: ['##....##', '.##..##.', '..####..', '...##...', '..####..', '.##..##.', '##....##'],
    energia: ['...##...', '.#.##.#.', '#..##..#', '#......#', '#......#', '.#....#.', '..####..'],
    globo: ['..####..', '.#o##o#.', '#oo##oo#', '########', '#oo##oo#', '.#o##o#.', '..####..'],
    terminal: ['########', '#oooooo#', '#o#oooo#', '#oo#ooo#', '#o#o##o#', '#oooooo#', '########'],
    casa: ['...##...', '..####..', '.######.', '########', '.#oooo#.', '.#o##o#.', '.#o##o#.'],
    relogio: ['..####..', '.#o#oo#.', '#oo#ooo#', '#oo###o#', '#oooooo#', '.#oooo#.', '..####..'],
    info: ['..##..', '......', '.###..', '..##..', '..##..', '.####.'],
    chave: ['.###....', '#ooo#...', '#ooo####', '#ooo#o#o', '.###....'],
    carta: ['########', '##oooo##', '#o#oo#o#', '#oo##oo#', '#oooooo#', '#oooooo#', '########'],
    discord: ['.#....#.', '########', '########', '##.##.##', '########', '###..###', '.#....#.'],
    lupa: ['.####...', '#oooo#..', '#oooo#..', '#oooo#..', '.####...', '....##..', '.....##.', '......##'],
    filtro: ['########', '.#oooo#.', '..#oo#..', '...##...', '...##...', '...##...'],
    estrela: ['...#...', '..###..', '#######', '.#####.', '..###..', '.##.##.', '##...##'],
    limpar: ['##....##', '.##..##.', '..####..', '...##...', '..####..', '.##..##.', '##....##'],
    certo: ['.......#', '......##', '#....##.', '##..##..', '.####...', '..##....'],
    link: ['....####', '.....###', '....####', '#..###.#', '#.###...', '#..#....', '#.......', '#####...']
  };
  const cache = {};
  function svg(nome) {
    if (cache[nome]) return cache[nome];
    const m = MAPAS[nome]; if (!m) return '';
    let cheio = '', meio = '';
    m.forEach((l, y) => [...l].forEach((c, x) => {
      const r = `M${x} ${y}h1v1h-1z`;
      if (c === '#') cheio += r; else if (c === 'o') meio += r;
    }));
    const w = m[0].length, h = m.length;
    return cache[nome] = `<svg viewBox="0 0 ${w} ${h}" width="${w * 2}" height="${h * 2}" aria-hidden="true" focusable="false" shape-rendering="crispEdges"><path d="${meio}" fill="currentColor" opacity=".45"/><path d="${cheio}" fill="currentColor"/></svg>`;
  }
  function pintar(raiz) {
    (raiz || document).querySelectorAll('i[data-ic]').forEach(i => {
      if (i.dataset.icFeito === i.dataset.ic) return;
      i.innerHTML = svg(i.dataset.ic); i.dataset.icFeito = i.dataset.ic; i.classList.add('ic');
    });
    // title nativo vira dica do jogo (e continua acessível pelo aria-label/description).
    (raiz || document).querySelectorAll('[title]').forEach(e => {
      if (!e.dataset.dica) e.dataset.dica = e.title;
      if (!e.getAttribute('aria-label') && !e.textContent.trim()) e.setAttribute('aria-label', e.title);
      e.removeAttribute('title');
    });
    // Botão só de ícone: o leitor de tela lê a dica como nome.
    (raiz || document).querySelectorAll('button[data-dica]:not([aria-label])').forEach(b => {
      if (!b.textContent.trim()) b.setAttribute('aria-label', b.dataset.dica.split('\n')[0]);
    });
  }

  const css = document.createElement('style');
  css.textContent = `
i.ic { display:inline-flex; flex:none; line-height:0; filter:drop-shadow(2px 2px 0 #3f3f3f); }
button:disabled i.ic, .apagado i.ic { filter:none; }
button:has(> i.ic), button:has(> .ics), a:has(> i.ic) { display:inline-flex; align-items:center; gap:8px; }
.ics { display:inline-flex; align-items:center; gap:3px; }
:where(button.so-ic) { padding:6px 8px; justify-content:center; min-width:34px; }
:where(button.mini.so-ic) { padding:3px 6px; min-width:28px; }
[data-dica].ajuda { cursor:help; text-decoration:underline dotted #6e6e78; text-underline-offset:4px; }
button.info { padding:0; min-width:0; min-height:0; width:22px; height:22px; justify-content:center; background:#2c2c31; box-shadow:inset 2px 2px #3a3a40, inset -2px -2px #18181b; color:var(--apagado, #b0b0b8); }
#dicaJogo { position:fixed; z-index:50; max-width:min(360px, calc(100vw - 16px)); padding:8px 12px 9px; background:#100010; color:#fff;
  font:13px/1.5 Monocraft, 'Segoe UI', sans-serif; text-shadow:1px 1px #3f3f3f; pointer-events:none; text-wrap:pretty;
  border:2px solid transparent; border-image:linear-gradient(#5000ff, #28007f) 1; outline:2px solid #100010; outline-offset:0;
  box-shadow:4px 4px 0 #0008; opacity:0; transform:translateY(2px);
  transition:opacity .12s cubic-bezier(.2,.8,.2,1), transform .12s cubic-bezier(.2,.8,.2,1); }
#dicaJogo .t { color:#fff; }
#dicaJogo .l { color:#aaa; text-shadow:1px 1px #2a2a2a; margin-top:4px; }
#dicaJogo .t + .l { margin-top:7px; padding-top:7px; border-top:2px solid #2a1050; }
#dicaJogo.on { opacity:1; transform:none; }
@media (prefers-reduced-motion:reduce) { #dicaJogo { transition:none; } }`;
  document.head.append(css);

  // Dica flutuante: aparece depois de 350 ms parado (ou no foco do teclado); some ao sair, rolar ou Esc.
  let dica, alvo = null, timer = 0;
  function mostrar(el) {
    const txt = el.dataset.dica; if (!txt) return;
    if (!dica) { dica = document.createElement('div'); dica.id = 'dicaJogo'; dica.setAttribute('role', 'tooltip'); document.body.append(dica); }
    // 1ª linha = título (branco); as outras = detalhes (cinza), como a descrição de item do jogo.
    const linhas = txt.split('\n').map(x => x.trim()).filter(Boolean);
    dica.replaceChildren(...linhas.map((x, i) => { const d = document.createElement('div'); d.className = i ? 'l' : 't'; d.textContent = x; return d; })); dica.classList.remove('on'); dica.style.left = '0px'; dica.style.top = '0px';
    const r = el.getBoundingClientRect(), d = dica.getBoundingClientRect(), m = 8;
    let x = Math.min(Math.max(m, r.left), innerWidth - d.width - m);
    let y = r.bottom + 6; if (y + d.height > innerHeight - m) y = r.top - d.height - 6;
    dica.style.left = x + 'px'; dica.style.top = Math.max(m, y) + 'px';
    requestAnimationFrame(() => dica.classList.add('on'));
  }
  function esconder() { clearTimeout(timer); alvo = null; if (dica) dica.classList.remove('on'); }
  const achar = e => e.target.closest && e.target.closest('[data-dica]');
  document.addEventListener('mouseover', e => {
    const el = achar(e); if (el === alvo) return;
    esconder(); if (!el) return;
    alvo = el; timer = setTimeout(() => mostrar(el), 350);
  });
  document.addEventListener('focusin', e => { const el = achar(e); esconder(); if (el && el.matches(':focus-visible')) { alvo = el; mostrar(el); } });
  document.addEventListener('focusout', esconder);
  document.addEventListener('scroll', esconder, true);
  document.addEventListener('keydown', e => { if (e.key === 'Escape') esconder(); });
  document.addEventListener('click', e => {
    // Botão (i): no toque não existe "parar o mouse", então o clique alterna a dica.
    const el = e.target.closest && e.target.closest('button.info[data-dica]');
    if (!el) { esconder(); return; }
    if (alvo === el && dica && dica.classList.contains('on')) esconder(); else { esconder(); alvo = el; mostrar(el); }
  });

  // Barra do topo: a Central já manda a barra pronta dentro do HTML (Get-NavCentral em central.ps1),
  // assim ela aparece no primeiro desenho da página, sem pular.
  // A barra é desenhada já: o script vem logo depois dela.
  pintar(document.querySelector('.central-nav'));

  window.UI = { svg, pintar };
  function iniciar() {
    pintar();
    new MutationObserver(ms => {
      const raizes = new Set();
      for (const m of ms) for (const n of m.addedNodes) if (n.nodeType === 1) raizes.add(n.parentNode || n);
      raizes.forEach(r => pintar(r));
    })
      .observe(document.body, { childList: true, subtree: true });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', iniciar); else iniciar();
})();
