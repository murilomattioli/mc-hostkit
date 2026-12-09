# MC SplitKit - mover os saves (mundos) para outra pasta ou disco sem perder nada.
# Depende de common.ps1 (carregue antes). servidor.ps1 é opcional: com ele, a pasta do servidor também
# pode ser movida. Usado pelo painel F8 (aba Saves) e pela Central do MCHostKit (aba Saves).
#
# Como funciona, para cada local escolhido:
#   1. Confere: Minecraft fechado, servidor desligado, espaço livre, destino vazio.
#   2. Copia tudo para o destino, calculando o MD5 de cada arquivo durante a leitura.
#   3. Confere a cópia: relê cada arquivo do destino e compara tamanho e MD5.
#   4. Troca: a pasta original vira "<nome>.antigo-<data>" e no lugar dela fica um atalho de pasta
#      (junction) que aponta para o destino. Jogo, launcher e servidor continuam usando o mesmo caminho.
#   5. Testa o atalho (abre o destino pelo caminho antigo e confere os arquivos).
# A pasta antiga só é apagada quando o usuário mandar. Erro ou cancelamento antes da troca apaga só a
# cópia nova; os originais não são tocados. Um diário em disco permite desfazer uma troca interrompida.

$Script:MoverArq    = if ($env:MCSK_MOVER_ARQ) { $env:MCSK_MOVER_ARQ } else { Join-Path $Script:KitDir 'saves-movidos.json' }
$Script:MoverDiario = "$($Script:MoverArq).diario"

class MoverCancelado : Exception { MoverCancelado() : base('Cancelado.') { } }

