# Guber

<img src="art/guber-logo-400.png" alt="Guber logo: a gold G on a round medal" width="120">

A small World of Warcraft addon for booking summons in WoW Forever. Type where you want to go, pick a driver, and press one button.

Guber is a fork of [Wuber](https://github.com/WuberAddon/wuber) by Anita Lift. It keeps the rider's part of Wuber and puts it in one new window. It is not made, endorsed or supported by Wuber's author.

## What it does

- Shows who is open now, where they can take you and what they charge
- Finds a town or a driver by name, and sorts by price or place
- Books in one click, with the price on the button
- Tells you each step: join the group, wait, accept the summon, pay
- Can alert you when a driver opens for a town you want
- Keeps a list of your trips, the time you saved and what you spent

You pay your driver yourself, in the normal trade window.

## Install

1. Download this repository (green **Code** button, then **Download ZIP**) and unzip it.
2. Copy the `Guber` folder inside it into `World of Warcraft\_forever_\Interface\AddOns`.
3. Start the game and type `/guber`.

You don't need Wuber. If both are installed, Guber uses the Wuber that is already running and only adds its own window.

## How it finds drivers

Guber uses Wuber's network: hidden addon messages between players. The drivers it shows are players who use Wuber to sell summons. Guber has no driver mode, so to sell summons, use Wuber.

## What changed from Wuber

Guber is based on Wuber 3.0.3.

- New: one window for booking, trips and settings, with its own look and icon
- Removed: driver mode, food and water orders, map pins, effects, themes, milestones and translations
- The rest of the code is Wuber's, cut down to what the window uses

The full list is in [Guber/CHANGES.txt](Guber/CHANGES.txt). Wuber's own history is kept in this repository.

## License and credits

GPL-3.0-only, the same as Wuber. See [LICENSE](LICENSE) and [NOTICE](NOTICE).

- Wuber: Copyright (c) 2026 Anita Lift
- Localisation code and travel coordinates from Polestar: Copyright (c) 2026 The Polestar authors

World of Warcraft is a trademark of Blizzard Entertainment. Guber is a fan-made addon and is not affiliated with Blizzard.
