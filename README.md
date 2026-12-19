# You Are Not Prepared

An addon for **WoW Forever** (Interface 16001). You keep profiles of the items you want in your bags, with a count for each. When something is missing at the right moment, a popup says "You are not prepared!" with Illidan's voice line, lists what is missing and can set waypoints to the cheapest place to get it.

## How to use it

- **Minimap button:** right-click opens a menu with your modes, "Show missing items", "Clear waypoints" while a route runs, the profile editor, test mode and the settings. Left-click opens the profile editor. Drag the button to move it around the minimap.
- **Slash commands:** `/yanp` opens or closes the profile editor, `/yanp show` shows the missing items, `/yanp test` starts or ends test mode, `/yanp settings` opens the settings, `/yanp clear` clears the waypoints.

### Profiles

The profile editor creates, renames, copies and deletes profiles. Delete needs a second click.

- **Items:** choose "Base items" in the List dropdown and add items by item id, by shift-clicking an item, or by dragging it from your bags onto the list. Then set the count you want in your bags. Only your bags count, not the bank.
- **Use on:** choose a character and tick "All specs", "Primary" or "Secondary". A character uses its "All specs" profile plus the profile of its current spec. The line "Also used by" shows the other characters that use the selected profile.
- **Modes:** a mode is an extra item list inside a profile. Create modes in the editor, then turn them on or off for the current character in the Modes submenu of the minimap menu. The items of active modes count together with the profile's base items.
- **Items in several lists:** when an item is in more than one active list, its counts add up. With the setting "Take the highest", the highest count wins instead.

### When the popup appears

The popup appears when one of these starts, and not again while it lasts:

- Entering a capital city of your faction (on by default).
- Leaving a capital city (off by default).
- Coming near a mailbox while another of your characters is in a capital city (on by default).
- Coming near a mailbox while another of your characters is near a mailbox and a source of a missing item (off by default).
- Coming near a vendor or auction house that sells a missing item (off by default).
- Opening a flight master's map when a vendor or auction house near it sells a missing item (on by default). Vendors and auction houses within the "Flight master range" setting count, 100 yards by default, and in a capital city the whole city.
- Moving away from a vendor that sells a missing item, farther than the "Leaving distance" setting, 50 yards by default (on by default). Not while on a flight path or dead.
- About to teleport away while within the leaving distance of a vendor that sells a missing item (on by default): starting a teleport, portal or hearthstone cast, using a teleport item, getting a summon, or pointing the mouse at a portal or teleport device. Walk-in portals, instance entrances and teleports offered by NPCs give no warning.

For the flight master, the vendor you leave and teleports, the items sold there come first in the list.

"Near" means within the "Nearby range" setting, 30 yards by default. Nothing missing means no popup, and nothing triggers inside instances. Other characters count with the place where you last played them, and only characters of the same faction count.

### The popup

The list of missing items starts collapsed; click its header to open it. Each row shows what you have and need and where to get the rest: "Vendor" or "Auction" with the price for the missing amount, or "No known source". Hover a row to see the item and the place; shift-click links the item.

"Set waypoints" starts a route to the cheapest source of each missing item, one stop at a time, nearest first. The current stop gets the game's map pin and a marker on screen that shows what to buy there. The route moves on when you reach the stop, open that vendor or auction house, or no longer miss its items. Sources on another continent are left out with a chat line. When the route ends, your own earlier map pin comes back. A reload or logout ends the route the same way. The map pin is never changed in combat or while the world map is open; the addon waits until both are over.

### Sources and prices

A vendor is used when your character can buy there: it is of your faction or neutral, and you have the reputation the item needs. An auction price is used when no vendor sells the item or the auction price is lower; the route then leads to the nearest auctioneer of your faction or a neutral one.

Supported price sources, asked in this order when the price source is "First available":

- TradeSkillMaster (DBMinBuyout)
- Auctionator
- FojjiCore (its own scan only)

Without any of them, only vendors are used.

The shipped data holds the vendors, auctioneers and mailboxes of Eastern Kingdoms and Kalimdor. The addon also learns the vendors (with their items and prices), auctioneers and mailboxes you visit. What it learns is shared by all characters of your account and replaces the shipped data of that vendor or auctioneer.

### Settings

In the game's settings under AddOns, "You Are Not Prepared": the triggers, the nearby range, the flight master range, the leaving distance, "Hide in combat", "Play sound", "Lock popup", "Popup scale", test mode, how items in several lists count, the price source and "Show minimap button". In test mode the popup shows and can be dragged; "Lock" ends test mode.

## Data source and licence

The vendor, auctioneer and mailbox data in `Data.lua` are generated from the open **VMaNGOS** world database (Vanilla 1.12, patch 10), https://github.com/vmangos/core, which is licensed under the GNU General Public License version 2. You Are Not Prepared is therefore distributed under the **GPL-2.0** as well; see `LICENSE`. `Data.lua` is a generated file and should not be edited by hand.
