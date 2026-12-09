# MC SplitKit - funções compartilhadas (instalador e painel)
$ErrorActionPreference = 'Stop'

$Script:KitVersao = '0.1.19'
$Script:KitRepo   = 'murilomattioli/mc-splitkit'
# MCSK_KITDIR e MCSK_PASTA_MC trocam as pastas (usadas só em testes).
$Script:KitDir    = if ($env:MCSK_KITDIR) { $env:MCSK_KITDIR } else { Join-Path $env:LOCALAPPDATA 'MC-SplitKit' }
$Script:KitConfig = Join-Path $Script:KitDir 'kit.json'

# Jogador marcado com "Usar teclado e mouse" sem controle específico (vazio ou Automático) fica travado só no teclado/mouse.
function Test-SomenteTeclado($j) {
  $c = [string]$j.controle
  return ([bool]$j.teclado -and (-not $c -or $c -eq '__auto__'))
}

# Mods fixos para Minecraft 26.3 (Fabric). Fonte: Modrinth.
$Script:Mods = @(
  @{ Nome = 'Fabric API'; Prefixo = 'fabric-api-';                      Arquivo = 'fabric-api-0.168.0+26.3.jar';                       Url = 'https://cdn.modrinth.com/data/P7dR8mSH/versions/MkVuWdxf/fabric-api-0.168.0%2B26.3.jar' },
  @{ Nome = 'YACL';       Prefixo = 'yet_another_config_lib_v3-';       Arquivo = 'yet_another_config_lib_v3-3.9.7+26.3-fabric.jar';    Url = 'https://cdn.modrinth.com/data/1eAoo2KR/versions/s9SjoFu1/yet_another_config_lib_v3-3.9.7%2B26.3-fabric.jar' },
  @{ Nome = 'Controlify'; Prefixo = 'controlify-';                      Arquivo = 'controlify-3.5.3+mc26.3-universal.jar';              Url = 'https://cdn.modrinth.com/data/DOUdJVEm/versions/fo76vL20/controlify-3.5.3%2Bmc26.3-universal.jar' }
)

# Mods de shader compatíveis para Minecraft 26.3 (Iris 1.11.7 + Sodium 0.9.2). Fonte: Modrinth.
$Script:ModsShader = @(
  @{ Nome = 'Sodium'; Prefixo = 'sodium-fabric-'; Arquivo = 'sodium-fabric-0.9.2+mc26.3.jar'; Url = 'https://cdn.modrinth.com/data/AANobbMI/versions/bAZQdGpg/sodium-fabric-0.9.2%2Bmc26.3.jar' },
  @{ Nome = 'Iris';   Prefixo = 'iris-fabric-';   Arquivo = 'iris-fabric-1.11.7+mc26.3.jar';  Url = 'https://cdn.modrinth.com/data/YL57xq9U/versions/vTN4NRGW/iris-fabric-1.11.7%2Bmc26.3.jar' }
)

$Script:ShadersRecomendados = @(
  @{ Id = 'bsl';    Nome = 'BSL Shaders (Recomendado)';      Arquivo = 'BSL_v10.1.8.zip';          Url = 'https://cdn.modrinth.com/data/Q1vvjJYV/versions/Y68yiql9/BSL_v10.1.8.zip' },
  @{ Id = 'makeup'; Nome = 'MakeUp - Ultra Fast (Mais leve)'; Arquivo = 'MakeUp-UltraFast-9.6b.zip'; Url = 'https://cdn.modrinth.com/data/izsIPI7a/versions/lmC9ppNR/MakeUp-UltraFast-9.6b.zip' }
)

function Get-PastaMinecraft {
  if ($env:MCSK_PASTA_MC) { return $env:MCSK_PASTA_MC }
  # Launchers alternativos guardam a pasta do jogo num arquivo .properties próprio; o launcher oficial usa %APPDATA%\.minecraft.
  $tl = Join-Path $env:APPDATA '.tlauncher\tlauncher-2.0.properties'
  if (Test-Path $tl) {
    $linha = Get-Content $tl -Encoding UTF8 | Where-Object { $_ -match '^minecraft\.gamedir=' } | Select-Object -First 1
    if ($linha) {
      $p = ($linha -replace '^minecraft\.gamedir=', '') -replace '\\:', ':' -replace '\\\\', '\'
      if (Test-Path $p) { return $p }
    }
  }
  return (Join-Path $env:APPDATA '.minecraft')
}

function Get-PastasMinecraftDetectadas([string]$atual = '') {
  $mapa = [ordered]@{}
  $add = {
    param([string]$rotulo, [string]$caminho)
    if (-not $caminho -or -not (Test-Path $caminho)) { return }
    $norm = $caminho.TrimEnd('\')
    if ($mapa.Contains($norm)) {
      if ($mapa[$norm] -notlike "*$rotulo*") { $mapa[$norm] = "$($mapa[$norm]) / $rotulo" }
    } else {
      $mapa[$norm] = $rotulo
    }
  }

  # 1. Launcher alternativo
  $tl = Join-Path $env:APPDATA '.tlauncher\tlauncher-2.0.properties'
  if (Test-Path $tl) {
    $linha = Get-Content $tl -Encoding UTF8 -ErrorAction SilentlyContinue | Where-Object { $_ -match '^minecraft\.gamedir=' } | Select-Object -First 1
    if ($linha) {
      $p = ($linha -replace '^minecraft\.gamedir=', '') -replace '\\:', ':' -replace '\\\\', '\'
      & $add 'Launcher alternativo' $p
    }
  }
  # 2. Launcher oficial (.minecraft padrão)
  & $add 'Launcher Oficial' (Join-Path $env:APPDATA '.minecraft')
  # 3. Pasta atual salva (caso seja customizada)
  if ($atual) { & $add 'Pasta personalizada' $atual }

  $res = @()
  foreach ($k in $mapa.Keys) {
    $res += [pscustomobject]@{ Rotulo = $mapa[$k]; Caminho = $k }
  }
  return $res
}

function Get-PastaControlify([string]$mc) { Join-Path $mc 'config\controlify' }

function Install-ModsKit([string]$mc) {
  $pastaMods = Join-Path $mc 'mods'
  New-Item -ItemType Directory -Force -Path $pastaMods | Out-Null
  $cache = Join-Path $Script:KitDir 'mods'
  New-Item -ItemType Directory -Force -Path $cache | Out-Null
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $instalados = @()
  foreach ($m in $Script:Mods) {
    $alvo = Join-Path $pastaMods $m.Arquivo
    if (Test-Path $alvo) { continue }
    $antigos = Get-ChildItem $pastaMods -File -Filter "$($m.Prefixo)*.jar" -ErrorAction SilentlyContinue
    if ($antigos) {
      $bak = Join-Path $pastaMods '.kit-antigos'; New-Item -ItemType Directory -Force -Path $bak | Out-Null
      $antigos | Move-Item -Destination $bak -Force
    }
    $local = Join-Path $cache $m.Arquivo
    if (-not (Test-Path $local)) {
      Invoke-WebRequest -UseBasicParsing -Uri $m.Url -OutFile $local -TimeoutSec 30
    }
    Copy-Item $local $alvo -Force
    $instalados += $m.Nome
  }
  return $instalados
}

function Set-IrisPropriedade([string]$mc, [hashtable]$pares) {
  $cfgDir = Join-Path $mc 'config'
  New-Item -ItemType Directory -Force -Path $cfgDir | Out-Null
  $p = Join-Path $cfgDir 'iris.properties'
  $linhas = @(); if (Test-Path $p) { $linhas = @(Get-Content $p -Encoding UTF8) }
  foreach ($chave in $pares.Keys) {
    $val = $pares[$chave]
    $achou = $false
    $linhas = $linhas | ForEach-Object { if ($_ -like "${chave}=*") { $achou = $true; "${chave}=$val" } else { $_ } }
    if (-not $achou) { $linhas += "${chave}=$val" }
  }
  [IO.File]::WriteAllLines($p, [string[]]$linhas, [Text.UTF8Encoding]::new($false))
}

function Install-PacoteShader([string]$mc, [string]$idShader) {
  $sh = $Script:ShadersRecomendados | Where-Object { $_.Id -eq $idShader } | Select-Object -First 1
  if (-not $sh) { throw "Shader desconhecido: $idShader" }
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

  # 1. Instala Sodium 0.9.2 + Iris 1.11.7 (movendo versões conflitantes para .kit-antigos)
  $pastaMods = Join-Path $mc 'mods'
  New-Item -ItemType Directory -Force -Path $pastaMods | Out-Null
  $cacheMods = Join-Path $Script:KitDir 'mods'
  New-Item -ItemType Directory -Force -Path $cacheMods | Out-Null
  foreach ($m in $Script:ModsShader) {
    $alvo = Join-Path $pastaMods $m.Arquivo
    $antigos = Get-ChildItem $pastaMods -File -Filter "$($m.Prefixo)*.jar" -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne $m.Arquivo }
    if ($antigos) {
      $bak = Join-Path $pastaMods '.kit-antigos'; New-Item -ItemType Directory -Force -Path $bak | Out-Null
      $antigos | Move-Item -Destination $bak -Force
    }
    if (-not (Test-Path $alvo)) {
      $local = Join-Path $cacheMods $m.Arquivo
      if (-not (Test-Path $local)) { Invoke-WebRequest -UseBasicParsing -Uri $m.Url -OutFile $local -TimeoutSec 30 }
      Copy-Item $local $alvo -Force
    }
  }

  # 2. Baixa o shaderpack para .minecraft\shaderpacks
  $pastaSh = Join-Path $mc 'shaderpacks'
  New-Item -ItemType Directory -Force -Path $pastaSh | Out-Null
  $cacheSh = Join-Path $Script:KitDir 'shaderpacks'
  New-Item -ItemType Directory -Force -Path $cacheSh | Out-Null
  $alvoSh = Join-Path $pastaSh $sh.Arquivo
  if (-not (Test-Path $alvoSh)) {
    $localSh = Join-Path $cacheSh $sh.Arquivo
    if (-not (Test-Path $localSh)) { Invoke-WebRequest -UseBasicParsing -Uri $sh.Url -OutFile $localSh -TimeoutSec 45 }
    Copy-Item $localSh $alvoSh -Force
  }

  # 3. Ativa automaticamente no iris.properties
  Set-IrisPropriedade $mc @{ 'enableShaders' = 'true'; 'shaderPack' = $sh.Arquivo }
  return $sh.Nome
}

