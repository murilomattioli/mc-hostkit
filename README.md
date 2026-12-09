English · [Português (Brasil)](README.pt-BR.md)

<p align="center"><img src="docs/img/mchostkit-logo.svg" alt="MCHostKit logo" width="128"></p>

# MCHostKit

Host a Minecraft Java Edition server for your friends on your own Windows PC. Everything is in one panel, the **Central**: start the server, invite people, choose the world and make backups.

![MCHostKit Central, Server tab](docs/img/hostkit-servidor.png)

> Private work in progress.

## Contents

- [Features](#features)
- [Requirements](#requirements)
- [Installation](#installation)
- [The Central](#the-central)
- [Invite friends](#invite-friends)
- [How the app is built](#how-the-app-is-built)
- [Development](#development)
- [Troubleshooting](#troubleshooting)

## Features

- Installs a Fabric dedicated server with the required mods and checks every downloaded file.
- Starts, restarts and stops the server without a console window. Closing the Central does not stop the server.
- Opens the server to the internet through [playit.gg](https://playit.gg), with no router setup.
- Invite links: your friend picks a nick and a password on a web page and is added to the server list.
- Lists every world on the PC, shows which one the server opens and switches it with one click.
- World backups, stored in the kit data folder.
- A gallery with thousands of builds to send straight to the game.
- Works on phones: the Central adapts to narrow screens.

> The app is in Portuguese for now. This README uses the English meaning of each label.

## Requirements

- Windows 10 or 11.
- Minecraft Java Edition installed on this PC (official launcher or another launcher that uses the standard game folder). The server uses the Java runtime that comes with the game.

## Installation

1. Download the latest `MCHostKit_<version>_x64-setup.exe`.
2. Run the installer. It installs for your user only and does not ask for administrator rights.
3. Open **MCHostKit** from the Start menu. The Central opens in the app window.

## The Central

### Server

Daily use is at the top: server state, players online, uptime, memory and the address for your friends, with buttons to copy the address and a ready-made Discord invite.

| Block | What it does |
| --- | --- |
| **Players** | Only players on this list can join. The green crown marks admins, who can use commands. The envelope creates an invite link. |
| **Console** | Shows the server output and sends commands such as `time set day`. |
| **World** | Current world, backup and the world folder. **Switch world** is collapsed. |
| **Settings** | Server list name, player limit, memory, how many backups to keep and the rules. |
| **How friends join** | Turns the public address on. **Own domain** and **Other addresses** are collapsed. |

On a phone, the blocks stack in one column:

<img src="docs/img/hostkit-servidor-celular.png" alt="Server tab on a phone" width="300">

### Worlds

All the worlds on the PC in one place, with search, sorting and a filter by profile. The world the server opens shows **Applied on the server**. **Use on the server** copies another world to the server and keeps the original where it was.

![Worlds tab](docs/img/hostkit-mundos.png)

### Gallery

Thousands of builds from public sites, with filters by type and size. **Add to the game** saves the build in the mod's **Builds** menu, ready to use in the game. You choose the folder and the tags first.

![Gallery tab](docs/img/hostkit-galeria.png)

## Invite friends

1. In **Players**, click the envelope to create an invite and copy the link.
2. Send the link to your friend. They open the page and pick a nick and a password.
3. Done: your friend is on the list and sees the server address and the steps to join.

<img src="docs/img/hostkit-convite.png" alt="Invite page" width="300">

Each invite works once, for 7 days. The link uses a Cloudflare quick tunnel. If Cloudflare refuses, the kit uses localhost.run.

## How the app is built

```mermaid
flowchart LR
  A["MCHostKit app<br>(Tauri, Rust)"] -->|starts| B["Central<br>tools/central.ps1"]
  A -->|shows| C["Pages<br>central/*.html"]
  B --> D["Fabric server<br>(javaw)"]
  B --> E["playit.gg"]
  B --> F["Invite tunnel"]
```

- The app uses [Tauri 2](https://v2.tauri.app/): a light window on the Windows WebView2, with an installer of about 1 MB.
- For now, the logic stays in the PowerShell scripts, which ship inside the installer. The plan is to move it to Rust step by step.
- Secrets (playit key, invite tokens, Central login token) are stored in the kit data folder, never in this repository.

| Path | What it is |
| --- | --- |
| `app/` | Tauri app: window, loading screen and installer. |
| `tools/central.ps1` | Local web server of the Central (`http://localhost:25580`). |
| `tools/servidor.ps1` | Dedicated server: install, mods, start and stop. |
| `tools/playit.ps1` | playit.gg tunnel. |
| `tools/convites.ps1` | Invite links and invite page. |
| `tools/construcoes.ps1` | Builds sent from the gallery. |
| `tools/common.ps1`, `tools/mover-saves.ps1` | Shared functions, copied from [MC SplitKit](https://github.com/murilomattioli/mc-splitkit). |
| `central/` | Pages and shared UI of the Central. |

## Development

You need [Rust](https://rustup.rs/), [Node.js](https://nodejs.org/) and the Visual Studio C++ Build Tools.

```powershell
cd app
npm install
npm run dev      # opens the app in development mode
npm run build    # builds the installer in app\src-tauri\target\release\bundle\nsis
```

## Troubleshooting

<details>
<summary>The app says the Central did not open</summary>

The red text shows the reason. Close the app and open it again. If the error stays, check whether another program uses port `25580`.

</details>

<details>
<summary>A friend cannot join</summary>

1. Check that the server is **On** and that **Public** is **online**.
2. Check that your friend is on the **Players** list.
3. Check that your friend uses the same Minecraft version as the server.

</details>

<details>
<summary>The invite link does not open</summary>

Cloudflare limits how many new links you can create in a short time. Wait a few minutes before you try again: many attempts in a row make the block last longer.

</details>
