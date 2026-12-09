# MCHostKit - convites: link de uso único em que o amigo escolhe o próprio nick e senha.
# Carregado pela Central (depois de common.ps1 e servidor.ps1).
# A página do convite roda à parte (porta convitePorta, só 127.0.0.1) e vai para a internet por um
# túnel rápido da Cloudflare (https://<nome>.trycloudflare.com, grátis e sem conta). Ela só fica no ar
# enquanto houver convite aberto e a Central estiver aberta. O painel completo continua só neste PC.

$Script:CfVersao = '2026.12.0'
$Script:CfUrl = "https://github.com/cloudflare/cloudflared/releases/download/$($Script:CfVersao)/cloudflared-windows-amd64.exe"
$Script:CfSha256 = 'd0e5ea55d46d0d28e5b55029f5a960b08751594634eb75e43652aeeb0082bcba'
$Script:ConviteDias = 7
$Script:ConviteMaxTentativas = 20

function Get-PastaConvites { Join-Path $Script:ServidorBase 'convites' }
function Get-ConvitesArq { Join-Path (Get-PastaConvites) 'convites.json' }
function Get-CloudflaredExe { Join-Path (Get-PastaConvites) 'cloudflared.exe' }

# A Central e a página do convite mexem no mesmo arquivo: um mutex evita que uma apague o que a outra gravou.
function Use-ConvitesTrava([scriptblock]$bloco) {
  $m = New-Object Threading.Mutex($false, 'Local\MCHostKitConvites')
  try { try { [void]$m.WaitOne(5000) } catch [Threading.AbandonedMutexException] { }; & $bloco } finally { try { $m.ReleaseMutex() } catch { }; $m.Dispose() }
}

function Read-Convites {
  $arq = Get-ConvitesArq
  if (-not (Test-Path $arq)) { return @() }
  try { return @((Get-Content $arq -Raw -Encoding UTF8 | ConvertFrom-Json) | ForEach-Object { $_ } | Where-Object { $_.token }) } catch { return @() }
}

function Save-Convites($lista) {
  New-Item -ItemType Directory -Force -Path (Get-PastaConvites) | Out-Null
  $json = if (@($lista).Count -eq 0) { '[]' } else { ConvertTo-Json -InputObject @($lista) -Depth 4 }
  $tmp = "$(Get-ConvitesArq).tmp"
  [IO.File]::WriteAllText($tmp, $json, [Text.UTF8Encoding]::new($false))
  Move-Item $tmp (Get-ConvitesArq) -Force
}

function Test-ConviteAberto($c) {
  return (-not $c.usadoPor) -and (-not $c.revogado) -and ([datetime]$c.expira -gt (Get-Date)) -and ([int]$c.tentativas -lt $Script:ConviteMaxTentativas)
}

function Get-ConvitesAbertos { return @(Read-Convites | Where-Object { Test-ConviteAberto $_ }) }

