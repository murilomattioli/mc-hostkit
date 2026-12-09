# MC SplitKit - "Mandar pro jogo": grava construções da galeria na pasta de construções do mod Companheiros.
# Contrato com o mod: mc-npcs/docs/08-construtor-e-galeria-no-jogo.md ("Contrato confirmado · versão 1").
# Precisa de servidor.ps1 carregado antes (Get-PastaServidor, Test-ServidorInstalado, Invoke-Rcon, Get-ProcessoServidor).

$Script:ExtsConstrucao = @('.litematic', '.schem', '.nbt')
$Script:RegexPastaConstr = '^[a-z0-9][a-z0-9-]{0,40}$'
$Script:RegexArqConstr = '^[A-Za-z0-9][A-Za-z0-9_.-]{0,120}$'
$Script:MaxBytesConstrucao = 20MB

# Pastas "construcoes" onde gravar: a do servidor e a do singleplayer (se o mod já rodou nesse Minecraft).
function Get-RaizesConstrucoes([string]$mc) {
  $r = @()
  if (Test-ServidorInstalado) { $r += [pscustomobject]@{ nome = 'servidor'; caminho = (Join-Path (Get-PastaServidor) 'config\companheiros\construcoes') } }
  if ($mc -and ((Test-Path (Join-Path $mc 'config\companheiros')) -or @(Get-ChildItem (Join-Path $mc 'mods') -Filter 'companheiros*.jar' -ErrorAction SilentlyContinue).Count)) {
    $r += [pscustomobject]@{ nome = 'singleplayer'; caminho = (Join-Path $mc 'config\companheiros\construcoes') }
  }
  return $r
}

