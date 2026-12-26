# GrindShield

Trains Shield Use and recovery, and replaces broken armor or shields from carried spares.

## Install or upgrade in Mudlet

Paste this line into the command bar of your Dragon's Gate profile. Requires Mudlet 5 or newer and GMCP. If your older copy asks you to stop before updating, stop it, apply this upgrade, then start it again.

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

Ready your shield before starting. The script checks carried inventory and backpacks for spares when gear breaks.

A bare switch flips the setting. Add `on` or `off` to set it explicitly. Run one combat package at a time. TheHunt and GrindTurning accept `wset` to select the attack style, or you can prefix it with the package command.

TheHunt and GrindTurning save preferences by race, class, and path in the profile's `DragonGateCombat` folder. Spellcasting uses the character's actual skill and prepared spells. Public builds have starter targets and spells. Spell damage rankings use estimates. See the [public spell list](https://www.dragons-gate.com/manual/characters/classes/spells/).

Stay present and able to respond while the script runs. See the [Dragon's Gate Rules of Conduct](https://dragons-gate.com/legal/rules/).

## Update

`check` reports the installed and available versions. Run `update` while the script is running or stopped. The script continues while Mudlet verifies the download, pauses while Mudlet installs it, and resumes if it was still running when the swap began. If installation fails, Mudlet attempts to restore the previous verified release and resume it. Stop the script before running `rollback` to switch to the previous saved release. Updates are manual.

## Build from source

```bash
python3 build.py GrindShield 0.1.0 --output dist
```

Attach both `.mpackage` files and `manifest.json` to the GitHub Release with tag `v0.1.0`.
