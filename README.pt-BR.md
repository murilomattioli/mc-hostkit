[English](README.md) · Português (Brasil)

<p align="center"><img src="docs/img/mchostkit-logo.svg" alt="Logo do MCHostKit" width="128"></p>

# MCHostKit

Hospede um servidor de Minecraft Java Edition para os amigos no seu próprio PC com Windows. Tudo fica num painel só, a **Central**: ligar o servidor, convidar pessoas, escolher o mundo e fazer backups.

![Central do MCHostKit, aba Servidor](docs/img/hostkit-servidor.png)

> Projeto privado em andamento.

## Índice

- [Recursos](#recursos)
- [Requisitos](#requisitos)
- [Instalação](#instalação)
- [A Central](#a-central)
- [Convidar amigos](#convidar-amigos)
- [Como o app é montado](#como-o-app-é-montado)
- [Desenvolvimento](#desenvolvimento)
- [Solução de problemas](#solução-de-problemas)
- [Aspectos legais e licença](#aspectos-legais-e-licença)

## Recursos

- Instala um servidor dedicado Fabric com os mods necessários e confere cada arquivo baixado.
- Liga, reinicia e desliga o servidor sem janela de console. Fechar a Central não desliga o servidor.
- Abre o servidor para a internet pelo [playit.gg](https://playit.gg), sem mexer no roteador.
- Links de convite: o amigo escolhe o nick e uma senha numa página, e já entra na lista do servidor.
- Lista todos os mundos do PC, mostra qual o servidor abre e troca o mundo com um clique.
- Backups de mundos, guardados na pasta de dados do kit.
- Galeria com milhares de construções, com links para baixar.
- Funciona no celular: a Central se ajusta a telas estreitas.

## Requisitos

- Windows 10 ou 11.
- Minecraft Java Edition instalado neste PC (launcher oficial ou outro launcher que use a pasta padrão do jogo). O servidor usa o Java que vem com o jogo.

## Instalação

1. Baixe o `MCHostKit_<versão>_x64-setup.exe` mais recente.
2. Rode o instalador. Ele instala só para o seu usuário e não pede administrador.
3. Abra o **MCHostKit** pelo Menu Iniciar. A Central aparece na janela do app.

### Atualizações

Quando sai uma versão nova, aparece um botão verde **Atualizar para vX** no topo da Central. Clique nele para baixar e instalar a versão nova; o app fecha e abre de novo sozinho, e o servidor do Minecraft continua ligado. Versões anteriores à 0.1.2 não têm esse botão: instale a versão nova uma vez pelo instalador.

## A Central

### Servidor

O dia a dia fica no topo: estado do servidor, jogadores online, tempo ligado, memória e o endereço para os amigos, com botões para copiar o endereço e um convite pronto para o Discord.

| Bloco | O que faz |
| --- | --- |
| **Jogadores** | Só entra quem está nesta lista. A coroa verde marca quem é admin e pode usar comandos. O envelope cria um link de convite. A chave cria um link de senha nova para aquele jogador. |
| **Console** | Mostra o que o servidor escreve e manda comandos, como `time set day`. |
| **Mundo** | Mundo atual, backup e a pasta do mundo. **Trocar de mundo** fica recolhido. |
| **Configurações** | Nome na lista, número de jogadores, memória, quantos backups guardar e as regras. |
| **Como os amigos entram** | Liga o endereço público. **Domínio próprio** e **Outros endereços** ficam recolhidos. |

No celular, os blocos ficam um embaixo do outro:

<img src="docs/img/hostkit-servidor-celular.png" alt="Aba Servidor no celular" width="300">

### Mundos

Todos os mundos do PC num lugar só, com busca, ordem e filtro por perfil. O mundo que o servidor abre aparece com **Aplicado no servidor**. **Usar no servidor** copia outro mundo para o servidor, e o original continua onde estava.

![Aba Mundos](docs/img/hostkit-mundos.png)

### Galeria

Links para milhares de construções publicadas em outros sites, com filtros por tipo e tamanho. Você baixa cada arquivo no site original.

![Aba Galeria](docs/img/hostkit-galeria.png)

## Convidar amigos

1. Em **Jogadores**, clique no envelope para criar um convite e copie o link.
2. Mande o link para o amigo. Ele abre a página, escolhe o nick e uma senha.
3. Pronto: o amigo já está na lista e vê o endereço do servidor e os passos para entrar.

<img src="docs/img/hostkit-convite.png" alt="Página de convite" width="300">

Cada convite vale uma vez só, por 7 dias. O link usa um túnel rápido da Cloudflare. Se a Cloudflare recusar, o kit usa o localhost.run.

## Como o app é montado

```mermaid
flowchart LR
  A["App MCHostKit<br>(Tauri, Rust)"] -->|inicia| B["Central<br>tools/central.ps1"]
  A -->|mostra| C["Páginas<br>central/*.html"]
  B --> D["Servidor Fabric<br>(javaw)"]
  B --> E["playit.gg"]
  B --> F["Túnel dos convites"]
```

- O app é feito com [Tauri 2](https://v2.tauri.app/): uma janela leve com o WebView2 do Windows, e o instalador tem cerca de 1 MB.
- Por enquanto, a lógica continua nos scripts PowerShell, que vão junto no instalador. A ideia é passá-la para Rust aos poucos.
- Segredos (chave do playit, tokens de convite, token de login da Central) ficam na pasta de dados do kit, nunca neste repositório.

| Caminho | O que é |
| --- | --- |
| `app/` | App Tauri: janela, tela de carregamento e instalador. |
| `tools/central.ps1` | Servidor web local da Central (`http://localhost:25580`). |
| `tools/servidor.ps1` | Servidor dedicado: instalação, mods, ligar e desligar. |
| `tools/playit.ps1` | Túnel do playit.gg. |
| `tools/convites.ps1` | Links e página de convite. |
| `tools/common.ps1`, `tools/mover-saves.ps1` | Funções compartilhadas, copiadas do [MC SplitKit](https://github.com/murilomattioli/mc-splitkit). |
| `central/` | Páginas e interface compartilhada da Central. |

## Desenvolvimento

Precisa de [Rust](https://rustup.rs/), [Node.js](https://nodejs.org/) e das ferramentas de C++ do Visual Studio (Build Tools).

```powershell
cd app
npm install
npm run dev      # abre o app em modo de desenvolvimento
npm run build    # gera o instalador em app\src-tauri\target\release\bundle\nsis
```

## Solução de problemas

<details>
<summary>O app mostra "A Central não abriu"</summary>

O texto vermelho mostra o motivo. Feche o app e abra de novo. Se o erro continuar, confira se outro programa usa a porta `25580`.

</details>

<details>
<summary>O amigo não consegue entrar</summary>

1. Confira se o servidor está **Ligado** e se **Público** está **no ar**.
2. Confira se o amigo está na lista de **Jogadores**.
3. Confira se o amigo usa a mesma versão do Minecraft que o servidor.

</details>

<details>
<summary>Um amigo perdeu a senha</summary>

1. Em **Jogadores**, clique na chave ao lado do nome do amigo e copie o link.
2. Mande o link para o amigo. Ele abre a página e escolhe uma senha nova.
3. A senha antiga para de valer. O link vale uma vez só, por 7 dias.

</details>

<details>
<summary>O link de convite não abre</summary>

A Central só mostra o link depois que ele abre pela internet, o que pode levar até um minuto. A Cloudflare limita quantos links novos dá para criar em pouco tempo. Espere alguns minutos antes de tentar de novo: tentar várias vezes seguidas faz o bloqueio durar mais.

</details>

## Aspectos legais e licença

O código do app está sob a [Licença MIT](LICENSE). Você pode usar, alterar e compartilhar, desde que mantenha o aviso da licença.

> NÃO É UM PRODUTO OFICIAL DO MINECRAFT. NÃO É APROVADO PELA MOJANG OU PELA MICROSOFT NEM ASSOCIADO A ELAS.

Minecraft é uma marca da Mojang Synergies AB. "MC" é usado só para dizer com o que o app funciona.

Outros nomes citados no app e neste arquivo, como Radmin VPN, playit.gg, Cloudflare e Discord, são dos seus donos. Eles aparecem só para dizer com o que o app funciona, e nenhuma dessas empresas fez, aprovou ou dá suporte ao app. O app não inclui nem instala o Radmin VPN: ele só mostra o endereço do Radmin quando o programa já está no seu PC.

### O jogo, o servidor e as contas

- O app não inclui o Minecraft. Para criar o servidor, ele baixa o [inicializador de servidor do Fabric](https://fabricmc.net/use/server/), que pega os arquivos do servidor na Mojang, no seu PC.
- O servidor só liga depois que você aceita o [EULA do Minecraft](https://aka.ms/MinecraftEULA) na Central.
- Cada jogador precisa da própria licença do [Minecraft Java Edition](https://www.minecraft.net/pt-br/store/minecraft-java-bedrock-edition-pc). O app não cria, não confere e não gerencia contas.
- O servidor aceita perfis sem login da Microsoft para amigos que usam outros launchers. Só entra quem está na lista, e cada um entra com senha ([EasyAuth](https://modrinth.com/mod/easyauth)).
- Você é responsável pelo servidor, por quem convida e por seguir o [EULA do Minecraft](https://www.minecraft.net/pt-br/eula) e as [Diretrizes de uso do Minecraft](https://www.minecraft.net/pt-br/usage-guidelines). Não cobre pelo acesso ao jogo.

### Galeria

- A Galeria é uma lista de links para construções publicadas em outros sites. As construções são dos autores e continuam nesses sites.
- Você baixa cada arquivo no site original.
- Confira a licença de cada construção antes de compartilhar ou publicar.

### Seus dados

- Tudo fica no seu PC: lista de jogadores, senhas (guardadas pelo EasyAuth no servidor), mundos, backups e configurações.
- O app não envia nada para os desenvolvedores.
- Os convites e o endereço público usam serviços de terceiros ([playit.gg](https://playit.gg), [Cloudflare](https://www.cloudflare.com/pt-br/) e [localhost.run](https://localhost.run)). Os termos deles valem enquanto estão em uso.

### Programas de terceiros

<details>
<summary>Lista de projetos de terceiros</summary>

| Projeto | Como o app usa | Licença |
| --- | --- | --- |
| Inicializador de servidor do [Fabric](https://fabricmc.net/) | Baixado do fabricmc.net | Apache-2.0 |
| [Fabric API](https://modrinth.com/mod/fabric-api) | Baixado do Modrinth | Apache-2.0 |
| [EasyAuth](https://modrinth.com/mod/easyauth) | Baixado do Modrinth | MIT |
| [playit agent](https://github.com/playit-cloud/playit-agent) | Baixado do GitHub | BSD-2-Clause |
| [cloudflared](https://github.com/cloudflare/cloudflared) | Baixado do GitHub | Apache-2.0 |
| [Tauri](https://tauri.app/) | Janela do app e instalador | MIT ou Apache-2.0 |
| [Monocraft](https://github.com/IdreesInc/Monocraft) | Fonte da Central, incluída em `assets/fonts` | SIL Open Font License 1.1 ([texto](assets/fonts/Monocraft-OFL.txt)) |

</details>
