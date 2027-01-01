# CrusaderRaidTools

Raid cooldown tracker and food/flask/buff check for the TBC 2.5.3 client. It works on its own;
the log parser does not need it.

## What it does

- **Cooldown tracker** with spell icons for 19 raid cooldowns (Innervate, Rebirth, Soulstone,
  Bloodlust/Heroism, Ankh, Mana Tide, Pain Suppression, Power Infusion, Shield Wall and more).
  Ready is green, on cooldown is yellow with a timer, dead is red, offline is grey.
- **Only spells a player really has.** Talent spells appear after the player was inspected (close by,
  out of combat), used the spell, or runs this addon too.
- **Raid check** for food, flask or elixirs, weapon oils, raid buffs and every blessing separately, with
  "has/possible" per player. It opens on a ready check. **Only my buffs** lists who needs a buff you can cast.
  Other players' oils are known if they run this addon too or you were near when they applied them; otherwise it shows `?`. Players out of your range are filled in by the group: those with this addon tell their own buffs, food and flasks, and for the others
  anybody with the addon who is near them tells what he sees. "Too far away" is left only when nobody with the addon sees that player.
- **Who cast which buff:** point at a player in the raid check. A blue **+** means somebody in the group has the talent for a stronger one
  (Fortitude, Divine Spirit, Mark of the Wild, Might, Wisdom, Thorns). **My buffs** also lists players whose buff yours would improve.
  The game only tells the caster for players near you, and talents are known after an inspect or from this addon.
- **Who it was used on:** Soulstone, Innervate, Divine Intervention, Blessing of Protection, Lay on Hands,
  Pain Suppression, Power Infusion, Fear Ward, Misdirection and Rebirth show `Caster > Target`.
- **My buffs list:** a small list of players who miss a buff you can cast, or have under 3 minutes left.
  Left-click casts the single buff, right-click the group version. The top button always casts the next one
  in range; for a key, make a macro with `/click CrusaderRaidToolsBuffNext`. Paladins change the blessing
  for a class with the mouse wheel. Point at its title for icons that choose which of your buffs are listed, with optional ones that are
  off at first: Shadow Protection, Thorns (tanks only), Amplify or Dampen Magic, Unending Breath, Water Breathing and
  Water Walking. **My buffs** on the quick bar opens the list at any time out of combat. It hides in combat, because the game does not allow click-casting changes then.
  A paladin with blessing assignments only sees those (see Blessings below).
- **Mana:** a window with the mana of your healers, lowest first, with the average in its title and an icon for Innervate and
  drinking. Right-click the title to choose who is watched: healers, mages, shadow priests, balance druids and others by group, and
  always or never for single players. Shift-click a row to tell the group, shift-right-click to stop watching that player.
- **Blessings:** which paladin gives which class what, shared with PallyPower in both directions, with a test of all addons.
- **Crowd control breaks:** who broke a Polymorph, Shackle, Trap, Sap and so on, and with what (`/crt cc`).
  The server does not log this, so it is the last hit before the control ended; simultaneous hits show both names.
- **Prep audit:** how well everybody's gear, enchants and gems fit the raid you are doing (see below).
- **Boss assignments:** tanks, healers, interrupts, Misdirection and boss-specific jobs for every raid boss, posted to
  the raid or whispered to each player. **Suggest** fills the standard jobs from the roles in the prep audit.
- **One window** with a menu on the left: Audit, Check, Assign, Blessings, Marks, Loot, Rolls, Invites, Summon, Breaks and Options are pages of it.
- **Quick bar:** a small bar on the screen for things you do often: import soft reserves or a roster, invite the guild, disband, reinvite,
  loot history, audit and My buffs. Ten more can be added, such as a ready check or Summon. The first button, CRT, opens the window. The bar can
  also be that one button, with the rest after a right-click. Which buttons show, their icon, text, letter and order are set in
  Options -> Menu & bars, as full text, a letter or icons. Disband and Invite ask once more. New users start with the one button.
- **Bars:** `/crt bars`, or a Bars button you can add to the quick bar, turns the cooldowns, Mana, My buffs, the marks bar and the quick bar on or off, and sets where
  each one shows: always, in any group, in a raid group, inside raids, inside dungeons, both, in the open world or never.
  Right-click it for all on or off.
- **Raid marks:** fixed marks on players, the next mark of your kill order on mobs you point at, and automatic
  marks on packs, with an editable list for every raid (see below). All off by default; they need leader or assistant.
