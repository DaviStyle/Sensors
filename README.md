# Project Genesis

A persistent, player-built open world on Roblox. Players claim land through 5-hour auctions, build homes and businesses, and shape a living city together.

Instead of a huge pre-made map full of NPCs, Project Genesis starts as a mostly empty city. The players are the ones who fill it: they discover plots, compete for land, build on it, open businesses, and turn the world into something new every week.

## Core ideas

- **Persistent world.** Land, buildings and progress stay after a player logs out.
- **Land economy.** A player marks an open plot with a starting offer. That opens a 5-hour window where others who come across it can outbid them. If nobody does, the claim goes through at the offered price. Location, scarcity and demand drive land value over time.
- **Flexible building.** Place ready-made structures from a catalogue, customize them, or build from scratch inside your plot's limits.
- **Player-driven economy.** Rent, businesses and services run by players, not scripted shops.
- **First or third person.** Players choose the camera they prefer.

## Roadmap

| Phase | Goal | Status |
| --- | --- | --- |
| 1. Setup | Studio, Rojo project, repo, AI tooling | Done |
| 2. Vertical slice | A small city block, spawning, movement, basic multiplayer | In progress (first block built) |
| 3. Land system | Plot discovery, land-mark claims, 5-hour timer, bidding, ownership | In progress (marking, bidding, ownership done) |
| 4. Construction MVP | Catalogue structures, placement, customization, plot limits | Planned |
| 5. Persistence | Save profiles, land, structures and currency between sessions | Planned |
| 6. Economy MVP | Test currency, purchases, one business loop, transaction history | Planned |
| 7. Social play | Friends, groups, collaboration, invites | Planned |
| 8. Inactivity rules | Warnings, grace period, review before inactive land is resold | Planned |
| 9. Test & harden | Exploit testing, data consistency, moderation, performance | Planned |
| 10. Launch | Private test, small public launch, iterate | Planned |

## The city

The city is built by code, not by hand, so it can grow block by block:

- `src/shared/CityLayout.luau` holds the measurements: street width, how big the land is, where the spawn plaza is. Change a number, press Play, and the city is rebuilt to match.
- `src/server/City/CityBuilder.luau` turns those numbers into streets, sidewalks, street lights and the land inside `Workspace.City` every time the server starts.

> **Note:** everything inside `Workspace.City` is deleted and rebuilt when the game starts. Put anything you build by hand in a different folder.

## Land and KTs

The game's money is **KAITs** ("currency associated in-game transactions"), **KTs** for short. Every new player gets **20,000 starter KTs**, which can only be spent on land.

Land is not cut into fixed plots. Each block is a grid of 10 × 10 stud squares, and players choose a rectangle of any size they like (between 30 × 30 and 100 × 100 studs for now).

- Every square has its own price in KTs. Squares along a street cost more, corners a bit more again, and squares near the spawn plaza cost more the closer they are.
- The price of an area is all of its squares added up, so bigger and better-placed land costs more.

### Buying land (the 5-hour bidding)

1. **Mark:** press **Pick land**, drag out a free area and press **Mark**. You pay its listed price, the KTs are held, and the land turns orange for 5 hours of bidding. Nobody gets a notification: other players only find out if they come across the orange land.
2. **Bid:** anyone else can click the orange land and bid at least 5% more. When someone outbids you, your KTs come straight back. A bid in the last 5 minutes pushes the end back to 5 minutes, so nobody can snipe at the last second.
3. **Owned:** when time runs out, the top bidder owns the land (it turns blue). If the first bidder lost, the game gives them **2% of the listed price** as KTs.

When you test in Studio, bidding lasts 2 minutes instead of 5 hours, and test data is kept apart from real players' data.

### Where the code is

| File | What it does |
| --- | --- |
| `src/shared/LandGrid.luau` | Squares, prices and size rules |
| `src/shared/LandClaims.luau` | Overlap checks, minimum next bid, countdown text |
| `src/server/Land/LandService.luau` | Marking, bidding and handing over land (all checked on the server) |
| `src/server/Land/ClaimVisuals.luau` | Draws claims on the ground with their labels |
| `src/server/Economy/WalletService.luau` | Each player's saved KTs |
| `src/server/Data/Store.luau` | Safe saving with Roblox DataStores |
| `src/client/LandPicker.luau` | The **Pick land** panel |
| `src/client/WalletHud.luau` | The KTs display in the corner |

All the numbers (prices, bidding time, the 2% reward, starter KTs) live in `Config.Land` in `src/shared/Config.luau`.

Land is saved under a region and block name (`Genesis-1/0_0`), so every server running a region shares the same land, ready for the world to grow into many regions.

