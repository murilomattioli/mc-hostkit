# MC SplitKit - endereço público pelo playit.gg (sem Radmin e sem abrir porta no roteador).
# Carregado por servidor.ps1. O playitd (serviço oficial do playit, sem janela) roda junto com o servidor
# e repassa as conexões de um endereço público (ex.: nome.joinmc.link) para 127.0.0.1:<porta do servidor>.
# O segredo do agente fica só neste PC (segredo.toml) e nunca é mostrado na Central.

$Script:PlayitApi = 'https://api.playit.gg'
$Script:PlayitVersao = '2.1.0'
$Script:PlayitExeUrl = "https://github.com/playit-cloud/playit-agent/releases/download/v$($Script:PlayitVersao)/playitd-windows-x86_64-signed.exe"
$Script:PlayitExeSha256 = '0d41b44091894fa9f4648264bf6a5dd3e11d17ba2ebcb9ebf7f5f5e0d7613fd6'
# Pipe próprio: não briga com um playit que o usuário já tenha instalado.
$Script:PlayitPipe = '\\.\pipe\mc-splitkit-playitd'

function Get-PastaPlayit { Join-Path $Script:ServidorBase 'playit' }
function Get-PlayitExe { Join-Path (Get-PastaPlayit) 'playitd.exe' }
function Get-PlayitSegredoArq { Join-Path (Get-PastaPlayit) 'segredo.toml' }
function Get-PlayitEstadoArq { Join-Path (Get-PastaPlayit) 'estado.json' }

function Test-PlayitConfigurado { return (Test-Path (Get-PlayitSegredoArq)) }

function Read-PlayitSegredo {
  $arq = Get-PlayitSegredoArq
  if (-not (Test-Path $arq)) { return $null }
  $t = [IO.File]::ReadAllText($arq)
  if ($t -match 'secret_key\s*=\s*"([0-9a-fA-F]+)"') { return $Matches[1] }
  return $null
}

