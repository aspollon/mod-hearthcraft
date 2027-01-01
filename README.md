# mod-hearthcraft

Professions done by hand, for a Conquest of Azeroth server (AzerothCore 3.3.5a). The first one is **cooking**.

Open the hearth with the button in the cooking window, the one on the minimap, or `/hearthcraft`. The ordinary profession
window stays exactly as it is: whoever does not want the game cooks as before.

**A round.** Choose what goes in, light the fire, and then:

- *Heat:* keep the left pointer in the golden field with the bellows. Every ingredient wants its own heat.
- *Add:* tap each ingredient when the ring closes around it.
- *Stir:* now and then, or the food cooks slowly, sticks and burns.
- *Off the fire:* when the right gauge stands in the bright field.

It is played with one mouse button, or with the keys 1, 2 and 3. The first round explains itself.

**How good it gets.** Burnt, simple, fine or masterful. Simple is what ordinary cooking makes. A fine dish does a quarter
more, a masterful one half again as much, and what it strengthens lasts twice as long.

**Known recipes** can be cooked up to twenty at once; that takes a little longer, not twenty times as long. If a whole pot
burns, half of it can be saved.

**New dishes.** One to four cooking ingredients that no recipe knows: a language model says what comes of them. The same
mixture gives the same dish for everyone on the realm. It goes into the cook's book with the name of who found it, and the
first time teaches a point of skill. An ingredient is whatever the game's own cooking recipes ask for, raw meat, and
everything one can eat or drink, except what a mage conjured.

**Dishes as ingredients.** What came out of a pot may go back into one: a stew with something added becomes a new dish of
its own, and that one may be cooked further, too. In the cookbook such a recipe hangs below the dish it grew out of. A dish
counts as itself however well it was cooked; the simple ones go into the pot first.

**With mod-everember.** The gentle flame of the reliquary knows the recipes of the cooks: the same things give the same dish
there. Shapes, companions and spells come out of the reliquary only.

## Needs

- For new dishes: mod-ollama-chat-coa with a language model. Learned recipes work without it.
- The add-on in `client/AddOns`. AFK Realm hands it out.
- No core patch and no client patch.

## For game masters

| Command | |
|---|---|
| `.hearthcraft find <letters>` | dishes by name, the newest first |
| `.hearthcraft delete <number or link>` | the realm forgets this invented dish; copies are gone at the next start |
| `.hearthcraft reset confirm` | the realm forgets every invented dish |

Do not remove the module while people carry such dishes: the server deletes items it does not know. Switch it off instead.
