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

## Recursos

- Instala um servidor dedicado Fabric com os mods necessários e confere cada arquivo baixado.
- Liga, reinicia e desliga o servidor sem janela de console. Fechar a Central não desliga o servidor.
- Abre o servidor para a internet pelo [playit.gg](https://playit.gg), sem mexer no roteador.
- Links de convite: o amigo escolhe o nick e uma senha numa página, e já entra na lista do servidor.
- Lista todos os mundos do PC, mostra qual o servidor abre e troca o mundo com um clique.
- Backups de mundos, guardados na pasta de dados do kit.
- Galeria com milhares de construções para mandar direto para o jogo.
- Funciona no celular: a Central se ajusta a telas estreitas.

## Requisitos

- Windows 10 ou 11.
- Minecraft Java Edition instalado neste PC (launcher oficial ou outro launcher que use a pasta padrão do jogo). O servidor usa o Java que vem com o jogo.

## Instalação

1. Baixe o `MCHostKit_<versão>_x64-setup.exe` mais recente.
2. Rode o instalador. Ele instala só para o seu usuário e não pede administrador.
3. Abra o **MCHostKit** pelo Menu Iniciar. A Central aparece na janela do app.

## A Central

### Servidor

O dia a dia fica no topo: estado do servidor, jogadores online, tempo ligado, memória e o endereço para os amigos, com botões para copiar o endereço e um convite pronto para o Discord.

| Bloco | O que faz |
| --- | --- |
| **Jogadores** | Só entra quem está nesta lista. A coroa verde marca quem é admin e pode usar comandos. O envelope cria um link de convite. |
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

Milhares de construções de sites públicos, com filtros por tipo e tamanho. **Adicionar ao jogo** guarda a construção no menu **Construções** do mod, para usar no jogo. Você escolhe a pasta e as tags antes.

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
| `tools/construcoes.ps1` | Construções mandadas pela galeria. |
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
<summary>O link de convite não abre</summary>

A Cloudflare limita quantos links novos dá para criar em pouco tempo. Espere alguns minutos antes de tentar de novo: tentar várias vezes seguidas faz o bloqueio durar mais.

</details>