function Read-PlayitEstado {
  $arq = Get-PlayitEstadoArq
  if (Test-Path $arq) { try { return (Get-Content $arq -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { } }
  return [pscustomobject]@{ endereco = ''; tunelId = ''; agentId = ''; portaLocal = 0; avisos = @(); atualizado = $null }
}

function Save-PlayitEstado($e) {
  New-Item -ItemType Directory -Force -Path (Get-PastaPlayit) | Out-Null
  [IO.File]::WriteAllText((Get-PlayitEstadoArq), ($e | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
}

# Chamada à API do playit. Devolve o campo "data" do sucesso; lança erro com o código da falha.
function Invoke-PlayitApi([string]$caminho, $corpo, [string]$segredo = '') {
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
  $h = @{ 'Accept' = 'application/json' }
  if ($segredo) { $h['Authorization'] = "Agent-Key $segredo" }
  $json = if ($null -eq $corpo) { '{}' } else { ConvertTo-Json -InputObject $corpo -Depth 8 -Compress }
  try {
    $r = Invoke-RestMethod -Method Post -Uri "$Script:PlayitApi$caminho" -Headers $h -ContentType 'application/json' -Body ([Text.Encoding]::UTF8.GetBytes($json)) -TimeoutSec 20 -UseBasicParsing
  } catch {
    $txt = [string]$_.ErrorDetails.Message
    if (-not $txt) { try { $sr = New-Object IO.StreamReader($_.Exception.Response.GetResponseStream()); $txt = $sr.ReadToEnd() } catch { } }
    if ($txt) { try { $r = $txt | ConvertFrom-Json } catch { $r = $null } }
    if (-not $r) { throw "Sem resposta do playit.gg ($($_.Exception.Message))." }
  }
  if ($r.status -eq 'success') { return $r.data }
  $d = $r.data
  $cod = if ($d -is [string]) { $d } elseif ($d.message) { [string]$d.message } elseif ($d.type) { [string]$d.type } else { ConvertTo-Json $d -Compress }
  throw "playit:$cod"
}

# Baixa o playitd oficial e confere o SHA-256 publicado na release.
function Install-Playitd {
  $exe = Get-PlayitExe
  if (Test-Path $exe) {
    if ((Get-FileHash $exe -Algorithm SHA256).Hash.ToLower() -eq $Script:PlayitExeSha256) { return }
    Stop-Playit | Out-Null
    Remove-Item $exe -Force
  }
  New-Item -ItemType Directory -Force -Path (Get-PastaPlayit) | Out-Null
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
  $tmp = "$exe.baixando"
  $wc = New-Object Net.WebClient
  $wc.Headers['User-Agent'] = 'MC-SplitKit'
  try { $wc.DownloadFile($Script:PlayitExeUrl, $tmp) } finally { $wc.Dispose() }
  if ((Get-FileHash $tmp -Algorithm SHA256).Hash.ToLower() -ne $Script:PlayitExeSha256) { Remove-Item $tmp -Force; throw 'O download do playit veio corrompido. Tente de novo.' }
  Move-Item $tmp $exe -Force
}

# ---------- processo ----------
function Get-ProcessoPlayit {
  $pidArq = Join-Path (Get-PastaPlayit) 'playitd.pid'
  if (-not (Test-Path $pidArq)) { return $null }
  $id = 0; [void][int]::TryParse(([IO.File]::ReadAllText($pidArq)).Trim(), [ref]$id)
  if ($id -le 0) { return $null }
  $w = Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction SilentlyContinue
  if ($w -and $w.ExecutablePath -and ($w.ExecutablePath -ieq (Get-PlayitExe))) { return (Get-Process -Id $id -ErrorAction SilentlyContinue) }
  return $null
}

function Start-Playit {
  if (-not (Test-PlayitConfigurado)) { return $false }
  if (Get-ProcessoPlayit) { return $true }
  $exe = Get-PlayitExe
  if (-not (Test-Path $exe)) { Install-Playitd }
  $d = Get-PastaPlayit
  $log = Join-Path $d 'playitd.log'
  if ((Test-Path $log) -and (Get-Item $log).Length -gt 5MB) { Move-Item $log "$log.old" -Force }
  $argumentos = "--secret-path `"$(Get-PlayitSegredoArq)`" --socket-path $Script:PlayitPipe -l `"$log`""
  $si = New-Object Diagnostics.ProcessStartInfo($exe, $argumentos)
  $si.WorkingDirectory = $d; $si.UseShellExecute = $false; $si.CreateNoWindow = $true
  $p = [Diagnostics.Process]::Start($si)
  [IO.File]::WriteAllText((Join-Path $d 'playitd.pid'), [string]$p.Id)
  return $true
}

function Stop-Playit {
  $p = Get-ProcessoPlayit
  if ($p) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
  Remove-Item (Join-Path (Get-PastaPlayit) 'playitd.pid') -Force -ErrorAction SilentlyContinue
  return [bool]$p
}

# ---------- túnel ----------
function Get-CampoTunel($tunel, [string]$nome) {
  foreach ($f in @($tunel.agent_config.fields)) { if ($f.name -eq $nome) { return [string]$f.value } }
  return ''
}

# Confere (e cria, se faltar) o túnel Minecraft Java deste PC e guarda o endereço público.
function Sync-PlayitTunel([int]$porta, [scriptblock]$progresso) {
  if (-not $progresso) { $progresso = { param($t) } }
  $seg = Read-PlayitSegredo
  if (-not $seg) { throw 'O endereço público ainda não foi ativado.' }
  $run = Invoke-PlayitApi '/v1/agents/rundata' $null $seg
  $tunel = @($run.tunnels) | Where-Object { $_.tunnel_type -eq 'minecraft-java' } | Select-Object -First 1
  $pend = @($run.pending) | Where-Object { $_.tunnel_type -eq 'minecraft-java' } | Select-Object -First 1
  if (-not $tunel -and -not $pend) {
    & $progresso 'Criando o túnel do Minecraft...'
    # O playit só cria o túnel depois que o programa dele se conectou pelo menos uma vez
    # (antes disso responde AgentVersionTooOld). Liga por um instante se estiver desligado.
    $liguei = $false
    if (-not (Get-ProcessoPlayit)) { [void](Start-Playit); $liguei = $true }
    # O /v1/tunnels/create recusa qualquer corpo ("failed to parse body"); o /tunnels/create funciona.
    $req = [ordered]@{
      name = 'MC SplitKit'; tunnel_type = 'minecraft-java'; port_type = 'tcp'; port_count = 1
      origin = [ordered]@{ type = 'agent'; data = [ordered]@{ agent_id = [string]$run.agent_id; local_ip = '127.0.0.1'; local_port = $porta } }
      enabled = $true; alloc = $null; firewall_id = $null; proxy_protocol = $null
    }
    try {
      for ($i = 0; ; $i++) {
        try { $novoId = [string](Invoke-PlayitApi '/tunnels/create' $req $seg).id; break }
        catch { if ($i -ge 14 -or "$($_.Exception.Message)" -notmatch 'AgentVersionTooOld') { throw }; Start-Sleep -Seconds 2 }
      }
    } finally { if ($liguei) { [void](Stop-Playit) } }
    # O endereço sai em alguns segundos (espera o túnel novo, não um resto em cache).
    for ($i = 0; $i -lt 20; $i++) {
      Start-Sleep -Seconds 2
      $run = Invoke-PlayitApi '/v1/agents/rundata' $null $seg
      $tunel = @($run.tunnels) | Where-Object { $_.tunnel_type -eq 'minecraft-java' -and (-not $novoId -or $_.id -eq $novoId) } | Select-Object -First 1
      if ($tunel -and $tunel.display_address) { break }
    }
  }
  $e = Read-PlayitEstado
  $e.agentId = [string]$run.agent_id
  $e.endereco = if ($tunel) { [string]$tunel.display_address } else { '' }
  $e.tunelId = if ($tunel) { [string]$tunel.id } else { '' }
  $e.portaLocal = if ($tunel) { [int](Get-CampoTunel $tunel 'local_port') } else { 0 }
  $av = @()
  foreach ($n in @($run.notices)) {
    if (-not $n.message) { continue }
    $txt = [string]$n.message; $lnk = [string]$n.resolve_link
    if ($txt -match 'verify your email') { $txt = 'Confirme seu e-mail no playit (veja a caixa de entrada). Sem isso o endereço pode parar de funcionar.'; if (-not $lnk) { $lnk = 'https://playit.gg/account' } }
    $av += [ordered]@{ texto = $txt; link = $lnk }
  }
  if ($tunel -and $tunel.disabled_reason) { $av += [ordered]@{ texto = "Túnel desativado pelo playit: $($tunel.disabled_reason)"; link = 'https://playit.gg/account/tunnels' } }
  if (-not $tunel -and $pend) { $av += [ordered]@{ texto = "O playit ainda está preparando o túnel: $($pend.status_msg)"; link = '' } }
  if ($e.portaLocal -and $e.portaLocal -ne $porta) { $av += [ordered]@{ texto = "O túnel aponta para a porta $($e.portaLocal), mas o servidor usa a $porta. Ajuste a porta do túnel no site do playit."; link = 'https://playit.gg/account/tunnels' } }
  $e | Add-Member -Force -NotePropertyName avisos -NotePropertyValue @($av)
  $e | Add-Member -Force -NotePropertyName atualizado -NotePropertyValue ((Get-Date).ToString('o'))
  Save-PlayitEstado $e
  return $e
}

# Traduz os códigos de erro do playit para algo que dá para entender.
function Get-ErroPlayitAmigavel([string]$msg) {
  switch -Regex ($msg) {
    'playit:InvalidAgentKey' { return 'A chave do playit guardada neste PC não vale mais (o agente pode ter sido apagado no site). Desligue o endereço público e ative de novo.' }
    'playit:UserRejected' { return 'O cadastro foi recusado no site do playit. Clique em Ativar para tentar de novo.' }
    'playit:CodeExpired' { return 'O link de cadastro expirou. Clique em Ativar para gerar outro.' }
    'playit:RequiresVerifiedAccount' { return 'O playit pede que você confirme seu e-mail antes de criar o túnel. Confirme e clique em Atualizar.' }
    'playit:(Region|PublicPort)RequiresPlayitPremium' { return 'Esse tipo de túnel exige o plano pago do playit.' }
    'playit:AgentVersionTooOld' { return 'A versão do playit ficou antiga. Atualize o MC SplitKit.' }
    'playit:' { return "O playit.gg recusou o pedido ($($msg.Substring(7)))." }
    default { return $msg }
  }
}

# Usado pela Central para montar a aba Servidor (rápido: só lê arquivos e o processo).
function Get-EstadoPlayit {
  $e = Read-PlayitEstado
  return [ordered]@{
    configurado = (Test-PlayitConfigurado)
    rodando = [bool](Get-ProcessoPlayit)
    endereco = [string]$e.endereco
    avisos = @($e.avisos)
    atualizado = $e.atualizado
  }
}

# Esquece o cadastro neste PC (a conta e o túnel continuam no site do playit).
function Remove-PlayitCadastro {
  [void](Stop-Playit)
  foreach ($a in @((Get-PlayitSegredoArq), (Get-PlayitEstadoArq))) { Remove-Item $a -Force -ErrorAction SilentlyContinue }
}

# Cadastro completo. Roda em segundo plano na Central; $st é uma hashtable sincronizada
# (fase, texto, link, erro, cancelar) que a página lê para mostrar o andamento.
function Invoke-PlayitAtivacao($st, [int]$porta, [bool]$servidorLigado) {
  $st.erro = ''
  $st.fase = 'preparando'; $st.texto = 'Baixando o playit (programa oficial, sem janela)...'
  Install-Playitd

  if (-not (Read-PlayitSegredo)) {
    $b = New-Object byte[] 5; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
    $codigo = (($b | ForEach-Object { $_.ToString('x2') }) -join '')
    $st.link = "https://playit.gg/claim/$codigo"
    $st.fase = 'aguardando'; $st.texto = 'Abra o link, entre (ou crie uma conta grátis) e clique em aprovar.'
    $limite = (Get-Date).AddMinutes(20)
    $aceito = $false
    while ((Get-Date) -lt $limite) {
      if ($st.cancelar) { throw 'Cancelado.' }
      $r = Invoke-PlayitApi '/claim/setup' ([ordered]@{ code = $codigo; agent_type = 'self-managed'; version = "MC SplitKit (playitd $Script:PlayitVersao)" })
      if ($r -eq 'UserAccepted') { $aceito = $true; break }
      if ($r -eq 'UserRejected') { throw 'playit:UserRejected' }
      if ($r -eq 'WaitingForUser') { $st.texto = 'Link aberto. Falta clicar em aprovar no site do playit.' }
      Start-Sleep -Seconds 2
    }
    if (-not $aceito) { throw 'playit:CodeExpired' }

    $st.fase = 'configurando'; $st.texto = 'Aprovado! Guardando a chave neste PC...'
    $seg = $null
    for ($i = 0; $i -lt 30 -and -not $seg; $i++) {
      try { $seg = (Invoke-PlayitApi '/claim/exchange' ([ordered]@{ code = $codigo })).secret_key }
      catch { if ($_.Exception.Message -notmatch 'NotAccepted|CodeNotFound') { throw }; Start-Sleep -Seconds 2 }
    }
    if (-not $seg) { throw 'O playit aprovou, mas não entregou a chave. Tente de novo.' }
    New-Item -ItemType Directory -Force -Path (Get-PastaPlayit) | Out-Null
    [IO.File]::WriteAllText((Get-PlayitSegredoArq), "secret_key = `"$seg`"`n", [Text.UTF8Encoding]::new($false))
  }

  $st.fase = 'configurando'; $st.texto = 'Criando o endereço público...'
  $p = { param($t) $st.texto = $t }.GetNewClosure()
  $e = Sync-PlayitTunel $porta $p
  if ($servidorLigado) { [void](Start-Playit) }
  $st.fase = 'pronto'
  $st.texto = if ($e.endereco) { "Pronto: $($e.endereco)" } else { 'Cadastro feito. O endereço aparece em instantes; clique em Atualizar.' }
  $st.link = ''
}