# ---------- locais que podem ser movidos ----------
function Get-LocaisSaves([string]$mc, $cfg) {
  $lista = [ordered]@{}
  foreach ($p in @($cfg.perfis)) {
    $nome = [string]$p.nome
    if ($p.usaSavesPadrao) { $link = Join-Path $mc 'saves'; $rot = "$nome (saves do Minecraft)" }
    else { $link = Join-Path $Script:KitDir ('perfis\' + ($nome -replace '[\\/:*?"<>|]', '_') + '\saves'); $rot = $nome }
    $chave = $link.TrimEnd('\').ToLower()
    if ($lista.Contains($chave)) { continue }
    $lista[$chave] = [pscustomobject]@{ id = "perfil:$nome"; rotulo = $rot; tipo = 'perfil'; link = $link.TrimEnd('\'); sub = 'saves\' + (Get-NomePastaSeguro $nome) }
  }
  # Servidor e backups só existem quando o MCHostKit está junto (servidor.ps1 carregado).
  if (Get-Command Get-PastaServidor -ErrorAction SilentlyContinue) {
    $srv = (Get-PastaServidor).TrimEnd('\')
    if (Test-Path -LiteralPath $srv) { $lista[$srv.ToLower()] = [pscustomobject]@{ id = 'servidor'; rotulo = 'Servidor (mundo e arquivos)'; tipo = 'servidor'; link = $srv; sub = 'servidor' } }
    $bk = (Get-PastaBackups).TrimEnd('\')
    if (Test-Path -LiteralPath $bk) { $lista[$bk.ToLower()] = [pscustomobject]@{ id = 'backups'; rotulo = 'Backups do servidor'; tipo = 'backups'; link = $bk; sub = 'servidor-backups' } }
  }
  return @($lista.Values)
}

# Caminho real (segue o atalho de pasta, se houver).
function Get-CaminhoReal([string]$p) {
  $it = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
  if (-not $it) { return $null }
  if ($it.Attributes -band [IO.FileAttributes]::ReparsePoint) {
    $alvo = [string](@($it.Target) | Select-Object -First 1)
    if ($alvo) { return $alvo.TrimEnd('\') }
  }
  return $it.FullName.TrimEnd('\')
}
function Test-AtalhoPasta([string]$p) {
  $it = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
  return [bool]($it -and ($it.Attributes -band [IO.FileAttributes]::ReparsePoint))
}

# Lista arquivos e pastas sem entrar em atalhos de pasta (evita laço e cópia de coisa de fora).
function Get-ConteudoPasta([string]$raiz) {
  $arqs = New-Object System.Collections.Generic.List[object]
  $dirs = New-Object System.Collections.Generic.List[string]
  $atalhos = New-Object System.Collections.Generic.List[string]
  $bytes = [long]0
  $fila = New-Object System.Collections.Generic.Queue[string]
  $fila.Enqueue($raiz)
  while ($fila.Count) {
    $d = New-Object IO.DirectoryInfo ($fila.Dequeue())
    foreach ($s in $d.EnumerateDirectories()) {
      $rel = $s.FullName.Substring($raiz.Length).TrimStart('\')
      if ($s.Attributes -band [IO.FileAttributes]::ReparsePoint) { $atalhos.Add($rel); continue }
      $dirs.Add($rel); $fila.Enqueue($s.FullName)
    }
    foreach ($f in $d.EnumerateFiles()) {
      $arqs.Add([pscustomobject]@{ rel = $f.FullName.Substring($raiz.Length).TrimStart('\'); tam = $f.Length })
      $bytes += $f.Length
    }
  }
  return [pscustomobject]@{ arquivos = $arqs; pastas = $dirs; atalhos = $atalhos; bytes = $bytes }
}

$Script:CacheInfo = @{}
function Get-InfoLocal($l, [switch]$SemCache) {
  $real = Get-CaminhoReal $l.link
  $chave = "$($l.link)|$real"
  $c = $Script:CacheInfo[$chave]
  if (-not $SemCache -and $c -and ((Get-Date) - $c.quando).TotalSeconds -lt 30) { return $c.info }
  $bytes = [long]0; $arqs = 0; $mundos = 0
  if ($real -and (Test-Path -LiteralPath $real)) {
    try { $ct = Get-ConteudoPasta $real; $bytes = $ct.bytes; $arqs = $ct.arquivos.Count } catch { }
    if ($l.tipo -eq 'perfil') { $mundos = @(Get-ChildItem -LiteralPath $real -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'level.dat') }).Count }
  }
  $info = [ordered]@{
    id = $l.id; rotulo = $l.rotulo; tipo = $l.tipo; link = $l.link; real = $real
    existe = [bool]$real; movido = (Test-AtalhoPasta $l.link)
    disco = $(if ($real) { [IO.Path]::GetPathRoot($real).TrimEnd('\') } else { [IO.Path]::GetPathRoot($l.link).TrimEnd('\') })
    bytes = $bytes; arquivos = $arqs; mundos = $mundos
  }
  $Script:CacheInfo[$chave] = @{ quando = Get-Date; info = $info }
  return $info
}

function Get-DiscosDestino {
  foreach ($d in [IO.DriveInfo]::GetDrives()) {
    if (-not $d.IsReady) { continue }
    if ($d.DriveType -notin @([IO.DriveType]::Fixed, [IO.DriveType]::Removable)) { continue }
    [ordered]@{
      letra = $d.Name.TrimEnd('\'); nome = $d.VolumeLabel; formato = $d.DriveFormat
      livre = $d.AvailableFreeSpace; total = $d.TotalSize; removivel = ($d.DriveType -eq [IO.DriveType]::Removable)
    }
  }
}

# ---------- registro (cópias antigas guardadas) ----------
function Read-Movidos {
  if (-not (Test-Path $Script:MoverArq)) { return @() }
  try { return @((Get-Content $Script:MoverArq -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ }) } catch { return @() }
}
function Save-Movidos($lista) {
  New-Item -ItemType Directory -Force -Path (Split-Path $Script:MoverArq -Parent) | Out-Null
  [IO.File]::WriteAllText($Script:MoverArq, (ConvertTo-Json -InputObject @($lista) -Depth 4), [Text.UTF8Encoding]::new($false))
}
function Get-CopiasAntigas {
  # "agora" é lido na hora (o local pode ter sido movido de novo depois).
  @(Read-Movidos | Where-Object { $_.antigo -and (Test-Path -LiteralPath $_.antigo) } | ForEach-Object {
    $r = Get-CaminhoReal $_.link; if ($r) { $_.agora = $r }; $_ })
}

function Get-MinecraftAberto {
  @(Get-CimInstance Win32_Process -Filter "Name='javaw.exe' OR Name='java.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -like '*--gameDir*' })
}

# ---------- recuperação de uma troca interrompida (PC desligou no meio) ----------
function Repair-MoverInterrompido {
  if (-not (Test-Path $Script:MoverDiario)) { return $null }
  $d = Get-Content $Script:MoverDiario -Raw -Encoding UTF8 | ConvertFrom-Json
  $msg = $null
  if (-not (Test-Path -LiteralPath $d.link)) {
    if ($d.renomeado -and (Test-Path -LiteralPath $d.antigo)) {
      Rename-Item -LiteralPath $d.antigo -NewName (Split-Path $d.link -Leaf)
      $msg = "Uma mudança foi interrompida. $($d.rotulo) voltou para o lugar de antes, sem perdas."
    } elseif (-not $d.renomeado -and (Test-Path -LiteralPath $d.antigo)) {
      cmd /c mklink /J "`"$($d.link)`"" "`"$($d.antigo)`"" | Out-Null
      $msg = "Uma mudança foi interrompida. $($d.rotulo) voltou a usar $($d.antigo), sem perdas."
    }
  }
  Remove-Item -LiteralPath $Script:MoverDiario -Force
  return $msg
}

# ---------- plano: tudo que precisa estar certo antes de começar ----------
function Get-PlanoMover([string]$mc, $cfg, [string[]]$ids, [string]$destinoBase) {
  $checks = New-Object System.Collections.Generic.List[object]
  # cod: 'jogo' ou 'servidor' quando quem chama pode resolver sozinho (o painel fecha o jogo e desliga o servidor).
  $add = { param($ok, $texto, $aviso = $false, $cod = '') $checks.Add([ordered]@{ ok = [bool]$ok; aviso = [bool]$aviso; texto = $texto; cod = $cod }) }
  $todos = @(Get-LocaisSaves $mc $cfg)
  $sel = @($todos | Where-Object { $_.id -in $ids })
  $itens = @()
  $base = $null

  if (-not $sel.Count) { & $add $false 'Escolha pelo menos um local para mover.' }

  $destinoBase = ([string]$destinoBase).Trim().Trim('"')
  # '*original*' = trazer de volta cada local para o caminho de sempre.
  $original = $destinoBase -eq '*original*'
  if ($original) { $base = '*original*' }
  elseif (-not $destinoBase) { & $add $false 'Escolha a pasta de destino.' }
  elseif (-not ($destinoBase -match '^[A-Za-z]:\\')) { & $add $false 'O destino precisa ser uma pasta com letra de disco (ex.: F:\MC-SplitKit).' }
  else {
    try { $base = [IO.Path]::GetFullPath($destinoBase).TrimEnd('\') } catch { & $add $false 'O nome da pasta de destino tem caracteres inválidos.' }
  }

  $disco = $null
  if ($base -and -not $original) {
    $raiz = [IO.Path]::GetPathRoot($base)
    $disco = [IO.DriveInfo]::GetDrives() | Where-Object { $_.Name -ieq $raiz } | Select-Object -First 1
    if (-not $disco -or -not $disco.IsReady) { & $add $false "O disco $($raiz.TrimEnd('\')) não está disponível."; $base = $null }
    elseif ($disco.DriveType -eq [IO.DriveType]::Network) { & $add $false 'Disco de rede não serve: o jogo ficaria sem os mundos quando a rede cair.'; $base = $null }
    elseif ($disco.DriveType -notin @([IO.DriveType]::Fixed, [IO.DriveType]::Removable)) { & $add $false 'Esse tipo de disco não serve para os mundos.'; $base = $null }
    elseif ($base -ieq $raiz.TrimEnd('\')) { & $add $false 'Escolha uma pasta dentro do disco, não a raiz (ex.: F:\MC-SplitKit).'; $base = $null }
    else {
      & $add $true "Disco $($raiz.TrimEnd('\')) disponível ($($disco.DriveFormat))."
      if ($disco.DriveType -eq [IO.DriveType]::Removable) { & $add $true 'É um disco removível: se ele estiver desconectado, os mundos não aparecem no jogo.' $true }
    }
  }

  $total = [long]0
  if ($base) {
    $reais = @($todos | ForEach-Object { $_.link; Get-CaminhoReal $_.link } | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') })
    $problemaDestino = $false
    foreach ($l in $sel) {
      $info = Get-InfoLocal $l -SemCache
      $para = if ($original) { $l.link } else { Join-Path $base $l.sub }
      $modo = 'mover'
      if ($info.movido -and ($para -ieq $l.link)) { $modo = 'voltar' }
      elseif ($original) { & $add $false "$($l.rotulo) já está no lugar original."; $problemaDestino = $true; continue }
      if ($info.real -and ($para -ieq $info.real)) { & $add $false "$($l.rotulo) já está nessa pasta."; $problemaDestino = $true; continue }
      foreach ($r in $reais) {
        if ($modo -eq 'voltar' -and $r -ieq $l.link) { continue }
        if (("$para\").StartsWith("$r\", 'OrdinalIgnoreCase') -or ("$r\").StartsWith("$para\", 'OrdinalIgnoreCase')) {
          & $add $false "O destino de $($l.rotulo) fica dentro de uma pasta de saves ($r). Escolha outra pasta."; $problemaDestino = $true; break
        }
      }
      $alvoCopia = if ($modo -eq 'voltar') { "$($l.link).kitnovo" } else { $para }
      if (Test-Path -LiteralPath $alvoCopia) {
        $temAlgo = [bool](Get-ChildItem -LiteralPath $alvoCopia -Force -ErrorAction SilentlyContinue | Select-Object -First 1)
        if ($temAlgo) { & $add $false "A pasta $alvoCopia já existe e tem arquivos. Escolha outra pasta ou esvazie essa."; $problemaDestino = $true }
      }
      if ($info.real) {
        $ct = Get-ConteudoPasta $info.real
        if ($ct.atalhos.Count) { & $add $false "$($l.rotulo) tem atalhos de pasta dentro ($($ct.atalhos[0])). Mova esses à mão."; $problemaDestino = $true }
      }
      $total += $info.bytes
      $itens += [ordered]@{ id = $l.id; rotulo = $l.rotulo; tipo = $l.tipo; link = $l.link; de = $info.real; para = $para; modo = $modo; bytes = $info.bytes; arquivos = $info.arquivos; mundos = $info.mundos }
    }
    if (-not $problemaDestino -and $sel.Count) { & $add $true 'A pasta de destino está livre.' }

    # Espaço: soma só o que vai para cada disco (o "voltar" usa o disco original).
    $porDisco = @{}
    foreach ($it in $itens) { $r = [IO.Path]::GetPathRoot($(if ($it.modo -eq 'voltar') { $it.link } else { $it.para })).ToUpper(); $porDisco[$r] = [long]$porDisco[$r] + $it.bytes }
    foreach ($r in $porDisco.Keys) {
      $dv = New-Object IO.DriveInfo $r
      $precisa = $porDisco[$r] + 200MB
      $ok = $dv.AvailableFreeSpace -ge $precisa
      & $add $ok ("Espaço no disco $($r.TrimEnd('\')) $(if ($ok) { 'dá' } else { 'não dá' }): precisa de $(Format-Bytes $precisa) e tem $(Format-Bytes $dv.AvailableFreeSpace) livres.")
    }
  }

  $mcAberto = @(Get-MinecraftAberto)
  if (Test-MoverEmAndamento) { & $add $false 'Já tem uma mudança de saves em andamento (em outra janela). Espere terminar.' }
  & $add (-not $mcAberto.Count) $(if ($mcAberto.Count) { 'Feche o Minecraft (todos os jogadores) antes de mover.' } else { 'Minecraft fechado.' }) $false 'jogo'
  if ($sel | Where-Object { $_.tipo -in @('servidor', 'backups') }) {
    $srvOn = [bool](Get-ProcessoServidor)
    & $add (-not $srvOn) $(if ($srvOn) { 'Desligue o servidor antes de mover a pasta dele.' } else { 'Servidor desligado.' }) $false 'servidor'
  }

  $erros = @($checks.ToArray() | Where-Object { -not $_.ok }).Count
  $res = [ordered]@{}
  $res.ok = [bool](($erros -eq 0) -and ($itens.Count -gt 0))
  $res.destino = $base
  $res.checks = $checks.ToArray()
  $res.itens = $itens
  $res.bytes = $total
  return $res
}

function Format-Bytes([long]$b) {
  if ($b -ge 1GB) { return ('{0:N1} GB' -f ($b / 1GB)) }
  if ($b -ge 1MB) { return ('{0:N0} MB' -f ($b / 1MB)) }
  if ($b -ge 1KB) { return ('{0:N0} KB' -f ($b / 1KB)) }
  return "$b bytes"
}

# ---------- cópia com conferência ----------
function Copy-ArquivoComMd5([string]$de, [string]$para, $tarefa, [byte[]]$buf) {
  $md5 = [Security.Cryptography.MD5]::Create()
  # FileShare.Read: se algum programa estiver gravando no arquivo, a abertura falha e nada é trocado.
  $in = [IO.File]::Open($de, 'Open', 'Read', 'Read')
  try {
    $out = [IO.File]::Open($para, 'CreateNew', 'Write', 'None')
    try {
      while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
        [void]$md5.TransformBlock($buf, 0, $n, $null, 0)
        $out.Write($buf, 0, $n)
        $tarefa.bytesFeitos += $n
        if ($tarefa.cancelar) { throw [MoverCancelado]::new() }
      }
      $out.Flush($true)
    } finally { $out.Dispose() }
  } finally { $in.Dispose() }
  [void]$md5.TransformFinalBlock($buf, 0, 0)
  return [BitConverter]::ToString($md5.Hash)
}

function Get-Md5Arquivo([string]$p, $tarefa, [byte[]]$buf) {
  $md5 = [Security.Cryptography.MD5]::Create()
  $in = [IO.File]::Open($p, 'Open', 'Read', 'Read')
  try {
    while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
      [void]$md5.TransformBlock($buf, 0, $n, $null, 0)
      $tarefa.bytesFeitos += $n
      if ($tarefa.cancelar) { throw [MoverCancelado]::new() }
    }
  } finally { $in.Dispose() }
  [void]$md5.TransformFinalBlock($buf, 0, 0)
  return [BitConverter]::ToString($md5.Hash)
}

function Set-Etapa($tarefa, [int]$n, [string]$nome, [long]$total) {
  $tarefa.etapa = $n; $tarefa.etapaNome = $nome; $tarefa.bytesFeitos = [long]0; $tarefa.bytesTotal = $total
  $tarefa.inicioEtapa = (Get-Date).ToString('o'); $tarefa.texto = $nome; $tarefa.arquivo = ''
}

# Move um local. Lança erro se algo der errado; os originais continuam no lugar até a etapa 4.
function Move-UmLocal($it, $tarefa) {
  $buf = New-Object byte[] (4MB)
  $voltar = $it.modo -eq 'voltar'
  $alvo = if ($voltar) { "$($it.link).kitnovo" } else { $it.para }
  $eraAtalho = Test-AtalhoPasta $it.link

  # Local sem pasta ainda (perfil novo, nunca jogou): cria vazia para o jogo já gravar no destino.
  if (-not $it.de -or -not (Test-Path -LiteralPath $it.de)) {
    New-Item -ItemType Directory -Force -Path $it.link | Out-Null
    $it.de = $it.link
  }
  $origem = $it.de

  # 1. Conferir
  Set-Etapa $tarefa 1 'Conferindo os arquivos' 0
  $ct = Get-ConteudoPasta $origem
  if ($ct.atalhos.Count) { throw "Há um atalho de pasta dentro de $origem ($($ct.atalhos[0]))." }

  $criouAlvo = -not (Test-Path -LiteralPath $alvo)
  $hashes = @{}
  try {
    # 2. Copiar
    Set-Etapa $tarefa 2 'Copiando' $ct.bytes
    New-Item -ItemType Directory -Force -Path $alvo | Out-Null
    foreach ($rel in $ct.pastas) { New-Item -ItemType Directory -Force -Path (Join-Path $alvo $rel) | Out-Null }
    foreach ($f in $ct.arquivos) {
      $tarefa.arquivo = $f.rel
      $de = Join-Path $origem $f.rel; $para = Join-Path $alvo $f.rel
      try { $hashes[$f.rel] = Copy-ArquivoComMd5 $de $para $tarefa $buf }
      catch {
        if ($_.Exception -is [MoverCancelado]) { throw }
        $m = $_.Exception.Message; if ($_.Exception.InnerException) { $m = $_.Exception.InnerException.Message }
        throw "Não consegui copiar $($f.rel): $m"
      }
      $fi = New-Object IO.FileInfo $de; $fo = New-Object IO.FileInfo $para
      $fo.CreationTimeUtc = $fi.CreationTimeUtc; $fo.LastWriteTimeUtc = $fi.LastWriteTimeUtc
      $fo.Attributes = $fi.Attributes
    }
    foreach ($rel in @($ct.pastas) + @('')) {
      try { (New-Object IO.DirectoryInfo (Join-Path $alvo $rel)).LastWriteTimeUtc = (New-Object IO.DirectoryInfo (Join-Path $origem $rel)).LastWriteTimeUtc } catch { }
    }

    # 3. Conferir a cópia (relê do disco de destino)
    Set-Etapa $tarefa 3 'Conferindo a cópia' $ct.bytes
    $copia = Get-ConteudoPasta $alvo
    if ($copia.arquivos.Count -ne $ct.arquivos.Count -or $copia.bytes -ne $ct.bytes) {
      throw "A cópia não bate com o original ($($copia.arquivos.Count) de $($ct.arquivos.Count) arquivos)."
    }
    foreach ($f in $ct.arquivos) {
      $tarefa.arquivo = $f.rel
      $p = Join-Path $alvo $f.rel
      if ((New-Object IO.FileInfo $p).Length -ne $f.tam) { throw "Tamanho diferente na cópia: $($f.rel)." }
      if ((Get-Md5Arquivo $p $tarefa $buf) -ne $hashes[$f.rel]) { throw "Conteúdo diferente na cópia: $($f.rel). O disco de destino pode ter problema." }
    }
  } catch {
    # Desfaz só o que esta função criou. Os originais não foram tocados.
    if ($criouAlvo -and (Test-Path -LiteralPath $alvo)) { Remove-Item -LiteralPath $alvo -Recurse -Force -ErrorAction SilentlyContinue }
    throw
  }

  # 4. Trocar
  Set-Etapa $tarefa 4 'Trocando a pasta' 0
  $tarefa.arquivo = ''
  $carimbo = Get-Date -Format 'yyyyMMdd-HHmmss'
  if ($eraAtalho) {
    # Já estava movido: a pasta antiga é o destino anterior; só o atalho muda.
    $antigo = $origem
    Set-Content -LiteralPath $Script:MoverDiario -Encoding UTF8 -Value (ConvertTo-Json @{ link = $it.link; antigo = $antigo; renomeado = $false; rotulo = $it.rotulo })
    cmd /c rmdir "`"$($it.link)`"" | Out-Null
    if (Test-Path -LiteralPath $it.link) { Remove-Item -LiteralPath $Script:MoverDiario -Force; Remove-Item -LiteralPath $alvo -Recurse -Force -ErrorAction SilentlyContinue; throw 'Não consegui trocar o atalho antigo. Nada mudou.' }
  } else {
    $antigo = "$($it.link).antigo-$carimbo"
    Set-Content -LiteralPath $Script:MoverDiario -Encoding UTF8 -Value (ConvertTo-Json @{ link = $it.link; antigo = $antigo; renomeado = $true; rotulo = $it.rotulo })
    try { Rename-Item -LiteralPath $it.link -NewName (Split-Path $antigo -Leaf) -ErrorAction Stop }
    catch {
      Remove-Item -LiteralPath $Script:MoverDiario -Force
      Remove-Item -LiteralPath $alvo -Recurse -Force -ErrorAction SilentlyContinue
      throw "A pasta $($it.link) está em uso por outro programa (Explorer aberto nela? jogo?). Feche e tente de novo. Nada mudou."
    }
  }
  try {
    if ($voltar) {
      Rename-Item -LiteralPath $alvo -NewName (Split-Path $it.link -Leaf) -ErrorAction Stop
    } else {
      # Outro programa pode ter recriado a pasta vazia nesse meio-tempo.
      if ((Test-Path -LiteralPath $it.link) -and -not (Get-ChildItem -LiteralPath $it.link -Force | Select-Object -First 1)) { Remove-Item -LiteralPath $it.link -Force }
      $r = cmd /c mklink /J "`"$($it.link)`"" "`"$alvo`"" 2>&1
      if ($LASTEXITCODE -ne 0 -or -not (Test-AtalhoPasta $it.link)) { throw "Não consegui criar o atalho de pasta: $r" }
    }
  } catch {
    $e = $_.Exception.Message
    if (Test-Path -LiteralPath $it.link) { if (Test-AtalhoPasta $it.link) { cmd /c rmdir "`"$($it.link)`"" | Out-Null } }
    if ($eraAtalho) { cmd /c mklink /J "`"$($it.link)`"" "`"$antigo`"" | Out-Null }
    else { Rename-Item -LiteralPath $antigo -NewName (Split-Path $it.link -Leaf) }
    Remove-Item -LiteralPath $Script:MoverDiario -Force
    Remove-Item -LiteralPath $alvo -Recurse -Force -ErrorAction SilentlyContinue
    throw "$e Tudo voltou como estava."
  }
  Remove-Item -LiteralPath $Script:MoverDiario -Force

  # 5. Testar pelo caminho de sempre
  Set-Etapa $tarefa 5 'Testando' 0
  $teste = Get-ConteudoPasta $it.link
  if ($teste.arquivos.Count -ne $ct.arquivos.Count -or $teste.bytes -ne $ct.bytes) {
    throw "O teste pelo caminho de sempre falhou. A pasta antiga continua guardada em $antigo."
  }

  $reg = @(Read-Movidos)
  $reg += [pscustomobject]@{ id = $it.id; rotulo = $it.rotulo; link = $it.link; agora = $(if ($voltar) { $it.link } else { $alvo }); antigo = $antigo; bytes = $ct.bytes; quando = (Get-Date).ToString('o') }
  Save-Movidos $reg
  return [ordered]@{ rotulo = $it.rotulo; agora = $(if ($voltar) { $it.link } else { $alvo }); antigo = $antigo; bytes = $ct.bytes; arquivos = $ct.arquivos.Count }
}

# Executa o plano inteiro. Cada local é movido por completo antes do próximo.
function Move-Saves([string]$mc, $cfg, [string[]]$ids, [string]$destinoBase, $tarefa) {
  # Com outra mudança rodando, o diário é dela: não mexe.
  if (-not (Test-MoverEmAndamento)) { [void](Repair-MoverInterrompido) }
  $plano = Get-PlanoMover $mc $cfg $ids $destinoBase
  if (-not $plano.ok) { throw (($plano.checks | Where-Object { -not $_.ok } | ForEach-Object { $_.texto }) -join ' ') }
  New-Item -ItemType Directory -Force -Path $Script:KitDir | Out-Null
  [IO.File]::WriteAllText($Script:MoverTrava, [string]$PID)
  $feitos = @()
  $tarefa.itens = $plano.itens.Count
  try {
    $i = 0
    foreach ($it in $plano.itens) {
      $i++
      $tarefa.itemAtual = $i; $tarefa.rotuloItem = $it.rotulo
      # O jogo pode ter sido aberto depois do plano.
      if (@(Get-MinecraftAberto).Count) { throw 'O Minecraft foi aberto durante a mudança. Feche e tente de novo.' }
      try { $feitos += (Move-UmLocal $it $tarefa) }
      catch {
        $tarefa.resultado = [ordered]@{ ok = $false; cancelado = ($_.Exception -is [MoverCancelado]); feitos = @($feitos); falhou = $it.rotulo; erro = $_.Exception.Message }
        throw
      }
    }
  } finally {
    Remove-Item -LiteralPath $Script:MoverTrava -Force -ErrorAction SilentlyContinue
    $Script:CacheInfo = @{}
  }
  $tarefa.resultado = [ordered]@{ ok = $true; cancelado = $false; feitos = @($feitos) }
  $soma = [long]0; foreach ($f in $feitos) { $soma += [long]$f.bytes }
  return "Pronto: $($feitos.Count) local(is) movido(s), $(Format-Bytes $soma) conferidos arquivo por arquivo."
}

# Apaga uma cópia antiga guardada, só se ela não estiver em uso por nenhum local.
function Remove-CopiaAntiga([string]$mc, $cfg, [string]$antigo) {
  $reg = @(Read-Movidos)
  $e = $reg | Where-Object { $_.antigo -eq $antigo } | Select-Object -First 1
  if (-not $e) { throw 'Cópia antiga não encontrada.' }
  if (-not (Test-Path -LiteralPath $e.antigo)) { throw 'Essa pasta já não existe.' }
  foreach ($l in Get-LocaisSaves $mc $cfg) {
    $r = Get-CaminhoReal $l.link
    if ($r -and ($r -ieq $e.antigo.TrimEnd('\'))) { throw "Essa pasta está em uso por $($l.rotulo). Nada foi apagado." }
  }
  if (Test-AtalhoPasta $e.antigo) { throw 'Essa pasta é um atalho. Nada foi apagado.' }
  Remove-Item -LiteralPath $e.antigo -Recurse -Force
  Save-Movidos @($reg | Where-Object { $_.antigo -ne $antigo })
  $Script:CacheInfo = @{}
  return "Cópia antiga apagada. $(Format-Bytes $e.bytes) liberados."
}

# ---------- lista de mundos (tela Saves) ----------
# Lê nome, última vez jogado, modo e versão do level.dat (NBT compactado) sem biblioteca:
# procura cada tag pelo tipo + nome, que no NBT vêm logo antes do valor.
function Read-InfoLevelDat([string]$pasta) {
  $r = [ordered]@{ nome = ''; jogado = $null; modo = -1; hardcore = $false; versao = '' }
  try {
    $fs = New-Object IO.FileStream((Join-Path $pasta 'level.dat'), 'Open', 'Read', 'ReadWrite')
    try {
      $gz = New-Object IO.Compression.GZipStream($fs, [IO.Compression.CompressionMode]::Decompress)
      $ms = New-Object IO.MemoryStream; $gz.CopyTo($ms); $b = $ms.ToArray()
    } finally { $fs.Dispose() }
  } catch { return $r }
  $s = [Text.Encoding]::GetEncoding(28591).GetString($b)
  function Find-Tag([int]$tipo, [string]$nome, [int]$desde = 0) {
    $p = $s.IndexOf(([string][char]$tipo) + [char]0 + [char]$nome.Length + $nome, $desde, [StringComparison]::Ordinal)
    if ($p -lt 0) { return -1 } else { return $p + 3 + $nome.Length }
  }
  function Get-BE([int]$p, [int]$n) { $x = $b[$p..($p + $n - 1)]; [array]::Reverse($x); return $x }
  # Texto do NBT é o "UTF-8 modificado" do Java: emojis vêm como dois pedaços de 3 bytes (um por metade),
  # que o UTF8 do .NET não aceita. Monta os caracteres à mão.
  function Read-TextoJava([int]$p, [int]$len) {
    $sb = New-Object Text.StringBuilder; $i = $p; $fim = $p + $len
    while ($i -lt $fim) {
      $c = [int]$b[$i]
      if ($c -lt 0x80) { [void]$sb.Append([char]$c); $i++ }
      elseif (($c -band 0xE0) -eq 0xC0) { [void]$sb.Append([char]((($c -band 0x1F) -shl 6) -bor ($b[$i + 1] -band 0x3F))); $i += 2 }
      else { [void]$sb.Append([char]((($c -band 0x0F) -shl 12) -bor (($b[$i + 1] -band 0x3F) -shl 6) -bor ($b[$i + 2] -band 0x3F))); $i += 3 }
    }
    return $sb.ToString()
  }
  try {
    $p = Find-Tag 8 'LevelName'
    if ($p -ge 0) { $len = $b[$p] * 256 + $b[$p + 1]; $r.nome = Read-TextoJava ($p + 2) $len }
    $p = Find-Tag 4 'LastPlayed'
    if ($p -ge 0) { $r.jogado = [DateTimeOffset]::FromUnixTimeMilliseconds([BitConverter]::ToInt64((Get-BE $p 8), 0)).LocalDateTime.ToString('o') }
    $p = Find-Tag 3 'GameType'
    if ($p -ge 0) { $r.modo = [BitConverter]::ToInt32((Get-BE $p 4), 0) }
    $p = Find-Tag 1 'hardcore'
    if ($p -ge 0) { $r.hardcore = $b[$p] -eq 1 }
    $v = Find-Tag 10 'Version'
    if ($v -ge 0) { $p = Find-Tag 8 'Name' $v; if ($p -ge 0 -and $p - $v -lt 200) { $len = $b[$p] * 256 + $b[$p + 1]; $r.versao = [Text.Encoding]::UTF8.GetString($b, $p + 2, $len) } }
  } catch { }
  return $r
}

$Script:CacheMundo = @{}
$Script:UltimaListaMundos = @()
function Get-ListaMundos([string]$mc) {
  $lista = New-Object Collections.Generic.List[object]
  foreach ($m in @(Get-MundosDisponiveis $mc (Read-KitConfig))) {
    $lista.Add([pscustomobject]@{ id = $m.id; perfil = $m.perfil; pasta = $m.nome; caminho = $m.caminho; servidor = $false })
  }
  $atual = ''
  if (Get-Command Get-PastaServidor -ErrorAction SilentlyContinue) {
    try { $atual = [string](Read-ServidorConfig).mundo } catch { }
    foreach ($w in @(Get-ChildItem -LiteralPath (Get-PastaServidor) -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'level.dat') })) {
      $lista.Add([pscustomobject]@{ id = "servidor|$($w.Name)"; perfil = 'Servidor'; pasta = $w.Name; caminho = $w.FullName; servidor = $true })
    }
  }
  $Script:UltimaListaMundos = $lista.ToArray()
  foreach ($m in $lista) {
    $ld = Get-Item -LiteralPath (Join-Path $m.caminho 'level.dat') -ErrorAction SilentlyContinue
    $chave = "$($m.caminho)|$(if ($ld) { $ld.LastWriteTimeUtc.Ticks })"
    $c = $Script:CacheMundo[$chave]
    if (-not $c) {
      $bytes = [long]0; try { $bytes = (Get-ConteudoPasta $m.caminho).bytes } catch { }
      $c = @{ info = (Read-InfoLevelDat $m.caminho); bytes = $bytes }
      $Script:CacheMundo[$chave] = $c
    }
    $i = $c.info
    [ordered]@{
      id = $m.id; perfil = $m.perfil; pasta = $m.pasta; nome = $(if ($i.nome) { $i.nome } else { $m.pasta })
      jogado = $(if ($i.jogado) { $i.jogado } elseif ($ld) { $ld.LastWriteTime.ToString('o') } else { $null })
      modo = $i.modo; hardcore = $i.hardcore; versao = $i.versao; bytes = $c.bytes
      icone = (Test-Path -LiteralPath (Join-Path $m.caminho 'icon.png')); servidor = $m.servidor
      atual = ($m.servidor -and $m.pasta -eq $atual)
    }
  }
}
function Find-Mundo([string]$id) {
  $m = $Script:UltimaListaMundos | Where-Object { $_.id -eq $id } | Select-Object -First 1
  if (-not $m) { throw 'Mundo não encontrado. Atualize a página.' }
  return $m
}

function Get-PastaBackupsMundos { Join-Path $Script:KitDir 'backups-mundos' }

# Backup em .zip (lê arquivos mesmo com o jogo aberto). Guarda os 5 mais recentes de cada mundo.
function Backup-MundoLocal([string]$caminho, [string]$pasta) {
  Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
  $d = Get-PastaBackupsMundos; New-Item -ItemType Directory -Force -Path $d | Out-Null
  $seguro = Get-NomePastaSeguro $pasta
  $zipArq = Join-Path $d ("{0}-{1}.zip" -f $seguro, (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'))
  $base = $caminho.TrimEnd('\')
  $arqs = @(Get-ChildItem -LiteralPath $base -Recurse -File -Force | Where-Object { $_.Name -ne 'session.lock' })
  $zip = [IO.Compression.ZipFile]::Open($zipArq, 'Create')
  try {
    $n = 0
    foreach ($f in $arqs) {
      $n++; if ($progresso -and $n % 25 -eq 0) { & $progresso "Backup de $pasta... $([int]($n * 100 / $arqs.Count))%" }
      $ent = $zip.CreateEntry(($seguro + '/' + $f.FullName.Substring($base.Length + 1).Replace('\', '/')), 'Optimal')
      $src = New-Object IO.FileStream($f.FullName, 'Open', 'Read', 'ReadWrite')
      try { $es = $ent.Open(); try { $src.CopyTo($es) } finally { $es.Dispose() } } finally { $src.Dispose() }
    }
  } catch { $zip.Dispose(); Remove-Item -LiteralPath $zipArq -Force -ErrorAction SilentlyContinue; throw }
  $zip.Dispose()
  Get-ChildItem -LiteralPath $d -Filter "$seguro-????-??-??_??-??-??.zip" | Sort-Object LastWriteTime -Descending | Select-Object -Skip 5 | Remove-Item -Force
  return "Backup de $pasta pronto ($(Format-Bytes (Get-Item -LiteralPath $zipArq).Length))."
}
