# QuestHoard

A World of Warcraft: Forever addon for the quests in your log that are ready to turn in. It shows what each one
is worth, runs a turn-in round in the quickest order with an arrow, and lets you hold quests back.

## The list

`/hoard` opens it. Every ready quest, in round order (by turn-in stop, quickest first) or by XP, with:

- **Stop - Quest**: the NPC you turn it in to and the quest, numbered by the stop's place in the round.
- **Turn in at**: the zone and coordinates, "portal Ironforge" when a party Mage's portal is the quickest way,
  "skipped" for a stop you skipped, "no spot" when no quest database knows where it goes.
- **XP**, and that XP as a **share of your current level**.
- **Slots**: the bag slots turning it in frees (the items its objectives collected, and anything the game ties
  to that quest).
- A **Defer** box. A deferred quest stays in the list, dimmed, but leaves the round and the **Ready** totals, so
  you can save turn-ins for later (a ding before a dungeon, a hub you'll pass anyway) and still see them.

Click a quest to point the arrow at its turn-in. Right-click to skip its stop (again to take it back). Drag a
quest up or down to move its stop in the round; the round keeps your order until **Reset order**. Hover for the
NPC, the travel time, the hearth or portal to take and the items it takes from your bags. A turn-in NPC that
only stands inside a dungeon shows "inside a dungeon" and goes last.

At the top: the **Ready** quests' XP, share of your level and where they'd leave you ("ding: about 43% into
58"), the **Deferred** ones, **Everything**, and how many bag slots are free now.

## The round

With **Auto** on (the default; the box under the list, or the settings) a round runs by itself while a quest is
ready to turn in, and ends once they're all in. Ending one yourself holds it off until another quest becomes
ready. Untick Auto to have rounds only when you ask: **Start round** (or `/hoard start`) starts one. The switch
holds on every character.

- A small **tracker** shows the next stop: the NPC and quest, the zone, coordinates and distance, its XP, the XP
  still open on the round and its share of your level, how many quests are done ("2/13"), the travel time to this
  stop and for the whole round left ("This stop: about 4 min - Whole round: about 23 min"), and which arrow
  points there (or why none does). The times are Polestar's estimates (flights, boats and the hearth leg
  included), the stop's updated every few seconds as you move; skipped stops don't count, and stops it can't
  time are counted apart. **Skip** moves on; clicking the stop points the arrow there again; clicking the title
  opens the list; the cog opens the settings. Drag it to move it.
- The **arrow** follows the round, one stop at a time: Polestar's arrow when Polestar is installed, else
  TomTom's (the arrow Questie drives), else the game's own waypoint.
- Each quest you turn in counts as done, and the round moves to the next stop by itself.
- **End round** (the tracker's close button, or `/hoard end`) stops it and takes QuestHoard's target off the
  arrow.

### How the order is chosen

The round goes to the quickest stop from where you stand, then the quickest from that stop, and so on (after any
stops you dragged into your own order). It's planned again whenever your quests, bags or zone change, so the
next stop is always chosen from where you actually are.

- **Turn-in NPCs** come from Polestar's quest database first, then Questie's; the spawn nearest to you counts.
- **Travel time** is Polestar's route planner when Polestar is installed: the flight paths you know, boats,
  zeppelins, the tram and walk-in portals. Without Polestar it's the straight line at running speed, and stops on
  another continent go last.
- **Your Hearthstone**, when it's ready and Polestar knows your inn, goes on the one leg it saves most on (at
  least two minutes): usually the last, long one, so standing in Stormwind with your hearth set in Hyjal, the
  round does Elwynn first and hearths to Hyjal at the end. The list and tracker say "hearth" on that stop.
- **A party Mage's portals**: when a Mage in your party is alive, online and within 100 yards, their city
  portals (Stormwind and Ironforge from level 40, Darnassus from 50; Orgrimmar, Undercity and Thunder Bluff for
  the Horde) count on every leg: about 45 seconds to ask, cast and step through, then the way on from the
  landing. The tracker says "ask Aewie for Portal: Ironforge" when that's quicker.

## Bag cleanup

**Bag cleanup** (under the list, or `/hoard bags`) lists the quest items in your bags that no quest you can
still do needs, with what to do:

- **Sell** (with what the vendor pays) or **Delete** (no vendor value): every quest it's for is handed in.
- **Bank**: a quest you haven't done and can still take uses it, or a repeatable one does; or it's a keepsake
  (it has a use, it's green or better, or it's cosmetic).

Items a quest in your log asks for, or that Polestar's guide wants later, aren't listed, nor are items no
database knows a quest for. It needs Polestar's quest database, and it's advice only: nothing is sold, deleted
or moved for you.

## Settings

Options > AddOns > QuestHoard (also `/hoard options`, the list's **Settings** button, the tracker's cog, or a
right-click on the minimap button): Auto round, the Hearthstone, the arrow following the round, a party Mage's
portals, the tracker, the list's order, the minimap button, and, with EllesmereUI installed, the **Theme**:
EllesmereUI's flat panel, font and accent colour for the tracker and the bag cleanup list, or the game's look.
These settings are shared by all your characters. The minimap button, positions, deferred quests and your
dragged order stay per character.

## Commands

- `/hoard` (or `/questhoard`, the minimap button or the addon compartment): open or close the list.
  Shift-click the minimap button to start or end a round.
- `/hoard start`, `/hoard end`: start or end a round.
- `/hoard skip`: skip the round's current stop. `/hoard arrow`: point the arrow at it again.
- `/hoard bags`: the bag cleanup list. `/hoard options`: the settings.
- `/hoard list`: print the list and totals in chat. `/hoard clear`: clear every deferral.
- `/hoard debug`: print what the round sees (sources, arrow, hearth, every stop) and keep it in the saved
  variables for a bug report.

## Good to know

- XP is the game's own number (`GetQuestLogRewardXP`). For a quest the server hasn't sent reward data for yet,
  the XP shows "..." until it arrives.
- "Share of a level" uses your current level's size. Past a ding, "about 43% into 58" assumes the next level is
  the same size; it's a little bigger in game.
- Objective items come from Polestar's quest database first, then Questie's, and from the name in the objective
  text when neither knows the quest (or names an item you don't hold).
- Slots freed assumes the items left over restack into as few slots as they fit.
- At the level cap quests pay no XP, so only the bag slots matter.

## Install

Copy `QuestHoard/` into `_forever_/Interface/AddOns/`. Polestar, Questie, TomTom and EllesmereUI are optional.
LibStub, CallbackHandler, LibDataBroker and LibDBIcon ship in `QuestHoard/Libs/` for the minimap button.

## Develop

```sh
luajit tests/run_tests.lua
luacheck QuestHoard tests
```