## Tech stack

- **[Roblox Studio](https://create.roblox.com/)** and **Luau** for the game itself.
- **[Rojo](https://rojo.space/)** to keep the code in this Git repo and sync it into Studio live.
- **[Rokit](https://github.com/rojo-rbx/rokit)** to install the exact tool versions listed in `rokit.toml`.
- **[Selene](https://github.com/Kampfkarren/selene)** (linter) and **[StyLua](https://github.com/JohnnyMorganz/StyLua)** (formatter) to keep code clean and consistent.

## Project layout

```
.
├── default.project.json   How Rojo maps folders in this repo to places in Studio
├── rokit.toml             Pinned versions of Rojo, Selene and StyLua
├── selene.toml            Linter settings
├── stylua.toml            Formatter settings
└── src
    ├── server/            Server-only code   -> ServerScriptService.Server
    ├── client/            Code on each player's device -> StarterPlayer.StarterPlayerScripts.Client
    └── shared/            Code used by both  -> ReplicatedStorage.Shared
```

File names tell Rojo what kind of script to make in Studio:

| File name | Becomes in Studio |
| --- | --- |
| `Something.server.luau` | `Script` (runs on the server) |
| `Something.client.luau` | `LocalScript` (runs on the player's device) |
| `Something.luau` | `ModuleScript` (code other scripts `require`) |

Rojo only manages the folders listed above. Anything you build by hand in Studio, such as parts in `Workspace`, is left alone, so the map can be built in Studio while the code lives here.

## Getting started

These steps are for Windows. You only need to do steps 1 to 4 once.

### 1. Install the tools you need

1. **Roblox Studio**: download it from [create.roblox.com](https://create.roblox.com/) and sign in.
2. **Git**: download it from [git-scm.com](https://git-scm.com/download/win) and install with the default options.
3. **Visual Studio Code** (the code editor): download it from [code.visualstudio.com](https://code.visualstudio.com/).

### 2. Download this project

Open **PowerShell** (press the Windows key, type `PowerShell`, press Enter) and run:

```powershell
cd $HOME\Documents
git clone https://github.com/DaviStyle/Sensors.git
cd Sensors
```

### 3. Install Rokit, then Rojo and the other tools

Rokit is a small program that installs the right version of Rojo for this project.

1. Go to the [Rokit releases page](https://github.com/rojo-rbx/rokit/releases/latest) and download the file ending in `windows-x86_64.zip`.
2. Unzip it, then double-click `rokit.exe` once. It installs itself and closes.
3. **Close PowerShell and open a new one** so it can find Rokit, then go back to the project folder and install the tools:

```powershell
cd $HOME\Documents\Sensors
rokit install
```

Check that it worked. This should print a version number starting with `7.`:

```powershell
rojo --version
```

### 4. Install the Rojo plugin in Studio

Run this once. It copies the Rojo plugin into Studio's plugin folder:

```powershell
rojo plugin install
```

Restart Roblox Studio. You should now see a **Rojo** button in the **Plugins** tab.

### 5. Sync the code into Studio (every time you work)

1. Open Studio and open the Project Genesis place (or create a new **Baseplate** place for testing).
2. In PowerShell, from the project folder, start the Rojo server and leave this window open:

   ```powershell
   rojo serve
   ```

3. In Studio, go to **Plugins**, click **Rojo**, then click **Connect**.
4. Press **Play**. In the **Output** window (View, then Output) you should see:

   ```
   [Project Genesis] Server started (v0.1.0)
   [Project Genesis] Client started for <your name>
   ```

While `rojo serve` is running, any change you save to a file in `src/` shows up in Studio in about a second. When you are done, click **Disconnect** in the Rojo panel and press `Ctrl+C` in PowerShell.

> **Important:** Rojo syncs one way, from the files into Studio. Make code changes in the files in `src/`, not in Studio's script editor, or Rojo will overwrite them the next time it syncs. Remember to save the place in Studio (`File`, then `Save to Roblox`) to keep anything you built by hand.

### 6. (Optional) Set up VS Code

Open the project folder in VS Code (`File`, then `Open Folder`). VS Code will suggest the extensions in `.vscode/extensions.json`; click **Install All**. They add Luau autocomplete, error highlighting, and format-on-save.

## Checking code quality

From the project folder:

```powershell
selene src      # find likely bugs and bad patterns
stylua src      # auto-format every file
```

## Building a place file without Studio

```powershell
rojo build -o ProjectGenesis.rbxl
```

This creates a place file with all the code in it, which you can open in Studio. Built files are ignored by Git.

## Author

David
