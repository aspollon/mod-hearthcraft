# mod-hearthcraft

Professions with a window of their own, for a Conquest of Azeroth server (AzerothCore 3.3.5a). The first one is **cooking**.

Cooking opens the hearth; so do the button on the minimap and `/hearthcraft`. Lay one to four things into the places above the
pot, press *Prepare*, and watch them go in. Everything a trainer taught is in the cookbook beside it, up to twenty portions
at once. Whoever likes the game's own window better switches to it with the note on the wall; a button there leads back.

**New dishes.** One to four things that no recipe knows: a language model says what comes of them, and the pot simmers until
it has made up its mind. The same mixture gives the same dish for everyone on the realm. It goes into the cook's book with the
name of who found it, and the first time teaches a point of skill. An ingredient is whatever the game's own cooking recipes
ask for, raw meat, and everything one can eat or drink, except what a mage conjured.

**How good it is** belongs to the recipe. The realm decides it when a dish is found: common, uncommon, rare, epic, or, once in
a blue moon, legendary. More different things and better ones help. From then on it turns out that way every time. An uncommon
dish does 20% more than an ordinary one, a legendary one 110%, and what an epic or legendary one strengthens lasts twice as
long. What a trainer teaches is always common. A mixture nobody has cooked yet may burn at the first try (20%); the next try
works, and what one knows never fails.

**Dishes as ingredients.** What came out of a pot may go back into one: a stew with something added becomes a new dish of
its own, and that one may be cooked further, too. In the cookbook such a recipe hangs below the dish it grew out of. A splendid
dish that goes back into the pot does not become a poor one.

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
| `.hearthcraft delete <number or link>` | the realm forgets this invented dish and takes every copy |
| `.hearthcraft reset confirm` | the realm forgets every invented dish and takes every copy |

Do not remove the module while people carry such dishes: the server deletes items it does not know. Switch it off instead.