- **Who pulled:** the first contact with a boss, only to you, to the group or off. Also saved in the pull history.
- **Loot window and rolls:** its own loot window, main and off-spec rolls, soft reserves, optional +1 and council votes,
  with what everybody wears now and already won this raid (see below).
- **Loot history:** epic items and tier tokens looted in raids, who got them and how, and who gains most from an item (see below).
- **Disband and reinvite:** removes everyone from a party or raid and brings the same group back, with subgroups, assistants and master loot.
  The buttons are on the Invites page.
- **Warlock summon queue:** the **Summon** page lists group members who type `123` in the group chat. A click on a name targets the player and
  casts Ritual of Summoning, a right-click removes the name. Players close to you leave the list by themselves. The start of a ritual is announced,
  and other warlocks with this addon or SummonHelper see who is being summoned. Keywords, range, texts and where they go are set in Options -> Summon.
  The list is kept across `/reload`. In combat it still collects names, but the game does not allow the clicks. It replaces the SummonHelper addon, so switch that one off.
- **Group tools (off by default):** invite on a keyword, invite the guild by rank, automatic assist by guild rank
  and for a list of names. You choose where keywords count: whispers, guild, officer, say and yell, or any channel
  by name. Every list is separated by commas.
- **Invite from Raid-Helper** signups, a comp, a CSV or a plain list of names (see below).
- **Sync** between everyone who runs the addon, so late joiners get running cooldowns.
- **Boss pull history** of who was missing consumables or buffs, with kill or wipe and the length.
- **Unrecognised buffs:** at a boss pull, long buffs on players who seem to lack food or a flask are saved, so missing IDs can be added (`/crt unknown`).
- **Auto combat log:** automatically turns on `/combatlog` when you enter a raid or dungeon (Options -> Group -> Raid).
- **Options** have six tabs. *Features*: every function of the addon with a checkbox. Without the tick it stops at once: no window, page, button,
  message or work in the background. Settings and saved data stay. *Windows*: what Cooldowns, Mana and My buffs list, their size and behaviour, and one shared look (font,
  texture, names) that each window can replace with its own. *Group*: invites and raid settings. *Loot*: handing out, rolls, window and
  history. *Summon*. *Menu & bars*. Test mode, on the Windows tab, shows made-up players in Cooldowns and Mana.
- **Windows** open on top of the others, and a click brings a window to the front. Drag the corner at the bottom right to make one bigger or smaller;
  a right-click on the corner sets the standard size. Cooldowns, Mana, My buffs, the quick bar and the marks bar show that corner while the mouse is on them and
  they are not locked. Options -> Menu & bars -> Window menu sets all windows back to the standard size.
- **Minimap button:** click for the window, right-click to show or hide the cooldowns.

## Commands

| Command | Does |
|---|---|
| `/crt` | Options |
| `/crt show`, `/crt lock`, `/crt test` | Show or hide, lock, test mode |
| `/crt check`, `/crt check raid` | Raid check window, or post it to the group |
| `/crt log`, `/crt history` | Recent tracked casts, saved boss pulls |
| `/crt buffs` | Open or close the My buffs list |
| `/crt mana`, `/crt mana edit`, `/crt mana post` | Open or close the mana window, choose who is watched, post it |
| `/crt bless`, `/crt bless test`, `/crt bless post` | Blessing assignments, test all addons, post them |
| `/crt cc` | Crowd control breaks |
| `/crt unknown` | Buffs that may be unlisted food, flasks or elixirs |
| `/crt invite` | Invite online guild members of the chosen rank (asks once more) |
| `/crt import` | Invite from Raid-Helper or a list of names |
| `/crt arrange` | Move the raid into the groups of the imported composition; again to stop |
| `/crt words inv, invite me` | Change the invite keywords |
| `/crt audit`, `/crt audit target`, `/crt audit <name>`, `/crt audit list`, `/crt audit read` | Prep audit window, details of your target or of a player, list the result in your own chat, test reading your target |
| `/crt assign`, `/crt assign post` | Boss assignments, or post the current boss |
| `/crt marks`, `/crt marks packs`, `/crt marks post` | Raid marks, the packs of this raid, or post the kill order |
| `/crt marks remark`, `clear`, `take`, `slave`, `bar` | Mark the pack again, clear all marks, become the primary marker, slave mode, marks bar on or off |
| `/crt bars`, `/crt bars all` | Choose which bars show and where, or turn all of them on or off |
| `/crt menu`, `/crt bar` | Open the window on the last page, show or hide the quick bar (`text`, `short`, `icon`, `lock`, `expand`) |
| `/crt pulled`, `/crt pulled raid` | Who pulled last, trash included, or post it |
| `/crt loot` | Loot history and who gains most |
| `/crt roll [item]`, `/crt roll 2x [item]` | Open an item for a roll, also one that is in your bags. Without an item: back to the running roll |
| `/crt bags` | Items in your bags you can still give away, to roll them |
| `/crt rolls` | Soft reserves and the items won this raid |
| `/crt rolls reset`, `/crt rolls resume` | Count items won from zero, or continue the raid before |
| `/crt disband`, `/crt reinvite` | Save and remove the party or raid (asks once more), bring it back |
| `/crt summon`, `/crt summon clear`, `/crt summon options` | Who asks for a summon, empty the list, its options. `/shelper` does the same |
| `/crt sync` | Ask the group for cooldowns |
| `/crt version` | Your version, and who in the group runs which one. Please add it to bug reports |
| `/crt clear`, `/crt reset` | Clear tracked data, reset settings |