# Com $nick, o link serve para o jogador escolher uma senha nova (perdeu a senha). Sem, é convite de conta nova.
function New-Convite([string]$nick = '') {
  $b = New-Object byte[] 18
  [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
  $token = [Convert]::ToBase64String($b).Replace('+', '-').Replace('/', '_').TrimEnd('=')
  $agora = Get-Date
  $c = [pscustomobject]@{ token = $token; criado = $agora.ToString('o'); expira = $agora.AddDays($Script:ConviteDias).ToString('o'); usadoPor = ''; usadoEm = ''; revogado = $false; tentativas = 0; nick = $nick }
  Use-ConvitesTrava {
    # Guarda só os últimos 30 já encerrados, para o arquivo não crescer para sempre.
    $todos = @(Read-Convites)
    $abertos = @($todos | Where-Object { Test-ConviteAberto $_ })
    $fechados = @($todos | Where-Object { -not (Test-ConviteAberto $_) } | Sort-Object criado -Descending | Select-Object -First 30)
    if ($abertos.Count -ge 20) { throw 'Já tem 20 convites abertos. Cancele alguns antes de criar outro.' }
    # Só um link de senha por jogador: o novo cancela o anterior.
    if ($nick) { foreach ($v in @($abertos | Where-Object { $_.nick -and ([string]$_.nick).ToLower() -eq $nick.ToLower() })) { $v.revogado = $true } }
    Save-Convites (@($abertos) + @($c) + @($fechados))
  }
  return $c
}

function Remove-Convite([string]$token) {
  Use-ConvitesTrava {
    $lista = @(Read-Convites)
    $c = $lista | Where-Object { $_.token -eq $token } | Select-Object -First 1
    if (-not $c) { throw 'Convite não encontrado.' }
    $c.revogado = $true
    Save-Convites $lista
  }
}

# O EasyAuth troca a senha de quem já existe ao rodar "auth register", então o convite nunca pode
# usar um nick que já passou pelo servidor. Confere listas, cache de nomes e o banco do EasyAuth.
function Test-NickJaExiste([string]$nick) {
  $baixo = $nick.ToLower()
  foreach ($arq in @('whitelist.json', 'ops.json', 'usercache.json', 'banned-players.json')) {
    if (@(Get-ListaJson $arq | Where-Object { ([string]$_.name).ToLower() -eq $baixo }).Count) { return $true }
  }
  # No banco (SQLite) cada conta grava o nome e o nome em minúsculas lado a lado: "Jogador1jogador1".
  $rx = [regex]::new([regex]::Escape($nick) + [regex]::Escape($baixo), 'IgnoreCase')
  $pasta = Join-Path (Get-PastaServidor) 'EasyAuth'
  foreach ($db in @(Get-ChildItem $pasta -Filter 'easyauth.db*' -ErrorAction SilentlyContinue)) {
    try {
      $fs = [IO.File]::Open($db.FullName, 'Open', 'Read', 'ReadWrite, Delete')
      try { $ms = New-Object IO.MemoryStream; $fs.CopyTo($ms); $txt = [Text.Encoding]::GetEncoding(28591).GetString($ms.ToArray()) } finally { $fs.Dispose() }
      if ($rx.IsMatch($txt)) { return $true }
    } catch { return $true }  # sem conseguir ler o banco, melhor recusar do que arriscar trocar a senha de alguém
  }
  return $false
}

# Textos da página do convite em inglês. A página escolhe o idioma pelo navegador do amigo (pt ou en).
$Script:ConviteLang = 'pt'
$Script:ConviteEn = @{
  'Este convite não vale mais. Peça outro para quem te convidou.' = 'This invite is no longer valid. Ask the person who invited you for a new one.'
  'O nick precisa ter de 3 a 16 letras, números ou _ (sem espaço nem acento).' = 'The username needs 3 to 16 letters, numbers or _ (no spaces or accents).'
  'A senha precisa ter de 6 a 64 caracteres.' = 'The password needs 6 to 64 characters.'
  'A senha tem um caractere que não dá para digitar no jogo.' = 'The password has a character that cannot be typed in the game.'
  'As duas senhas não são iguais.' = 'The two passwords do not match.'
  'O servidor está desligado agora. Peça para ligarem e tente de novo (o convite continua valendo).' = 'The server is off right now. Ask them to turn it on and try again (the invite is still valid).'
  'O nick {0} já existe neste servidor. Escolha outro, ou peça a quem te convidou.' = 'The username {0} already exists on this server. Choose another one, or ask the person who invited you.'
  'O servidor não respondeu. Tente de novo em um minuto.' = 'The server did not respond. Try again in a minute.'
  'Convite' = 'Invite'
  'Você foi convidado' = 'You have been invited'
  'Para o servidor <b>{0}</b>. Escolha o nome que vai usar no jogo e uma senha.' = 'To the server <b>{0}</b>. Choose the name you will use in the game and a password.'
  'Nick (o mesmo do seu Minecraft)' = 'Username (the same as your Minecraft one)'
  'Senha (você digita ela ao entrar)' = 'Password (you type it when you join)'
  'Repita a senha' = 'Repeat the password'
  'Entrar na lista' = 'Join the list'
  'O convite vale uma vez só.' = 'The invite works only once.'
  'Pronto, {0}!' = 'Done, {0}!'
  'Você já está na lista do servidor.' = 'You are now on the server list.'
  'Abra o Minecraft na versão {0}.' = 'Open Minecraft version {0}.'
  'Multijogador &gt; Adicionar servidor &gt; cole este endereço:' = 'Multiplayer &gt; Add Server &gt; paste this address:'
  'Ao entrar, digite <b>/login</b> e a sua senha no chat.' = 'When you join, type <b>/login</b> and your password in the chat.'
  'Pode fechar esta página.' = 'You can close this page.'
  '<h1>Página não encontrada</h1><p>Confira o link do convite.</p>' = '<h1>Page not found</h1><p>Check the invite link.</p>'
  'Este convite já foi usado.' = 'This invite has already been used.'
  'Este convite não vale mais (expirou ou foi cancelado).' = 'This invite is no longer valid (it expired or was cancelled).'
  '<h1>Convite encerrado</h1><p>{0} Peça outro para quem te convidou.</p>' = '<h1>Invite closed</h1><p>{0} Ask the person who invited you for a new one.</p>'
  '<h1>Pedido inválido</h1>' = '<h1>Invalid request</h1>'
  'Muitas tentativas agora. Espere um minuto.' = 'Too many attempts right now. Wait a minute.'
  '<h1>Pedido grande demais</h1>' = '<h1>Request too large</h1>'
  'peça o endereço a quem te convidou' = 'ask the person who invited you for the address'
  'Nova senha' = 'New password'
  'Para o servidor <b>{0}</b>. Escolha uma senha nova para a conta <b>{1}</b>.' = 'For the server <b>{0}</b>. Choose a new password for the account <b>{1}</b>.'
  'Nick' = 'Username'
  'Senha nova' = 'New password'
  'Salvar a senha' = 'Save the password'
  'O link vale uma vez só.' = 'The link works only once.'
  'A senha nova já vale.' = 'Your new password works now.'
  'Ao entrar, digite <b>/login</b> e a senha nova no chat.' = 'When you join, type <b>/login</b> and your new password in the chat.'
  'Este link já foi usado.' = 'This link has already been used.'
  'Este link não vale mais (expirou ou foi cancelado).' = 'This link is no longer valid (it expired or was cancelled).'
  '<h1>Link encerrado</h1><p>{0} Peça outro para o dono do servidor.</p>' = '<h1>Link closed</h1><p>{0} Ask the server owner for a new one.</p>'
}
function Tc([string]$pt) { if ($Script:ConviteLang -eq 'en' -and $Script:ConviteEn.ContainsKey($pt)) { return $Script:ConviteEn[$pt] }; return $pt }

# Usa um convite: cria a conta no EasyAuth e põe na lista de permitidos. Devolve '' se deu certo, ou o erro.
function Use-Convite([string]$token, [string]$nick, [string]$senha, [string]$senha2) {
  # O bloco roda num escopo próprio: o erro sai como saída do bloco ('' = deu certo).
  return [string](Use-ConvitesTrava {
    $lista = @(Read-Convites)
    $c = $lista | Where-Object { $_.token -eq $token } | Select-Object -First 1
    if (-not $c -or -not (Test-ConviteAberto $c)) { return (Tc 'Este convite não vale mais. Peça outro para quem te convidou.') }
    $erro = ''
    $c.tentativas = [int]$c.tentativas + 1
    # Link de senha nova: o nick vem do link, e a conta já existe de propósito.
    $troca = [bool]$c.nick
    if ($troca) { $nick = [string]$c.nick }
    if (-not (Test-NomeJogador $nick)) { $erro = Tc 'O nick precisa ter de 3 a 16 letras, números ou _ (sem espaço nem acento).' }
    elseif ($senha.Length -lt 6 -or $senha.Length -gt 64) { $erro = Tc 'A senha precisa ter de 6 a 64 caracteres.' }
    elseif ($senha -match '[\x00-\x1f\x7f]') { $erro = Tc 'A senha tem um caractere que não dá para digitar no jogo.' }
    elseif ($senha -cne $senha2) { $erro = Tc 'As duas senhas não são iguais.' }
    elseif (-not (Get-ProcessoServidor)) { $erro = Tc 'O servidor está desligado agora. Peça para ligarem e tente de novo (o convite continua valendo).' }
    elseif (-not $troca -and (Test-NickJaExiste $nick)) { $erro = (Tc 'O nick {0} já existe neste servidor. Escolha outro, ou peça a quem te convidou.') -f $nick }
    if (-not $erro) {
      try {
        # Senha entre aspas (o EasyAuth aceita espaço e símbolos assim); só \ e " precisam de escape.
        $q = '"' + $senha.Replace('\', '\\').Replace('"', '\"') + '"'
        # Na conta que já existe, o "auth register" troca a senha (é o que o link de senha nova quer).
        [void](Invoke-Rcon "auth register $nick $q" 8000)
        if (-not $troca) { [void](Set-Permitido $nick $true) }
        $c.usadoPor = $nick; $c.usadoEm = (Get-Date).ToString('o')
      } catch { $erro = Tc 'O servidor não respondeu. Tente de novo em um minuto.' }
    }
    Save-Convites $lista
    return $erro
  })
}

# ---------- serviço da página (roda num runspace separado da Central) ----------
function Install-Cloudflared {
  $exe = Get-CloudflaredExe
  if ((Test-Path $exe) -and (Get-FileHash $exe -Algorithm SHA256).Hash.ToLower() -eq $Script:CfSha256) { return }
  New-Item -ItemType Directory -Force -Path (Get-PastaConvites) | Out-Null
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
  $tmp = "$exe.baixando"
  $wc = New-Object Net.WebClient
  $wc.Headers['User-Agent'] = 'MCHostKit'
  try { $wc.DownloadFile($Script:CfUrl, $tmp) } finally { $wc.Dispose() }
  if ((Get-FileHash $tmp -Algorithm SHA256).Hash.ToLower() -ne $Script:CfSha256) { Remove-Item $tmp -Force; throw 'O download da Cloudflare veio corrompido. Tente de novo.' }
  Move-Item $tmp $exe -Force
}

function Get-SshExe { Join-Path $env:WINDIR 'System32\OpenSSH\ssh.exe' }

# Fecha túneis que sobraram (Cloudflare e a reserva por ssh), conferindo o executável antes de matar.
function Stop-Cloudflared {
  foreach ($par in @(@('cloudflared.pid', (Get-CloudflaredExe)), @('reserva.pid', (Get-SshExe)))) {
    $pidArq = Join-Path (Get-PastaConvites) $par[0]
    if (-not (Test-Path $pidArq)) { continue }
    $id = 0; [void][int]::TryParse(([IO.File]::ReadAllText($pidArq)).Trim(), [ref]$id)
    if ($id -gt 0) {
      $w = Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction SilentlyContinue
      if ($w -and $w.ExecutablePath -ieq $par[1]) { Stop-Process -Id $id -Force -ErrorAction SilentlyContinue }
    }
    Remove-Item $pidArq -Force -ErrorAction SilentlyContinue
  }
}

# Repassador local para a reserva: o localhost.run manda o nome público no cabeçalho Host, e a página
# (HttpListener sem admin) só responde a localhost. Ele troca o Host e fecha a conexão a cada pedido.
if (-not ('KitRepasseHost' -as [type])) {
  Add-Type -TypeDefinition @'
using System; using System.Net; using System.Net.Sockets; using System.Text; using System.Threading;
public class KitRepasseHost {
  TcpListener ouvinte; int destino; volatile bool parado;
  public int Porta { get { return ((IPEndPoint)ouvinte.LocalEndpoint).Port; } }
  public KitRepasseHost(int destino) {
    this.destino = destino;
    ouvinte = new TcpListener(IPAddress.Loopback, 0); ouvinte.Start();
    var t = new Thread(Aceitar); t.IsBackground = true; t.Start();
  }
  public void Parar() { parado = true; try { ouvinte.Stop(); } catch { } }
  void Aceitar() {
    while (!parado) {
      TcpClient c; try { c = ouvinte.AcceptTcpClient(); } catch { return; }
      var t = new Thread(() => Atender(c)); t.IsBackground = true; t.Start();
    }
  }
  static int FimCabecalho(byte[] b, int n) {
    for (int i = 3; i < n; i++) if (b[i-3] == 13 && b[i-2] == 10 && b[i-1] == 13 && b[i] == 10) return i - 3;
    return -1;
  }
  void Atender(TcpClient c) {
    try {
      using (c) using (var d = new TcpClient()) {
        c.ReceiveTimeout = 30000;
        var ns = c.GetStream();
        var buf = new byte[65536]; int n = 0, fim = -1;
        while (fim < 0 && n < buf.Length) { int r = ns.Read(buf, n, buf.Length - n); if (r <= 0) return; n += r; fim = FimCabecalho(buf, n); }
        if (fim < 0) return;
        var sb = new StringBuilder();
        foreach (var l in Encoding.ASCII.GetString(buf, 0, fim).Split(new[] { "\r\n" }, StringSplitOptions.None)) {
          if (l.StartsWith("Host:", StringComparison.OrdinalIgnoreCase) || l.StartsWith("Connection:", StringComparison.OrdinalIgnoreCase)) continue;
          sb.Append(l).Append("\r\n");
        }
        sb.Append("Host: localhost:" + destino + "\r\nConnection: close\r\n\r\n");
        d.Connect(IPAddress.Loopback, destino);
        var ds = d.GetStream();
        var cab = Encoding.ASCII.GetBytes(sb.ToString());
        ds.Write(cab, 0, cab.Length); ds.Write(buf, fim + 4, n - fim - 4);
        var ida = new Thread(() => { try { ns.CopyTo(ds); } catch { } }); ida.IsBackground = true; ida.Start();
        ds.CopyTo(ns);
      }
    } catch { }
  }
}
'@
}

# Reserva quando a Cloudflare recusa: túnel ssh do localhost.run (grátis, sem conta, link https://<nome>.lhr.life).
function Start-TunelReserva([int]$portaLocal) {
  $ssh = Get-SshExe
  if (-not (Test-Path $ssh)) { return $null }
  $arg = "-T -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=30 -o ExitOnForwardFailure=yes -R 80:127.0.0.1:$portaLocal nokey@localhost.run -- --output json"
  $si = New-Object Diagnostics.ProcessStartInfo($ssh, $arg)
  $si.UseShellExecute = $false; $si.CreateNoWindow = $true; $si.RedirectStandardOutput = $true; $si.RedirectStandardInput = $true
  $p = [Diagnostics.Process]::Start($si)
  [IO.File]::WriteAllText((Join-Path (Get-PastaConvites) 'reserva.pid'), [string]$p.Id)
  return $p
}

# Confere de fora se o link já abre, antes de mostrá-lo. O nome novo da Cloudflare leva alguns segundos
# para existir; quem abre antes recebe "site não encontrado", e o roteador guarda essa resposta por um tempo.
# Pergunta o endereço direto ao DNS da Cloudflare (1.1.1.1), sem passar pelo do PC, para não guardar o erro aqui.
# Roda o curl à parte: a página só responde enquanto o laço principal está livre.
function Start-ChecagemLink([string]$url) {
  $curl = Join-Path $env:WINDIR 'System32\curl.exe'
  if (-not (Test-Path $curl)) { return 'sem-curl' }
  $h = ([uri]$url).Host
  $ip = try { (Resolve-DnsName $h -Server 1.1.1.1 -DnsOnly -Type A -QuickTimeout -ErrorAction Stop | Where-Object IP4Address | Select-Object -First 1).IP4Address } catch { $null }
  if (-not $ip) { return $null }
  $si = New-Object Diagnostics.ProcessStartInfo($curl, "-s -o NUL -w %{http_code} --max-time 10 --resolve ${h}:443:$ip $url/ok")
  $si.UseShellExecute = $false; $si.CreateNoWindow = $true; $si.RedirectStandardOutput = $true
  return [Diagnostics.Process]::Start($si)
}

function Get-HtmlSeguro([string]$t) { return [Net.WebUtility]::HtmlEncode($t) }

function Get-PaginaConvite([string]$corpo) {
  return @"
<!DOCTYPE html><html lang="$(if ($Script:ConviteLang -eq 'en') { 'en' } else { 'pt-BR' })"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex"><title>$(Tc 'Convite') · MCHostKit</title>
<style>
@font-face { font-family:Monocraft; src:url('/fonte.ttf'); }
* { box-sizing:border-box; }
body { margin:0; min-height:100vh; display:flex; align-items:center; justify-content:center; padding:16px; background:#18181b; color:#fff; font:15px/1.5 Monocraft, 'Segoe UI', sans-serif; }
main { width:100%; max-width:420px; background:#212125; border:2px solid #000; box-shadow:inset 2px 2px #2c2c31, inset -2px -2px #111; padding:20px; display:flex; flex-direction:column; gap:14px; }
h1 { margin:0; font-size:18px; font-weight:normal; text-shadow:2px 2px #3f3f3f; }
p { margin:0; color:#b0b0b8; }
label { display:flex; flex-direction:column; gap:6px; color:#b0b0b8; font-size:13px; }
input { font:inherit; color:#fff; background:#000; border:2px solid #a0a0a0; height:40px; padding:0 10px; outline:none; caret-color:#ffffa0; }
input:focus { border-color:#ffffa0; }
button { font:inherit; color:#fff; height:42px; cursor:pointer; border:2px solid #000; background:#388030; box-shadow:inset 2px 2px #5aa04c, inset -2px -2px #255a1f; text-shadow:2px 2px #3f3f3f; }
button:hover, button:focus-visible { outline:2px solid #fff; outline-offset:-2px; color:#ffffa0; }
.erro { color:#ff5555; }
code { display:block; background:#000; border:2px solid #3a3a40; padding:8px 10px; color:#55ff55; font-family:inherit; overflow-wrap:anywhere; }
ol { margin:0; padding-left:20px; color:#ddd; display:flex; flex-direction:column; gap:6px; }
small { color:#8d8d95; }
</style></head><body><main>$corpo</main></body></html>
"@
}

function Get-CorpoFormulario([string]$token, [string]$servidor, [string]$erro, [string]$nick, [string]$nickTroca = '') {
  $e = if ($erro) { "<p class=`"erro`" role=`"alert`">$(Get-HtmlSeguro $erro)</p>" } else { '' }
  if ($nickTroca) {
    return @"
<h1>$(Tc 'Nova senha')</h1>
<p>$((Tc 'Para o servidor <b>{0}</b>. Escolha uma senha nova para a conta <b>{1}</b>.') -f (Get-HtmlSeguro $servidor), (Get-HtmlSeguro $nickTroca))</p>
$e
<form method="post" action="/c/$token" autocomplete="off" style="display:flex;flex-direction:column;gap:12px">
<input type="text" name="usuario" value="$(Get-HtmlSeguro $nickTroca)" autocomplete="username" hidden>
<label>$(Tc 'Senha nova')<input name="senha" type="password" required minlength="6" maxlength="64" autocomplete="new-password"></label>
<label>$(Tc 'Repita a senha')<input name="senha2" type="password" required minlength="6" maxlength="64" autocomplete="new-password"></label>
<button type="submit">$(Tc 'Salvar a senha')</button>
</form>
<small>$(Tc 'O link vale uma vez só.')</small>
"@
  }
  return @"
<h1>$(Tc 'Você foi convidado')</h1>
<p>$((Tc 'Para o servidor <b>{0}</b>. Escolha o nome que vai usar no jogo e uma senha.') -f (Get-HtmlSeguro $servidor))</p>
$e
<form method="post" action="/c/$token" autocomplete="off" style="display:flex;flex-direction:column;gap:12px">
<label>$(Tc 'Nick (o mesmo do seu Minecraft)')<input name="nick" required minlength="3" maxlength="16" pattern="[A-Za-z0-9_]{3,16}" value="$(Get-HtmlSeguro $nick)" autocapitalize="off" spellcheck="false"></label>
<label>$(Tc 'Senha (você digita ela ao entrar)')<input name="senha" type="password" required minlength="6" maxlength="64" autocomplete="new-password"></label>
<label>$(Tc 'Repita a senha')<input name="senha2" type="password" required minlength="6" maxlength="64" autocomplete="new-password"></label>
<button type="submit">$(Tc 'Entrar na lista')</button>
</form>
<small>$(Tc 'O convite vale uma vez só.')</small>
"@
}

function Get-CorpoPronto([string]$nick, [string]$endereco, [bool]$troca = $false) {
  if ($troca) {
    return @"
<h1>$((Tc 'Pronto, {0}!') -f (Get-HtmlSeguro $nick))</h1>
<p>$(Tc 'A senha nova já vale.')</p>
<p>$(Tc 'Ao entrar, digite <b>/login</b> e a senha nova no chat.')</p>
<small>$(Tc 'Pode fechar esta página.')</small>
"@
  }
  return @"
<h1>$((Tc 'Pronto, {0}!') -f (Get-HtmlSeguro $nick))</h1>
<p>$(Tc 'Você já está na lista do servidor.')</p>
<ol>
<li>$((Tc 'Abra o Minecraft na versão {0}.') -f $Script:ServidorMcVersao)</li>
<li>$(Tc 'Multijogador &gt; Adicionar servidor &gt; cole este endereço:')</li>
</ol>
<code>$(Get-HtmlSeguro $endereco)</code>
<ol start="3"><li>$(Tc 'Ao entrar, digite <b>/login</b> e a sua senha no chat.')</li></ol>
<small>$(Tc 'Pode fechar esta página.')</small>
"@
}

# Palavras que não queremos no endereço do convite. Compara palavra inteira, separada por hífen.
$Script:PalavrasFeias = @(
  'sperm', 'semen', 'sex', 'sexy', 'sexual', 'porn', 'nude', 'naked', 'anal', 'penis', 'vagina', 'dick', 'cock', 'pussy',
  'ass', 'butt', 'boob', 'boobs', 'breast', 'breasts', 'nipple', 'orgasm', 'erotic', 'fetish', 'condom', 'viagra', 'horny',
  'fuck', 'shit', 'bitch', 'slut', 'whore', 'nazi', 'hitler', 'rape', 'suicide', 'murder', 'cocaine', 'heroin', 'drunk',
  'kill', 'killing', 'dead', 'death', 'terror', 'terrorist', 'bomb', 'toilet', 'poop', 'urine', 'vomit'
)
function Test-NomeFeio([string]$nome) {
  foreach ($p in ($nome -split '-')) { if ($Script:PalavrasFeias -contains $p) { return $true } }
  return $false
}

# Laço do serviço. $st (sincronizada): fase, url, erro, parar. Sai sozinho quando não sobra convite aberto.
function Invoke-ServicoConvites($st, [int]$porta, [string]$fonte) {
  $st.erro = ''; $st.url = ''
  $http = New-Object Net.HttpListener
  $http.Prefixes.Add("http://localhost:$porta/")
  $http.Start()
  $cf = $null; $reserva = $null; $repasse = $null; $linha = $null; $inicioReserva = $null
  # Link recebido, mas ainda sem confirmar que abre de fora (ver Start-ChecagemLink).
  $candidato = $null; $checagem = $null; $inicioChecagem = $null; $proxChecagem = Get-Date
  try {
    $st.fase = 'baixando'
    Install-Cloudflared
    Stop-Cloudflared
    $st.fase = 'conectando'
    $log = Join-Path (Get-PastaConvites) 'cloudflared.log'
    # --http-host-header: a página só aceita o nome localhost, como o resto da Central.
    $arg = "tunnel --no-autoupdate --url http://127.0.0.1:$porta --http-host-header localhost:$porta --logfile `"$log`" --loglevel info"
    $iniciarCf = {
      Remove-Item $log -Force -ErrorAction SilentlyContinue
      $si = New-Object Diagnostics.ProcessStartInfo((Get-CloudflaredExe), $arg)
      $si.UseShellExecute = $false; $si.CreateNoWindow = $true; $si.WorkingDirectory = (Get-PastaConvites)
      $p = [Diagnostics.Process]::Start($si)
      [IO.File]::WriteAllText((Join-Path (Get-PastaConvites) 'cloudflared.pid'), [string]$p.Id)
      return $p
    }
    $cf = & $iniciarCf
    # A Cloudflare sorteia o nome juntando palavras em inglês; às vezes sai algo constrangedor para mandar a amigos.
    # Pede outro nome até 2 vezes. Mais que isso esbarra no limite de links novos.
    $trocasNome = 0

    $inicioCf = Get-Date
    $tarefa = $http.GetContextAsync()
    $ultimaChecagem = Get-Date
    $janela = New-Object Collections.Generic.Queue[datetime]
    while (-not $st.parar) {
      if (-not $st.url -and -not $candidato -and -not $reserva -and (Test-Path $log)) {
        try {
          # O cloudflared mantém o log aberto: lê compartilhando o arquivo.
          $fs = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite, Delete')
          try { $t = (New-Object IO.StreamReader($fs)).ReadToEnd() } finally { $fs.Dispose() }
          if ($t -match 'https://([a-z0-9-]+)\.trycloudflare\.com') {
            if ($trocasNome -lt 2 -and (Test-NomeFeio $Matches[1])) {
              $trocasNome++
              try { $cf.Kill(); $cf.WaitForExit(3000) } catch { }
              $cf = & $iniciarCf; $inicioCf = Get-Date
            } else { $candidato = $Matches[0]; $inicioChecagem = Get-Date }
          }
        } catch { }
      }
      # Cloudflare recusou (quase sempre limite de links novos), demorou ou deu um link que não abre: passa para a reserva.
      if (-not $st.url -and -not $reserva -and ($cf.HasExited -or (-not $candidato -and ((Get-Date) - $inicioCf).TotalSeconds -ge 40) -or
          ($candidato -and ((Get-Date) - $inicioChecagem).TotalSeconds -ge 45))) {
        if (-not $cf.HasExited) { try { $cf.Kill() } catch { } }
        $candidato = $null; if ($checagem -is [Diagnostics.Process]) { try { $checagem.Kill() } catch { } }; $checagem = $null
        Remove-Item (Join-Path (Get-PastaConvites) 'cloudflared.pid') -Force -ErrorAction SilentlyContinue
        $repasse = New-Object KitRepasseHost($porta)
        $reserva = Start-TunelReserva $repasse.Porta
        if (-not $reserva) { throw 'A Cloudflare não liberou o link agora. Espere uns minutos.' }
        $linha = $reserva.StandardOutput.ReadLineAsync()
        $inicioReserva = Get-Date
      }
      if ($reserva) {
        # Lê a saída sempre, para o ssh não travar com o buffer cheio.
        while ($linha.IsCompleted -and $null -ne $linha.Result) {
          if (-not $st.url -and -not $candidato -and $linha.Result -match 'https://[a-z0-9-]+(\.[a-z0-9-]+)*\.lhr\.life') { $candidato = $Matches[0]; $inicioChecagem = Get-Date }
          $linha = $reserva.StandardOutput.ReadLineAsync()
        }
        # A reserva é a última opção: se a checagem não confirmar a tempo, mostra o link assim mesmo.
        if ($candidato -and -not $st.url -and ((Get-Date) - $inicioChecagem).TotalSeconds -ge 45) { $st.url = $candidato; $st.fase = 'no-ar' }
        if ($reserva.HasExited -or (-not $st.url -and -not $candidato -and ((Get-Date) - $inicioReserva).TotalSeconds -ge 40)) {
          if (-not $st.url) { throw 'Nenhum serviço de link respondeu agora. Espere uns minutos.' }
          throw 'O link do convite caiu.'
        }
      } elseif ($st.url -and $cf.HasExited) {
        throw 'O link do convite caiu.'
      }
      if ($candidato -and -not $st.url) {
        if ($checagem -is [Diagnostics.Process]) {
          if ($checagem.HasExited) {
            $cod = $checagem.StandardOutput.ReadToEnd().Trim(); $checagem.Dispose(); $checagem = $null
            if ($cod -eq '204') { $st.url = $candidato; $st.fase = 'no-ar' } else { $proxChecagem = (Get-Date).AddSeconds(2) }
          }
        } elseif ((Get-Date) -ge $proxChecagem) {
          $checagem = Start-ChecagemLink $candidato
          if ($checagem -eq 'sem-curl') {
            # Windows sem curl: só espera o nome novo se espalhar.
            $checagem = $null
            if (((Get-Date) - $inicioChecagem).TotalSeconds -ge 15) { $st.url = $candidato; $st.fase = 'no-ar' }
          } elseif (-not $checagem) { $proxChecagem = (Get-Date).AddSeconds(2) }
        }
      }
      if (((Get-Date) - $ultimaChecagem).TotalSeconds -ge 10) {
        $ultimaChecagem = Get-Date
        # @(): no PowerShell 5.1 um objeto sozinho não tem .Count, e o serviço fechava achando que não havia convite.
        if (-not @(Get-ConvitesAbertos).Count) { break }
      }
      if (-not $tarefa.Wait(500)) { continue }
      $ctx = $tarefa.Result
      $tarefa = $http.GetContextAsync()
      try { Invoke-PedidoConvite $ctx $fonte $janela } catch { try { $ctx.Response.StatusCode = 500; $ctx.Response.Close() } catch { } }
    }
    $st.fase = ''
  } catch {
    $st.fase = 'erro'; $st.erro = $_.Exception.Message
  } finally {
    $st.url = ''
    if ($checagem -is [Diagnostics.Process]) { try { if (-not $checagem.HasExited) { $checagem.Kill() } } catch { } }
    if ($cf -and -not $cf.HasExited) { try { $cf.Kill() } catch { } }
    if ($reserva -and -not $reserva.HasExited) { try { $reserva.Kill() } catch { } }
    if ($repasse) { $repasse.Parar() }
    Remove-Item (Join-Path (Get-PastaConvites) 'cloudflared.pid'), (Join-Path (Get-PastaConvites) 'reserva.pid') -Force -ErrorAction SilentlyContinue
    try { $http.Stop(); $http.Close() } catch { }
  }
}

function Send-RespostaConvite($ctx, [int]$status, [byte[]]$corpo, [string]$tipo) {
  $r = $ctx.Response
  $r.StatusCode = $status; $r.ContentType = $tipo
  $r.Headers['X-Content-Type-Options'] = 'nosniff'
  $r.Headers['X-Frame-Options'] = 'DENY'
  $r.Headers['Referrer-Policy'] = 'no-referrer'
  $r.Headers['Cache-Control'] = 'no-store'
  $r.Headers['Content-Security-Policy'] = "default-src 'none'; style-src 'unsafe-inline'; font-src 'self'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'"
  $r.ContentLength64 = $corpo.Length
  try { $r.OutputStream.Write($corpo, 0, $corpo.Length) } catch { }
  $r.Close()
}

function Send-PaginaConvite($ctx, [int]$status, [string]$corpo) {
  Send-RespostaConvite $ctx $status ([Text.Encoding]::UTF8.GetBytes((Get-PaginaConvite $corpo))) 'text/html; charset=utf-8'
}

# Só três caminhos existem: a fonte, a página de um convite (GET) e o envio do formulário (POST).
function Invoke-PedidoConvite($ctx, [string]$fonte, $janela) {
  $req = $ctx.Request
  $langs = @($req.UserLanguages | Where-Object { $_ })
  $Script:ConviteLang = if ($langs.Count -and "$($langs[0])" -notlike 'pt*') { 'en' } else { 'pt' }
  $caminho = $req.Url.AbsolutePath
  if ($caminho -eq '/ok') { Send-RespostaConvite $ctx 204 ([byte[]]@()) 'text/plain'; return }
  if ($caminho -eq '/fonte.ttf' -and $req.HttpMethod -eq 'GET' -and (Test-Path $fonte)) {
    Send-RespostaConvite $ctx 200 ([IO.File]::ReadAllBytes($fonte)) 'font/ttf'; return
  }
  if ($caminho -notmatch '^/c/([A-Za-z0-9_-]{20,40})$') { Send-PaginaConvite $ctx 404 (Tc '<h1>Página não encontrada</h1><p>Confira o link do convite.</p>'); return }
  $token = $Matches[1]
  $c = Read-Convites | Where-Object { $_.token -eq $token } | Select-Object -First 1
  $cfg = Read-ServidorConfig
  $nomeSrv = if ($cfg.motd) { [string]$cfg.motd } else { 'Minecraft' }
  $nickTroca = if ($c) { [string]$c.nick } else { '' }
  if ($c -and $nickTroca -and -not (Test-ConviteAberto $c)) {
    $txt = if ($c.usadoPor) { Tc 'Este link já foi usado.' } else { Tc 'Este link não vale mais (expirou ou foi cancelado).' }
    Send-PaginaConvite $ctx 410 ((Tc '<h1>Link encerrado</h1><p>{0} Peça outro para o dono do servidor.</p>') -f $txt); return
  }
  if (-not $c -or -not (Test-ConviteAberto $c)) {
    $txt = if ($c -and $c.usadoPor) { Tc 'Este convite já foi usado.' } else { Tc 'Este convite não vale mais (expirou ou foi cancelado).' }
    Send-PaginaConvite $ctx 410 ((Tc '<h1>Convite encerrado</h1><p>{0} Peça outro para quem te convidou.</p>') -f $txt); return
  }
  if ($req.HttpMethod -eq 'GET') { Send-PaginaConvite $ctx 200 (Get-CorpoFormulario $token $nomeSrv '' '' $nickTroca); return }
  if ($req.HttpMethod -ne 'POST') { Send-PaginaConvite $ctx 405 (Tc '<h1>Pedido inválido</h1>'); return }

  # Freio geral: no máximo 30 envios por minuto, de qualquer convite.
  $agora = Get-Date
  while ($janela.Count -and ($agora - $janela.Peek()).TotalSeconds -gt 60) { [void]$janela.Dequeue() }
  if ($janela.Count -ge 30) { Send-PaginaConvite $ctx 429 (Get-CorpoFormulario $token $nomeSrv (Tc 'Muitas tentativas agora. Espere um minuto.') '' $nickTroca); return }
  $janela.Enqueue($agora)

  if ($req.ContentLength64 -gt 4096) { Send-PaginaConvite $ctx 413 (Tc '<h1>Pedido grande demais</h1>'); return }
  $buf = New-Object byte[] 4096; $n = 0
  while ($n -lt 4096) { $r = $req.InputStream.Read($buf, $n, 4096 - $n); if ($r -le 0) { break }; $n += $r }
  Add-Type -AssemblyName System.Web
  $form = [Web.HttpUtility]::ParseQueryString([Text.Encoding]::UTF8.GetString($buf, 0, $n))
  $nick = ([string]$form['nick']).Trim(); $senha = [string]$form['senha']; $senha2 = [string]$form['senha2']
  $erro = Use-Convite $token $nick $senha $senha2
  if ($erro) { Send-PaginaConvite $ctx 400 (Get-CorpoFormulario $token $nomeSrv $erro $nick $nickTroca); return }
  if ($nickTroca) { Send-PaginaConvite $ctx 200 (Get-CorpoPronto $nickTroca '' $true); return }
  $end = @(Get-EnderecosServidor | Where-Object { $_.tipo -notin @('Rede local') }) | Select-Object -First 1
  Send-PaginaConvite $ctx 200 (Get-CorpoPronto $nick $(if ($end) { $end.endereco } else { Tc 'peça o endereço a quem te convidou' }))
}
