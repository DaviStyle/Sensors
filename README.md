# Build Your World: Land & Farms

_Code name: Project Genesis._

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
| 3. Land system | Plot discovery, land-mark claims, 5-hour timer, bidding, ownership | Done (marking, bidding, ownership, 2% choice) |
| 4. Construction MVP | Catalogue structures, placement, customization, plot limits | In progress (buildings, roads, colours, scratch pieces, saved designs done) |
| 5. Persistence | Save profiles, land, structures and currency between sessions | Planned |
| 6. Economy MVP | Test currency, purchases, one business loop, transaction history | In progress (businesses with prices, visitors and collecting done) |
| 7. Social play | Friends, groups, collaboration, invites | Planned |
| 8. Inactivity rules | Warnings, grace period, review before inactive land is resold | Planned |
| 9. Test & harden | Exploit testing, data consistency, moderation, performance | Planned |
| 10. Launch | Private test, small public launch, iterate | Planned |

## The city

The world is built by code, not by hand. Players spawn in a plaza in the middle with a ring road around it. **Everything else is one big joined stretch of land for sale** (about 5,000 × 5,000 studs, a minute's drive across), with no streets cutting it up: players buy as much as they like and design their own roads. Only the plaza and its ring road can't be bought. A highway runs all the way round the outside of the land, and a wall past it stops anyone driving or falling off the edge. The map size is `CityLayout.AREAS`.

- `src/shared/CityLayout.luau` holds the measurements: how big the world is (`AREAS`), the plaza and its road. Change a number, press Play, and the world is rebuilt to match.
- `src/server/City/CityBuilder.luau` turns those numbers into the plaza, the ring road, street lights and the land inside `Workspace.City` every time the server starts.

> **Note:** everything inside `Workspace.City` is deleted and rebuilt when the game starts. Put anything you build by hand in a different folder.

## The screen

One small **Menu** button sits at the bottom middle. It opens a list of every tool: **Buy land**, **Build** (once you own land), **Businesses** and **My land** (who can come in, spots and offers). Only one tool is open at a time; its panel opens on the right and the Menu button turns into **Close**, so nothing overlaps. On small screens (phones, or a small Studio window) everything shrinks to fit. The layout lives in `src/client/Hud.luau`.

## Day and night

The sun moves across the sky: a full day takes 20 real minutes (14 of daytime, 6 of night). In the evening the street lamps, building lamps and street light pieces switch on, and they go off in the morning. To make another lamp do this, give its part the tag `NightLight`. The timings are in `Config.DayNight`.

The spawn plaza has benches you can sit on and trees in flower planters.

## Earning KTs

Open the menu and press **Earn KTs**:

- **Daily reward:** take free KTs once a day. Come back the next day for more: 200 KTs on day 1, rising to 1,000 KTs on day 7 and every day after. Miss a day and it starts again at day 1. A pop-up reminds you when it's ready.
- **Delivery jobs:** press **Start a delivery** and a yellow beacon appears somewhere on the land. Get there before the time runs out (walk, or take your car) to earn 80 to 340 KTs, more for further trips. There's a short wait between jobs.

All the amounts are in `Config.Earn`. They're kept small next to land prices, so land stays valuable and the Robux packs are still worth buying.

## Avatar store

Open the menu and press **Avatar store**:

- **Outfit:** pick a shirt colour and a trousers colour, then press **Put on this outfit** (100 KTs). **My own clothes** puts your normal Roblox outfit back for free.
- **Hats:** a cap, shades, headphones, a top hat and a crown, from 500 to 5,000 KTs. Buy a hat once and it's yours: wear it or take it off whenever you like.

Your look is saved and comes back every time you join. Prices are in `Config.Avatar`, and the hats are built in `Shared/AvatarItems`. Starter KTs can't be spent here (they're for land).

## Buying KTs with Robux

Open the menu and press **Get KTs** to buy a pack of KTs with Robux. Roblox takes the payment and the game adds the KTs to your wallet; a purchase is never paid out twice. Bought KTs are normal KTs, so they can be spent on anything.

The packs are listed in `Config.KTShop.PACKS`. Each one needs a **developer product with exactly the same name** (for example `5,000 KTs`) in the Creator Dashboard under the game's Monetization > Developer Products. The game finds them by name when a server starts, and the price players see is the one set there. A pack with no matching product simply isn't shown.