## Prep audit

`/crt audit`, or the button in the raid check window. Gear is kept for two weeks, so you can also look at it outside the raid.

- **Players with this addon (2.16 or newer)** send their own gear, enchants, gems and talents to the group, on joining and after every change
  outside combat. That is always complete, at any distance.
- **Everybody else** is inspected by whoever with the addon is within about 28 yards, out of combat, and the result goes to the others. The work is shared.
- Something missing? Target the player and type `/crt audit read`: it says what the game shows and what is saved.
- **Content:** follows the raid you are in, or the last one you were in. The arrows choose another one: T4, T5,
  Zul'Aman, T6 or Sunwell.
- **Fit** is gear 65%, enchants 20% and gems 15%. 100% means the best a player could have on the first night of that
  content. 100% and up is "Carries", 90% "Solid", 78% "Needs work", below that "Carried".
- **Gear** compares the stats of each item, weighted for the role, with the best item available before that content.
  Item level is not used, so a crafted piece that is still the best counts as the best. Hover a cell to see
  the comparison and how long the item stays good.
- **Enchants** and **Gems** have their own tabs: missing, weak, fine or good. *Fine* is a strong weapon enchant although another one is better for the role. The gems show as icons, with the empty sockets.
- **Where is it?** Hover a score for all items behind it, or *What to fix* for every problem with its slot. Click a player for the
  **details window**: each item with its gear score, enchant and gems. **Only what to fix** hides the rest, the arrows go to the next player.
- The role comes from talents and gear. Click it to change it.
- **?** is a slot the inspect gave no answer for. It is not counted, and tried again while the player is close. **none** is a slot that was
  empty three times in a row. Druids are only judged like that outside their forms.
- **Post**, **Post weak**, **Post full** and **Whisper to each** name every problem with its slot. Choose what **Post** tells (missing, weak enchants, weak gems, weak gear) and
  where: raid or party, raid warning, officer or guild chat, your own chat, or a channel you are in. **Post weak** posts only the extra smaller issues
  (weak enchants, weak gems, weak gear and warnings, skipping missing enchants and empty sockets); **Post full** always includes everything.
  In a channel the game wants one click per line. The verdict is never posted. The same settings are in Options -> Group -> Audit.

It does not count set bonuses, hit caps or whether a meta gem is active. Trinket procs are averages and some are
estimates. It measures preparation, not how well somebody plays.

