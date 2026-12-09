# MC SplitKit - servidor dedicado (Fabric) que roda sem o jogo aberto.
# Usado pela Central (central.ps1). Depende de common.ps1 (carregue antes).
# O servidor roda escondido (javaw, sem janela) e é controlado por RCON; fechar a Central não desliga o servidor.

# Pasta base do servidor. A variável MCSK_PASTA_SERVIDOR troca a pasta (usada só em testes).
$Script:ServidorBase = if ($env:MCSK_PASTA_SERVIDOR) { $env:MCSK_PASTA_SERVIDOR } else { $Script:KitDir }
$Script:ServidorConfigArq = Join-Path $Script:ServidorBase 'servidor.json'
$Script:ServidorMcVersao  = '26.3'
$Script:ServidorLoader    = '0.20.1'
$Script:ServidorInstalador = '1.1.2'

# Mods do servidor (só os que rodam no servidor). SHA-1 do Modrinth para conferir o download.
$Script:ServidorMods = @(
  @{ Nome = 'Fabric API'; Prefixo = 'fabric-api-'; Arquivo = 'fabric-api-0.169.0+26.3.jar'; Sha1 = 'c44058a55280aea963774abe2861bdb21a22620f'
     Url = 'https://cdn.modrinth.com/data/P7dR8mSH/versions/nhe4QKNC/fabric-api-0.169.0%2B26.3.jar' },
  # Login com senha: obrigatório num servidor offline, senão qualquer um entra com o nome de outro jogador.
  @{ Nome = 'EasyAuth'; Prefixo = 'easyauth-'; Arquivo = 'easyauth-mc26.3-3.5.2.jar'; Sha1 = '44981e6ada14224cccb6cd4098657051b06cd4c4'
     Url = 'https://cdn.modrinth.com/data/aZj58GfX/versions/tg9zq3cP/easyauth-mc26.3-3.5.2.jar' }
)

. "$PSScriptRoot\playit.ps1"

function Get-PastaServidor { Join-Path $Script:ServidorBase 'servidor' }
function Get-PastaBackups { Join-Path $Script:ServidorBase 'servidor-backups' }