function Read-KitConfig {
  $padrao = [ordered]@{
    perfis = @(
      [ordered]@{ nome = 'Jogador1'; usaSavesPadrao = $true },
      [ordered]@{ nome = 'Jogador2'; usaSavesPadrao = $false }
    )
    jogadores = @(
      [ordered]@{ nome = 'Jogador1'; teclado = $true;  controle = '' },
      [ordered]@{ nome = 'Jogador2'; teclado = $false; controle = '__auto__' }
    )
    organizarJanelas = $true
    divisao = 'vertical'
    telaCheia = $true
    travarMouse = $true
    monitorJ1 = 0
    monitorJ2 = 1
    fps = 'monitor'
    versao = 'Fabric 26.3'
  }
  if (Test-Path $Script:KitConfig) {
    try {
      $c = Get-Content $Script:KitConfig -Raw -Encoding UTF8 | ConvertFrom-Json
      for ($i = 0; $i -lt $c.jogadores.Count; $i++) {
        if (-not $c.jogadores[$i].PSObject.Properties['nome'] -or -not $c.jogadores[$i].nome) {
          $c.jogadores[$i] | Add-Member -Force -NotePropertyName nome -NotePropertyValue "Jogador$($i+1)"
        }
      }
      if (-not $c.PSObject.Properties['perfis'] -or -not $c.perfis -or $c.perfis.Count -eq 0) {
        $lista = @()
        for ($i = 0; $i -lt $c.jogadores.Count; $i++) {
          $n = [string]$c.jogadores[$i].nome
          if (-not ($lista | Where-Object { $_.nome -eq $n })) {
            $lista += [pscustomobject]@{ nome = $n; usaSavesPadrao = ($i -eq 0) }
          }
        }
        $c | Add-Member -Force -NotePropertyName perfis -NotePropertyValue $lista
      }
      if (-not $c.PSObject.Properties['divisao'] -or -not $c.divisao) { $c | Add-Member -Force -NotePropertyName divisao -NotePropertyValue 'vertical' }
      if (-not $c.PSObject.Properties['telaCheia']) { $c | Add-Member -Force -NotePropertyName telaCheia -NotePropertyValue $true }
      if (-not $c.PSObject.Properties['travarMouse']) { $c | Add-Member -Force -NotePropertyName travarMouse -NotePropertyValue $true }
      if (-not $c.PSObject.Properties['monitorJ1']) { $c | Add-Member -Force -NotePropertyName monitorJ1 -NotePropertyValue 0 }
      if (-not $c.PSObject.Properties['monitorJ2']) { $c | Add-Member -Force -NotePropertyName monitorJ2 -NotePropertyValue 1 }
      if (-not $c.PSObject.Properties['fps'] -or -not $c.fps) { $c | Add-Member -Force -NotePropertyName fps -NotePropertyValue 'monitor' }
      if (-not $c.PSObject.Properties['versao'] -or -not $c.versao) { $c | Add-Member -Force -NotePropertyName versao -NotePropertyValue 'Fabric 26.3' }
      return $c
    } catch { }
  }
  return ([pscustomobject]$padrao | ConvertTo-Json -Depth 5 | ConvertFrom-Json)
}

