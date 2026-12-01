# Loadouts

World of Warcraft: Forever addon. Keeps `/equipslot` lines inside your macros
in sync with your Equipment Manager sets, so one macro can swap weapons and
cast in a single press.

## Usage

1. In the Equipment Manager, select a set and tick **Loadout**. The set is
   renamed with a loadout suffix (`Arms` becomes `Arms -@ld0`; edit the set
   name to pick your own, e.g. `Arms -@2h`) and every slot except
   the weapons is greyed out (ignored). You can also name a set by hand; the
   loadout is whatever follows `-@`:

   | Equipment set name | Loadout       |
   |--------------------|---------------|
   | `-@2h`             | `2h`          |
   | `Arms -@2h`        | `2h`          |
   | `Fury -@dw`        | `dw`          |
   | `Tank`             | not a loadout |

2. Mark a block in any macro with `-@<loadout>` and `-@`:

   ```
   #showtooltip
   -@2h
   -@
   /cast Mortal Strike
   ```

3. Loadouts fills the block and rewrites it whenever the set changes:

   ```
   #showtooltip
   -@2h
   /equipslot 16 Arcanite Reaper
   -@
   /cast Mortal Strike
   ```

Only the main hand, off hand and ranged slots are written, because those
are the slots the client allows to be swapped in combat. While a loadout set
is selected, any other slot you un-ignore is ignored again straight away.

Ticking **Loadout** on the set you are wearing saves the greyed slots right
away. On a set you are not wearing, saving would replace its weapons with
your current ones, so the addon only greys the slots and lights up Save:
equip the set, then press Save. Until then a chat warning reminds you; the
macros are correct either way.

Unticking switches the loadout off without renaming the set or changing its
ignored slots; macros that use it are left as they are. Ticking again
switches it back on under the same name. A suffix is only added when the set
name has none.

A block needs both lines: `-@<tag>` and, below it, `-@`, each on its own
line. A marker without its partner is reported in chat and the macro is left
alone. Everything between the two lines belongs to the addon; do not put
your own lines there. Keep tags to 4 characters or fewer (longer ones work
but are reported), since macros are limited to 255 characters. Macros are
rewritten when a loadout's weapons or name change, when you save a macro
that has a block, and on `/loadouts refresh`; logging in does not edit them.
Macros are not edited during combat; pending updates are applied when combat
ends. A macro that would exceed 255 characters is
left alone and reported.

## Commands

`/loadouts` (also `/loadout`, `/ld`):

- `show` lists loadouts and their weapons.
- `equip <loadout>` equips the loadout's equipment set.
- `refresh` rewrites macro blocks now.
- `tutorial` prints the setup steps.
- `loglevel <error|always|info|debug>` sets chat verbosity.

The addon also has an entry in the minimap's addon dropdown; clicking it
lists your loadouts in chat. (Addons cannot open the character frame on
this client without causing errors, so open the Equipment Manager yourself.)

## Install

Put or symlink this folder into
`World of Warcraft/_forever_/Interface/AddOns/` as `Loadouts`.

Targets the Forever client only (interface 16001). The Era/TBC version with
its own loadout editor is the `master` branch history before this migration.
