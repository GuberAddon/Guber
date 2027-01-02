# Guber

<img src="art/guber-logo-400.png" alt="Guber logo: a gold G on a round medal" width="120">

A small World of Warcraft addon for booking summons and finding mage portals in WoW Forever. Type where you want to go, pick a driver, and press one button.

Guber is a fork of [Wuber](https://github.com/WuberAddon/wuber) by Anita Lift. It keeps the rider's part of Wuber and puts it in one new window. It is not made, endorsed or supported by Wuber's author.

## What it does

- Shows who is open now, where they can take you and what they charge
- Finds a town, a zone or a driver by name, and sorts by price or place. A zone shows every town and dungeon in it: Tanaris finds Gadgetzan and Zul'Farrak too
- Forgives typos: "tuneris" asks "Did you mean Tanaris?"
- Shows the zone next to each place
- Lists drivers in a fair order: the lowest price first, and nobody is favoured for their name. At the same price, drivers it hears from directly come first, and the rest is random
- Books in one click, with the price on the button
- Tells you each step: join the group, wait, accept the summon, pay
- Can alert you when a driver opens for a town or zone you want, also when the drivers listed are all busy or paused
- Finds mage portals: the Portals tab lists mages who advertise portals in Trade, Services, General or /yell, with their price, or "Free". Pick a city and whisper them from the same window, or press **Yell for one** to ask everybody near you
- Checks the game's Looking For Group window: **Check LFG** lists the warlocks under Custom, with their note
- Lists summoners who advertise in Trade, Services, General or /yell under **From chat**, with their town and price, so you can whisper them
- Can tell your party where you are going when you leave it for a summon (a switch in Settings, on at first)
- Can be resized: drag the bottom edge for more or fewer rows, or the bottom right corner for a bigger or smaller window. Double-click either to reset
- Keeps a list of your trips, the time you saved and what you spent

You pay your driver yourself, in the normal trade window.

## Install

1. Download this repository (green **Code** button, then **Download ZIP**) and unzip it.
2. Copy the `Guber` folder inside it into `World of Warcraft\_forever_\Interface\AddOns`.
3. Start the game and type `/guber`.

You don't need Wuber. If both are installed, Guber uses the Wuber that is already running and only adds its own window and minimap button.

## How it finds drivers

Guber uses Wuber's network: hidden addon messages between players. The drivers it shows are players who use Wuber to sell summons. Guber has no driver mode, so to sell summons, use Wuber.

Portals and the summoners under **From chat** come from the chat your character can see. Guber only reads it, and whispers or yells to them only when you press the button.

## What changed from Wuber

Guber is based on Wuber 3.0.3.

- New: one window for booking, portals, trips and settings, with its own look and icon
- Removed: driver mode, food and water orders, map pins, effects, themes, milestones and translations
- The rest of the code is Wuber's, cut down to what the window uses

The full list is in [Guber/CHANGES.txt](Guber/CHANGES.txt). Wuber's own history is kept in this repository.

## Size compared with Wuber

Guber is about 63 times smaller than Wuber once installed.

| | Wuber 4.2.0 | Guber 1.8.2 |
|---|---|---|
| Installed size | 103.9 MB | 1.7 MB |
| Zipped | 25.9 MB | 0.55 MB |
| Files | 541 | 50 |
| Code | 12.6 MB | 1.6 MB |
| Pictures | 300 files, 90.8 MB | 2 files, 0.03 MB |

Most of the difference is pictures. Wuber also does much more than Guber: driving, food orders, themes and milestones. Sizes measured on 30 December 2026.

## License and credits

GPL-3.0-only, the same as Wuber. See [LICENSE](LICENSE) and [NOTICE](NOTICE).

- Wuber: Copyright (c) 2026 Anita Lift
- Localisation code and travel coordinates from Polestar: Copyright (c) 2026 The Polestar authors

World of Warcraft is a trademark of Blizzard Entertainment. Guber is a fan-made addon and is not affiliated with Blizzard.