## Redeem codes (for creators)

Open the menu and press **Redeem code**, type a code from a creator's video and get free KTs. Each code works once per player.

Codes live in `Config.Codes.LIST` in `src/shared/Config.luau`. To give a creator their own code, copy a line and set the code, the KTs and the creator's name, for example `{ code = "REPPO", kts = 2000, creator = "REPPO", active = true }`. Set `active = false` to end a code. `creator = false` makes a plain gift code (like the launch code `GENESIS`).

The first creator code a player uses becomes their creator code, and every Robux purchase they make after that is counted for it, per month. The game's owner (and anyone testing in Studio) sees each code's numbers at the bottom of the **Redeem code** panel: players who used it, players who signed up with it, and Robux spent this month and in total. That's what a creator's revenue share is worked out from. The numbers are saved in the `CodeStats_v1` store (`src/server/Economy/CodeService.luau`).

## Vehicles

Open the menu and press **Vehicles** to take out a **car** or a **bike** in the colour you like. It appears next to you. Walk up to it and press **E** to drive (W A S D or the arrow keys), and **Space** to get out. Only you can drive your vehicle, but a friend can press E on your car to ride in the passenger seat. You can have one vehicle out at a time; taking out another puts the old one away. Vehicles are free for now and go away when you leave. The speeds live in `Config.Vehicles`.

**Planes:** take out a plane from the same menu (it needs an open spot, so walk onto the land first). Press **E** to get in, hold **W** to speed up, and once you're going fast enough press **R** (or the **Up** button) to take off. **F** (or **Down**) dives, **A/D** turn and the plane leans into the turn, and **S** slows down. Fly too slowly and it sinks gently back to the ground. Get out on the ground with **Space**; jumping out in the air puts the plane away. Planes can't fly past the highway at the edge of the map. Their numbers are in `Config.Vehicles.Plane`.

## Land and KTs

The game's money is **KAITs** ("currency associated in-game transactions"), **KTs** for short. Every new player gets **20,000 starter KTs**, which can only be spent on land.

Land is not cut into fixed plots. All the land is one grid of 10 × 10 stud squares, and players choose a rectangle of any size they like (from 30 × 30 up to 600 × 600 studs in one go, and they can buy more right next to it). When **Buy land** is open, the price map shows near you and follows you as you walk. Standing on land nobody owns shows a small **Free land here · Buy it** button.

- Every square has its own price in KTs. Squares facing the ring road cost more, and squares near the spawn plaza cost more the closer they are.
- The price of an area is all of its squares added up, so bigger and better-placed land costs more.

### Buying land (the 5-hour bidding)

1. **Mark:** open the menu, press **Buy land**, drag out a free area and press **Mark**. You pay its listed price, the KTs are held, and the land turns orange for 5 hours of bidding. Nobody gets a notification: other players only find out if they come across the orange land.
2. **Bid:** anyone else can click the orange land and bid at least 5% more. When someone outbids you, your KTs come straight back. A bid in the last 5 minutes pushes the end back to 5 minutes, so nobody can snipe at the last second.
3. **Owned:** when time runs out, the top bidder owns the land (it turns blue).
4. **The 2% reward:** if the first bidder lost, the game owes them **2% of the listed price** (the price before any bidding). A pop-up lets them choose:
   - **Take the KTs**, paid by the game, or
   - **Ask for a 2% share** of the land. The owner gets a pop-up to accept or refuse. If they refuse, or don't answer within a day, the game pays the KTs instead, so the first bidder never ends up with nothing. Accepted shares show on the land's label.

When you test in Studio, bidding lasts 2 minutes instead of 5 hours, the owner has 1 minute to answer a share request, and test data is kept apart from real players' data.

### Who can come onto your land

Once you own land, press **My land** to choose one of three levels for each piece of land you own:

- **Open** (the default): anyone can walk in and use everything.
- **Visit only:** anyone can walk around, but only you and your guests can go into buildings, climb onto them or use things there.
- **Private:** a see-through red wall keeps everyone else out. When someone walks up to it they can press **Ask to enter**.

When someone asks, and you're in the same server, you get a pop-up with three answers:

- **Just this visit:** they can come in until they leave the game.
- **Always:** they go on your saved guest list.
- **Refuse:** they stay out.

