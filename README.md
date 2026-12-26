# GrindShield

Train Shield Use and recovery while the script monitors your health, fatigue, room, and equipment.

## Requirements

- Mudlet 5 or newer with GMCP enabled. Log in and wait for Mudlet to receive your character and vitals.
- Ready a shield before running `grindshield start`. Start in a room where you can safely train against incoming attacks.
- For automatic gear replacement, carry an intact spare of the same type as each piece you want replaced. For example, bring a second bone shield for a bone shield and a second leather mail for leather mail. Put spares directly in your inventory or in a carried backpack. Leave enough carrying capacity to retrieve them.
- Magical recovery depends on your race or class and the spells and runes available to your character.

## Install or upgrade in Mudlet

Paste this line into the command bar of your Dragon's Gate profile. If your older copy asks you to stop before updating, stop it, apply the upgrade, then start it again.

```lua
lua installPackage("https://github.com/wizzydizzy-ctrl/dragons-gate-grindshield/releases/latest/download/GrindShieldInstaller.mpackage")
```

The same line installs GrindShield on a fresh profile, upgrades the older local alias package, or checks an existing GitHub install for updates. It saves a profile backup before replacing an older copy. Once installed, use `grindshield status` to see the version.

## Commands

```text
grindshield start
grindshield stop
grindshield status
grindshield help
grindshield check
grindshield update
grindshield rollback
```

## What it does

- Monitors incoming damage, HP, fatigue, and roundtime while you train. It uses Treat or Lay Hands as appropriate for your character and uses supported fatigue recovery when available.
- In the Mercenary's Guild Practice Yard, starting in an empty room prompts a search for one to four novice mercenaries with no other players present. Low-HP escape logic retries blocked exits before settling to recover.
- Detects supported break messages for body armor and shields. It checks carried items first, opens and checks backpacks when needed, retrieves an intact spare, and verifies what ended up equipped. It can try numbered item selectors when several pieces share a keyword.

## What it does not do

- It does not repair broken gear, buy replacements, or pull spares from nested containers. An absent or inaccessible spare requires manual replacement.
- It does not hunt or loot. It is intended for training in a room you choose.
- It cannot guarantee an escape if the room has no usable exit or the game keeps blocking movement.

Stay present and able to respond while the script runs. See the [Dragon's Gate Rules of Conduct](https://dragons-gate.com/legal/rules/).

## Update

`check` reports the installed and available versions. Run `update` while the script is running or stopped. The script continues while Mudlet verifies the download, pauses while Mudlet installs it, and resumes if it was still running when the swap began. If installation fails, Mudlet attempts to restore the previous verified release and resume it. Stop the script before running `rollback` to switch to the previous saved release. Updates are manual.

## Build from source

```bash
python3 build.py GrindShield 0.1.0 --output dist
```

Attach both `.mpackage` files and `manifest.json` to the GitHub Release with tag `v0.1.0`.