# "Casas Medievais!" -> "casas-medievais"
function ConvertTo-NomePastaConstr([string]$t) {
  $t = $t.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', ''
  $t = ($t.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
  if ($t.Length -gt 41) { $t = $t.Substring(0, 41).Trim('-') }
  return $t
}

# Caminho de pasta digitado ("Casas/Medievais") -> "casas/medievais" (0 a 3 níveis), ou erro.
function ConvertTo-PastaRelativa([string]$p) {
  $partes = @(([string]$p) -split '[\\/]+' | ForEach-Object { ConvertTo-NomePastaConstr $_ } | Where-Object { $_ })
  if ($partes.Count -gt 3) { throw 'Use no máximo 3 níveis de pasta.' }
  foreach ($x in $partes) { if ($x -notmatch $Script:RegexPastaConstr) { throw "Nome de pasta inválido: $x" } }
  return ($partes -join '/')
}

# Nome de arquivo baixado -> nome aceito pelo mod (sem espaço, acento ou parênteses).
function ConvertTo-NomeArqConstr([string]$nome) {
  $ext = [IO.Path]::GetExtension($nome).ToLowerInvariant()
  $base = [IO.Path]::GetFileNameWithoutExtension($nome).Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', ''
  $base = ($base -replace '[^A-Za-z0-9_.-]+', '-' -replace '\.{2,}', '.' -replace '-{2,}', '-').Trim('-', '.', '_')
  if (-not $base) { $base = 'construcao' }
  $max = 120 - $ext.Length
  if ($base.Length -gt $max) { $base = $base.Substring(0, $max).Trim('-', '.', '_') }
  return "$base$ext"
}

# Pastas que já existem (união do servidor e do singleplayer), como "casas/medievais".
function Get-PastasConstrucoes([string]$mc) {
  $set = New-Object 'Collections.Generic.SortedSet[string]'
  foreach ($raiz in Get-RaizesConstrucoes $mc) {
    if (-not (Test-Path $raiz.caminho)) { continue }
    $fila = @(@{ dir = $raiz.caminho; rel = ''; nivel = 0 })
    while ($fila.Count) {
      $at = $fila[0]; $fila = @($fila | Select-Object -Skip 1)
      if ($at.nivel -ge 3) { continue }
      foreach ($d in Get-ChildItem -LiteralPath $at.dir -Directory -ErrorAction SilentlyContinue) {
        if ($d.Name -notmatch $Script:RegexPastaConstr) { continue }
        $rel = if ($at.rel) { "$($at.rel)/$($d.Name)" } else { $d.Name }
        [void]$set.Add($rel)
        $fila += @{ dir = $d.FullName; rel = $rel; nivel = $at.nivel + 1 }
      }
    }
  }
  return @($set)
}

function Get-HashBytes([byte[]]$b) {
  $h = [Security.Cryptography.SHA256]::Create()
  try { return [BitConverter]::ToString($h.ComputeHash($b)) } finally { $h.Dispose() }
}

# Grava com nome temporário e renomeia (o mod ignora ".<nome>.tmp").
function Write-ArquivoAtomico([string]$destino, [byte[]]$bytes) {
  $tmp = Join-Path (Split-Path $destino) ('.' + (Split-Path $destino -Leaf) + '.tmp')
  [IO.File]::WriteAllBytes($tmp, $bytes)
  if (Test-Path -LiteralPath $destino) { Remove-Item -LiteralPath $destino -Force }
  [IO.File]::Move($tmp, $destino)
}

# Miniatura: qualquer imagem -> PNG de até 256x256 e 256 KB. Devolve $null se não der.
function ConvertTo-MiniaturaPng([byte[]]$bytes) {
  if (-not $bytes -or $bytes.Length -gt 8MB) { return $null }
  Add-Type -AssemblyName System.Drawing
  $ms = New-Object IO.MemoryStream(, $bytes)
  try {
    $img = [Drawing.Image]::FromStream($ms)
    try {
      foreach ($lado in 256, 192, 128) {
        $k = [Math]::Min(1.0, $lado / [Math]::Max($img.Width, $img.Height))
        $w = [Math]::Max(1, [int]($img.Width * $k)); $h = [Math]::Max(1, [int]($img.Height * $k))
        $bmp = New-Object Drawing.Bitmap($w, $h)
        $g = [Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = 'HighQualityBicubic'; $g.DrawImage($img, 0, 0, $w, $h); $g.Dispose()
        $out = New-Object IO.MemoryStream
        $bmp.Save($out, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
        if ($out.Length -le 256KB) { return $out.ToArray() }
      }
    } finally { $img.Dispose() }
  } catch { } finally { $ms.Dispose() }
  return $null
}

function Get-BytesUrl([string]$url, [int]$max = 8MB) {
  if ($url -notmatch '^https?://') { return $null }
  try {
    $r = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 20 -MaximumRedirection 5
    $b = $r.RawContentStream.ToArray()
    if ($b.Length -gt $max) { return $null }
    return $b
  } catch { return $null }
}

# Ficha .ficha.json dentro dos limites do contrato.
function New-FichaConstrucao($info, [string]$miniatura) {
  $corta = { param($s, $n) $s = ([string]$s).Trim() -replace '[\r\n\t]+', ' '; if ($s.Length -gt $n) { $s.Substring(0, $n) } else { $s } }
  $f = [ordered]@{ versaoFicha = 1 }
  $t = & $corta $info.titulo 80; if ($t) { $f.titulo = $t }
  $a = & $corta $info.autor 48; if ($a) { $f.autor = $a }
  $fo = & $corta $info.fonte 32; if ($fo) { $f.fonte = $fo }
  $u = ([string]$info.url).Trim(); if ($u -match '^https?://' -and $u.Length -le 300) { $f.url = $u }
  $tags = @(@($info.tags) | ForEach-Object { (& $corta $_ 32).ToLowerInvariant() } | Where-Object { $_ } | Select-Object -Unique | Select-Object -First 20)
  if ($tags.Count) { $f.tags = $tags }
  if ($miniatura) { $f.miniatura = $miniatura }
  return $f
}

# Arquivos de construção dentro de um download (.zip é extraído numa pasta temporária).
function Get-ArquivosDoDownload([string]$arq, [string]$tmpDir) {
  $ext = [IO.Path]::GetExtension($arq).ToLowerInvariant()
  if ($ext -in $Script:ExtsConstrucao) { return @(Get-Item -LiteralPath $arq) }
  if ($ext -ne '.zip') { throw 'Formato não aceito. Use .litematic, .schem, .nbt ou .zip.' }
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip = [IO.Compression.ZipFile]::OpenRead($arq)
  $achados = @()
  try {
    foreach ($e in $zip.Entries) {
      $x = [IO.Path]::GetExtension($e.Name).ToLowerInvariant()
      if (-not $e.Name -or $x -notin $Script:ExtsConstrucao) { continue }
      if ($e.Length -gt $Script:MaxBytesConstrucao) { continue }
      if ($achados.Count -ge 20) { break }
      # Só o nome do arquivo, nunca o caminho de dentro do zip.
      $dest = Join-Path $tmpDir ("{0}-{1}" -f $achados.Count, (ConvertTo-NomeArqConstr $e.Name))
      [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $dest, $true)
      $achados += Get-Item -LiteralPath $dest
    }
  } finally { $zip.Dispose() }
  if (-not $achados.Count) { throw 'O .zip não tem nenhum .litematic, .schem ou .nbt.' }
  return $achados
}

# Traduz as respostas do mod (C4) para frases.
function Get-RespostaModAmigavel([string]$r, [string]$cmd) {
  $r = ([string]$r).Trim()
  if ($r -match '^OK') { return $null }
  if ($r -match '^ERRO (\w+)') {
    switch ($Matches[1]) {
      'caminho_invalido' { return 'O mod recusou o caminho da construção.' }
      'nao_encontrado' { return 'O mod não achou o arquivo (tente de novo em alguns segundos).' }
      'jogador_offline' { return 'Esse jogador não está no servidor agora.' }
      'sem_permissao' { return 'Esse jogador não pode construir (precisa ser admin).' }
      'grande_demais' { return 'A construção é grande demais para o mod.' }
      'invalido' { return 'O mod não conseguiu ler esse arquivo.' }
      'sem_blocos' { return 'O arquivo não tem nenhum bloco.' }
      default { return "O mod respondeu: $r" }
    }
  }
  # Mod antigo (sem os comandos da fase 2c) ou sem o mod.
  return "O mod do servidor ainda não tem o comando '$cmd' (chega na fase 2c). O arquivo já está na pasta."
}

# Importa um arquivo baixado (ou .zip) para as pastas do mod. Devolve o resumo.
function Import-ConstrucaoArquivo([string]$mc, [string]$arq, $info, [string]$pastaRel, [string]$jogador, [scriptblock]$progresso) {
  if (-not $progresso) { $progresso = { param($t) } }
  $raizes = @(Get-RaizesConstrucoes $mc)
  if (-not $raizes.Count) { throw 'Não achei onde guardar: crie o servidor na Central ou abra o Minecraft com o mod Companheiros uma vez.' }
  $pastaRel = ConvertTo-PastaRelativa $pastaRel
  if ((Get-Item -LiteralPath $arq).Length -gt 200MB) { throw 'Arquivo grande demais.' }
  $tmpDir = Join-Path ([IO.Path]::GetTempPath()) ('mcsk-constr-' + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $tmpDir | Out-Null
  try {
    & $progresso 'Lendo o arquivo...'
    $arquivos = @(Get-ArquivosDoDownload $arq $tmpDir)
    # Miniatura: local (escaneados) ou baixada do site.
    $png = $null
    if ($info.miniaturaArquivo -and (Test-Path -LiteralPath $info.miniaturaArquivo)) { $png = ConvertTo-MiniaturaPng ([IO.File]::ReadAllBytes($info.miniaturaArquivo)) }
    elseif ($info.img) { & $progresso 'Baixando a miniatura...'; $png = ConvertTo-MiniaturaPng (Get-BytesUrl ([string]$info.img)) }

    $gravados = @()
    $i = 0
    foreach ($a in $arquivos) {
      $i++
      if ($a.Length -gt $Script:MaxBytesConstrucao) { throw "$($a.Name) passa de 20 MB, o limite do mod." }
      $bytes = [IO.File]::ReadAllBytes($a.FullName)
      $nomeBase = ConvertTo-NomeArqConstr ($a.Name -replace '^\d+-', '')
      if ($arquivos.Count -eq 1 -and $info.nomeArquivo) { $nomeBase = ConvertTo-NomeArqConstr $info.nomeArquivo }
      # Nome único em todas as raízes (mesmo conteúdo = reaproveita).
      $ext = [IO.Path]::GetExtension($nomeBase); $sem = [IO.Path]::GetFileNameWithoutExtension($nomeBase)
      $nome = $nomeBase; $n = 2
      while ($true) {
        $conflito = $false
        foreach ($rz in $raizes) {
          $d = Join-Path $rz.caminho (($pastaRel -replace '/', '\') + '\' + $nome)
          if ((Test-Path -LiteralPath $d) -and (Get-HashBytes ([IO.File]::ReadAllBytes($d))) -ne (Get-HashBytes $bytes)) { $conflito = $true }
        }
        if (-not $conflito) { break }
        $nome = "$sem-$n$ext"; $n++
      }
      if ($nome -notmatch $Script:RegexArqConstr) { throw "Nome de arquivo inválido: $nome" }
      $titulo = if ($arquivos.Count -gt 1) { "$($info.titulo) ($i)" } else { $info.titulo }
      $nomeMini = if ($png) { "$nome.png" } else { '' }
      $ficha = New-FichaConstrucao ([pscustomobject]@{ titulo = $titulo; autor = $info.autor; fonte = $info.fonte; url = $info.url; tags = $info.tags }) $nomeMini
      $fichaBytes = [Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json $ficha -Depth 4))
      foreach ($rz in $raizes) {
        & $progresso "Gravando em $($rz.nome)..."
        $dir = if ($pastaRel) { Join-Path $rz.caminho ($pastaRel -replace '/', '\') } else { $rz.caminho }
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        # Ordem do contrato: miniatura -> ficha -> construção.
        if ($png) { Write-ArquivoAtomico (Join-Path $dir $nomeMini) $png }
        Write-ArquivoAtomico (Join-Path $dir "$nome.ficha.json") $fichaBytes
        Write-ArquivoAtomico (Join-Path $dir $nome) $bytes
      }
      $gravados += $(if ($pastaRel) { "$pastaRel/$nome" } else { $nome })
    }

    $avisos = @()
    if (Get-ProcessoServidor) {
      & $progresso 'Avisando o servidor...'
      try {
        $r = Invoke-Rcon 'npc construcoes recarregar' 15000
        $av = Get-RespostaModAmigavel $r 'construcoes recarregar'; if ($av) { $avisos += $av }
        if ($jogador -and -not $av) {
          if (-not (Test-NomeJogador $jogador)) { throw 'Nome de jogador inválido.' }
          $r2 = Invoke-Rcon "npc obra abrir $jogador $($gravados[0])" 15000
          $av2 = Get-RespostaModAmigavel $r2 'obra abrir'; if ($av2) { $avisos += $av2 } else { $avisos += "Prévia aberta para $jogador no jogo." }
        }
      } catch { $avisos += "Não consegui falar com o servidor: $($_.Exception.Message)" }
    }
    return [ordered]@{ caminhos = $gravados; destinos = @($raizes | ForEach-Object { $_.nome }); avisos = $avisos }
  } finally { Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue }
}

function Get-PastaDownloads {
  try {
    $p = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction Stop).'{374DE290-123F-4565-9164-39C4925E467B}'
    if ($p) { $p = [Environment]::ExpandEnvironmentVariables($p); if (Test-Path $p) { return $p } }
  } catch { }
  return (Join-Path $env:USERPROFILE 'Downloads')
}

# Onde o arquivo baixado pode cair: Downloads, Área de Trabalho, Documentos
# e a pasta padrão escolhida em cada navegador (Chrome, Edge, Brave, Firefox).
function Get-PastasDownloadCandidatas {
  $l = [Collections.Generic.List[string]]::new()
  $l.Add((Get-PastaDownloads))
  $l.Add([Environment]::GetFolderPath('Desktop')); $l.Add([Environment]::GetFolderPath('MyDocuments'))
  foreach ($pref in @("$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Preferences", "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Preferences", "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\User Data\Default\Preferences")) {
    try {
      $j = Get-Content -LiteralPath $pref -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
      if ($j.download.default_directory) { $l.Add([string]$j.download.default_directory) }
      if ($j.savefile.default_directory) { $l.Add([string]$j.savefile.default_directory) }
    } catch { }
  }
  foreach ($prefs in @(Get-ChildItem "$env:APPDATA\Mozilla\Firefox\Profiles\*\prefs.js" -ErrorAction SilentlyContinue)) {
    $m = Select-String -LiteralPath $prefs.FullName -Pattern 'user_pref\("browser\.download\.dir", "(.+)"\);' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($m) { $l.Add(($m.Matches[0].Groups[1].Value -replace '\\\\', '\')) }
  }
  return @($l | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | ForEach-Object { (Resolve-Path -LiteralPath $_).ProviderPath.TrimEnd('\') } | Sort-Object -Unique)
}

# Espera um .litematic/.schem/.nbt/.zip novo aparecer numa das pastas de download (até $minutos). Devolve o caminho.
function Wait-DownloadConstrucao([datetime]$desde, [int]$minutos, $estado) {
  $pastas = Get-PastasDownloadCandidatas
  $exts = $Script:ExtsConstrucao + '.zip'
  $limite = (Get-Date).AddMinutes($minutos)
  $tamAnterior = @{}
  while ((Get-Date) -lt $limite) {
    if ($estado.cancelar) { throw 'Cancelado.' }
    $resta = [int]($limite - (Get-Date)).TotalSeconds
    $estado.texto = "Esperando o download ($([math]::Floor($resta / 60)):$('{0:d2}' -f ($resta % 60)))..."
    foreach ($f in @(foreach ($pasta in $pastas) { Get-ChildItem -LiteralPath $pasta -File -ErrorAction SilentlyContinue })) {
      if ($f.Extension.ToLowerInvariant() -notin $exts) { continue }
      if ($f.LastWriteTime -lt $desde.AddSeconds(-5) -and $f.CreationTime -lt $desde.AddSeconds(-5)) { continue }
      # Pronto quando o tamanho para de mudar e dá para abrir.
      if ($tamAnterior[$f.FullName] -ne $f.Length) { $tamAnterior[$f.FullName] = $f.Length; continue }
      try { $s = [IO.File]::Open($f.FullName, 'Open', 'Read', 'None'); $s.Close() } catch { continue }
      return $f.FullName
    }
    Start-Sleep -Milliseconds 1500
  }
  throw "Nenhum arquivo novo chegou em $minutos minutos. Se você salvou numa pasta diferente, use Já tenho o arquivo."
}
