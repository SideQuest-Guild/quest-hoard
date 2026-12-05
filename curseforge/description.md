# QuestHoard

QuestHoard is a World of Warcraft: Forever addon for the quests you've finished but not handed in. It shows what each one is worth, plans the quickest round to hand them all in, points the arrow at each stop in turn, and tells you which quest items in your bags you're done with.

## The list

Open it with `/hoard`, the minimap button or the minimap's addon list. Every quest ready to turn in shows:

- the NPC you hand it in to and where they stand
- its XP, and that XP as a share of your current level ("6%")
- how many bag slots handing it in frees: the items its objectives collected, and anything the game ties to that quest
- a **Defer** box: a deferred quest stays in the list, dimmed, but leaves the round and the totals, so you can hold turn-ins back for a ding before a dungeon or a hub you'll pass anyway

At the top: the XP you're ready to hand in, where it would leave you ("ding: about 22% into 58"), what you're holding back, and how many bag slots are free now. Two quests that want the same stack of items free its slots together, counted once.

Click a quest to point the arrow at its turn-in. Right-click to skip its stop. Drag a quest up or down to put its stop where you want it in the round.

## The round

With **Auto** on, a round starts by itself as soon as a quest is ready to hand in, and ends when they're all in. A small tracker shows:

- the next stop: the NPC and quest, the zone, coordinates and distance
- its XP, the XP still open on the round and its share of your level, and how many quests are done ("2/7")
- how long this stop takes to reach, and how long the whole round has left
- which arrow points there

**Skip** moves on to the next stop. Each quest you hand in counts as done, and the arrow moves to the next stop by itself.

## How the round is ordered

The round goes to the quickest stop from where you stand, then the quickest from there, and so on. It's planned again whenever your quests, bags or zone change, so the next stop is always chosen from where you actually are.

- **Travel time** comes from Polestar's route planner when Polestar is installed: the flight paths you know, boats, zeppelins, the tram and walk-in portals. Without it, the straight line at running speed.
- **Your Hearthstone**, when it's ready and Polestar knows your inn, goes on the one leg it saves most on. Standing in Stormwind with your hearth set in Hyjal, the round does Elwynn first and hearths to Hyjal at the end.
- **A Mage in your party** standing near you adds their city portals. The tracker says "ask Aewie for Portal: Ironforge" when that's quicker.
- A turn-in NPC who only stands inside a dungeon shows as such and goes last.

## Bag cleanup

**Bag cleanup** lists the quest items in your bags that no quest you can still do needs:

- **Sell** (with what the vendor pays) or **Delete** (no vendor value): every quest it's for is handed in.
- **Bank**: a quest you haven't done yet uses it, a repeatable quest does, or it's a keepsake (it has a use, it's green or better, or it's cosmetic).

Items a quest in your log still asks for, or that Polestar's guide wants later, aren't listed. It's advice only: nothing is sold, deleted or moved for you.

## Integrations

- **Polestar**: its quest database places every turn-in NPC and names the items objectives collect, its route planner times every leg, and its arrow guides the round. Polestar is always asked first.
- **Questie**: its database places turn-ins and items when Polestar's doesn't know them.
- **TomTom**: the arrow when Polestar isn't installed (the same arrow Questie uses). Without either, the game's own waypoint.
- **EllesmereUI**: with it installed, the settings offer its look (flat panel, its font and accent colour) for the tracker and the bag cleanup list.
- **Minimap**: a minimap button through LibDBIcon, so minimap button collectors pick it up, and an entry in the minimap's addon list.

None of these are required.

## Settings

Options > AddOns > QuestHoard, also from the tracker's cog, the list's Settings button or a right-click on the minimap button. They're shared by all your characters, so switching Auto round off once holds everywhere:

- start rounds by themselves, or only when you ask
- use your Hearthstone in the round, or not
- let the arrow follow the round, or point it only when you click
- count a party Mage's portals
- show or hide the tracker
- sort the list by round order or by XP
- reset the order you dragged the stops into
- show or hide the minimap button
- the EllesmereUI theme, when EllesmereUI is installed

## Commands

- `/hoard`: open or close the list
- `/hoard start`, `/hoard end`: start or end a round
- `/hoard skip`: skip the current stop; `/hoard arrow`: point the arrow at it again
- `/hoard bags`: bag cleanup; `/hoard options`: the settings
- `/hoard list`: print the list in chat; `/hoard clear`: clear every deferral

## Limits

- XP is the game's own number for each quest. A quest whose reward the server hasn't sent yet shows "..." until it arrives.
- "Ding: about 22% into 58" assumes the next level is the same size as this one; it's a little bigger.
- Slots freed assumes leftover items restack into as few slots as they fit.
- Travel times are estimates and leave out talking to NPCs.
- Without Polestar or Questie, turn-in NPCs have no known place, so the round can't be ordered or pointed at; the list and XP still work.