function Save-KitConfig($cfg) {
  New-Item -ItemType Directory -Force -Path $Script:KitDir | Out-Null
  [IO.File]::WriteAllText($Script:KitConfig, ($cfg | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
}

function Test-Kit($cfg) {
  # Regra: no máximo um jogador com teclado e mouse; o mesmo controle não pode ir para dois jogadores.
  $erros = @()
  $comTeclado = @($cfg.jogadores | Where-Object { $_.teclado }).Count
  if ($comTeclado -gt 1) { $erros += 'Só um jogador pode usar teclado e mouse.' }
  if ($cfg.jogadores[0].nome -eq $cfg.jogadores[1].nome) { $erros += 'Jogador 1 e Jogador 2 precisam de perfis diferentes.' }
  $ctrls = @($cfg.jogadores | Where-Object { $_.controle -and $_.controle -ne '__auto__' } | ForEach-Object { $_.controle })
  if ($ctrls.Count -ne @($ctrls | Select-Object -Unique).Count) { $erros += 'O mesmo controle está em dois jogadores.' }
  if ($cfg.divisao -eq 'monitores') {
    $mons = @(Get-MonitoresDisponiveis)
    if ($mons.Count -lt 2) { $erros += 'Modo por monitor precisa de 2 monitores conectados.' }
    elseif ([int]$cfg.monitorJ1 -eq [int]$cfg.monitorJ2) { $erros += 'Escolha monitores diferentes para Jogador 1 e Jogador 2.' }
  }
  return $erros
}

function Get-MonitoresDisponiveis {
  Add-Type -AssemblyName System.Windows.Forms
  $telas = @([Windows.Forms.Screen]::AllScreens | Sort-Object @{ Expression = { -not $_.Primary } }, DeviceName)
  $lista = @()
  for ($i = 0; $i -lt $telas.Count; $i++) {
    $t = $telas[$i]
    $tag = $(if ($t.Primary) { 'Principal - ' } else { '' })
    $lista += [pscustomobject]@{
      Indice      = $i
      DeviceName  = $t.DeviceName
      Principal   = $t.Primary
      Bounds      = $t.Bounds
      WorkingArea = $t.WorkingArea
      Rotulo      = "Monitor $($i + 1) ($tag$($t.Bounds.Width)x$($t.Bounds.Height))"
    }
  }
  return $lista
}

function Get-RetangulosJogadores($cfg) {
  $mons = @(Get-MonitoresDisponiveis)
  $semBorda = [bool]$cfg.telaCheia
  $idx1 = [Math]::Min([Math]::Max([int]$cfg.monitorJ1, 0), $mons.Count - 1)
  $idx2 = [Math]::Min([Math]::Max([int]$cfg.monitorJ2, 0), $mons.Count - 1)
  if ($cfg.divisao -eq 'monitores' -and $mons.Count -ge 2) {
    $a1 = $(if ($semBorda) { $mons[$idx1].Bounds } else { $mons[$idx1].WorkingArea })
    $a2 = $(if ($semBorda) { $mons[$idx2].Bounds } else { $mons[$idx2].WorkingArea })
    return @(
      [pscustomobject]@{ X = $a1.X; Y = $a1.Y; Width = $a1.Width; Height = $a1.Height },
      [pscustomobject]@{ X = $a2.X; Y = $a2.Y; Width = $a2.Width; Height = $a2.Height }
    )
  }
  $area = $(if ($semBorda) { $mons[$idx1].Bounds } else { $mons[$idx1].WorkingArea })
  $horiz = ($cfg.divisao -eq 'horizontal')
  $w = $(if ($horiz) { [int]$area.Width } else { [int]($area.Width / 2) })
  $h = $(if ($horiz) { [int]($area.Height / 2) } else { [int]$area.Height })
  return @(
    [pscustomobject]@{ X = $area.X; Y = $area.Y; Width = $w; Height = $h },
    [pscustomobject]@{ X = $(if ($horiz) { $area.X } else { $area.X + $w }); Y = $(if ($horiz) { $area.Y + $h } else { $area.Y }); Width = $w; Height = $h }
  )
}

function Read-JsonArquivo([string]$p) {
  if (-not (Test-Path $p)) { return $null }
  return (Get-Content $p -Raw -Encoding UTF8 | ConvertFrom-Json)
}

function Write-JsonArquivo([string]$p, $obj) {
  if (Test-Path $p) { Copy-Item $p "$p.kitbak" -Force }
  [IO.File]::WriteAllText($p, ($obj | ConvertTo-Json -Depth 30), [Text.UTF8Encoding]::new($false))
}

function Get-ControlesConhecidos([string]$mc) {
  # O Controlify registra cada controle já visto em controlify.json -> devices { uid: { name, last_seen } }
  $shared = Read-JsonArquivo (Join-Path (Get-PastaControlify $mc) 'controlify.json')
  $lista = @()
  if ($shared -and $shared.devices) {
    foreach ($p in $shared.devices.PSObject.Properties) {
      $lista += [pscustomobject]@{ Uid = $p.Name; Nome = [string]$p.Value.name; Visto = [int64]$p.Value.last_seen }
    }
  }
  return ($lista | Sort-Object Visto -Descending)
}

function Get-ControlesConectadosWindows {
  # Detecta controles conectados agora via USB ou Bluetooth (incluindo PS5 DualSense e PS4 DualShock 4 nativos via Sony 054C).
  $devs = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object {
    $_.Status -eq 'OK' -and (
      $_.InstanceId -match 'VID[_&]0*054C.*PID[_&]0*(0CE6|0DF2|05C4|09CC|0BA0)' -or
      ($_.Class -in @('XnaComposite', 'XboxComposite')) -or
      ($_.Class -in @('HIDClass', 'Bluetooth') -and $_.FriendlyName -match 'DualSense|DualShock|Wireless Controller|PlayStation|Game Controller|Gamepad')
    )
  })
  $nomes = [Collections.Generic.List[string]]::new()
  foreach ($d in $devs) {
    $id = [string]$d.InstanceId
    $rotulo = if ($id -match 'PID[_&]0*0CE6') { 'PS5 DualSense' }
              elseif ($id -match 'PID[_&]0*0DF2') { 'PS5 DualSense Edge' }
              elseif ($id -match 'PID[_&]0*(05C4|09CC|0BA0)') { 'PS4 DualShock 4' }
              elseif ($d.FriendlyName) { [string]$d.FriendlyName }
              else { 'Controle' }
    if (-not $nomes.Contains($rotulo)) { $nomes.Add($rotulo) }
  }
  return @($nomes)
}

function Get-PerfisControlify([string]$mc) {
  $dir = Get-PastaControlify $mc
  if (-not (Test-Path $dir)) { return @() }
  Get-ChildItem $dir -Filter 'profile-*.json' | Where-Object { $_.Name -match '^profile-(\d+)\.json$' } |
    ForEach-Object { [pscustomobject]@{ Indice = [int]$Matches[1]; Caminho = $_.FullName } } | Sort-Object Indice
}

function Set-ControlesNoControlify([string]$mc, $cfg) {
  # Jogador 1 = primeiro jogo aberto = perfil preferido; Jogador 2 = próximo perfil livre.
  $dir = Get-PastaControlify $mc
  $sharedPath = Join-Path $dir 'controlify.json'
  $shared = Read-JsonArquivo $sharedPath
  if (-not $shared) { return 'Abra o jogo uma vez com o kit instalado para o Controlify criar a configuração.' }

  # Garante out_of_focus_input e mixed_input antes mesmo de checar os arquivos profile-*.json.
  $g = $shared.global
  foreach ($par in @(@('out_of_focus_input', $true), @('mixed_input', $true), @('show_splitscreen_ad', $false))) {
    if ($g.PSObject.Properties[$par[0]]) { $g.($par[0]) = $par[1] } else { $g | Add-Member -NotePropertyName $par[0] -NotePropertyValue $par[1] }
  }
  Write-JsonArquivo $sharedPath $shared

  $perfis = @(Get-PerfisControlify $mc)
  while ($perfis.Count -lt $cfg.jogadores.Count) {
    # Cria o perfil que falta copiando o primeiro, sem controle definido.
    if ($perfis.Count -eq 0) { return 'O Controlify ainda não criou o perfil do Jogador 1. Abra o jogo uma vez.' }
    $novo = ($perfis | Measure-Object Indice -Maximum).Maximum + 1
    $base = Read-JsonArquivo $perfis[0].Caminho
    $base.PSObject.Properties.Remove('controller_uid')
    if ($base.PSObject.Properties['name']) { $base.name = "Jogador $($perfis.Count + 1)" }
    Write-JsonArquivo (Join-Path $dir "profile-$novo.json") $base
    $perfis = @(Get-PerfisControlify $mc)
  }

  for ($i = 0; $i -lt $cfg.jogadores.Count; $i++) {
    $j = $cfg.jogadores[$i]; $p = $perfis[$i]
    $obj = Read-JsonArquivo $p.Caminho
    if (Test-SomenteTeclado $j) {
      # Jogador de teclado/mouse: trava o perfil sem controle para nunca pegar o controle do outro.
      if ($obj.PSObject.Properties['controller_uid']) { $obj.controller_uid = '__sem_controle__' }
      else { $obj | Add-Member -NotePropertyName controller_uid -NotePropertyValue '__sem_controle__' }
    } elseif ($j.controle -eq '__auto__' -or (-not $j.teclado -and -not $j.controle)) {
      # Deixa livre para o Controlify detectar automaticamente (ex.: PS5 DualSense na 1ª abertura).
      if ($obj.PSObject.Properties['controller_uid']) { $obj.PSObject.Properties.Remove('controller_uid') }
    } else {
      $uid = $(if ($j.controle) { $j.controle } else { '__sem_controle__' })
      if ($obj.PSObject.Properties['controller_uid']) { $obj.controller_uid = $uid }
      else { $obj | Add-Member -NotePropertyName controller_uid -NotePropertyValue $uid }
    }
    if ($obj.PSObject.Properties['name']) { $obj.name = "Jogador $($i+1)" }
    else { $obj | Add-Member -NotePropertyName name -NotePropertyValue "Jogador $($i+1)" }
    Write-JsonArquivo $p.Caminho $obj
  }

  # Controle funciona com a janela fora de foco; teclado e controle juntos no mesmo jogador.
  $g = $shared.global
  foreach ($par in @(@('out_of_focus_input', $true), @('mixed_input', $true), @('preferred_profile', ($perfis[0].Indice - 1)), @('show_splitscreen_ad', $false))) {
    if ($g.PSObject.Properties[$par[0]]) { $g.($par[0]) = $par[1] } else { $g | Add-Member -NotePropertyName $par[0] -NotePropertyValue $par[1] }
  }
  Write-JsonArquivo $sharedPath $shared
  return $null
}

function Set-OpcaoMinecraft([string]$mc, [string]$chave, [string]$valor) {
  $p = Join-Path $mc 'options.txt'
  $linhas = @(); if (Test-Path $p) { $linhas = @(Get-Content $p -Encoding UTF8) }
  $achou = $false
  $linhas = $linhas | ForEach-Object { if ($_ -like "${chave}:*") { $achou = $true; "${chave}:$valor" } else { $_ } }
  if (-not $achou) { $linhas += "${chave}:$valor" }
  [IO.File]::WriteAllLines($p, [string[]]$linhas, [Text.UTF8Encoding]::new($false))
}

# Em tela cheia exclusiva o Minecraft (26.x) limita a 10 FPS a janela que perde o foco,
# então quem joga fora de foco no splitscreen travava. O kit já cuida da tela cheia sem bordas.
function Set-OpcoesJanelaSplitscreen([string]$mc) {
  Set-OpcaoMinecraft $mc 'fullscreen' 'false'
  Set-OpcaoMinecraft $mc 'exclusiveFullscreen' 'false'
}

# Taxa de atualização (Hz) atual de um monitor, pelo DeviceName (ex.: \\.\DISPLAY1). 0 se não conseguir ler.
function Get-HzMonitor([string]$deviceName) {
  if (-not ('KitTela' -as [type])) {
    Add-Type @'
using System; using System.Runtime.InteropServices;
public static class KitTela {
  [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] public struct DM {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmDeviceName;
    public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra; public int dmFields;
    public int dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
    public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string dmFormName;
    public short dmLogPixels; public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
    public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
  }
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern bool EnumDisplaySettingsW(string dev, int mode, ref DM dm);
  public static int Hz(string dev) {
    DM dm = new DM(); dm.dmSize = (short)Marshal.SizeOf(typeof(DM));
    return EnumDisplaySettingsW(dev, -1, ref dm) ? dm.dmDisplayFrequency : 0;
  }
}
'@
  }
  try { return [KitTela]::Hz($deviceName) } catch { return 0 }
}

# Modos de limite de FPS do painel. Fator = múltiplo do Hz do monitor; 0 = ilimitado.
$Script:ModosFps = @(
  [pscustomobject]@{ Id = 'monitor';   Fator = 1.0; Rotulo = 'Automático (taxa do monitor)' },
  [pscustomobject]@{ Id = '1.5x';      Fator = 1.5; Rotulo = '1,5x a taxa do monitor' },
  [pscustomobject]@{ Id = '2x';        Fator = 2.0; Rotulo = '2x a taxa do monitor' },
  [pscustomobject]@{ Id = 'ilimitado'; Fator = 0;   Rotulo = 'Ilimitado' }
)
$Script:FpsIlimitado = 260   # no Minecraft, 260 no FPS máximo = ilimitado

# FPS máximo para um monitor de $hz Hz no modo $modo. Retorna 0 se não der para calcular (mantém o atual).
function Get-FpsMaximo([int]$hz, [string]$modo) {
  $m = $Script:ModosFps | Where-Object { $_.Id -eq $modo } | Select-Object -First 1
  if (-not $m) { $m = $Script:ModosFps[0] }
  if ($m.Fator -eq 0) { return $Script:FpsIlimitado }
  if ($hz -lt 30) { return 0 }
  return [int][Math]::Min([Math]::Round($hz * $m.Fator), $Script:FpsIlimitado)
}

# Índice do monitor onde fica a janela do jogador $i (0 ou 1).
function Get-IndiceMonitorJogador($cfg, [int]$i, [int]$total) {
  $idx = $(if ($cfg.divisao -eq 'monitores' -and $total -ge 2 -and $i -eq 1) { [int]$cfg.monitorJ2 } else { [int]$cfg.monitorJ1 })
  return [Math]::Min([Math]::Max($idx, 0), $total - 1)
}

# FPS máximo de cada jogador a partir do Hz do monitor dele (acima disso costuma ser GPU desperdiçada,
# que faz falta para a outra janela). Monitor desconhecido mantém o valor atual.
function Set-FpsPeloMonitor([string]$dir, $cfg, [int]$i) {
  $mons = @(Get-MonitoresDisponiveis)
  if ($mons.Count -eq 0) { return }
  $hz = Get-HzMonitor $mons[(Get-IndiceMonitorJogador $cfg $i $mons.Count)].DeviceName
  $fps = Get-FpsMaximo $hz ([string]$cfg.fps)
  if ($fps -gt 0) { Set-OpcaoMinecraft $dir 'maxFps' ([string]$fps) }
}

# Mod de skins (TLSkinCape) já baixado pelo launcher alternativo em libraries.
# Ele busca a skin pelo apelido no servidor de skins do launcher, então funciona com o nome e o UUID offline
# que o kit já usa (não muda a identidade do jogador nos mundos).
function Get-ModSkinsTLauncher([string]$mc, [string[]]$versoes) {
  $raiz = Join-Path $mc 'libraries\org\tlauncher'
  if (-not (Test-Path $raiz)) { return $null }
  # Se o mod já está na pasta mods, não carrega de novo.
  if (Get-ChildItem (Join-Path $mc 'mods') -Filter 'tl_skin_cape*.jar' -ErrorAction SilentlyContinue) { return $null }
  foreach ($v in $versoes) {
    if (-not $v -or $v -notmatch '(\d+\.\d+(\.\d+)?)') { continue }
    $num = $Matches[1]
    $pasta = Join-Path $raiz "tl_skin_cape_fabric_$num"
    if (-not (Test-Path $pasta)) { continue }
    $jar = Get-ChildItem $pasta -Recurse -Filter '*.jar' -ErrorAction SilentlyContinue |
      Sort-Object { try { [version]$_.Directory.Name } catch { [version]'0.0' } } -Descending | Select-Object -First 1
    if ($jar) { return $jar.FullName }
  }
  return $null
}

function Get-OfflineUuid([string]$nome) {
  $bytes = [Text.Encoding]::UTF8.GetBytes("OfflinePlayer:$nome")
  $hash = [Security.Cryptography.MD5]::Create().ComputeHash($bytes)
  $hash[6] = ($hash[6] -band 0x0F) -bor 0x30
  $hash[8] = ($hash[8] -band 0x3F) -bor 0x80
  return ([BitConverter]::ToString($hash) -replace '-', '').ToLower()
}

function Test-RegraBiblioteca($lib) {
  if (-not $lib.rules) { return $true }
  $ok = $false
  foreach ($r in $lib.rules) {
    $bate = $true
    if ($r.os -and $r.os.name -and $r.os.name -ne 'windows') { $bate = $false }
    if ($bate) { $ok = ($r.action -eq 'allow') }
  }
  return $ok
}

function Resolve-CaminhoBiblioteca([string]$libsDir, $lib) {
  $rel = $null
  if ($lib.downloads -and $lib.downloads.artifact -and $lib.downloads.artifact.path) { $rel = $lib.downloads.artifact.path }
  elseif ($lib.artifact -and $lib.artifact.path) { $rel = $lib.artifact.path }
  elseif ($lib.name) {
    $p = $lib.name -split ':'
    if ($p.Count -ge 3) {
      $grp = $p[0] -replace '\.', '/'
      $art = $p[1]; $ver = $p[2]
      $cls = $(if ($p.Count -ge 4) { "-$($p[3])" } else { '' })
      $rel = "$grp/$art/$ver/$art-$ver$cls.jar"
    }
  }
  if (-not $rel) { return $null }
  $full = Join-Path $libsDir ($rel -replace '/', '\')
  if (Test-Path $full) { return $full }
  return $null
}

function Get-PastaPerfil([string]$mc, $cfg, [string]$nome) {
  $p = $cfg.perfis | Where-Object { $_.nome -eq $nome } | Select-Object -First 1
  if ($p -and $p.usaSavesPadrao) { return $mc }
  $seguro = ($nome -replace '[\\/:*?"<>|]', '_')
  $dir = Join-Path $Script:KitDir "perfis\$seguro"
  New-Item -ItemType Directory -Force -Path (Join-Path $dir 'saves') | Out-Null
  New-Item -ItemType Directory -Force -Path (Join-Path $dir 'logs')  | Out-Null
  foreach ($sub in @('mods', 'config', 'resourcepacks', 'shaderpacks')) {
    $orig = (Join-Path $mc $sub).TrimEnd('\')
    $dest = Join-Path $dir $sub
    # Cria a pasta original se ainda não existe (1ª abertura): sem isso o jogo do P2 criava uma config própria e separada.
    if (-not (Test-Path $orig)) { New-Item -ItemType Directory -Force -Path $orig | Out-Null }
    if (Test-Path $dest) {
      $item = Get-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue
      if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        $alvoAtual = ([string]$item.Target).TrimEnd('\')
        if ($alvoAtual -ieq $orig) { continue }
        # Junction apontava para uma pasta antiga do Minecraft: remove o link e recria para a pasta atual.
        cmd /c rmdir "`"$dest`"" | Out-Null
      } else {
        # Pasta real criada pelo próprio jogo do P2 (ex.: controlify.json com out_of_focus_input=false): guarda como backup e troca pelo link.
        $bak = "$dest.kitbak-$(Get-Date -Format 'yyyyMMddHHmmss')"
        try { Rename-Item -LiteralPath $dest -NewName (Split-Path $bak -Leaf) -ErrorAction Stop } catch { continue }
        # Leva para a pasta principal só o que ainda não existe lá (sem sobrescrever).
        Get-ChildItem -LiteralPath $bak -Recurse -Force -File -ErrorAction SilentlyContinue | ForEach-Object {
          $rel = $_.FullName.Substring($bak.Length).TrimStart('\')
          $alvo = Join-Path $orig $rel
          if (-not (Test-Path -LiteralPath $alvo)) {
            New-Item -ItemType Directory -Force -Path (Split-Path $alvo -Parent) | Out-Null
            Copy-Item -LiteralPath $_.FullName -Destination $alvo -Force -ErrorAction SilentlyContinue
          }
        }
      }
    }
    cmd /c mklink /J "`"$dest`"" "`"$orig`"" | Out-Null
  }
  $optOrig = Join-Path $mc 'options.txt'
  $optDest = Join-Path $dir 'options.txt'
  if ((Test-Path $optOrig) -and -not (Test-Path $optDest)) {
    Copy-Item $optOrig $optDest -Force
  }
  Set-OpcaoMinecraft $dir 'pauseOnLostFocus' 'false'
  Set-OpcaoMinecraft $dir 'inactivityFpsLimit' '"minimized"'
  Set-OpcoesJanelaSplitscreen $dir
  # Garante entrada fora de foco na config que este perfil vai ler (pode ter acabado de virar link).
  $ctlJson = Join-Path $dir 'config\controlify\controlify.json'
  $sh = Read-JsonArquivo $ctlJson
  if ($sh -and $sh.global) {
    foreach ($par in @(@('out_of_focus_input', $true), @('mixed_input', $true))) {
      if ($sh.global.PSObject.Properties[$par[0]]) { $sh.global.($par[0]) = $par[1] } else { $sh.global | Add-Member -NotePropertyName $par[0] -NotePropertyValue $par[1] }
    }
    Write-JsonArquivo $ctlJson $sh
  }
  return $dir
}

function Get-VersoesInstaladas([string]$mc) {
  $vDir = Join-Path $mc 'versions'
  if (-not (Test-Path $vDir)) { return @() }
  Get-ChildItem $vDir -Directory | Where-Object { Test-Path (Join-Path $_.FullName "$($_.Name).json") } |
    Sort-Object LastWriteTime -Descending | ForEach-Object { $_.Name }
}

function Resolve-JavaMinecraft([string]$mc, [string]$comp) {
  $candidatos = @(
    (Join-Path $mc "runtime\$comp\windows\$comp\bin\javaw.exe"),
    (Join-Path $mc "runtime\$comp\windows-x64\$comp\bin\javaw.exe"),
    (Join-Path $env:LOCALAPPDATA "Packages\Microsoft.4297127D64EC6_8wekyb3d8bbwe\LocalCache\Local\runtime\$comp\windows-x64\$comp\bin\javaw.exe"),
    "C:\Program Files (x86)\Minecraft Launcher\runtime\$comp\windows-x64\$comp\bin\javaw.exe",
    "C:\Program Files\Minecraft Launcher\runtime\$comp\windows-x64\$comp\bin\javaw.exe"
  )
  foreach ($c in $candidatos) { if ($c -and (Test-Path $c)) { return $c } }
  # Procura qualquer javaw.exe nos runtimes do Minecraft Launcher / .minecraft (ex.: java-runtime-delta / gamma / epsilon)
  foreach ($raiz in @(
    (Join-Path $mc 'runtime'),
    (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.4297127D64EC6_8wekyb3d8bbwe\LocalCache\Local\runtime'),
    'C:\Program Files (x86)\Minecraft Launcher\runtime',
    'C:\Program Files\Minecraft Launcher\runtime'
  )) {
    if (Test-Path $raiz) {
      $achado = Get-ChildItem $raiz -Recurse -Filter 'javaw.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($achado) { return $achado.FullName }
    }
  }
  $cmd = Get-Command 'javaw.exe' -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  throw "Java (javaw.exe) não encontrado. Abra o jogo uma vez no launcher oficial ou instale o Java 21+."
}

# $indices: quais jogadores abrir (0 = Jogador 1, 1 = Jogador 2). Padrão: os dois.
# Trava gravada pelo painel (ou pela Central do MCHostKit) enquanto move os saves (contém o PID de quem está movendo).
$Script:MoverTrava = Join-Path $Script:KitDir 'mover-saves.trava'
function Test-MoverEmAndamento {
  if (-not (Test-Path $Script:MoverTrava)) { return $false }
  $id = 0; [void][int]::TryParse(([IO.File]::ReadAllText($Script:MoverTrava)).Trim(), [ref]$id)
  if ($id -gt 0 -and (Get-Process -Id $id -ErrorAction SilentlyContinue)) { return $true }
  Remove-Item -LiteralPath $Script:MoverTrava -Force -ErrorAction SilentlyContinue
  return $false
}

function Start-MinecraftSplitscreen([string]$mc, $cfg, [string]$versao = '', [int[]]$indices = @(0, 1)) {
  if (Test-MoverEmAndamento) { throw 'Os saves estão sendo movidos para outra pasta. Espere terminar para abrir o jogo.' }
  if (-not $versao) { $versao = $(if ($cfg.versao) { [string]$cfg.versao } else { 'Fabric 26.3' }) }
  $verDir = Join-Path $mc "versions\$versao"
  $verJson = Join-Path $verDir "$versao.json"
  if (-not (Test-Path $verJson)) { throw "Versão '$versao' não encontrada em $mc\versions. Selecione a versão instalada na aba 3. Jogo e Tela." }
  $meta = Get-Content $verJson -Raw -Encoding UTF8 | ConvertFrom-Json

  # Suporte a inheritsFrom (usado pelo launcher oficial da Mojang e instalador oficial do Fabric)
  $parentMeta = $null; $parentDir = $null; $parentName = $null
  if ($meta.PSObject.Properties['inheritsFrom'] -and $meta.inheritsFrom) {
    $parentName = [string]$meta.inheritsFrom
    $parentDir  = Join-Path $mc "versions\$parentName"
    $parentJson = Join-Path $parentDir "$parentName.json"
    if (-not (Test-Path $parentJson)) { throw "Versão base '$parentName' (exigida por '$versao') não encontrada em $mc\versions." }
    $parentMeta = Get-Content $parentJson -Raw -Encoding UTF8 | ConvertFrom-Json
  }

  $javaInfo = $(if ($meta.PSObject.Properties['javaVersion'] -and $meta.javaVersion) { $meta.javaVersion } elseif ($parentMeta -and $parentMeta.PSObject.Properties['javaVersion']) { $parentMeta.javaVersion } else { $null })
  $comp = $(if ($javaInfo -and $javaInfo.component) { [string]$javaInfo.component } else { 'java-runtime-delta' })
  $java = Resolve-JavaMinecraft $mc $comp

  $assetObj = $(if ($meta.PSObject.Properties['assetIndex'] -and $meta.assetIndex) { $meta.assetIndex } elseif ($parentMeta -and $parentMeta.PSObject.Properties['assetIndex']) { $parentMeta.assetIndex } else { $null })
  $assetId  = $(if ($assetObj -and $assetObj.id) { [string]$assetObj.id } elseif ($meta.PSObject.Properties['assets'] -and $meta.assets) { [string]$meta.assets } elseif ($parentMeta -and $parentMeta.PSObject.Properties['assets']) { [string]$parentMeta.assets } else { '' })
  $mainClass = $(if ($meta.mainClass) { [string]$meta.mainClass } elseif ($parentMeta) { [string]$parentMeta.mainClass } else { '' })

  $libsDir = Join-Path $mc 'libraries'
  $cpList = [Collections.Generic.List[string]]::new()
  $vistos = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  $todasLibs = @()
  if ($meta.libraries) { $todasLibs += @($meta.libraries) }
  if ($parentMeta -and $parentMeta.libraries) { $todasLibs += @($parentMeta.libraries) }
  foreach ($lib in $todasLibs) {
    if (-not (Test-RegraBiblioteca $lib)) { continue }
    $jar = Resolve-CaminhoBiblioteca $libsDir $lib
    if ($jar -and $vistos.Add($jar)) { $cpList.Add($jar) }
  }
  $verJar = Join-Path $verDir "$versao.jar"
  if (Test-Path $verJar) { [void]$vistos.Add($verJar); $cpList.Add($verJar) }
  elseif ($parentDir -and $parentName) {
    $parentJar = Join-Path $parentDir "$parentName.jar"
    if (Test-Path $parentJar) { [void]$vistos.Add($parentJar); $cpList.Add($parentJar) }
  }

  $nat = Join-Path $verDir 'natives'
  $jvmFile = Join-Path $Script:KitDir 'jvm_args.txt'
  New-Item -ItemType Directory -Force -Path $Script:KitDir | Out-Null
  $cpJoined = $cpList -join ';'
  $jvmLines = [Collections.Generic.List[string]]::new()
  foreach ($l in @(
    '-XX:HeapDumpPath=MojangTricksIntelDriversForPerformance_javaw.exe_minecraft.exe.heapdump',
    '-Xss1M', '-Xms1G', '-Xmx3G',
    '-XX:+UnlockDiagnosticVMOptions', '-XX:-UseBASE64Intrinsics', '-XX:StackShadowPages=32',
    '--enable-native-access=ALL-UNNAMED', '--add-exports', 'java.base/jdk.internal.misc=ALL-UNNAMED',
    '-Dminecraft.launcher.brand=MC-SplitKit',
    "-Dminecraft.launcher.version=$Script:KitVersao"
  )) { $jvmLines.Add($l) }
  if (Test-Path (Join-Path $nat 'java'))  { $jvmLines.Add("`"-Djava.library.path=$($nat -replace '\\','\\')\\java`"") }
  elseif (Test-Path $nat)                { $jvmLines.Add("`"-Djava.library.path=$($nat -replace '\\','\\')`"") }
  if (Test-Path (Join-Path $nat 'jna'))   { $jvmLines.Add("`"-Djna.tmpdir=$($nat -replace '\\','\\')\\jna`"") }
  if (Test-Path (Join-Path $nat 'lwjgl')) { $jvmLines.Add("`"-Dorg.lwjgl.system.SharedLibraryExtractPath=$($nat -replace '\\','\\')\\lwjgl`"") }
  if (Test-Path (Join-Path $nat 'netty')) { $jvmLines.Add("`"-Dio.netty.native.workdir=$($nat -replace '\\','\\')\\netty`"") }
  if ($mainClass -like '*fabric*')        { $jvmLines.Add('"-DFabricMcEmu= net.minecraft.client.main.Main "') }
  if ($mainClass -like '*fabric*' -and $cfg.skinsTLauncher -ne $false) {
    $modSkins = Get-ModSkinsTLauncher $mc @($versao, $parentName)
    if ($modSkins) { $jvmLines.Add("`"-Dfabric.addMods=$($modSkins -replace '\\','\\')`"") }
  }
  $jvmLines.Add('-cp')
  $jvmLines.Add("`"$($cpJoined -replace '\\','\\')`"")
  [IO.File]::WriteAllText($jvmFile, ($jvmLines -join "`n"), [Text.UTF8Encoding]::new($false))

  $rects = @(Get-RetangulosJogadores $cfg)

  # Remove perfis extras para garantir que Jogador 1 pegue profile-1 e Jogador 2 pegue profile-2.
  $ctrlDir = Get-PastaControlify $mc
  if (Test-Path $ctrlDir) {
    Get-ChildItem $ctrlDir -Filter 'profile-*.*' | Where-Object { $_.Name -match '^profile-(\d+)\.' -and [int]$Matches[1] -gt 2 } | Remove-Item -Force -ErrorAction SilentlyContinue
  }

  $pids = @()
  foreach ($i in $indices) {
    $j = $cfg.jogadores[$i]
    if (Test-SomenteTeclado $j) {
      # Isolamento total: janela exclusiva de teclado/mouse não lê nenhum controle via SDL3.
      $env:SDL_JOYSTICK_HIDAPI = '0'
      $env:SDL_JOYSTICK_HIDAPI_PS5 = '0'
      $env:SDL_JOYSTICK_HIDAPI_PS4 = '0'
      $env:SDL_JOYSTICK_HIDAPI_PS5_RUMBLE = '0'
      # Nomes reais do SDL 3.4 (testados com o SDL3.dll do Controlify): XInput, DirectInput e GameInput (GAMEINPUT_RAW).
      $env:SDL_XINPUT_ENABLED = '0'
      $env:SDL_JOYSTICK_DIRECTINPUT = '0'
      $env:SDL_JOYSTICK_RAWINPUT = '0'
      $env:SDL_JOYSTICK_WGI = '0'
      $env:SDL_JOYSTICK_GAMEINPUT = '0'
      $env:SDL_JOYSTICK_GAMEINPUT_RAW = '0'
      $env:SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS = '0'
    } else {
      # Janela com controle: força HIDAPI nativo para PS5/PS4, XInput para Xbox e eventos fora de foco no SDL3.
      $env:SDL_JOYSTICK_HIDAPI = '1'
      $env:SDL_JOYSTICK_HIDAPI_PS5 = '1'
      $env:SDL_JOYSTICK_HIDAPI_PS4 = '1'
      $env:SDL_JOYSTICK_HIDAPI_PS5_RUMBLE = '1'
      # Desfaz o bloqueio do P1 (o mesmo processo abre os dois jogos e o ambiente é herdado).
      $env:SDL_XINPUT_ENABLED = '1'
      $env:SDL_JOYSTICK_DIRECTINPUT = '1'
      Remove-Item Env:SDL_JOYSTICK_GAMEINPUT_RAW -ErrorAction SilentlyContinue
      $env:SDL_JOYSTICK_RAWINPUT = '1'
      # WGI (Windows.Gaming.Input) só entrega o controle à janela em foco: desligado para o P2 seguir jogando quando o P1 clica na janela dele.
      $env:SDL_JOYSTICK_WGI = '0'
      $env:SDL_JOYSTICK_GAMEINPUT = '0'
      $env:SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS = '1'
    }

    $nome = $(if ($j.nome) { [string]$j.nome } else { "Jogador$($i+1)" })
    $uuid = Get-OfflineUuid $nome
    $gameDir = Get-PastaPerfil $mc $cfg $nome
    try { Set-FpsPeloMonitor $gameDir $cfg $i } catch { }
    $args = @(
      "-Dcontrolify.debug.profile=$i",
      "@$jvmFile",
      $mainClass,
      '--username', $nome,
      '--version', "`"$versao`"",
      '--gameDir', "`"$gameDir`"",
      '--assetsDir', "`"$(Join-Path $mc 'assets')`"",
      '--assetIndex', $assetId,
      '--uuid', $uuid,
      '--accessToken', '0',
      '--userType', 'legacy',
      '--versionType', 'release',
      '--width', "$($rects[$i].Width)",
      '--height', "$($rects[$i].Height)"
    )
    $proc = Start-Process -FilePath $java -ArgumentList $args -WorkingDirectory $gameDir -WindowStyle Normal -PassThru
    $pids += $proc.Id
  }
  return $pids
}

# Tema visual do painel no estilo Minecraft (fonte Monocraft, botões de pedra, caixas,
# lista com a cabeça da skin). O código fica em tema-minecraft.cs, ao lado deste arquivo.
function Initialize-KitTema {
  if (-not ('KitTema' -as [type])) {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $cs = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'tema-minecraft.cs'))
    Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition $cs
  }
  [KitTema]::CarregarFonte((Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\fonts\Monocraft.ttf'))
  [KitSkin]::Pasta = Join-Path $env:LOCALAPPDATA 'MC-SplitKit\skins'
}

function Initialize-KitWin32 {
  if (-not ('KitWin32' -as [type])) {
    Add-Type @'
using System; using System.Runtime.InteropServices;
[StructLayout(LayoutKind.Sequential)] public struct KitRect { public int left, top, right, bottom; }
[StructLayout(LayoutKind.Sequential)] public struct KitPoint { public int x, y; }
public static class KitWin32 {
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int w, int hh, uint f);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int n, int v);
  [DllImport("user32.dll")] public static extern bool AdjustWindowRectEx(ref KitRect r, int s, bool m, int ex);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out KitRect r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref KitPoint p);
  [DllImport("user32.dll")] public static extern bool ClipCursor(ref KitRect r);
  [DllImport("user32.dll", EntryPoint="ClipCursor")] public static extern bool UnclipCursor(IntPtr zero);
  [DllImport("user32.dll")] public static extern bool GetClipCursor(out KitRect r);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr p);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
  delegate bool EnumProc(IntPtr h, IntPtr p);
  // Janela do jogo (GLFW) de um processo. Funciona mesmo quando a janela virou toolwindow e o
  // MainWindowHandle do processo passou a retornar 0.
  public static IntPtr JanelaDoProcesso(int pid) {
    IntPtr achada = IntPtr.Zero;
    EnumWindows(delegate(IntPtr h, IntPtr p) {
      uint dono; GetWindowThreadProcessId(h, out dono);
      if (dono != (uint)pid || !IsWindowVisible(h)) return true;
      var sb = new System.Text.StringBuilder(64); GetClassName(h, sb, 64);
      // Versões novas do jogo usam SDL (SDL_app); as antigas, GLFW.
      string cls = sb.ToString();
      if (cls.StartsWith("GLFW") || cls.StartsWith("SDL")) { achada = h; return false; }
      return true;
    }, IntPtr.Zero);
    return achada;
  }
}
'@
  }
}

# Processo do jogo de um jogador (0 = Jogador 1, 1 = Jogador 2), pela marca que o kit põe na linha de comando.
function Get-ProcessoJogador([int]$i) {
  Get-CimInstance Win32_Process -Filter "Name='javaw.exe' OR Name='java.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -match "-Dcontrolify\.debug\.profile=$i(\s|`"|$)" } | Select-Object -First 1
}

# Janelas dos dois jogadores: @(janela do Jogador 1, janela do Jogador 2); Zero quando o jogador está fechado.
# Guarda qual jogador é cada processo para consultar a linha de comando só uma vez por jogo aberto.
$Script:IndicePorPid = @{}
function Get-JanelasJogadores {
  Initialize-KitWin32
  $h = [IntPtr[]]@([IntPtr]::Zero, [IntPtr]::Zero)
  $procs = @(Get-Process javaw, java -ErrorAction SilentlyContinue)
  if ($procs.Count -eq 0) { return ,$h }
  $novos = @($procs | Where-Object { -not $Script:IndicePorPid.ContainsKey($_.Id) })
  if ($novos.Count -gt 0) {
    $cim = @(Get-CimInstance Win32_Process -Filter "Name='javaw.exe' OR Name='java.exe'" -ErrorAction SilentlyContinue)
    foreach ($p in $novos) {
      $c = $cim | Where-Object { $_.ProcessId -eq $p.Id } | Select-Object -First 1
      $idx = -1
      if ($c -and $c.CommandLine -match '-Dcontrolify\.debug\.profile=(\d+)') { $idx = [int]$Matches[1] }
      $Script:IndicePorPid[$p.Id] = $idx
    }
  }
  foreach ($p in $procs) {
    $idx = $Script:IndicePorPid[$p.Id]
    if (($idx -eq 0 -or $idx -eq 1) -and $h[$idx] -eq [IntPtr]::Zero) { $h[$idx] = [KitWin32]::JanelaDoProcesso($p.Id) }
  }
  return ,$h
}

# Posiciona a janela de um jogador na área dele da tela dividida.
function Set-JanelaJogador([IntPtr]$hwnd, [int]$i, $cfg) {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  Initialize-KitWin32
  $semBorda = [bool]$cfg.telaCheia
  $rects    = @(Get-RetangulosJogadores $cfg)
  $z = $(if ($semBorda) { [IntPtr](-1) } else { [IntPtr](-2) })
  $flags = $(if ($semBorda) { 0x0040 } else { 0x0044 })
  [void][KitWin32]::ShowWindow($hwnd, 9)
  # Mantém apenas 1 ícone na barra de tarefas/dock ocultando a janela do Jogador 2 como toolwindow.
  if ($i -eq 1) {
    $ex2 = [KitWin32]::GetWindowLong($hwnd, -20)
    $ex2 = ($ex2 -band (-bnot 0x00040000)) -bor 0x00000080
    [void][KitWin32]::SetWindowLong($hwnd, -20, $ex2)
  }
  $x = $rects[$i].X; $y = $rects[$i].Y; $w = $rects[$i].Width; $h = $rects[$i].Height
  if ($semBorda) {
    $r = New-Object KitRect
    $r.left = 0; $r.top = 0; $r.right = $w; $r.bottom = $h
    $st = [KitWin32]::GetWindowLong($hwnd, -16)
    $ex = [KitWin32]::GetWindowLong($hwnd, -20)
    if ([KitWin32]::AdjustWindowRectEx([ref]$r, $st, $false, $ex)) {
      $x += $r.left; $y += $r.top
      [void][KitWin32]::SetWindowPos($hwnd, $z, $x, $y, $r.right - $r.left, $r.bottom - $r.top, $flags)
      return
    }
  }
  [void][KitWin32]::SetWindowPos($hwnd, $z, $x, $y, $w, $h, $flags)
}

function Set-JanelasDivididas($jan, $cfg) {
  Add-Type -AssemblyName System.Windows.Forms
  Initialize-KitWin32
  for ($i = 0; $i -lt 2; $i++) { Set-JanelaJogador ([IntPtr]$jan[$i].MainWindowHandle) $i $cfg }
  for ($i = 0; $i -lt 2; $i++) {
    if ($cfg.jogadores[$i].teclado) { [void][KitWin32]::SetForegroundWindow($jan[$i].MainWindowHandle) }
  }
}

function Set-TravaMouseJanela([IntPtr]$hwnd) {
  Initialize-KitWin32
  if ($hwnd -eq [IntPtr]::Zero) {
    [void][KitWin32]::UnclipCursor([IntPtr]::Zero)
    return
  }
  $cr = New-Object KitRect
  if (-not [KitWin32]::GetClientRect($hwnd, [ref]$cr)) { return }
  $tl = New-Object KitPoint; $tl.x = $cr.left; $tl.y = $cr.top
  $br = New-Object KitPoint; $br.x = $cr.right; $br.y = $cr.bottom
  if (-not [KitWin32]::ClientToScreen($hwnd, [ref]$tl)) { return }
  if (-not [KitWin32]::ClientToScreen($hwnd, [ref]$br)) { return }
  if (($br.x - $tl.x) -le 10 -or ($br.y - $tl.y) -le 10) { return }

  # Só aplica ClipCursor se o retângulo atual permitir sair da janela (não interfere na trava de câmera 3D do GLFW).
  $atual = New-Object KitRect
  if ([KitWin32]::GetClipCursor([ref]$atual)) {
    if ($atual.left -ge $tl.x -and $atual.top -ge $tl.y -and $atual.right -le $br.x -and $atual.bottom -le $br.y) { return }
  }
  $alvo = New-Object KitRect
  $alvo.left = $tl.x; $alvo.top = $tl.y; $alvo.right = $br.x; $alvo.bottom = $br.y
  [void][KitWin32]::ClipCursor([ref]$alvo)
}

function Set-TopoSplitscreen([IntPtr[]]$handles, [bool]$noTopo) {
  $z = $(if ($noTopo) { [IntPtr](-1) } else { [IntPtr](-2) })
  foreach ($h in $handles) {
    if ($h -ne [IntPtr]::Zero) {
      [void][KitWin32]::SetWindowPos($h, $z, 0, 0, 0, 0, 0x0013)
    }
  }
}

# Nome de pasta válido no Windows a partir do nome de um mundo.
function Get-NomePastaSeguro([string]$nome) {
  $n = ($nome -replace '[\\/:*?"<>|]', '_').Trim().TrimEnd('.')
  if (-not $n -or $n -in @('.', '..')) { $n = 'mundo' }
  return $n
}

function Write-UpdateLog([string]$texto) {
  try {
    New-Item -ItemType Directory -Force -Path $Script:KitDir | Out-Null
    $linha = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $texto"
    Add-Content -LiteralPath (Join-Path $Script:KitDir 'update.log') -Value $linha -Encoding UTF8
  } catch { }
}

function Compare-KitVersao([string]$local, [string]$remota) {
  try {
    $a = [version](($local  -replace '^[vV]', '') -replace '-.*$', '')
    $b = [version](($remota -replace '^[vV]', '') -replace '-.*$', '')
    return ($b -gt $a)
  } catch { return $false }
}

function Get-ReleaseMaisRecente {
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  try {
    $url = "https://api.github.com/repos/$Script:KitRepo/releases/latest"
    $hdr = @{ 'User-Agent' = "MC-SplitKit/$Script:KitVersao"; 'Accept' = 'application/vnd.github+json' }
    $r = Invoke-RestMethod -Uri $url -Headers $hdr -TimeoutSec 5
    if ($r -and $r.tag_name -and -not $r.draft -and -not $r.prerelease) {
      $tag = [string]$r.tag_name
      $ver = ($tag -replace '^[vV]', '')
      $zipAsset = @($r.assets | Where-Object { $_.name -like '*.zip' } | Select-Object -First 1)
      $zipUrl = $(if ($zipAsset.Count -gt 0 -and $zipAsset[0].browser_download_url) { [string]$zipAsset[0].browser_download_url } else { [string]$r.zipball_url })
      return [pscustomobject]@{
        Tag        = $tag
        Versao     = $ver
        Url        = [string]$r.html_url
        ZipUrl     = $zipUrl
        Notas      = [string]$r.body
        Disponivel = (Compare-KitVersao $Script:KitVersao $ver)
      }
    }
  } catch { }
  # Fallback sem rate limit de API: segue o redirecionamento de /releases/latest -> /releases/tag/<tag>
  try {
    $req = [Net.HttpWebRequest]::Create("https://github.com/$Script:KitRepo/releases/latest")
    $req.UserAgent = "MC-SplitKit/$Script:KitVersao"
    $req.Timeout = 5000
    $req.AllowAutoRedirect = $false
    $resp = $req.GetResponse()
    $loc = $resp.Headers['Location']
    $resp.Close()
    if ($loc -match '/releases/tag/([^/?#]+)$') {
      $tag = $Matches[1]
      $ver = ($tag -replace '^[vV]', '')
      return [pscustomobject]@{
        Tag        = $tag
        Versao     = $ver
        Url        = $loc
        ZipUrl     = "https://github.com/$Script:KitRepo/releases/download/$tag/mc-splitkit-$tag.zip"
        Notas      = ''
        Disponivel = (Compare-KitVersao $Script:KitVersao $ver)
      }
    }
  } catch { }
  return $null
}

function Set-AtalhosKit([string]$pastaApp) {
  $wscript = Join-Path $env:WINDIR 'System32\wscript.exe'
  $vbs     = Join-Path $pastaApp 'tools\silencio.vbs'
  $painel  = Join-Path $pastaApp 'tools\painel.ps1'
  $icoApp  = Join-Path $pastaApp 'assets\mc-splitkit.ico'
  $icone   = $(if (Test-Path $icoApp) { $icoApp } else {
    @(
      (Join-Path (Get-PastaMinecraft) 'TLauncher.exe'),
      (Join-Path $env:LOCALAPPDATA 'Programs\Minecraft Launcher\MinecraftLauncher.exe'),
      'C:\Program Files (x86)\Minecraft Launcher\MinecraftLauncher.exe',
      'C:\Program Files\Minecraft Launcher\MinecraftLauncher.exe'
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1
  })
  $wsh = New-Object -ComObject WScript.Shell
  foreach ($pastaAtalho in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs'))) {
    if ($pastaAtalho -and (Test-Path $pastaAtalho)) {
      $lnk = $wsh.CreateShortcut((Join-Path $pastaAtalho 'MC Splitscreen.lnk'))
      $lnk.TargetPath       = $wscript
      $lnk.Arguments        = "//B //Nologo `"$vbs`" `"$painel`""
      $lnk.WorkingDirectory = $pastaApp
      $lnk.Description      = 'MC SplitKit - Minecraft Splitscreen'
      if ($icone) { $lnk.IconLocation = "$icone,0" }
      $lnk.Save()
    }
  }
}

function Install-AtualizacaoRelease($rel, [string]$pastaApp) {
  if (-not $rel -or -not $rel.ZipUrl) { throw 'URL da release indisponível.' }
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  Write-UpdateLog "Iniciando atualização v$Script:KitVersao -> $($rel.Tag) ($($rel.ZipUrl))"
  $tmp = Join-Path $env:TEMP ("mc-splitkit-upd-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
  $zip = Join-Path $tmp 'release.zip'
  $ext = Join-Path $tmp 'src'
  New-Item -ItemType Directory -Force -Path $ext | Out-Null
  try {
    $hdr = @{ 'User-Agent' = "MC-SplitKit/$Script:KitVersao" }
    Invoke-WebRequest -UseBasicParsing -Uri $rel.ZipUrl -Headers $hdr -OutFile $zip -TimeoutSec 30
    Expand-Archive -LiteralPath $zip -DestinationPath $ext -Force
    $raiz = $ext
    if (-not (Test-Path (Join-Path $raiz 'install.ps1'))) {
      $sub = Get-ChildItem $ext -Directory | Select-Object -First 1
      if ($sub -and (Test-Path (Join-Path $sub.FullName 'install.ps1'))) { $raiz = $sub.FullName }
    }
    if (-not (Test-Path (Join-Path $raiz 'tools\painel.ps1'))) { throw 'Pacote da release inválido (tools\painel.ps1 ausente).' }
    Get-ChildItem $raiz -Force | Where-Object { $_.Name -notin @('.git', '.github') } | ForEach-Object {
      Copy-Item -LiteralPath $_.FullName -Destination $pastaApp -Recurse -Force
    }
    try { Set-AtalhosKit $pastaApp } catch { }
    Write-UpdateLog "Atualização aplicada com sucesso para $($rel.Tag)"
    return $true
  } catch {
    Write-UpdateLog "Erro ao atualizar: $($_.Exception.Message)"
    throw
  } finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  }
}