function New-SenhaAleatoria([int]$n = 32) {
  $b = New-Object byte[] $n
  [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
  return (([Convert]::ToBase64String($b) -replace '[+/=]', '').Substring(0, [Math]::Min($n, 40)))
}

function Read-ServidorConfig {
  $padrao = [ordered]@{
    porta = 25565; memoriaMB = 4096; maxJogadores = 8; motd = 'Servidor do MC SplitKit'
    mundo = 'mundo'; rconPorta = 25575; rconSenha = ''; centralPorta = 25580; centralToken = ''; convitePorta = 25581
    enderecoExterno = ''; manterBackups = 10; regras = ''
  }
  $c = $null
  if (Test-Path $Script:ServidorConfigArq) { try { $c = Get-Content $Script:ServidorConfigArq -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $c = $null } }
  if (-not $c) { $c = [pscustomobject]$padrao }
  foreach ($k in $padrao.Keys) { if (-not $c.PSObject.Properties[$k]) { $c | Add-Member -Force -NotePropertyName $k -NotePropertyValue $padrao[$k] } }
  $mudou = $false
  if (-not $c.rconSenha) { $c.rconSenha = New-SenhaAleatoria 32; $mudou = $true }
  if (-not $c.centralToken) { $c.centralToken = New-SenhaAleatoria 32; $mudou = $true }
  if ($mudou) { Save-ServidorConfig $c }
  return $c
}

function Save-ServidorConfig($c) {
  New-Item -ItemType Directory -Force -Path $Script:ServidorBase | Out-Null
  [IO.File]::WriteAllText($Script:ServidorConfigArq, ($c | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($false))
}

function Test-ServidorInstalado {
  $d = Get-PastaServidor
  return (Test-Path (Join-Path $d 'fabric-server-launch.jar')) -and (Test-Path (Join-Path $d 'eula.txt'))
}

# ---------- server.properties ----------
function Read-Propriedades([string]$arq) {
  $m = [ordered]@{}
  if (Test-Path $arq) {
    foreach ($l in [IO.File]::ReadAllLines($arq)) {
      if ($l -match '^\s*#' -or $l -notmatch '=') { continue }
      $i = $l.IndexOf('='); $m[$l.Substring(0, $i).Trim()] = $l.Substring($i + 1)
    }
  }
  return $m
}

function Write-Propriedades([string]$arq, $valores) {
  $m = Read-Propriedades $arq
  foreach ($k in $valores.Keys) { $m[$k] = [string]$valores[$k] }
  $linhas = @('# Gerado pelo MC SplitKit. Edite pela Central.')
  foreach ($k in $m.Keys) { $linhas += "$k=$($m[$k])" }
  [IO.File]::WriteAllLines($arq, [string[]]$linhas, [Text.UTF8Encoding]::new($false))
}

# Resumo das regras do jogo (modo, dificuldade, PvP) para mostrar e para o convite do Discord.
function Get-ResumoPropriedades {
  $p = Read-Propriedades (Join-Path (Get-PastaServidor) 'server.properties')
  $v = { param($k, $padrao) if ($p.Contains($k) -and $p[$k]) { ([string]$p[$k]).Trim().ToLower() } else { $padrao } }
  return [ordered]@{
    modo = & $v 'gamemode' 'survival'; dificuldade = & $v 'difficulty' 'easy'
    pvp = (& $v 'pvp' 'true') -ne 'false'; hardcore = (& $v 'hardcore' 'false') -eq 'true'
  }
}

function Set-PropriedadesServidor($c) {
  $arq = Join-Path (Get-PastaServidor) 'server.properties'
  Write-Propriedades $arq ([ordered]@{
    'server-port' = $c.porta; 'max-players' = $c.maxJogadores; 'motd' = $c.motd; 'level-name' = $c.mundo
    # Jogadores com perfil offline precisam de online-mode=false; a lista de permitidos e o EasyAuth protegem.
    'online-mode' = 'false'; 'enforce-secure-profile' = 'false'; 'white-list' = 'true'; 'enforce-whitelist' = 'true'
    'enable-rcon' = 'true'; 'rcon.port' = $c.rconPorta; 'rcon.password' = $c.rconSenha; 'broadcast-rcon-to-ops' = 'false'
  })
}

# ---------- download conferido ----------
function Get-Arquivo([string]$url, [string]$destino, [string]$sha1 = '') {
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
  $tmp = "$destino.baixando"
  $wc = New-Object Net.WebClient
  $wc.Headers['User-Agent'] = "MC-SplitKit/$Script:KitVersao"
  try { $wc.DownloadFile($url, $tmp) } finally { $wc.Dispose() }
  if ($sha1) {
    $h = (Get-FileHash $tmp -Algorithm SHA1).Hash.ToLower()
    if ($h -ne $sha1.ToLower()) { Remove-Item $tmp -Force; throw "Arquivo corrompido ao baixar $(Split-Path -Leaf $destino)." }
  }
  if (Test-Path $destino) { Remove-Item $destino -Force }
  Move-Item $tmp $destino
}

# Cria o servidor do zero (ou completa o que falta). $progresso recebe textos curtos.
function Install-Servidor([string]$mc, [scriptblock]$progresso) {
  if (-not $progresso) { $progresso = { param($t) } }
  $d = Get-PastaServidor
  New-Item -ItemType Directory -Force -Path (Join-Path $d 'mods') | Out-Null
  $c = Read-ServidorConfig

  & $progresso 'Baixando o Fabric para servidor...'
  $jar = Join-Path $d 'fabric-server-launch.jar'
  if (-not (Test-Path $jar)) {
    Get-Arquivo "https://meta.fabricmc.net/v2/versions/loader/$Script:ServidorMcVersao/$Script:ServidorLoader/$Script:ServidorInstalador/server/jar" $jar
  }

  foreach ($m in $Script:ServidorMods) {
    & $progresso "Baixando $($m.Nome)..."
    $dest = Join-Path $d "mods\$($m.Arquivo)"
    if (Test-Path $dest) { continue }
    Get-ChildItem (Join-Path $d 'mods') -Filter "$($m.Prefixo)*.jar" -ErrorAction SilentlyContinue | Remove-Item -Force
    Get-Arquivo $m.Url $dest $m.Sha1
  }

  # Mod Companheiros (NPCs): se estiver no jogo, vai para o servidor também.
  $comp = Get-ChildItem (Join-Path $mc 'mods') -Filter 'companheiros-*.jar' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if ($comp) {
    & $progresso 'Copiando o mod Companheiros...'
    Get-ChildItem (Join-Path $d 'mods') -Filter 'companheiros-*.jar' -ErrorAction SilentlyContinue | Remove-Item -Force
    Copy-Item $comp.FullName (Join-Path $d "mods\$($comp.Name)") -Force
  }

  & $progresso 'Configurando...'
  # A Central só chama esta função depois que o usuário marca que aceita o EULA do Minecraft.
  [IO.File]::WriteAllText((Join-Path $d 'eula.txt'), "# Aceito pelo usuário na Central do MC SplitKit (https://aka.ms/MinecraftEULA)`neula=true`n")
  foreach ($j in @('whitelist.json', 'ops.json')) { $p = Join-Path $d $j; if (-not (Test-Path $p)) { [IO.File]::WriteAllText($p, '[]') } }
  Set-PropriedadesServidor $c
  & $progresso 'Servidor criado.'
}

# ---------- processo ----------
function Get-ProcessoServidor {
  $d = (Get-PastaServidor).TrimEnd('\')
  $pidArq = Join-Path $d 'servidor.pid'
  if (-not (Test-Path $pidArq)) { return $null }
  $id = 0; [void][int]::TryParse(([IO.File]::ReadAllText($pidArq)).Trim(), [ref]$id)
  if ($id -le 0) { return $null }
  $w = Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction SilentlyContinue
  # Confere que o PID ainda é o nosso servidor (o Windows reaproveita números de processo).
  if ($w -and $w.CommandLine -like '*fabric-server-launch.jar*' -and $w.ExecutablePath -like '*java*') { return (Get-Process -Id $id -ErrorAction SilentlyContinue) }
  return $null
}

function Start-Servidor([string]$mc) {
  if (Get-ProcessoServidor) { return 'O servidor já está ligado.' }
  if (-not (Test-ServidorInstalado)) { throw 'Crie o servidor primeiro.' }
  $c = Read-ServidorConfig
  Set-PropriedadesServidor $c
  $d = Get-PastaServidor
  # Pelo playit todo mundo chega com o mesmo IP (127.0.0.1). A "sessão" do EasyAuth lembra o login por IP,
  # então outra pessoa com o mesmo nome entraria sem senha. Com o endereço público ativo, a sessão fica desligada.
  $ea = Join-Path $d 'config\EasyAuth\main.conf'
  if ((Test-PlayitConfigurado) -and (Test-Path $ea)) {
    $t = [IO.File]::ReadAllText($ea)
    $novo = $t -replace '(?m)^session-timeout=.*$', 'session-timeout=-1'
    if ($novo -ne $t) { [IO.File]::WriteAllText($ea, $novo, [Text.UTF8Encoding]::new($false)) }
  }
  # Mod Companheiros: se o Minecraft deste PC tem uma versão mais nova, o servidor passa a usar a mesma
  # (cliente e servidor com versões diferentes = tela B e outros recursos não funcionam).
  try {
    $modsSrv = Join-Path $d 'mods'
    $doSrv = @(Get-ChildItem $modsSrv -Filter 'companheiros*.jar' -ErrorAction SilentlyContinue)
    $doCli = Get-ChildItem (Join-Path $mc 'mods') -Filter 'companheiros*.jar' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($doSrv.Count -and $doCli -and ($doSrv | Where-Object { $_.LastWriteTime -lt $doCli.LastWriteTime -and (Get-FileHash $_.FullName).Hash -ne (Get-FileHash $doCli.FullName).Hash })) {
      foreach ($v in $doSrv) { Move-Item $v.FullName (Join-Path $d "$($v.Name).antigo") -Force }
      Copy-Item $doCli.FullName (Join-Path $modsSrv $doCli.Name) -Force
    }
  } catch { }
  $java =Resolve-JavaMinecraft $mc 'java-runtime-epsilon'
  $mem = [Math]::Max(1024, [int]$c.memoriaMB)
  $si = New-Object Diagnostics.ProcessStartInfo($java, "-Xms1024M -Xmx$($mem)M -jar fabric-server-launch.jar nogui")
  $si.WorkingDirectory = $d; $si.UseShellExecute = $false; $si.CreateNoWindow = $true
  # Entrada própria (que fica vazia): sem ela, o console do servidor registra um erro "handle is invalid" a cada início.
  $si.RedirectStandardInput = $true
  $p = [Diagnostics.Process]::Start($si)
  [IO.File]::WriteAllText((Join-Path $d 'servidor.pid'), [string]$p.Id)
  # Endereço público (playit.gg), se foi ativado: liga junto.
  try { [void](Start-Playit) } catch { }
  return 'Ligando o servidor...'
}

function Stop-Servidor([int]$esperaSeg = 90) {
  $p = Get-ProcessoServidor
  try { [void](Stop-Playit) } catch { }
  if (-not $p) { return 'O servidor já está desligado.' }
  try { [void](Invoke-Rcon 'stop') } catch { }
  $limite = (Get-Date).AddSeconds($esperaSeg)
  while ((Get-Date) -lt $limite) {
    if (-not (Get-Process -Id $p.Id -ErrorAction SilentlyContinue)) { break }
    Start-Sleep -Milliseconds 500
  }
  if (Get-Process -Id $p.Id -ErrorAction SilentlyContinue) { Stop-Process -Id $p.Id -Force; return 'O servidor não respondeu e foi encerrado à força.' }
  Remove-Item (Join-Path (Get-PastaServidor) 'servidor.pid') -Force -ErrorAction SilentlyContinue
  return 'Servidor desligado.'
}

# ---------- RCON (protocolo do Minecraft: tamanho, id, tipo, texto, dois zeros) ----------
function Invoke-Rcon([string]$comando, [int]$timeoutMs = 4000) {
  $c = Read-ServidorConfig
  $tcp = New-Object Net.Sockets.TcpClient
  try {
    $ar = $tcp.BeginConnect('127.0.0.1', [int]$c.rconPorta, $null, $null)
    if (-not $ar.AsyncWaitHandle.WaitOne($timeoutMs)) { throw 'RCON indisponível.' }
    $tcp.EndConnect($ar)
    $tcp.ReceiveTimeout = $timeoutMs; $tcp.SendTimeout = $timeoutMs
    $s = $tcp.GetStream()
    $enviar = {
      param([int]$id, [int]$tipo, [string]$txt)
      $corpo = [Text.Encoding]::UTF8.GetBytes($txt)
      $ms = New-Object IO.MemoryStream
      $bw = New-Object IO.BinaryWriter($ms)
      $bw.Write([int](10 + $corpo.Length)); $bw.Write($id); $bw.Write($tipo); $bw.Write($corpo); $bw.Write([byte]0); $bw.Write([byte]0)
      $buf = $ms.ToArray(); $s.Write($buf, 0, $buf.Length)
    }
    $ler = {
      $cab = New-Object byte[] 4; $n = 0
      while ($n -lt 4) { $r = $s.Read($cab, $n, 4 - $n); if ($r -le 0) { throw 'RCON fechou a conexão.' }; $n += $r }
      $tam = [BitConverter]::ToInt32($cab, 0)
      $buf = New-Object byte[] $tam; $n = 0
      while ($n -lt $tam) { $r = $s.Read($buf, $n, $tam - $n); if ($r -le 0) { throw 'RCON fechou a conexão.' }; $n += $r }
      [pscustomobject]@{ Id = [BitConverter]::ToInt32($buf, 0); Texto = [Text.Encoding]::UTF8.GetString($buf, 8, [Math]::Max(0, $tam - 10)) }
    }
    & $enviar 1 3 $c.rconSenha
    $auth = & $ler
    if ($auth.Id -eq -1) { throw 'Senha do RCON recusada.' }
    & $enviar 2 2 $comando
    $resp = & $ler
    return ($resp.Texto -replace '§.', '')
  } finally { $tcp.Close() }
}

function Get-EstadoServidor {
  $p = Get-ProcessoServidor
  $e = [ordered]@{ instalado = (Test-ServidorInstalado); rodando = $false; pronto = $false; jogadores = @(); online = 0; max = 0; desde = $null }
  if ($p) {
    $e.rodando = $true
    try { $e.desde = $p.StartTime.ToString('o') } catch { }
    try {
      $txt = Invoke-Rcon 'list' 1500
      $e.pronto = $true
      if ($txt -match 'There are (\d+) of a max of (\d+) players online:?\s*(.*)$') {
        $e.online = [int]$Matches[1]; $e.max = [int]$Matches[2]
        $e.jogadores = @($Matches[3] -split ',\s*' | Where-Object { $_ })
      }
    } catch { }
  }
  return $e
}

function Get-LogServidor([int]$linhas = 200) {
  $arq = Join-Path (Get-PastaServidor) 'logs\latest.log'
  if (-not (Test-Path $arq)) { return @() }
  $fs = New-Object IO.FileStream($arq, 'Open', 'Read', 'ReadWrite')
  try {
    # Lê só o fim do arquivo (o log pode ficar grande).
    $tam = [Math]::Min($fs.Length, 256KB); [void]$fs.Seek(-$tam, 'End')
    $sr = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8)
    $todas = $sr.ReadToEnd() -split "`r?`n"
  } finally { $fs.Dispose() }
  # Esconde as linhas de conexão do RCON (a Central consulta o servidor a cada 2 segundos).
  $todas = @($todas | Where-Object { $_ -ne '' -and $_ -notmatch '\[RCON (Listener|Client)' })
  # Nunca mostra a senha do RCON se ela aparecer em algum aviso.
  $senha = (Read-ServidorConfig).rconSenha
  return @($todas | Select-Object -Last $linhas | ForEach-Object { $_.Replace($senha, '***') })
}

# ---------- mundos ----------
# Mundos que podem virar o mundo do servidor: os saves de cada perfil do SplitKit (sempre copiados, nunca movidos).
function Get-MundosDisponiveis([string]$mc, $cfg) {
  $lista = @()
  foreach ($p in @($cfg.perfis)) {
    $saves = Join-Path (Get-PastaPerfil $mc $cfg ([string]$p.nome)) 'saves'
    if (-not (Test-Path $saves)) { continue }
    foreach ($w in Get-ChildItem $saves -Directory -ErrorAction SilentlyContinue) {
      if (-not (Test-Path (Join-Path $w.FullName 'level.dat'))) { continue }
      $lista += [pscustomobject]@{ id = "$($p.nome)|$($w.Name)"; perfil = [string]$p.nome; nome = $w.Name; caminho = $w.FullName; data = $w.LastWriteTime.ToString('o') }
    }
  }
  return @($lista | Sort-Object data -Descending)
}

function Import-MundoServidor([string]$origem, [string]$nome) {
  if (Get-ProcessoServidor) { throw 'Desligue o servidor antes de trocar o mundo.' }
  $c = Read-ServidorConfig
  $dest = Join-Path (Get-PastaServidor) (Get-NomePastaSeguro $nome)
  if (Test-Path $dest) {
    # Nunca apaga um mundo do servidor sem backup.
    [void](Backup-MundoServidor (Split-Path -Leaf $dest))
    Remove-Item $dest -Recurse -Force
  }
  Copy-PastaCompartilhada $origem $dest
  Remove-Item (Join-Path $dest 'session.lock') -Force -ErrorAction SilentlyContinue
  $c.mundo = Split-Path -Leaf $dest
  Save-ServidorConfig $c
  Set-PropriedadesServidor $c
  return "Mundo '$($c.mundo)' copiado para o servidor."
}

# Copia arquivos mesmo abertos por outro processo (o jogo ou o servidor podem estar usando o mundo).
function Copy-PastaCompartilhada([string]$origem, [string]$destino) {
  $origem = (Resolve-Path $origem).Path.TrimEnd('\')
  foreach ($f in Get-ChildItem $origem -Recurse -File -Force) {
    if ($f.Name -eq 'session.lock') { continue }
    $rel = $f.FullName.Substring($origem.Length + 1)
    $alvo = Join-Path $destino $rel
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $alvo) | Out-Null
    $src = New-Object IO.FileStream($f.FullName, 'Open', 'Read', 'ReadWrite')
    try { $dst = [IO.File]::Create($alvo); try { $src.CopyTo($dst) } finally { $dst.Dispose() } } finally { $src.Dispose() }
  }
}

# ---------- backups ----------
function Get-BackupsServidor {
  $d = Get-PastaBackups
  if (-not (Test-Path $d)) { return @() }
  return @(Get-ChildItem $d -Filter '*.zip' | Sort-Object LastWriteTime -Descending | ForEach-Object {
    [pscustomobject]@{ nome = $_.Name; tamanhoMB = [Math]::Round($_.Length / 1MB, 1); data = $_.LastWriteTime.ToString('o') }
  })
}

function Backup-MundoServidor([string]$mundo = '') {
  Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
  $c = Read-ServidorConfig
  if (-not $mundo) { $mundo = $c.mundo }
  $orig = Join-Path (Get-PastaServidor) $mundo
  if (-not (Test-Path $orig)) { throw "O mundo '$mundo' ainda não existe (ligue o servidor uma vez)." }
  $ligado = [bool](Get-ProcessoServidor)
  if ($ligado) { try { [void](Invoke-Rcon 'save-off'); [void](Invoke-Rcon 'save-all flush' 30000) } catch { } }
  try {
    $d = Get-PastaBackups; New-Item -ItemType Directory -Force -Path $d | Out-Null
    $zipArq = Join-Path $d ("{0}-{1}.zip" -f $mundo, (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'))
    $base = (Resolve-Path $orig).Path.TrimEnd('\')
    $zip = [IO.Compression.ZipFile]::Open($zipArq, 'Create')
    try {
      foreach ($f in Get-ChildItem $base -Recurse -File -Force) {
        if ($f.Name -eq 'session.lock') { continue }
        $ent = $zip.CreateEntry(($mundo + '/' + $f.FullName.Substring($base.Length + 1).Replace('\', '/')), 'Optimal')
        $src = New-Object IO.FileStream($f.FullName, 'Open', 'Read', 'ReadWrite')
        try { $es = $ent.Open(); try { $src.CopyTo($es) } finally { $es.Dispose() } } finally { $src.Dispose() }
      }
    } finally { $zip.Dispose() }
  } finally {
    if ($ligado) { try { [void](Invoke-Rcon 'save-on') } catch { } }
  }
  # Guarda só os mais recentes.
  $manter = [Math]::Max(1, [int]$c.manterBackups)
  Get-ChildItem $d -Filter '*.zip' | Sort-Object LastWriteTime -Descending | Select-Object -Skip $manter | Remove-Item -Force
  return "Backup criado: $(Split-Path -Leaf $zipArq)"
}

# ---------- lista de permitidos e operadores (UUID offline, igual ao do jogo com perfil offline) ----------
function Format-Uuid([string]$h) { "{0}-{1}-{2}-{3}-{4}" -f $h.Substring(0, 8), $h.Substring(8, 4), $h.Substring(12, 4), $h.Substring(16, 4), $h.Substring(20) }

function Test-NomeJogador([string]$nome) { return $nome -match '^[A-Za-z0-9_]{3,16}$' }

function Get-ListaJson([string]$arquivo) {
  $p = Join-Path (Get-PastaServidor) $arquivo
  if (-not (Test-Path $p)) { return @() }
  # No PowerShell 5, ConvertFrom-Json devolve a lista como um objeto só; o ForEach desmonta (e "[]" vira lista vazia de verdade).
  try { $o = Get-Content $p -Raw -Encoding UTF8 | ConvertFrom-Json; return @($o | ForEach-Object { $_ } | Where-Object { $_.name }) } catch { return @() }
}

function Set-ListaJson([string]$arquivo, $itens) {
  $p = Join-Path (Get-PastaServidor) $arquivo
  $json = if (@($itens).Count -eq 0) { '[]' } else { ConvertTo-Json -InputObject @($itens) -Depth 3 }
  [IO.File]::WriteAllText($p, $json, [Text.UTF8Encoding]::new($false))
}

function Set-Permitido([string]$nome, [bool]$incluir) {
  if (-not (Test-NomeJogador $nome)) { throw 'Nome inválido (3 a 16 letras, números ou _).' }
  $lista = @(Get-ListaJson 'whitelist.json' | Where-Object { $_.name -ne $nome })
  if ($incluir) { $lista += [pscustomobject]@{ uuid = (Format-Uuid (Get-OfflineUuid $nome)); name = $nome } }
  Set-ListaJson 'whitelist.json' $lista
  if (Get-ProcessoServidor) { try { [void](Invoke-Rcon 'whitelist reload') } catch { } }
  return $(if ($incluir) { "$nome pode entrar." } else { "$nome saiu da lista." })
}

function Set-Operador([string]$nome, [bool]$incluir) {
  if (-not (Test-NomeJogador $nome)) { throw 'Nome inválido (3 a 16 letras, números ou _).' }
  if (Get-ProcessoServidor) {
    # Com o servidor ligado, "op" para quem não está online gera o UUID errado (nome em minúsculas). Por isso exige o jogador online.
    if ($incluir -and -not ((Get-EstadoServidor).jogadores -contains $nome)) { throw "$nome precisa estar online (ou desligue o servidor) para virar administrador." }
    $r = Invoke-Rcon $(if ($incluir) { "op $nome" } else { "deop $nome" })
    return $(if ($r) { $r } else { 'Feito.' })
  }
  $lista = @(Get-ListaJson 'ops.json' | Where-Object { $_.name -ne $nome })
  if ($incluir) { $lista += [pscustomobject]@{ uuid = (Format-Uuid (Get-OfflineUuid $nome)); name = $nome; level = 4; bypassesPlayerLimit = $false } }
  Set-ListaJson 'ops.json' $lista
  return $(if ($incluir) { "$nome agora é administrador." } else { "$nome deixou de ser administrador." })
}

# ---------- endereços para os amigos ----------
function Get-EnderecosServidor {
  $c = Read-ServidorConfig
  $lista = @()
  if (Test-PlayitConfigurado) {
    $pl = Read-PlayitEstado
    if ($pl.endereco) { $lista += [pscustomobject]@{ tipo = 'Público (playit.gg)'; endereco = [string]$pl.endereco } }
  }
  if ($c.enderecoExterno) { $lista += [pscustomobject]@{ tipo = 'Externo'; endereco = [string]$c.enderecoExterno } }
  foreach ($ip in @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue)) {
    $a = [string]$ip.IPAddress; $nome = [string]$ip.InterfaceAlias
    if ($a -like '127.*' -or $a -like '169.254.*') { continue }
    $tipo = if ($nome -like '*Radmin*') { 'Radmin VPN' } elseif ($nome -like '*Tailscale*') { 'Tailscale' } elseif ($nome -like 'vEthernet*') { $null } elseif ($a -match '^(192\.168|10\.|172\.(1[6-9]|2\d|3[01]))') { 'Rede local' } else { $null }
    if ($tipo) { $lista += [pscustomobject]@{ tipo = $tipo; endereco = "${a}:$($c.porta)" } }
  }
  return @($lista | Sort-Object @{ Expression = { switch ($_.tipo) { 'Público (playit.gg)' { -1 } 'Externo' { 0 } 'Radmin VPN' { 1 } 'Tailscale' { 2 } default { 3 } } } })
}