Item data is generated by `python tools/build_item_data.py` from [wowsims/tbc](https://github.com/wowsims/tbc) (MIT)
and the client tables on [wago.tools](https://wago.tools).

## Marking packs

The Marks page has a tab per tier and a list per raid, from Karazhan to Sunwell. Turn on **Mark packs automatically**
and enemy nameplates (V). It works inside the matching raid, for the leader or an assistant.

**Lists.** Every mob is in one of three groups: **Kill first**, **Must CC** and **Others**. Kill targets choose their marks
first, then the mobs to control, and the rest only get what is left. Within a group the upper ones go first (**Up**).
Click the group button to change it. With `skull, cross` the first of these mobs gets skull and the second cross.
The suggested marks for control are moon for sheep, triangle for sap, square for trap, diamond for banish and circle for shackle.
"CC that works" comes from creature types and immunities in the cMaNGOS TBC database, so your server can differ.
The lists are suggestions and use the names of the English client.

**Which pack.** The one you target, otherwise the one that seems closest. A pack you picked stays until you pick another
one, it dies or it is out of view for 10 seconds. Moving the mouse over mobs does nothing, unless you hold the key (Alt):
then exactly the mobs you touch become the pack. Addons only see rough ranges, so two packs at the same
distance can be taken for one; sweep over the right one. In a fight only mobs in combat are marked, and no mark moves.

**Marks set by hand** are never moved. If you remove an automatic mark, that mob is left alone until **Re-mark pack**.
**Clear all** removes every mark, also those set by hand.

**Several people with the addon.** Only one of them, the primary marker, marks automatically: the leader, or whoever pressed
**Take over** last. **Slave mode** steps back until you take over again. Everyone needs version 2.8, older ones do not take part.

**Marks bar:** a small bar for those who can set marks (in a raid the leader and assistants) with Re-mark pack, Clear all, automatic on or off, and take over or slave mode.
`/crt marks remark`, `clear`, `take` and `slave` do the same, for macros.

## Blessings

`/crt bless`. Columns are the paladins, rows the classes. Click or right-click a cell to change it; click a class to give one
of its players something else. The leader and assistants can change everybody, others only themselves. **Suggest** gives every class
its best blessings without doubles. Changes are only possible out of combat.

**With PallyPower.** If it is installed on your computer, this page shows and changes PallyPower's own assignments. If not, the addon
sends and reads PallyPower's messages itself, so other paladins see you in their PallyPower. It only uses messages that the old
version (2.4.3 client) and the new one (2.5.3) both understand. Auras are left to PallyPower. For messages to reach
the other client, the server has to pass addon messages between them.

**Test all addons** asks the addon of every paladin which blessings it has, and compares the answers with this page:

- **OK:** that paladin has the same assignments.
- **Differs:** hover the name to see what is wrong. **Send differences again** repeats only those.
- **No answer:** no PallyPower and not this addon, or the message did not arrive.

It also says whether others with this addon see the same. Old versions answer only once in 15 seconds, so wait between two tests.

My buffs then lists only the blessings assigned to you (Options -> Windows -> My buffs). A blessing for a single player is always cast
as the single version, so it does not replace the one of the whole class. The mouse wheel changes the assignment.

## Loot

`/crt loot`. Click an item, or type a name into the lower field, to see whose gear score it raises most. Tier tokens are
compared with the set piece of each class. In a raid the best three also appear on item tooltips (Options -> Loot).
It uses the gear from the prep audit, so set bonuses and hit caps are not counted. "Last boss" is the boss killed
before the item dropped, within 30 minutes, so trash loot can be listed under it.

**Won with** shows how an item was won and the roll. **Change** sets another owner or type, or makes the item not count; others with
the addon get the change too. When you trade an item away, the entry follows by itself, with the roll if the other player rolled for it.
Trades between two other players are not visible to addons, so change those by hand.

## Rolls

1. **Soft reserves (optional).** On softres.it choose Addon Export, then Gargul, copy everything, paste it on the Rolls page and press **Read**.
   The CSV and raidres.top exports work too. Type the character name where it differs; it is remembered.
   The list is grouped into **In group, no reserve**, **In group, reserved**, and **Not in group**; **Missing** posts those without a reserve to chat.
2. As master looter, click an item in the loot window. The window next to it lists the group: reserves first, then who gains most.
3. **Roll** (main 1-100, off-spec 1-99) or **Reserved roll**. If there are enough copies for all who reserved it, no roll is needed.
   Ties are rolled again by themselves.
4. Press **Give** twice (once, if "Ask for a second click" is changed in Options -> Loot -> Handing out). Click the type first if it should be another one. If the item is not in the open loot window the button says
   **Record**: it only writes the new owner into the history, and you trade the item yourself.

- **Quick loot (on by default).** Picks up everything that does not need to be handed out as fast as possible and skips showing the loot window when nothing is left to assign. It follows the game's Auto Loot setting. Hold the game's auto-loot key (Shift) or switch quick loot off in Options -> Loot -> Window & history to see the loot window fade in.
- **Look.** Options -> Loot -> Look sets size, font, background, rows and where the loot window opens, with a preview.
- **Master loot by itself (off by default).** In Options -> Loot -> Handing out the raid leader can have it set when entering a raid instance,
  when targeting a raid boss, or both, for himself or a named player, with the lowest quality to hand out. On entering it happens once per
  raid, so changes by hand stay; targeting a boss turns it on every time it is off.
- **Bank and disenchant.** As master looter you get **Bank** and **DE** on every item in the loot window, and both buttons in the
  distribution window. The first click lets you choose the character from the group (grey: nobody chosen, or not here); a right-click changes it.
  Then press twice to give the item, no roll needed. These items never count as a win. The names are also in Options -> Loot -> Handing out.
- **Roll from bags.** For items that were looted before a roll, or given to you by mistake. **Roll from bags** on the Rolls page, `/crt bags`, or
  Alt-click on an item in your bags (in a group; can be switched off in Options -> Loot -> Rolls). The list has the items you can still
  give away, of any quality, with the trade time left and who won them. For another item, link it into the box on top. Click one, press Roll as usual, then **Record** the winner and trade the item.
  Rolling a wrongly recorded item again corrects its history entry. **From bags** is also on the loot window, the distribution window and the history.
- **Reroll.** Every line of the loot history has a **Reroll** button. The new winner takes over that entry, also for others with the addon.
- **Reserved items below the loot threshold** are kept for a roll too and never picked up by quick loot. The game does not hand those out, so
  **Give** puts the item in your bags and records the winner, and you trade it. If somebody else picks one up, the master looter gets a message.
- **Won this raid** is always shown. Whether fewer wins go first is a choice for main spec and off-spec separately, both off at first.
- **Wears now:** point at the item to see exactly what that player wears, in the normal game tooltip with the enchant, the gems and empty sockets.
- **Gain** is the change in gear score with the item. For an off-spec roll it compares with the off-spec gear seen on that player in the last
  45 days. If none was seen, it shows how close the item comes to the best of its kind, which says nothing about what they have now.
- **The raid ends** 10 seconds after you leave the group, and the next one counts from zero. After Disband and Reinvite it continues
  within two hours. After any other break use **Resume last**.
- **Who runs it.** The game only lets the master looter hand out items. With "Who can start a roll" set to leader and assistants, an
  assistant can run the roll and the master looter gives the item from the same list. Every one of them has to set that option.
- **Council.** Leader and assistants with the addon can vote. Votes are advice and show next to the names.
- Raiders without the addon just use `/roll`. Those with it get a small window with Main spec, Off-spec and Pass.

Use only one loot addon at a time. To keep another loot window, switch this one off in Options -> Loot and use `/crt roll [item]`.

## Invite from Raid-Helper

1. `/crt import`, paste the link of the event or raid plan and press **Read**. Addons cannot open web pages, so
   the link turns into the address of the event data.
2. Copy that address into your browser, copy everything on the page and paste it back. Press **Read** again.
3. Check the list. Composition groups come first (Group 1, Group 2, ...), followed by Bench, Tentative, Late and Absent sections.
   Click a section header to tick or untick everyone in it. Bench, late, tentative and absent players start unticked. If a Discord name is not the character name,
   click the character and type the right one; it is remembered for the next raid.
4. Press **Invite**. You can press it again later for those who did not join.
5. Once you are in a group, the bar above the list says who is missing. Red lines are players who should be here and are not, with the reason (offline, invited, not in guild).
   Orange lines on top are players in the group who are not on the list, and yellow means another group than in the composition. **Only problems** hides the rest.
6. Somebody is here under another name? Press **Match** on the red or the orange line and choose who it is. It is remembered like a typed name.
7. **Arrange groups** (raid leader or assistant) moves everybody into the group of the composition, one move at a time. It waits while you are in combat.
   Players without a place are only moved to make room. Press it again when more have joined.

A CSV with a `name` column, or names separated by commas or lines, works too.

## Saved data

Cooldowns survive `/reload` and logging out. WoW only writes saved data at those moments, so **a game
crash loses anything newer**. After a crash the addon asks other users in the group for running cooldowns.
The loot history, soft reserves and items won this raid are saved the same way. The history keeps the last 1000 items.

## Install

Copy the `CrusaderRaidTools` subfolder to `Interface/AddOns/CrusaderRaidTools` in the folder of your client.
