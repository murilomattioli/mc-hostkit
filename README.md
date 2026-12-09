English · [Português (Brasil)](README.pt-BR.md)

# MC HostKit

Host a Minecraft Java Edition server for friends from your own Windows PC, managed from a web panel (the **Central**). It is an add-on for [MC SplitKit](https://github.com/murilomattioli/mc-splitkit).

> Private work in progress. A standalone installer app is planned.

## Features

- **Servidor** (Server): installs and updates a Fabric dedicated server with the required mods, starts and stops it, and opens it to the internet through [playit.gg](https://playit.gg).
- **Convites** (Invites): one-click invite links through a Cloudflare quick tunnel, with a fallback to localhost.run.
- **Mundos** (Worlds): lists every world, shows which one the server opens, switches it and makes backups.
- **Galeria** (Gallery): sends builds to the game.

## Requirements

- Windows 10 or 11.
- [MC SplitKit](https://github.com/murilomattioli/mc-splitkit) installed. The Central uses its `tools/common.ps1`, `tools/mover-saves.ps1`, `tools/silencio.vbs` and `assets/fonts`.

## Installation

1. Copy the `central` and `tools` folders of this repository over the MC SplitKit folder.
2. Open the MC SplitKit panel. The **Central** button appears in it.

## Layout

| Path | What it is |
| --- | --- |
| `tools/central.ps1` | Local web server of the Central (`http://localhost:25580`). |
| `tools/servidor.ps1` | Dedicated server: install, mods, start and stop. |
| `tools/playit.ps1` | playit.gg tunnel. |
| `tools/convites.ps1` | Invite links and tunnel. |
| `tools/construcoes.ps1` | Builds sent from the gallery. |
| `central/` | Pages and shared UI of the Central. |

Secrets (playit key, invite tokens, login token) are stored in the kit data folder, never in this repository.