On **Visit only** land, a visitor who is stopped at a building gets a button to ask for that one building ("Ask Davi to go into the Small house"). Answering **Always** gives them a building pass for just that building. Everything you build from scratch pieces counts as one building, "your custom builds".

The same panel shows your guest list (you can also add someone by typing their Roblox username) and your building passes, each with a **Remove** button. People with a 2% share of your land always count as guests.

### Selling a spot of your land

You can sell part of your land to another player. In **My land**, type a price, press **Mark a spot** and drag over an empty area of your land. A yellow outline and a "SPOT FOR SALE" sign appear. A buyer walks onto the sign and presses **Buy**.

- The sale is between the two of you: you set the price and get all of it. The game takes nothing.
- The buyer owns the spot for good. Only they can go into it (not even you), and they can build there or run a business there.
- The buyer can open their spot to everyone (handy for a shop) or keep it private, in their own **My land** panel.
- You can cancel a spot until someone buys it. You can't build on a spot you're selling or have sold.

### Offering to buy someone's land

Stand on (or next to) land someone else owns and press **Offer to buy this land**. Type your price and press **Send offer**.

- Your KTs are held while the offer is open, so the owner can accept even when you're offline. You get them back if the owner says no, or if you press **Take back** in your **My land** panel. A new offer replaces your old one.
- The owner sees offers in their **My land** panel, highest first, with **Accept** (press it twice to be sure) and **No**.
- The deal is only between the two of you: the owner gets the full price and the game takes nothing.
- When an offer is accepted, the land and everything the owner built on it go to the buyer. Spots already sold stay with their owners, spots still for sale are taken down, the guest list and passes are cleared, the land goes back to Open, and everyone else's offers are paid back.

### Where the code is

| File | What it does |
| --- | --- |
| `src/shared/LandGrid.luau` | Squares, prices and size rules |
| `src/shared/LandClaims.luau` | Overlap checks, minimum next bid, countdown text |
| `src/server/Land/LandService.luau` | Marking, bidding and handing over land (all checked on the server) |
| `src/server/Land/ClaimVisuals.luau` | Draws claims on the ground with their labels |
| `src/shared/LandAccessRules.luau` | The Open / Visit only / Private rules |
| `src/server/Land/LandAccess.luau` | Keeps people out of land they aren't allowed on, and handles asking to enter |
| `src/client/LandAccessUI.luau` | The **My land** panel, private walls and the ask/allow pop-ups |
| `src/server/Economy/WalletService.luau` | Each player's saved KTs |
| `src/server/Economy/CodeService.luau` | Redeem codes and creator code numbers |
| `src/server/Data/Store.luau` | Safe saving with Roblox DataStores |
| `src/client/LandPicker.luau` | The **Buy land** panel and the "Free land here" button |
| `src/client/RewardPrompt.luau` | The 2% reward pop-up |
| `src/client/WalletHud.luau` | The KTs display in the corner |
| `src/client/Hud.luau` | The shared toolbar, where panels open, and shrinking the screen to fit |

All the numbers (prices, bidding time, the 2% reward, starter KTs) live in `Config.Land` in `src/shared/Config.luau`.

Land is saved under a region and block name (`Genesis-1/open-2`; `open-1` was the old, smaller map), so every server running a region shares the same land, ready for the world to grow into many regions.

## Building

Once you own land, **Build** appears in the menu. Each item shows as a card with a little 3D picture. There are five tabs:

