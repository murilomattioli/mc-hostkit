# MC SplitKit - Central: site local (só neste PC) com a Galeria de construções e o controle do servidor.
# Abre em http://localhost:<porta>/. O acesso exige o link com a chave gerado pelo painel (cookie HttpOnly).
# -Imprimir: escreve "LINK <url>" na saída quando a Central estiver pronta (usado pelo app MCHostKit).
param([switch]$Abrir, [switch]$Imprimir)

. "$PSScriptRoot\common.ps1"
. "$PSScriptRoot\servidor.ps1"
. "$PSScriptRoot\mover-saves.ps1"
. "$PSScriptRoot\convites.ps1"

$cfgSrv = Read-ServidorConfig
$porta = [int]$cfgSrv.centralPorta
$token = [string]$cfgSrv.centralToken
$base = "http://localhost:$porta"
$linkEntrar = "$base/entrar?t=$token"

# Já está aberta? Então só abre o navegador.
$teste = New-Object Net.Sockets.TcpClient
try { $teste.Connect('127.0.0.1', $porta); $jaAberta = $true } catch { $jaAberta = $false } finally { $teste.Close() }
function Write-LinkPronto { if ($Imprimir) { [Console]::Out.WriteLine("LINK $linkEntrar"); [Console]::Out.Flush() } }
if ($jaAberta) { Write-LinkPronto; if ($Abrir) { Start-Process $linkEntrar }; return }

$mc = Get-PastaMinecraft
$pastaWww = Join-Path (Split-Path -Parent $PSScriptRoot) 'central'
$pastaGaleria = Join-Path $Script:KitDir 'galeria'
$pastaFontes = Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\fonts'

$http = New-Object Net.HttpListener
$http.Prefixes.Add("$base/")
$http.Start()
Write-LinkPronto
if ($Abrir) { Start-Process $linkEntrar }

# ---------- tarefas demoradas (criar, desligar, backup...) rodam em segundo plano ----------
$Script:Tarefa = [hashtable]::Synchronized(@{ nome = ''; rodando = $false; texto = ''; erro = ''; fim = $null })
$Script:AvisoRecuperacao = $null
try { $Script:AvisoRecuperacao = Repair-MoverInterrompido } catch { }
$Script:TarefaPs = $null

function Start-Tarefa([string]$nome, [string]$codigo, $arg = $null, [string]$tipo = '') {
  if ($Script:Tarefa.rodando) { throw "Espere terminar: $($Script:Tarefa.nome)." }
  # Campos de andamento detalhado (usados pela mudança dos saves).
  foreach ($k in @('etapa', 'etapaNome', 'itemAtual', 'itens', 'rotuloItem', 'bytesFeitos', 'bytesTotal', 'arquivo', 'inicioEtapa', 'resultado')) { $Script:Tarefa[$k] = $null }
  $Script:Tarefa.cancelar = $false; $Script:Tarefa.tipo = $tipo; $Script:Tarefa.inicio = (Get-Date).ToString('o')
  $Script:Tarefa.nome = $nome; $Script:Tarefa.rodando = $true; $Script:Tarefa.texto = "$nome..."; $Script:Tarefa.erro = ''; $Script:Tarefa.fim = $null
  if ($Script:TarefaPs) { $Script:TarefaPs.Dispose() }
  $ps = [powershell]::Create()
  [void]$ps.AddScript({
    param($tools, $tarefa, $mc, $codigo, $arg)
    try {
      . "$tools\common.ps1"; . "$tools\servidor.ps1"; . "$tools\mover-saves.ps1"
      $progresso = { param($t) $tarefa.texto = $t }
      $r = & ([scriptblock]::Create($codigo))
      $tarefa.texto = [string]($r | Select-Object -Last 1)
    } catch { $tarefa.erro = $_.Exception.Message; $tarefa.texto = '' }
    finally { $tarefa.rodando = $false; $tarefa.fim = (Get-Date).ToString('o') }
  }).AddArgument($PSScriptRoot).AddArgument($Script:Tarefa).AddArgument($mc).AddArgument($codigo).AddArgument($arg)
  [void]$ps.BeginInvoke()
  $Script:TarefaPs = $ps
}

# ---------- endereço público (playit.gg): o cadastro espera o usuário aprovar no site, então roda à parte ----------
$Script:Playit = [hashtable]::Synchronized(@{ fase = ''; texto = ''; link = ''; erro = ''; cancelar = $false; rodando = $false })
$Script:PlayitPs = $null

function Start-PlayitAtivacao {
  if ($Script:Playit.rodando) { throw 'A ativação já está em andamento.' }
  $c = Read-ServidorConfig
  $Script:Playit.fase = 'preparando'; $Script:Playit.texto = 'Começando...'; $Script:Playit.link = ''; $Script:Playit.erro = ''
  $Script:Playit.cancelar = $false; $Script:Playit.rodando = $true
  if ($Script:PlayitPs) { $Script:PlayitPs.Dispose() }
  $ps = [powershell]::Create()
  [void]$ps.AddScript({
    param($tools, $st, $porta, $ligado)
    try {
      . "$tools\common.ps1"; . "$tools\servidor.ps1"
      Invoke-PlayitAtivacao $st $porta $ligado
    } catch {
      $st.fase = if ($_.Exception.Message -eq 'Cancelado.') { '' } else { 'erro' }
      $st.erro = if ($st.fase) { Get-ErroPlayitAmigavel $_.Exception.Message } else { '' }
      $st.texto = ''; $st.link = ''
    } finally { $st.rodando = $false }
  }).AddArgument($PSScriptRoot).AddArgument($Script:Playit).AddArgument([int]$c.porta).AddArgument([bool](Get-ProcessoServidor))
  [void]$ps.BeginInvoke()
  $Script:PlayitPs = $ps
}

