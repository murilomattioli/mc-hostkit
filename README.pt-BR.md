[English](README.md) · Português (Brasil)

# MC HostKit

Hospede um servidor de Minecraft Java Edition para os amigos no seu próprio PC com Windows, gerenciado por um painel web (a **Central**). É um complemento do [MC SplitKit](https://github.com/murilomattioli/mc-splitkit).

> Projeto privado em andamento. Está previsto um app instalador próprio.

## Recursos

- **Servidor**: instala e atualiza um servidor dedicado Fabric com os mods necessários, liga e desliga, e abre para a internet pelo [playit.gg](https://playit.gg).
- **Convites**: links de convite com um clique por um túnel rápido da Cloudflare, com reserva no localhost.run.
- **Mundos**: lista todos os mundos, mostra qual o servidor abre, troca o mundo e faz backups.
- **Galeria**: manda construções para o jogo.

## Requisitos

- Windows 10 ou 11.
- [MC SplitKit](https://github.com/murilomattioli/mc-splitkit) instalado. A Central usa os arquivos `tools/common.ps1`, `tools/mover-saves.ps1`, `tools/silencio.vbs` e `assets/fonts` dele.

## Instalação

1. Copie as pastas `central` e `tools` deste repositório por cima da pasta do MC SplitKit.
2. Abra o painel do MC SplitKit. O botão **Central** aparece nele.

## Estrutura

| Caminho | O que é |
| --- | --- |
| `tools/central.ps1` | Servidor web local da Central (`http://localhost:25580`). |
| `tools/servidor.ps1` | Servidor dedicado: instalação, mods, ligar e desligar. |
| `tools/playit.ps1` | Túnel do playit.gg. |
| `tools/convites.ps1` | Links de convite e túnel. |
| `tools/construcoes.ps1` | Construções mandadas pela galeria. |
| `central/` | Páginas e interface compartilhada da Central. |

Segredos (chave do playit, tokens de convite, token de login) ficam na pasta de dados do kit, nunca neste repositório.