- **Buildings:** ready-made house (30 × 30), mansion (40 × 40), shop, apartment block, glass office tower, tree and paving. They come with windows, lamps and gardens, in bright colours you can change, and you can walk inside them through the front door: each has a wooden floor, a ceiling light and furniture.
- **Roads:** road squares (they join up when placed side by side), zebra crossings, sidewalks, street lights, fences and benches.
- **Business:** a ticket booth, shop counter or laptop workbench starts a business (see [Businesses](#businesses)). Rides (Ferris wheel, carousel, slide) make an amusement park better.
- **Scratch:** basic pieces (block, wall, window, floor, pillar, roof slope) for your own designs. Point at the ground or at another piece and click to stack them, up to 80 studs high.
- **Designs:** your own templates. Type a name, press **+ Save an area** and drag over scratch pieces you built to save them as a design. Pick a saved design to place a copy anywhere on land you own, turned any way you like (press **R**). With **Remove** on, clicking a design in the list deletes it. You can keep up to 12 designs of up to 300 pieces each, and they go with you to any land you own.

Under the tabs you choose a **colour**, a **trim / roof** colour and a **material** (smooth, brick, concrete, wood, marble, metal). A green preview means it fits, red means it doesn't. Press **R** or **Turn** to turn it. **Paint** recolours something you already built, and **Remove** takes it away.

The server checks everything: you can only build inside land you own, ready-made things can't overlap, and each piece of land holds up to 120 ready-made things and 600 pieces. Building is free for now.

| File | What it does |
| --- | --- |
| `src/shared/BuildCatalog.luau` | Everything you can build, the colours and materials, and the limits |
| `src/server/Building/BuildService.luau` | Placing, painting and removing (all checked on the server), and saving |
| `src/shared/StructureModels.luau` | What each building, road piece and scratch piece looks like (shared so the build menu can show 3D pictures) |
| `src/server/Building/DesignService.luau` | Saving, listing, placing and deleting your own designs |
| `src/client/BuildTool.luau` | The **Build** menu and the preview |

## Businesses

Build a business on your land and it earns KTs, even while you're away:

| Build this | To start | Customers buy | Contract (price range) | Made better by |
| --- | --- | --- | --- | --- |
| Ticket booth | Amusement park | a ticket | 5 to 80 KTs | Ferris wheel, carousel, slide, benches, trees |
| Shop counter | Shop | a snack | 2 to 40 KTs | a Shop building, more counters, benches, trees |
| Laptop workbench | Laptop company | a laptop | 100 to 900 KTs | more workbenches, an office tower |

One business of each kind per piece of land. How it earns:

- **City visitors** come every 5 minutes (every 20 seconds when testing in Studio). They're shared between all businesses of the same kind. Cheaper and better businesses pull in more of them, so a high price earns more per customer but brings fewer customers, like real life.
- **Real players** can walk up to the counter and buy (normal KTs only; starter KTs are just for land).
- The game keeps **10%** of every sale. The rest waits at the business until the owner presses **Collect**.
- If no server was running for a while, missed visitors are paid when one starts again (up to 12 hours).

Press **Businesses** (top right) to set your prices, see your visitors and collect your earnings. The **Places to visit** tab lists every business you're allowed into, cheapest first, with a **Go** button.

| File | What it does |
| --- | --- |
| `src/shared/BusinessRules.luau` | The kinds of business, price contracts and how visitors choose |
| `src/server/Economy/BusinessService.luau` | Visitor rounds, buying, prices and collecting (all on the server), and saving |
| `src/client/BusinessUI.luau` | The **Businesses** panel |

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
   [Build Your World: Land & Farms] Server started (v0.1.0)
   [Build Your World: Land & Farms] Client started for <your name>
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

## Food, hunger and animals

Everyone gets hungry: the **Food** bar under the wallet drops by 1 every 15 seconds (full to empty in about 25 minutes). With an empty stomach you slowly lose health, so you have to eat. Open **Menu > Food** to see your food bag and eat.

Where food comes from:
- **Market stall** on the west side of the plaza: buy bread with KTs, and sell eggs, milk, meat and wool for KTs. Buying and selling only work standing at the stall.
- **Farm animals**: stand on your own land and buy a chicken, sheep or cow in the Food menu (up to 8). They wander your land and make eggs, wool or milk over time; walk up and hold **E** to collect.
- **Wild animals**: rabbits, deer and boars roam the land nobody owns. Hold **E** next to one to catch it for meat (it vanishes in a puff of sparkles, no blood). Rabbits and deer run away when you get close.
- **Players' shops**: a snack bought at a shop goes into your food bag.

All the numbers (prices, how filling each food is, how fast animals make things) are in `Config.Food`. Saved in the `Food_v1` data store.

## Graphics

Future lighting with shadows, haze in the distance, clouds, a soft glow and gentle colour (`src/server/City/Graphics.luau`). The land has real terrain grass that sways in the wind, poking up through the flat green ground, so walking, driving and building work as before. The lighting style and the grass setting are in `default.project.json`, because scripts can't change them.

## Invites and badges

- **Invite friends** in the menu opens Roblox's own invite window (`src/client/InviteUI.luau`).
- **Badges** for a player's first land, first flight and first animal caught are given by
  `src/server/Social/BadgeAwards.luau`. Make them in the Creator Dashboard, then put their IDs in
  `Config.Badges`. A badge with ID 0 is skipped.