# ---------- convites: página pública (Cloudflare) só enquanto houver convite aberto ----------
$Script:Convite = [hashtable]::Synchronized(@{ fase = ''; url = ''; erro = ''; parar = $false; rodando = $false })
$Script:ConvitePs = $null
try { Stop-Cloudflared } catch { }  # sobra de uma Central fechada à força

function Start-ServicoConvites {
  $st = $Script:Convite
  if ($st.rodando) { return }
  $st.rodando = $true; $st.parar = $false; $st.erro = ''; $st.url = ''; $st.fase = 'conectando'
  if ($Script:ConvitePs) { $Script:ConvitePs.Dispose() }
  $ps = [powershell]::Create()
  [void]$ps.AddScript({
    param($tools, $st, $porta, $fonte)
    try {
      . "$tools\common.ps1"; . "$tools\servidor.ps1"; . "$tools\convites.ps1"
      Invoke-ServicoConvites $st $porta $fonte
    } catch { $st.fase = 'erro'; $st.erro = $_.Exception.Message }
    finally { $st.rodando = $false }
  }).AddArgument($PSScriptRoot).AddArgument($st).AddArgument([int]$cfgSrv.convitePorta).AddArgument((Join-Path $pastaFontes 'Monocraft.ttf'))
  [void]$ps.BeginInvoke()
  $Script:ConvitePs = $ps
}

function Get-EstadoConvites {
  $st = $Script:Convite
  $abertos = @(Get-ConvitesAbertos)
  # Liga sozinho quando há convite aberto (inclusive ao abrir a Central); depois de um erro, espera o "tentar de novo".
  if ($abertos.Count -and -not $st.rodando -and $st.fase -ne 'erro') { Start-ServicoConvites }
  $url = [string]$st.url
  $usados = @(Read-Convites | Where-Object { $_.usadoPor } | Sort-Object usadoEm -Descending | Select-Object -First 5)
  return [ordered]@{
    fase = $(if ($abertos.Count) { [string]$st.fase } else { '' }); erro = [string]$st.erro
    abertos = @($abertos | Sort-Object criado -Descending | ForEach-Object { [ordered]@{ token = $_.token; nick = [string]$_.nick; criado = $_.criado; expira = $_.expira; link = $(if ($url) { "$url/c/$($_.token)" } else { '' }) } })
    usados = @($usados | ForEach-Object { [ordered]@{ nick = $_.usadoPor; quando = $_.usadoEm } })
  }
}

# ---------- respostas ----------
function Send-Resposta($ctx, [int]$status, [byte[]]$corpo, [string]$tipo, [string]$cache = '') {
  $r = $ctx.Response
  $r.StatusCode = $status
  $r.ContentType = $tipo
  $r.Headers['X-Content-Type-Options'] = 'nosniff'
  $r.Headers['X-Frame-Options'] = 'DENY'
  $r.Headers['Cache-Control'] = if ($cache) { $cache } else { 'no-store' }
  $r.ContentLength64 = $corpo.Length
  try { $r.OutputStream.Write($corpo, 0, $corpo.Length) } catch { }
  $r.Close()
}
function Send-Json($ctx, $obj, [int]$status = 200) {
  Send-Resposta $ctx $status ([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $obj -Depth 6 -Compress))) 'application/json; charset=utf-8'
}
# Páginas de aviso saem no idioma do navegador: português para quem pede pt, inglês para o resto.
function Send-Texto($ctx, [int]$status, [string]$txt, [string]$en = '') {
  $langs = @($ctx.Request.UserLanguages)
  if ($en -and -not ($langs.Count -and "$($langs[0])" -like 'pt*')) { $txt = $en }
  Send-Resposta $ctx $status ([Text.Encoding]::UTF8.GetBytes($txt)) 'text/html; charset=utf-8'
}

$Script:Tipos = @{ '.html' = 'text/html; charset=utf-8'; '.js' = 'text/javascript; charset=utf-8'; '.css' = 'text/css; charset=utf-8'; '.ttf' = 'font/ttf'; '.png' = 'image/png'; '.ico' = 'image/x-icon'; '.svg' = 'image/svg+xml' }

# Barra do topo: um componente só para todas as abas. Vai pronta dentro do HTML (a página só tem
# <nav class="central-nav" data-aba="..."></nav>), então aparece no primeiro desenho, sem pular.
$Script:AbasCentral = @(
  @('servidor', 'Servidor', 'servidor', 'Ligar, desligar e cuidar do servidor'),
  @('galeria', 'Galeria', 'casa', 'Construções grátis para baixar'),
  @('saves', 'Mundos', 'disco', 'Seus mundos: backup, usar no servidor, mudar de disco')
)
function Get-NavCentral([string]$aba) {
  $h = '<nav class="central-nav" data-aba="' + $aba + '" aria-label="Abas da Central"><span class="marca"><img src="/logo.svg" alt="" width="22" height="22">MCHostKit</span>'
  foreach ($a in $Script:AbasCentral) {
    $on = if ($a[0] -eq $aba) { ' class="on" aria-current="page"' } else { '' }
    $h += '<a href="/' + $a[0] + '"' + $on + ' data-dica="' + $a[3] + '" aria-label="' + $a[1] + '"><i data-ic="' + $a[2] + '"></i><span class="rot">' + $a[1] + '</span></a>'
  }
  # Atualização: fica escondido até o atualizacao.js achar uma versão nova.
  $h += '<button type="button" class="dir atualizar oculto" id="btAtualizar"><i data-ic="baixar"></i><span class="rot">Atualizar</span></button>'
  # Idioma: o rótulo e a dica certos vêm do i18n.js (que sabe o idioma escolhido).
  $h += '<button type="button" class="dir" id="btIdioma" translate="no" data-dica="Switch to English" aria-label="Switch to English"><i data-ic="globo"></i><span class="rot">EN</span></button>'
  $h += '</nav>'
  return $h
}
# Scripts de idioma no <head> de toda página: traduzem enquanto a página é montada.
$Script:HeadIdioma = '<script src="/i18n-en.js"></script><script src="/i18n.js"></script><script src="/atualizacao.js" defer></script>'

