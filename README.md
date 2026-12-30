# GrindShield

Train Shield Use and recovery while the script monitors your health, fatigue, room, and equipment.

## Requirements

- Mudlet 5 or newer with GMCP enabled. Log in and wait for Mudlet to receive your character and vitals.
- Ready a shield before running `grindshield start`. Start in a room where you can safely train against incoming attacks.
- For gear replacement, carry an intact spare in inventory or in an accessible backpack. The script checks for a matching piece first in each location. Fallbacks include leather mail, a light soft leather breastplate, or a light bearskin pelt for body armor, and a light leather buckler for shields. Leave enough space to retrieve the spare.
- For Fighter prayer, be dedicated to a deity and have enough favor for Strengthen. Use `info religion` to see your deity and favor balance. The game decides whether a prayer is answered. The public guide gives no fixed favor cost for Strengthen. [Prayer and religion](https://www.dragons-gate.com/commands/misc/#pray)
- For spell recovery, prepare an eligible self-Vigor spell, meet its Spellcasting rank, and keep your weapon hand free. Your shield can stay readied. GrindShield checks `info runespells` for prepared corridors and `info magick` for charges. It requires at least **10 weaves remaining in each elemental rune used by the spell**, and enough current fatigue to cast. The 10-weave threshold is a GrindShield rule. [Dragon's Gate spell list](https://www.dragons-gate.com/manual/characters/classes/spells/)

## Install or upgrade in Mudlet

Paste this line into the command bar of your Dragon's Gate profile. If your older copy asks you to stop before updating, stop it, apply the upgrade, then start it again.

```lua
lua installPackage("https://github.com/wizzydizzy-ctrl/dragons-gate-grindshield/releases/latest/download/GrindShieldInstaller.mpackage")
```

The same line installs GrindShield on a fresh profile, upgrades the older local alias package, or checks an existing GitHub install for updates. It saves a profile backup before replacing an older copy. Once installed, use `grindshield status` to see the version.

## Commands

After the script name, use a unique prefix of at least three letters or a singular or plural form. For example, try `grindshield stat` or `grindshield upd`. Ambiguous prefixes list the available choices.

Type `grindshield` to start or stop. Use `grindshield status` to check the session. Explicit `start` and `stop` commands also work.

```text
grindshield
grindshield start
grindshield stop
grindshield status
grindshield help
grindshield check
grindshield update
grindshield rollback
```

This script sets Defensive on characters with verified stance eligibility. The status box shows whether the current character is eligible.

## What it does

- Monitors incoming damage, HP, fatigue, and roundtime. When injured, it sits and uses Treat, or Lay Hands for the Heart Cleric profile. When the game reports no treatable injury, it waits for further damage.
- At startup, above 33% HP, GrindShield finds a room with at least one mob and no other players. It accepts any mob count and can use the current room if it qualifies.
- Mercenary instructors are excluded from room counts and punch targeting, including during startup, retreats, and the search after recovery.
- Before each Treat, reads the current character’s saved OR and DR from DGHUD. An OR of **6 or less** means brawling is active. Above 6, it frees the weapon hand if needed and punches a supported mob before treating. It can use `stat` when the HUD has no ratings or still shows the previous ratings after an attack or weapon change. In the Practice Yard, it can punch at any crowd size above the low-health retreat threshold. Urgent healing, retreat, and active defensive weapon or Bite use take priority.
- Stows broken armor, mail, shields, bucklers, and similar protective gear in an accessible backpack. It then equips an intact spare from your inventory or retrieves one from the backpack, and verifies the equipped piece. It can try numbered item selectors when several pieces share a keyword.
- Keeps intact armor and mail on once equipped. The gear replacement routine can remove a broken piece to make room for a matching spare.

### When it retreats

At **33% HP or less**, every race and class checks the current room. With **zero to three mobs**, GrindShield stays and heals there. With **four or more mobs**, it retries blocked exits until it reaches a different room with **zero to three mobs** and no other players, then sits and heals. This retreat takes priority over the startup search.

After a retreat, GrindShield heals to **100% HP** and checks the room again. It stays if there are **three or more mobs** and no other players. Otherwise, it tries to retrace its steps and checks the original room for **six or more mobs**. If the return route is blocked or the original room falls short, it looks for the next room with **three or more mobs** and no other players.

### When it recovers fatigue

| Character | When | Action and requirements |
| --- | --- | --- |
| Fighter | Below **10%** fatigue | Sends `pray <deity> strengthen me` using the current character's deity. It reads GMCP or DGHUD's character data and falls back to `info religion`. An unanswered prayer is retried when roundtime allows. One success ends the cycle until fatigue reaches at least 10% and then drops below it again. A known zero favor balance skips prayer. No rune weaves are used. |
| RuneMage | Below **50%** fatigue, aiming for **80%** | Invokes a prepared Vigor spell for the character's circle. Vigor of Earth, for example, requires Spellcasting **3**, the Aura shape, and at least **10 Earth** and **10 Vigor** weaves. |
| Cleric | Below **20%** fatigue, continuing until **within 18 fatigue of maximum** | Uses an eligible prepared self-Vigor spell. Hand Clerics use **Spirit Vigor**, which requires Spellcasting **2**, the Spirit shape, at least **10 Vigor** weaves, and **3 fatigue** to cast. GrindShield follows the roundtime reported by each cast, including shorter delays as Spellcasting improves. Vigor Touch requires Spellcasting **1**, the Touch shape, and at least **10 Vigor** weaves. |
| Dragon | Below **33%** fatigue, including exactly **33%** in the Practice Yard | Casts Dragon Vigor once, waits for the pulses to finish, then checks fatigue again. Requires Spellcasting **2**, the Aura shape, and at least **10 Dragon** and **10 Vigor** weaves. Outside the yard, it can also cast below **50%** before readying a defensive hatchet. |
| Other eligible casters | Below **50%** fatigue, aiming for **80%** | Uses a supported, prepared self-Vigor spell with enough charges in every required elemental rune. |

Roundtime, urgent healing or movement, and missing gear can delay a recovery action. Fighters without a deity and casters without a usable Vigor spell may need to recover fatigue manually.

With DGHUD, GrindShield can reuse a recent rune report for the current character. It tracks confirmed casts and requests `info magick` when counts get near the minimum, a cast is rejected for insufficient charges, or the report expires.

## What it does not do

- It does not repair broken gear, buy replacements, or pull spares from nested containers. An absent or inaccessible spare requires manual replacement.
- It does not hunt or loot. It is intended for training in a room you choose.
- It cannot guarantee an escape if the room has no usable exit or the game keeps blocking movement.

Stay present and able to respond while the script runs. See the [Dragon's Gate Rules of Conduct](https://dragons-gate.com/legal/rules/).

## Update

`check` reports the installed and available versions. Run `update` while the script is running or stopped. The script continues while Mudlet verifies the download, pauses while Mudlet installs it, and resumes if it was still running when the swap began. If installation fails, Mudlet attempts to restore the previous verified release and resume it. Stop the script before running `rollback` to switch to the previous saved release. Updates are manual.

With [Dragon’s Gate Core](https://github.com/wizzydizzy-ctrl/dragons-gate-core) installed, `dgcore status` includes this package and `dgcore update` updates it along with the other installed automations.

## Build from source

```bash
python3 build.py GrindShield 0.1.0 --output dist
```

Attach both `.mpackage` files and `manifest.json` to the GitHub Release with tag `v0.1.0`.