# ---------- atualização do app ----------
# O app MCHostKit passa a própria versão em MCHK_VERSAO. Sem ela (Central aberta pelo painel do SplitKit),
# não há o que atualizar por aqui. A versão nova vem da última release pública do GitHub.
$Script:AppVersao = [string]$env:MCHK_VERSAO
$Script:RepoApp = 'murilomattioli/mc-hostkit'
$Script:Atualizacao = @{ quando = [datetime]::MinValue; dados = $null }

function ConvertTo-Versao([string]$s) {
  $v = $null; if ([version]::TryParse(($s -replace '^v', '' -replace '-.*$', ''), [ref]$v)) { return $v }; return $null
}

function Get-AtualizacaoApp([switch]$Forcar) {
  $atual = ConvertTo-Versao $Script:AppVersao
  if (-not $atual) { return [ordered]@{ atual = ''; nova = '' } }
  # Consulta no máximo a cada 6 horas (falhas: 30 minutos), para não pesar na API do GitHub.
  $idade = (Get-Date) - $Script:Atualizacao.quando
  $validade = if ($Script:Atualizacao.dados) { 6 } else { 0.5 }
  if ($Forcar -or $idade.TotalHours -ge $validade) {
    $Script:Atualizacao.quando = Get-Date; $Script:Atualizacao.dados = $null
    try {
      [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
      $hdr = @{ 'User-Agent' = "MCHostKit/$Script:AppVersao"; 'Accept' = 'application/vnd.github+json' }
      $r = Invoke-RestMethod -UseBasicParsing -Uri "https://api.github.com/repos/$Script:RepoApp/releases/latest" -Headers $hdr -TimeoutSec 8
      $exe = @($r.assets | Where-Object { $_.name -like '*-setup.exe' }) | Select-Object -First 1
      if ($exe) { $Script:Atualizacao.dados = @{ tag = [string]$r.tag_name; url = [string]$exe.browser_download_url; tamanho = [long]$exe.size } }
    } catch { }
  }
  $d = $Script:Atualizacao.dados
  $nova = if ($d -and (ConvertTo-Versao $d.tag) -gt $atual) { ($d.tag -replace '^v', '') } else { '' }
  return [ordered]@{ atual = [string]$atual; nova = $nova }
}

# Baixa o instalador e o abre no modo de atualização: /P mostra só o progresso e fecha o app sozinho,
# /UPDATE mantém os atalhos e /R abre o app de novo no fim. A Central fecha logo depois de responder,
# para liberar a porta para a Central nova. O servidor do Minecraft é outro processo e continua.
function Start-AtualizacaoApp {
  if ($Script:Tarefa.rodando) { throw 'Espere a tarefa atual terminar antes de atualizar.' }
  $info = Get-AtualizacaoApp -Forcar
  if (-not $info.nova) { throw 'Não há versão nova para instalar.' }
  $d = $Script:Atualizacao.dados
  $pasta = Join-Path $env:TEMP 'mchostkit-update'
  New-Item -ItemType Directory -Force -Path $pasta | Out-Null
  $arq = Join-Path $pasta ([IO.Path]::GetFileName(([uri]$d.url).AbsolutePath))
  try {
    Invoke-WebRequest -UseBasicParsing -Uri $d.url -Headers @{ 'User-Agent' = "MCHostKit/$Script:AppVersao" } -OutFile $arq -TimeoutSec 120
  } catch { throw "Não deu para baixar a atualização: $($_.Exception.Message)" }
  if ($d.tamanho -and (Get-Item -LiteralPath $arq).Length -ne $d.tamanho) { throw 'O download da atualização veio incompleto. Tente de novo.' }
  Start-Process -FilePath $arq -ArgumentList '/P', '/UPDATE', '/R'
  $Script:Sair = $true
  return "Instalando a v$($info.nova). O MCHostKit fecha e abre de novo sozinho."
}

function Send-Arquivo($ctx, [string]$pasta, [string]$nome) {
  $arq = Join-Path $pasta $nome
  if (-not (Test-Path $arq -PathType Leaf)) { Send-Texto $ctx 404 'Não encontrado.' 'Not found.'; return }
  $ext = [IO.Path]::GetExtension($arq).ToLower()
  $tipo = $Script:Tipos[$ext]; if (-not $tipo) { $tipo = 'application/octet-stream' }
  if ($ext -eq '.html') {
    $html = [IO.File]::ReadAllText($arq, [Text.Encoding]::UTF8)
    $html = ([regex]'<nav class="central-nav" data-aba="(\w+)"></nav>').Replace($html, { param($m) Get-NavCentral $m.Groups[1].Value }, 1)
    $html = ([regex]'(<meta charset="utf-8">)').Replace($html, ('$1' + $Script:HeadIdioma), 1)
    Send-Resposta $ctx 200 ([Text.Encoding]::UTF8.GetBytes($html)) $tipo; return
  }
  # A fonte não muda: guardar no navegador evita o texto piscar a cada troca de aba.
  # Os dados da galeria (vários MB) só mudam quando ela é remontada: 1 hora basta.
  $cache = if ($ext -eq '.ttf') { 'public, max-age=604800' } elseif ($nome -eq 'dados.js') { 'private, max-age=3600' } else { '' }
  Send-Resposta $ctx 200 ([IO.File]::ReadAllBytes($arq)) $tipo $cache
}

function Read-Corpo($ctx) {
  $sr = New-Object IO.StreamReader($ctx.Request.InputStream, [Text.Encoding]::UTF8)
  $t = $sr.ReadToEnd(); $sr.Dispose()
  if (-not $t) { return [pscustomobject]@{} }
  return ($t | ConvertFrom-Json)
}

function Get-Estado {
  $c = Read-ServidorConfig
  $e = Get-EstadoServidor
  return [ordered]@{
    servidor = $e
    tarefa = [ordered]@{ nome = $Script:Tarefa.nome; rodando = $Script:Tarefa.rodando; texto = $Script:Tarefa.texto; erro = $Script:Tarefa.erro; fim = $Script:Tarefa.fim }
    enderecos = @(Get-EnderecosServidor)
    playit = [ordered]@{ estado = (Get-EstadoPlayit); fase = $Script:Playit.fase; texto = $Script:Playit.texto; link = $Script:Playit.link; erro = $Script:Playit.erro; ativando = $Script:Playit.rodando }
    config = [ordered]@{ porta = $c.porta; memoriaMB = $c.memoriaMB; maxJogadores = $c.maxJogadores; motd = $c.motd; mundo = $c.mundo; enderecoExterno = $c.enderecoExterno; manterBackups = $c.manterBackups; regras = $c.regras }
    versaoMc = $Script:ServidorMcVersao
    regrasJogo = (Get-ResumoPropriedades)
    permitidos = @(Get-ListaJson 'whitelist.json' | ForEach-Object { $_.name })
    operadores = @(Get-ListaJson 'ops.json' | ForEach-Object { $_.name })
    backups = @(Get-BackupsServidor)
    # Durante a mudança dos saves não lista mundos (listar recria pastas de perfil vazias).
    mundos = @(if (Test-MoverEmAndamento) { } else { Get-MundosDisponiveis $mc (Read-KitConfig) | ForEach-Object { [ordered]@{ id = $_.id; perfil = $_.perfil; nome = $_.nome; data = $_.data } } })
    convites = (Get-EstadoConvites)
    memoriaPcMB = [int]((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1MB)
    pastaServidor = Get-PastaServidor
  }
}

# Domínio próprio: o amigo digita mc.seudominio.com e o registro SRV leva ao endereço do playit.
function Get-DominioLimpo([string]$t) {
  return ($t.Trim().ToLower() -replace '^[a-z]+://', '' -replace '[/?#].*$', '' -replace '\.$', '')
}
function Get-AlvoDominio {
  # O playit mostra só o nome; a porta real vem do registro SRV dele.
  if (-not (Test-PlayitConfigurado)) { return $null }
  $nomeAlvo = [string](Read-PlayitEstado).endereco
  if (-not $nomeAlvo) { return $null }
  $porta = 25565
  if ($nomeAlvo -match '^(.+):(\d+)$') { $nomeAlvo = $Matches[1]; $porta = [int]$Matches[2] }
  else {
    $srv = @(Resolve-DnsName "_minecraft._tcp.$nomeAlvo" -Type SRV -Server 1.1.1.1 -DnsOnly -QuickTimeout -ErrorAction SilentlyContinue | Where-Object { $_.Type -eq 'SRV' }) | Select-Object -First 1
    if ($srv) { $nomeAlvo = ([string]$srv.NameTarget).TrimEnd('.'); $porta = [int]$srv.Port }
  }
  return [ordered]@{ host = $nomeAlvo; porta = $porta }
}
function Test-DominioServidor([string]$nome) {
  $r = [ordered]@{ estado = ''; msg = ''; alvo = (Get-AlvoDominio) }
  if (-not $r.alvo) { $r.estado = 'semAlvo'; $r.msg = 'Ative o endereço público primeiro: o domínio aponta para ele.'; return $r }
  if (-not $nome) { return $r }
  if ($nome -notmatch '^([a-z0-9-]+\.)+[a-z]{2,}$') { throw 'Domínio inválido. Exemplo: mc.seudominio.com' }
  $alvoNome = $r.alvo.host; $alvoPorta = $r.alvo.porta
  $srv = @(Resolve-DnsName "_minecraft._tcp.$nome" -Type SRV -Server 1.1.1.1 -DnsOnly -QuickTimeout -ErrorAction SilentlyContinue | Where-Object { $_.Type -eq 'SRV' }) | Select-Object -First 1
  if ($srv) {
    $t = ([string]$srv.NameTarget).TrimEnd('.').ToLower()
    if ($t -ne $alvoNome) { $r.estado = 'errado'; $r.msg = "O registro aponta para $t. O destino certo é $alvoNome." }
    elseif ([int]$srv.Port -ne $alvoPorta) { $r.estado = 'porta'; $r.msg = "O registro está com a porta $($srv.Port). A certa é $alvoPorta." }
    else { $r.estado = 'ok'; $r.msg = 'Tudo certo: os amigos já entram por ' + $nome + '.' }
    return $r
  }
  # Sem SRV: só funciona se o playit estiver na porta padrão e o nome apontar para ele.
  $ips = @(Resolve-DnsName $nome -Type A -Server 1.1.1.1 -DnsOnly -QuickTimeout -ErrorAction SilentlyContinue | Where-Object { $_.Type -eq 'A' } | ForEach-Object { [string]$_.IPAddress })
  $ipsAlvo = @(Resolve-DnsName $alvoNome -Type A -Server 1.1.1.1 -DnsOnly -QuickTimeout -ErrorAction SilentlyContinue | Where-Object { $_.Type -eq 'A' } | ForEach-Object { [string]$_.IPAddress })
  $mesmoIp = @($ips | Where-Object { $ipsAlvo -contains $_ }).Count -gt 0
  if ($mesmoIp -and $alvoPorta -eq 25565) { $r.estado = 'ok'; $r.msg = 'Tudo certo: os amigos já entram por ' + $nome + '.' }
  elseif ($mesmoIp) { $r.estado = 'porta'; $r.msg = 'O nome já aponta para o playit, mas falta o registro SRV com a porta ' + $alvoPorta + '.' }
  else { $r.estado = 'nada'; $r.msg = 'Ainda não achei o registro. Crie e espere alguns minutos.' }
  return $r
}

function Invoke-Api($ctx, [string]$acao) {
  $q = Read-Corpo $ctx
  switch ($acao) {
    'instalar' {
      if ($q.eula -ne $true) { throw 'Para criar o servidor, marque que você aceita o EULA do Minecraft.' }
      Start-Tarefa 'Criando o servidor' 'Install-Servidor $mc $progresso'
      return 'Criando o servidor...'
    }
    'ligar' { return (Start-Servidor $mc) }
    'desligar' { Start-Tarefa 'Desligando' 'Stop-Servidor'; return 'Desligando...' }
    'reiniciar' { Start-Tarefa 'Reiniciando' '[void](Stop-Servidor); Start-Sleep 2; Start-Servidor $mc'; return 'Reiniciando...' }
    'backup' { Start-Tarefa 'Fazendo backup' 'Backup-MundoServidor'; return 'Fazendo backup...' }
    'comando' {
      $cmd = ([string]$q.comando).Trim().TrimStart('/')
      if (-not $cmd) { throw 'Digite um comando.' }
      if (-not (Get-ProcessoServidor)) { throw 'O servidor está desligado.' }
      $r = Invoke-Rcon $cmd 10000
      return $(if ($r) { $r } else { 'Comando enviado.' })
    }
    'importar' {
      # Escolhe pelo id da lista (perfil|mundo), nunca por um caminho vindo do navegador.
      $m = Get-MundosDisponiveis $mc (Read-KitConfig) | Where-Object { $_.id -eq [string]$q.id } | Select-Object -First 1
      if (-not $m) { throw 'Mundo não encontrado.' }
      if (Get-ProcessoServidor) { throw 'Desligue o servidor antes de trocar o mundo.' }
      Start-Tarefa 'Copiando o mundo' 'Import-MundoServidor $arg.caminho $arg.nome' $m
      return 'Copiando o mundo...'
    }
    'permitido' { return (Set-Permitido ([string]$q.nome).Trim() ([bool]$q.incluir)) }
    'operador' { return (Set-Operador ([string]$q.nome).Trim() ([bool]$q.incluir)) }
    'config' {
      $c = Read-ServidorConfig
      $porta = [int]$q.porta; if ($porta -lt 1024 -or $porta -gt 65535 -or $porta -in @([int]$c.rconPorta, [int]$c.centralPorta)) { throw 'Porta inválida.' }
      $memTotal = [int]((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1MB)
      $mem = [int]$q.memoriaMB; if ($mem -lt 1024 -or $mem -gt ($memTotal - 2048)) { throw "Memória deve ficar entre 1024 e $($memTotal - 2048) MB." }
      $max = [int]$q.maxJogadores; if ($max -lt 1 -or $max -gt 100) { throw 'Máximo de jogadores entre 1 e 100.' }
      $motd = ([string]$q.motd) -replace '[\r\n]', ' '; if ($motd.Length -gt 59) { $motd = $motd.Substring(0, 59) }
      $bk = [int]$q.manterBackups; if ($bk -lt 1 -or $bk -gt 100) { throw 'Backups guardados entre 1 e 100.' }
      # Regras do convite do Discord: texto livre, uma por linha.
      $regras = (([string]$q.regras) -replace "`r", '').Trim(); if ($regras.Length -gt 800) { throw 'As regras passam de 800 letras. Encurte um pouco.' }
      $c.porta = $porta; $c.memoriaMB = $mem; $c.maxJogadores = $max; $c.motd = $motd; $c.manterBackups = $bk; $c.regras = $regras
      Save-ServidorConfig $c
      if (Test-ServidorInstalado) { Set-PropriedadesServidor $c }
      return $(if (Get-ProcessoServidor) { 'Salvo. Reinicie o servidor para aplicar.' } else { 'Salvo.' })
    }
    'dominio' {
      $nome = Get-DominioLimpo $q.nome
      if ($nome -and $nome -notmatch '^([a-z0-9-]+\.)+[a-z]{2,}$') { throw 'Domínio inválido. Exemplo: mc.seudominio.com' }
      $c = Read-ServidorConfig; $c | Add-Member -NotePropertyName enderecoExterno -NotePropertyValue $nome -Force; Save-ServidorConfig $c
      return $(if ($nome) { 'Domínio salvo. Agora crie o registro e clique em Verificar.' } else { 'Domínio removido.' })
    }
    'dominio-verificar' { return (Test-DominioServidor (Get-DominioLimpo $q.nome)) }
    'playit-ativar' {
      if (-not (Test-ServidorInstalado)) { throw 'Crie o servidor primeiro.' }
      Start-PlayitAtivacao
      return 'Preparando o endereço público...'
    }
    'playit-cancelar' {
      if (-not $Script:Playit.rodando) { throw 'Nada para cancelar.' }
      $Script:Playit.cancelar = $true
      return 'Cancelando...'
    }
    'playit-atualizar' {
      if (-not (Test-PlayitConfigurado)) { throw 'O endereço público ainda não foi ativado.' }
      try { $e = Sync-PlayitTunel ([int](Read-ServidorConfig).porta) } catch { throw (Get-ErroPlayitAmigavel $_.Exception.Message) }
      if (Get-ProcessoServidor) { [void](Start-Playit) }
      return $(if ($e.endereco) { "Endereço: $($e.endereco)" } else { 'O playit ainda está preparando o endereço.' })
    }
    'playit-desativar' {
      if ($Script:Playit.rodando) { throw 'Espere a ativação terminar ou cancele.' }
      Remove-PlayitCadastro
      $Script:Playit.fase = ''; $Script:Playit.erro = ''; $Script:Playit.texto = ''
      return 'Endereço público desligado neste PC. O túnel continua na sua conta do playit.gg (dá para apagar lá).'
    }
    'convite-criar' {
      if (-not (Test-ServidorInstalado)) { throw 'Crie o servidor primeiro.' }
      # Com nick: link de senha nova para um jogador que já está na lista.
      $nick = [string]$q.nick
      if ($nick) {
        if (-not (Test-NomeJogador $nick)) { throw 'Nome inválido (3 a 16 letras, números ou _).' }
        $lista = @(Get-ListaJson 'whitelist.json') + @(Get-ListaJson 'ops.json')
        if (-not @($lista | Where-Object { ([string]$_.name).ToLower() -eq $nick.ToLower() }).Count) { throw "$nick não está na lista." }
        $nick = [string](@($lista | Where-Object { ([string]$_.name).ToLower() -eq $nick.ToLower() })[0].name)
      }
      [void](New-Convite $nick)
      if ($Script:Convite.fase -eq 'erro') { $Script:Convite.fase = '' }
      Start-ServicoConvites
      if ($nick) { return "Link de senha nova para $nick criado. Copie quando ficar verde." }
      return 'Convite criado. Copie o link quando ficar verde.'
    }
    'convite-cancelar' {
      Remove-Convite ([string]$q.token)
      return 'Convite cancelado.'
    }
    'convite-tentar' {
      $Script:Convite.fase = ''; $Script:Convite.erro = ''
      Start-ServicoConvites
      return 'Tentando de novo...'
    }
    'abrir-pasta' {
      $qual = if ($q.qual -eq 'backups') { Get-PastaBackups } else { Get-PastaServidor }
      New-Item -ItemType Directory -Force -Path $qual | Out-Null
      Start-Process explorer.exe $qual
      return 'Pasta aberta.'
    }
    'saves-planejar' { return (Get-PlanoMover $mc (Read-KitConfig) @($q.ids) ([string]$q.destino)) }
    'saves-mover' {
      $plano = Get-PlanoMover $mc (Read-KitConfig) @($q.ids) ([string]$q.destino)
      if (-not $plano.ok) { throw (($plano.checks | Where-Object { -not $_.ok } | ForEach-Object { $_.texto }) -join ' ') }
      Start-Tarefa 'Movendo os saves' 'Move-Saves $mc (Read-KitConfig) $arg.ids $arg.destino $tarefa' ([pscustomobject]@{ ids = @($q.ids); destino = [string]$q.destino }) 'mover'
      return 'Começou. Não abra o Minecraft até terminar.'
    }
    'saves-cancelar' {
      if (-not ($Script:Tarefa.rodando -and $Script:Tarefa.tipo -eq 'mover')) { throw 'Nada para cancelar.' }
      if ([int]$Script:Tarefa.etapa -ge 4) { throw 'Já está trocando a pasta; isso leva só um instante e não pode parar no meio.' }
      $Script:Tarefa.cancelar = $true
      return 'Cancelando... a cópia nova vai ser apagada e nada muda.'
    }
    'saves-apagar-antigo' {
      $a = [string]$q.antigo
      Start-Tarefa 'Apagando a cópia antiga' 'Remove-CopiaAntiga $mc (Read-KitConfig) $arg' $a 'apagar'
      return 'Apagando a cópia antiga...'
    }
    'saves-abrir' {
      # Só abre pastas conhecidas (locais de saves e cópias antigas), nunca um caminho qualquer.
      $p = [string]$q.caminho
      $ok = @(Get-LocaisSaves $mc (Read-KitConfig) | ForEach-Object { $_.link; Get-CaminhoReal $_.link }) + @(Read-Movidos | ForEach-Object { $_.antigo; $_.agora })
      if (-not ($ok | Where-Object { $_ -and $_.TrimEnd('\') -ieq $p.TrimEnd('\') })) { throw 'Pasta desconhecida.' }
      if (-not (Test-Path -LiteralPath $p)) { throw 'Essa pasta não existe.' }
      Start-Process explorer.exe "`"$p`""
      return 'Pasta aberta.'
    }
    # Mundos: sempre pelo id da última lista mostrada, nunca por um caminho vindo do navegador.
    'mundo-abrir' { $m = Find-Mundo ([string]$q.id); Start-Process explorer.exe "`"$($m.caminho)`""; return 'Pasta aberta.' }
    'mundo-backup' {
      $m = Find-Mundo ([string]$q.id)
      Start-Tarefa "Backup de $($m.pasta)" 'Backup-MundoLocal $arg.caminho $arg.pasta' $m 'backup-mundo'
      return "Fazendo backup de $($m.pasta)..."
    }
    'mundo-pasta-backups' {
      $d = Get-PastaBackupsMundos; New-Item -ItemType Directory -Force -Path $d | Out-Null
      Start-Process explorer.exe "`"$d`""; return 'Pasta aberta.'
    }
    'saves-escolher-pasta' {
      Add-Type -AssemblyName System.Windows.Forms
      $dono = New-Object Windows.Forms.Form -Property @{ TopMost = $true; ShowInTaskbar = $false; Opacity = 0; StartPosition = 'CenterScreen' }
      $dono.Show(); $dono.Activate()
      $dlg = New-Object Windows.Forms.FolderBrowserDialog -Property @{ Description = 'Escolha a pasta para onde os saves vão (ex.: uma pasta no disco F:)'; ShowNewFolderButton = $true }
      if ($q.atual -and (Test-Path -LiteralPath ([string]$q.atual))) { $dlg.SelectedPath = [string]$q.atual }
      $r = $dlg.ShowDialog($dono); $dono.Close()
      if ($r -ne 'OK') { return [ordered]@{ caminho = '' } }
      return [ordered]@{ caminho = $dlg.SelectedPath }
    }
    'atualizar' { return (Start-AtualizacaoApp) }
    'sair' {
      if ($Script:Tarefa.rodando -and $Script:Tarefa.tipo -eq 'mover') { throw 'Espere a mudança dos saves terminar antes de fechar a Central.' }
      $Script:Sair = $true; return 'A Central foi fechada. O servidor continua como estava.' }
    default { throw 'Ação desconhecida.' }
  }
}

# ---------- laço principal ----------
$Script:Sair = $false
$hostsOk = @("localhost:$porta")
while ($http.IsListening -and -not $Script:Sair) {
  try { $ctx = $http.GetContext() } catch { break }
  try {
    $req = $ctx.Request
    $caminho = $req.Url.AbsolutePath.TrimEnd('/'); if (-not $caminho) { $caminho = '/' }

    # Só aceita o nome localhost (bloqueia sites que tentam se passar por localhost via DNS).
    if ($hostsOk -notcontains $req.Headers['Host']) { Send-Texto $ctx 403 'Acesso negado.' 'Access denied.'; continue }

    if ($caminho -eq '/entrar') {
      if ($req.QueryString['t'] -ne $token) { Send-Texto $ctx 403 'Link inválido. Abra a Central pelo painel do MC SplitKit.' 'Invalid link. Open the Central from the MC SplitKit panel.'; continue }
      $ctx.Response.Headers.Add('Set-Cookie', "central=$token; Path=/; HttpOnly; SameSite=Strict")
      $ir = $req.QueryString['ir']; if ($ir -notin @('/servidor', '/galeria', '/saves')) { $ir = '/servidor' }
      $ctx.Response.Redirect($ir); $ctx.Response.Close(); continue
    }

    $ck = $req.Cookies['central']
    if (-not $ck -or $ck.Value -ne $token) {
      Send-Texto $ctx 401 '<body style="background:#18181b;color:#fff;font-family:sans-serif;padding:40px">Abra a Central pelo painel do MC SplitKit (botão Central).</body>' '<body style="background:#18181b;color:#fff;font-family:sans-serif;padding:40px">Open the Central from the MC SplitKit panel (Central button).</body>'; continue
    }

    if ($req.HttpMethod -eq 'POST') {
      # Pedidos que mudam algo só valem vindos da própria Central.
      $orig = $req.Headers['Origin']
      if (($orig -and $orig -ne $base) -or $req.Headers['X-Central'] -ne '1') { Send-Json $ctx @{ erro = 'Origem recusada.' } 403; continue }
      if ($caminho -notlike '/api/*') { Send-Json $ctx @{ erro = 'Não encontrado.' } 404; continue }
      try {
        $res = Invoke-Api $ctx $caminho.Substring(5)
        if ($res -is [Collections.IDictionary]) { Send-Json $ctx @{ ok = $true; dados = $res } } else { Send-Json $ctx @{ ok = $true; msg = [string]$res } }
      }
      catch { Send-Json $ctx @{ ok = $false; erro = $_.Exception.Message } 400 }
      continue
    }

    switch -Regex ($caminho) {
      '^/$' { $ctx.Response.Redirect('/servidor'); $ctx.Response.Close() }
      '^/servidor$' { Send-Arquivo $ctx $pastaWww 'servidor.html' }
      '^/saves$' { Send-Arquivo $ctx $pastaWww 'saves.html' }
      '^/galeria$' {
        # A tela é do kit (central\galeria.html); da pasta da galeria só vêm os dados.
        if (Test-Path (Join-Path $pastaGaleria 'dados.js')) { Send-Arquivo $ctx $pastaWww 'galeria.html' }
        else { Send-Texto $ctx 404 '<body style="background:#18181b;color:#fff;font-family:sans-serif;padding:40px">A galeria ainda não foi montada neste PC.</body>' '<body style="background:#18181b;color:#fff;font-family:sans-serif;padding:40px">The gallery has not been set up on this PC yet.</body>' }
      }
      '^/dados\.js$' { Send-Arquivo $ctx $pastaGaleria 'dados.js' }
      '^/escaneados\.js$' {
        # Construções escaneadas pelos NPCs: o mod acrescenta uma linha JSON por escaneamento.
        $linhas = @()
        $arq = Join-Path $pastaGaleria 'escaneados.jsonl'
        if (Test-Path $arq) {
          foreach ($l in [IO.File]::ReadAllLines($arq, [Text.Encoding]::UTF8)) { if ($l.Trim()) { try { [void]($l | ConvertFrom-Json); $linhas += $l.Trim() } catch { } } }
        }
        # O JSON vai dentro de um script: "</" escapado para não fechar a tag.
        $js = 'window.ESCANEADOS=[' + (($linhas -join ',') -replace '</', '<\/') + '];'
        Send-Resposta $ctx 200 ([Text.Encoding]::UTF8.GetBytes($js)) 'text/javascript; charset=utf-8'
      }
      '^/escaneados/([a-z0-9][a-z0-9\-]{0,80})/([A-Za-z0-9][A-Za-z0-9_.\-]{0,120})$' {
        # Só nomes simples (sem .. nem barras): a miniatura e o .litematic de cada construção escaneada.
        $slug = $Matches[1]; $nome = $Matches[2]
        if ($nome -like '*..*') { Send-Texto $ctx 404 'Não encontrado.' 'Not found.' }
        else {
          if ($nome -like '*.litematic') { $ctx.Response.Headers['Content-Disposition'] = "attachment; filename=`"$nome`"" }
          Send-Arquivo $ctx (Join-Path $pastaGaleria "escaneados\$slug") $nome
        }
      }
      '^/Monocraft\.ttf$' { Send-Arquivo $ctx $pastaFontes 'Monocraft.ttf' }
      '^/api/estado$' { Send-Json $ctx (Get-Estado) }
      '^/api/saves$' {
        $t = $Script:Tarefa
        $cfgKit = Read-KitConfig
        Send-Json $ctx ([ordered]@{
          tarefa = [ordered]@{ nome = $t.nome; tipo = $t.tipo; rodando = $t.rodando; texto = $t.texto; erro = $t.erro; fim = $t.fim; inicio = $t.inicio
            etapa = $t.etapa; etapaNome = $t.etapaNome; itemAtual = $t.itemAtual; itens = $t.itens; rotuloItem = $t.rotuloItem
            bytesFeitos = $t.bytesFeitos; bytesTotal = $t.bytesTotal; arquivo = $t.arquivo; inicioEtapa = $t.inicioEtapa; cancelar = $t.cancelar; resultado = $t.resultado }
          locais = @(if ($t.rodando -and $t.tipo -eq 'mover') { } else { Get-LocaisSaves $mc $cfgKit | ForEach-Object { Get-InfoLocal $_ } })
          copiasAntigas = @(Get-CopiasAntigas)
          discos = @(Get-DiscosDestino)
          minecraftAberto = (@(Get-MinecraftAberto).Count -gt 0)
          servidorLigado = [bool](Get-ProcessoServidor)
          aviso = $Script:AvisoRecuperacao
        })
      }
      '^/api/mundos$' {
        Send-Json $ctx ([ordered]@{ mundos = @(if (Test-MoverEmAndamento) { } else { Get-ListaMundos $mc }); moverRodando = [bool](Test-MoverEmAndamento) })
      }
      '^/mundo-icone$' {
        $m = $Script:UltimaListaMundos | Where-Object { $_.id -eq $req.QueryString['id'] } | Select-Object -First 1
        if ($m) { Send-Arquivo $ctx $m.caminho 'icon.png' } else { Send-Texto $ctx 404 'Não encontrado.' 'Not found.' }
      }
      '^/ui\.js$' { Send-Arquivo $ctx $pastaWww 'ui.js' }
      '^/i18n\.js$' { Send-Arquivo $ctx $pastaWww 'i18n.js' }
      '^/atualizacao\.js$' { Send-Arquivo $ctx $pastaWww 'atualizacao.js' }
      '^/api/atualizacao$' { Send-Json $ctx (Get-AtualizacaoApp) }
      '^/i18n-en\.js$' {
        # O dicionário fica em JSON (fácil de revisar); aqui vira um script para carregar antes da página.
        $arq = Join-Path $pastaWww 'i18n\en.json'
        $json = if (Test-Path $arq) { [IO.File]::ReadAllText($arq, [Text.Encoding]::UTF8) } else { '{}' }
        $js = 'window.I18N_EN=' + ($json -replace '</', '<\/') + ';'
        Send-Resposta $ctx 200 ([Text.Encoding]::UTF8.GetBytes($js)) 'text/javascript; charset=utf-8'
      }
      '^/logo\.svg$' { Send-Arquivo $ctx $pastaWww 'logo.svg' }
      '^/central\.css$' { Send-Arquivo $ctx $pastaWww 'central.css' }
      '^/api/log$' { Send-Json $ctx @{ linhas = @(Get-LogServidor 300) } }
      default { Send-Texto $ctx 404 'Não encontrado.' 'Not found.' }
    }
  } catch {
    try { Send-Json $ctx @{ erro = $_.Exception.Message } 500 } catch { }
  }
}
$http.Stop()
# Fecha a página dos convites junto (ela não pode ficar na internet sem a Central).
$Script:Convite.parar = $true
for ($i = 0; $i -lt 20 -and $Script:Convite.rodando; $i++) { Start-Sleep -Milliseconds 250 }
try { Stop-Cloudflared } catch { }
