// mod-hearthcraft: professions with a window of their own. The first one is cooking: one to four things go into a pot, for
// the recipes a cook has learned and for mixtures nobody ever tried.
//
// The window only says what goes in. The realm knows which things are ingredients and which recipes a hero has, lets the
// pot simmer, takes the ingredients and hands out the food.
//
// An invented dish is an item of its own: a copy of a real one with a number from FIRST_ENTRY on, served through the core's
// hook for runtime templates (LocalLevelScaling::ScaledItemTemplateOwner; the owner before us still gets everything
// else). The client learns the Item.dbc row from SMSG_PATCH_ITEM, as with CoA's own scaled items. How good it is was
// decided by the realm when it was found, and stays with the recipe. When such food is eaten, its effects are raised as
// they are calculated, so no new spells are needed.
//
// Mixtures nobody tried are named and described by the language model of mod-ollama-chat-coa, asked while the pot simmers.
// Their effect is that of a real dish, so its tooltip is right. Without a model only learned recipes can be cooked.
//
// Threads: chat runs inside map updates, the model answers on a worker. Both only leave a note; everything else happens in
// the world update. What eating does runs in map updates and keeps to g_mealLock.

#include "AllItemScript.h"
#include "Bag.h"
#include "Chat.h"
#include "CoaChatBridge.h"
#include "CraftLink.h"
#include "CommandScript.h"
#include "Config.h"
#include "DBCStores.h"
#include "DatabaseEnv.h"
#include "GameObject.h"
#include "GameTime.h"
#include "Item.h"
#include "LocalLevelScaling.h"
#include "Log.h"
#include "Map.h"
#include "ObjectAccessor.h"
#include "ObjectMgr.h"
#include "Opcodes.h"
#include "Player.h"
#include "ScriptMgr.h"
#include "SharedDefines.h"
#include "SpellAuraEffects.h"
#include "SpellAuras.h"
#include "SpellInfo.h"
#include "SpellMgr.h"
#include "World.h"
#include "WorldPacket.h"
#include "WorldSession.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <map>
#include <memory>
#include <mutex>
#include <random>
#include <set>
#include <shared_mutex>
#include <sstream>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace
{
    uint32 constexpr FIRST_ENTRY = 4940000, LAST_ENTRY = 4949999;   // between CoA's scaled items and mod-everember's
    uint32 constexpr MUSH = 9907010;
    uint32 constexpr PLAIN_DISH = 2681;        // Roasted Boar Meat: lends its look to a dish without one
    uint32 constexpr LAST_CLASSIC = 60000;     // food every client has
    uint32 constexpr COOKING = 185, COOKING_FIRE = 4;   // skill line; SpellFocusObject.dbc
    uint16 constexpr SMSG_PATCH_ITEM_ROW = 0x0932;
    uint32 constexpr MAX_IN = 4;

    // how good a dish is: the realm's own colours of things. What a trainer teaches is always simple.
    enum Grade : uint8 { BURNT, SIMPLE, FINE, RARE, EPIC, LEGENDARY };

    struct Cfg
    {
        bool on = true, cooking = true, needFire = false, invent = true;
        float simmer = 4.0f, perPortion = 0.5f;
        uint32 portions = 20;
        uint32 more[LEGENDARY + 1] = { 0, 0, 20, 45, 75, 110 };   // percent, by grade
        uint32 longer = 2, fail = 20, luck = 100;
        uint32 waitSeconds = 90, perMinute = 6;
        std::string tone = "a warm, homely voice with a dry joke now and then";
    } g;

    // ---- the dishes that are items of their own ------------------------------------------------------------------

    struct Dish
    {
        uint32 entry = 0, donor = 0, look = 0;
        uint8 grade = SIMPLE;
        std::string recipe, name, line;
        bool dead = false;                     // taken back by a game master; its number is never used again
        std::unique_ptr<ItemTemplate> proto;
    };

    std::shared_mutex g_dishLock;
    std::unordered_map<uint32, Dish> g_dishes;
    uint32 g_next = FIRST_ENTRY;
    LocalLevelScaling::ScaledItemTemplateResolver g_before = nullptr;

    bool Ours(uint32 entry) { return entry >= FIRST_ENTRY && entry <= LAST_ENTRY; }

    // Some looks have no icon at all: the game would show a question mark.
    bool HasIcon(uint32 display)
    {
        ItemDisplayInfoEntry const* x = display ? sItemDisplayInfoStore.LookupEntry(display) : nullptr;
        return x && x->inventoryIcon && *x->inventoryIcon;
    }

    std::unique_ptr<ItemTemplate> Build(Dish const& d)
    {
        ItemTemplate const* donor = sObjectMgr->GetItemTemplate(d.donor);
        ItemTemplate const* look = sObjectMgr->GetItemTemplate(d.look);
        if (!donor)
            return nullptr;
        auto t = std::make_unique<ItemTemplate>(*donor);
        t->ItemId = d.entry;
        t->Name1 = d.name;
        t->Quality = std::clamp<uint32>(d.grade, ITEM_QUALITY_NORMAL, ITEM_QUALITY_LEGENDARY);
        // the green line below it is the client's own and shows what plain food does: here is what this one adds
        uint32 const percent = g.more[std::min<uint8>(d.grade, LEGENDARY)];
        std::string const more = !percent ? "" : "Does " + std::to_string(percent) + "% more than it says" +
            (d.grade >= EPIC && g.longer > 1 ? ", and what it strengthens lasts " + (g.longer == 2 ? std::string("twice") : std::to_string(g.longer) + " times") + " as long." : ".");
        t->Description = d.line + (d.line.empty() || more.empty() ? "" : " ") + more;
        if (look && HasIcon(look->DisplayInfoID))
            t->DisplayInfoID = look->DisplayInfoID;
        else if (!HasIcon(t->DisplayInfoID))
            if (ItemTemplate const* plain = sObjectMgr->GetItemTemplate(PLAIN_DISH))
                t->DisplayInfoID = plain->DisplayInfoID;
        t->StartQuest = 0; t->PageText = 0; t->MaxCount = 0; t->Area = 0; t->Map = 0; t->Duration = 0; t->HolidayId = 0;
        t->ItemLimitCategory = 0; t->ScriptId = 0; t->BuyPrice = 0; t->Bonding = NO_BIND;
        t->RequiredReputationFaction = 0; t->RequiredReputationRank = 0;
        t->SellPrice = uint32(donor->SellPrice * (1.0f + 0.25f * (std::max<uint8>(d.grade, SIMPLE) - SIMPLE)));
        t->Stackable = std::max<int32>(20, t->Stackable);
        t->Flags = ItemFlags(t->Flags & ~(ITEM_FLAG_HAS_LOOT | ITEM_FLAG_CONJURED));
        return t;
    }

    ItemTemplate const* DishTemplate(uint32 entry)
    {
        if (!Ours(entry))
            return nullptr;
        {
            std::shared_lock lock(g_dishLock);
            auto it = g_dishes.find(entry);
            if (it == g_dishes.end())
                return nullptr;
            if (it->second.proto)
                return it->second.proto.get();
        }
        // built when first asked for: this list is loaded before the realm's own item templates are
        std::unique_lock lock(g_dishLock);
        auto it = g_dishes.find(entry);
        if (it == g_dishes.end())
            return nullptr;
        if (!it->second.proto)
            it->second.proto = Build(it->second);
        return it->second.proto.get();
    }

    ItemTemplate const* Resolve(uint32 entry)
    {
        if (Ours(entry))
            return DishTemplate(entry);
        return g_before ? g_before(entry) : nullptr;
    }

    // ---- small helpers -------------------------------------------------------------------------------------------

    std::mt19937 g_rng{ std::random_device{}() };
    uint32 Rand(uint32 a, uint32 b) { return a >= b ? a : std::uniform_int_distribution<uint32>(a, b)(g_rng); }   // world thread

    bool Real(Player* p) { return p && p->GetSession() && !p->GetSession()->IsBot(); }

    void Send(Player* p, std::string const& body)
    {
        WorldPacket data;
        ChatHandler::BuildChatPacket(data, CHAT_MSG_WHISPER, LANG_ADDON, p, p, "HCR\t" + body);
        p->SendDirectMessage(&data);
    }

    void Say(Player* p, std::string const& text) { ChatHandler(p->GetSession()).SendSysMessage("|cffffc864Hearthcraft:|r " + text); }

    void SendRow(Player* p, ItemTemplate const* t)
    {
        if (!t)
            return;
        WorldPacket data(SMSG_PATCH_ITEM_ROW, 8 * 4);
        data << uint32(t->ItemId) << uint32(t->Class) << uint32(t->SubClass) << uint32(t->SoundOverrideSubclass)
             << uint32(t->Material) << uint32(t->DisplayInfoID) << uint32(t->InventoryType) << uint32(t->Sheath);
        p->SendDirectMessage(&data);
    }

    bool NeedsRow(uint32 entry) { return Ours(entry) || entry == MUSH; }

    std::string JsonField(std::string const& text, char const* key)
    {
        size_t at = text.find(std::string("\"") + key + "\"");
        if (at == std::string::npos || (at = text.find(':', at)) == std::string::npos)
            return "";
        at = text.find_first_not_of(" \t\r\n", at + 1);
        if (at == std::string::npos)
            return "";
        std::string out;
        if (text[at] != '"')
        {
            while (at < text.size() && text[at] != ',' && text[at] != '}' && text[at] != '\n' && text[at] != ' ')
                out += text[at++];
            return out;
        }
        for (++at; at < text.size() && text[at] != '"'; ++at)
        {
            if (text[at] != '\\' || at + 1 >= text.size()) { out += text[at]; continue; }
            char const c = text[++at];
            if (c == 'n' || c == 'r' || c == 't') out += ' ';
            else if (c == 'u' && at + 4 < text.size())
            {
                uint32 const u = uint32(std::strtoul(text.substr(at + 1, 4).c_str(), nullptr, 16));
                out += u == 0x2019 || u == 0x2018 ? "'" : u == 0x2014 || u == 0x2013 ? "-" : u < 128 ? std::string(1, char(u)) : "";
                at += 4;
            }
            else out += c;
        }
        return out;
    }

    // what the model wrote, fit for a tooltip: one line, no colour codes, no quotes around it
    std::string Clean(std::string const& s, size_t most)
    {
        std::string out;
        for (char c : s)
            if (c != '|' && c != '"' && c != '\\' && c != '*' && c != '#' && uint8(c) >= 32)
                out += c;
        while (!out.empty() && (out.front() == ' ' || out.front() == '\'')) out.erase(out.begin());
        while (!out.empty() && out.back() == ' ') out.pop_back();
        if (out.size() > most)
        {
            size_t cut = out.rfind(most > 80 ? '.' : ' ', most - 1);
            out.resize(cut == std::string::npos || cut < most / 3 ? most : cut + (most > 80 ? 1 : 0));
            while (!out.empty() && (uint8(out.back()) & 0xC0) == 0x80) out.pop_back();
        }
        return out;
    }

    std::string Sql(std::string s) { CharacterDatabase.EscapeString(s); return s; }

    // a name inside a message whose parts are kept apart by these signs
    std::string Plain(std::string s)
    {
        for (char& c : s)
            if (c == '\t' || c == ';' || c == ':' || c == '|') c = ' ';
        return s;
    }

    // ---- what the game knows about cooking (built once at startup, read only afterwards) --------------------------

    struct Taught { uint32 spell = 0, product = 0, count = 1; std::vector<std::pair<uint32, uint32>> need; };
    std::vector<Taught> g_taught;
    std::unordered_map<uint32, size_t> g_bySpell;
    std::set<uint32> g_ingredients;            // whatever any cooking recipe asks for, and what a cook made of it
    std::unordered_set<uint32> g_edible;       // and everything else one can eat or drink; the window asks for what is in the bags

    struct Meal { ItemTemplate const* item; std::string does; };
    std::vector<Meal> g_meals;                 // real food whose effect a new dish may have

    bool Presentable(ItemTemplate const* t)
    {
        if (t->ItemId > LAST_CLASSIC || !HasIcon(t->DisplayInfoID) || t->Name1.size() < 4)
            return false;
        for (char const* bad : { "Test", "TEST", "Monster", "Deprecated", "DEPRECATED", "OLD", "PH]", "[PH", "Unused", "UNUSED", "QA", "DEBUG", "(old", "Conjured", "zz", "DND" })
            if (t->Name1.find(bad) != std::string::npos)
                return false;
        return true;
    }

    // What a dish does besides filling the stomach: "stamina and spirit". Empty: nothing.
    std::string Strengthens(SpellInfo const* food)
    {
        static char const* const stats[] = { "strength", "agility", "stamina", "intellect", "spirit" };
        std::vector<std::string> out;
        auto add = [&out](std::string const& x) { if (std::find(out.begin(), out.end(), x) == out.end()) out.push_back(x); };
        for (SpellEffectInfo const& e : food->Effects)
        {
            SpellInfo const* fed = e.TriggerSpell ? sSpellMgr->GetSpellInfo(e.TriggerSpell) : nullptr;
            if (!fed)
                continue;
            for (SpellEffectInfo const& x : fed->Effects)
                switch (x.ApplyAuraName)
                {
                    case SPELL_AURA_MOD_STAT: if (x.MiscValue >= 0 && x.MiscValue < 5) add(stats[x.MiscValue]); else add("every attribute"); break;
                    case SPELL_AURA_MOD_ATTACK_POWER: case SPELL_AURA_MOD_RANGED_ATTACK_POWER: add("attack power"); break;
                    case SPELL_AURA_MOD_DAMAGE_DONE: case SPELL_AURA_MOD_HEALING_DONE: add("spell power"); break;
                    case SPELL_AURA_MOD_POWER_REGEN: add("mana regeneration"); break;
                    case SPELL_AURA_MOD_RATING:
                        add((x.MiscValue & (1 << CR_HIT_MELEE)) ? "hit" : (x.MiscValue & (1 << CR_CRIT_MELEE)) ? "critical strike" : (x.MiscValue & (1 << CR_HASTE_MELEE)) ? "haste" :
                            (x.MiscValue & (1 << CR_EXPERTISE)) ? "expertise" : (x.MiscValue & (1 << CR_ARMOR_PENETRATION)) ? "armor penetration" : "skill in battle");
                        break;
                    case SPELL_AURA_MOD_RESISTANCE: add("resistance"); break;
                    default: break;
                }
        }
        std::string s;
        for (size_t i = 0; i < out.size() && i < 3; ++i)
            s += (i ? " and " : "") + out[i];
        return s;
    }

    // Food, drink, and raw meat. What a mage conjures costs nothing, so nothing comes of it.
    bool Edible(ItemTemplate const* t)
    {
        if (t->HasFlag(ITEM_FLAG_CONJURED) || t->StartQuest || t->Bonding == BIND_QUEST_ITEM || t->Bonding == BIND_QUEST_ITEM1 || t->ItemId == MUSH)
            return false;
        if (t->Class == ITEM_CLASS_TRADE_GOODS)
            return t->SubClass == ITEM_SUBCLASS_MEAT;
        if (t->Class != ITEM_CLASS_CONSUMABLE || t->SubClass != ITEM_SUBCLASS_FOOD)
            return false;
        for (auto const& x : t->Spells)
            if (SpellInfo const* s = x.SpellId > 0 && x.SpellTrigger == ITEM_SPELLTRIGGER_ON_USE ? sSpellMgr->GetSpellInfo(uint32(x.SpellId)) : nullptr)
                if (s->HasAura(SPELL_AURA_MOD_REGEN) || s->HasAura(SPELL_AURA_MOD_POWER_REGEN) || s->HasAura(SPELL_AURA_OBS_MOD_HEALTH) ||
                    s->HasAura(SPELL_AURA_OBS_MOD_POWER) || s->HasEffect(SPELL_EFFECT_INEBRIATE))
                    return true;
        return false;
    }

    void Index()
    {
        std::unordered_set<uint32> seen;
        for (uint32 i = 0; i < sSkillLineAbilityStore.GetNumRows(); ++i)
        {
            SkillLineAbilityEntry const* a = sSkillLineAbilityStore.LookupEntry(i);
            SpellInfo const* s = a && a->SkillLine == COOKING && seen.insert(a->Spell).second ? sSpellMgr->GetSpellInfo(a->Spell) : nullptr;
            if (!s)
                continue;
            Taught t;
            t.spell = s->Id;
            for (SpellEffectInfo const& e : s->Effects)
                if (!t.product && e.Effect == SPELL_EFFECT_CREATE_ITEM && e.ItemType)
                {
                    t.product = e.ItemType;
                    t.count = std::max<int32>(1, e.CalcValue());
                }
            if (!t.product || !sObjectMgr->GetItemTemplate(t.product))
                continue;
            for (uint32 r = 0; r < MAX_SPELL_REAGENTS; ++r)
                if (s->Reagent[r] > 0 && s->ReagentCount[r] > 0 && sObjectMgr->GetItemTemplate(uint32(s->Reagent[r])))
                    t.need.emplace_back(uint32(s->Reagent[r]), s->ReagentCount[r]);
            if (t.need.empty())
                continue;
            for (auto const& [item, count] : t.need)
                g_ingredients.insert(item);
            // a finished dish may go back into the pot
            if (ItemTemplate const* made = sObjectMgr->GetItemTemplate(t.product); made->Class == ITEM_CLASS_CONSUMABLE && made->SubClass == ITEM_SUBCLASS_FOOD)
                g_ingredients.insert(t.product);
            g_bySpell[t.spell] = g_taught.size();
            g_taught.push_back(std::move(t));
        }
        for (auto const& [id, t] : *sObjectMgr->GetItemTemplateStore())
        {
            if (!Ours(id) && Edible(&t))
                g_edible.insert(id);
            if (t.Class != ITEM_CLASS_CONSUMABLE || t.SubClass != ITEM_SUBCLASS_FOOD || !Presentable(&t) || t.RequiredSkill || t.HolidayId || t.Area || t.Map || t.MaxCount ||
                t.Quality > ITEM_QUALITY_UNCOMMON || t.Quality < ITEM_QUALITY_NORMAL || t.Spells[0].SpellId <= 0 || t.Spells[0].SpellTrigger != ITEM_SPELLTRIGGER_ON_USE)
                continue;
            SpellInfo const* s = sSpellMgr->GetSpellInfo(uint32(t.Spells[0].SpellId));
            if (!s || !s->HasAura(SPELL_AURA_MOD_REGEN))   // food fills; drinks and jokes are something else
                continue;
            g_meals.push_back({ &t, Strengthens(s) });
        }
        LOG_INFO("server.loading", ">> Hearthcraft: {} cooking recipes, {} ingredients, {} things to eat or drink, {} dishes to draw on, {} of its own", g_taught.size(), g_ingredients.size(), g_edible.size(), g_meals.size(), g_dishes.size());
    }

    // ---- recipes --------------------------------------------------------------------------------------------------

    // A mixture somebody found: the same things always give the same dish, for everyone on the realm. Its key is the sorted
    // numbers of its things, "2672+4537"; a recipe from a trainer is "s2538".
    struct Found { uint32 donor = 0, look = 0, finder = 0; uint8 quality = SIMPLE; std::string by, name, line; };
    std::map<std::string, Found> g_found;
    std::unordered_map<uint32, std::map<std::string, uint8>> g_known;    // hero -> recipe -> the best that came of it
    std::unordered_map<uint32, uint32> g_minute, g_asks;

    std::vector<uint32> PartsOf(std::string const& key)
    {
        std::vector<uint32> out;
        std::istringstream in(key);
        for (std::string x; std::getline(in, x, '+');)
            out.push_back(uint32(std::strtoul(x.c_str(), nullptr, 10)));
        return out;
    }

    // How good a dish is belongs to its recipe: it was decided when somebody found it. What a trainer teaches is simple.
    uint8 QualityOf(std::string const& recipe)
    {
        auto it = recipe[0] == 's' ? g_found.end() : g_found.find(recipe);
        return it == g_found.end() ? uint8(SIMPLE) : it->second.quality;
    }

    // The dish of a recipe. A trainer's is the game's own item.
    uint32 DishOf(std::string const& recipe)
    {
        uint8 const grade = QualityOf(recipe);
        uint32 donor = 0, look = 0;
        std::string name, line;
        if (recipe[0] == 's')
        {
            auto it = g_bySpell.find(uint32(std::strtoul(recipe.c_str() + 1, nullptr, 10)));
            ItemTemplate const* t = it == g_bySpell.end() ? nullptr : sObjectMgr->GetItemTemplate(g_taught[it->second].product);
            return t ? t->ItemId : 0;
        }
        else
        {
            auto it = g_found.find(recipe);
            if (it == g_found.end())
                return 0;
            donor = it->second.donor;
            look = it->second.look;
            name = it->second.name;
            line = it->second.line;
        }
        std::unique_lock lock(g_dishLock);
        for (auto const& [entry, d] : g_dishes)
            if (d.grade == grade && !d.dead && d.recipe == recipe)
                return entry;
        if (g_next > LAST_ENTRY)
        {
            LOG_ERROR("module", "Hearthcraft: all numbers for dishes are used up");
            return donor;
        }
        Dish d;
        d.entry = g_next;
        d.donor = donor; d.look = look; d.grade = grade; d.recipe = recipe; d.name = name; d.line = line;
        d.proto = Build(d);
        if (!d.proto)
            return donor;
        ++g_next;
        // written down before anybody holds one: a number without a template would be gone at the next login
        CharacterDatabase.DirectExecute("INSERT INTO `hearthcraft_dish` (`entry`, `recipe`, `grade`, `donor`, `look`, `name`, `line`) VALUES ({}, '{}', {}, {}, {}, '{}', '{}')",
            d.entry, Sql(recipe), uint32(grade), donor, look, Sql(name), Sql(line));
        uint32 const entry = d.entry;
        g_dishes.emplace(entry, std::move(d));
        return entry;
    }

    bool Knows(Player* p, std::string const& recipe)
    {
        if (recipe[0] == 's')
        {
            uint32 const spell = uint32(std::strtoul(recipe.c_str() + 1, nullptr, 10));
            return g_bySpell.count(spell) && p->HasSpell(spell);
        }
        auto const& mine = g_known[p->GetGUID().GetCounter()];
        return mine.count(recipe) && g_found.count(recipe);
    }

    std::vector<std::pair<uint32, uint32>> NeedOf(std::string const& recipe)
    {
        if (recipe[0] == 's')
        {
            auto it = g_bySpell.find(uint32(std::strtoul(recipe.c_str() + 1, nullptr, 10)));
            return it == g_bySpell.end() ? std::vector<std::pair<uint32, uint32>>() : g_taught[it->second].need;
        }
        std::map<uint32, uint32> sum;
        for (uint32 x : PartsOf(recipe)) ++sum[x];
        return { sum.begin(), sum.end() };
    }

    // DISH key, item, quality, T(aught) or F(ound), main ingredient, name, finder, "id:count:name;..."
    void SendDish(Player* p, std::string const& recipe)
    {
        uint32 const entry = DishOf(recipe);
        ItemTemplate const* t = sObjectMgr->GetItemTemplate(entry);
        auto const need = NeedOf(recipe);
        if (!t || need.empty())
            return;
        if (NeedsRow(entry))
            SendRow(p, t);
        std::string parts, main;
        for (auto const& [item, count] : need)
            if (ItemTemplate const* x = sObjectMgr->GetItemTemplate(item))
            {
                // sorted under what it is made of: meat and fish before spices and flour
                if (main.empty() || (x->Class == ITEM_CLASS_TRADE_GOODS && x->SubClass == ITEM_SUBCLASS_MEAT && main.back() != '\1'))
                    main = Plain(x->Name1) + (x->Class == ITEM_CLASS_TRADE_GOODS && x->SubClass == ITEM_SUBCLASS_MEAT ? "\1" : "");
                parts += (parts.empty() ? "" : ";") + std::to_string(item) + ":" + std::to_string(count) + ":" + Plain(x->Name1);
            }
        if (!main.empty() && main.back() == '\1') main.pop_back();
        bool const taught = recipe[0] == 's';
        Send(p, "DISH\t" + recipe + "\t" + std::to_string(entry) + "\t" + std::to_string(uint32(QualityOf(recipe))) + "\t" + (taught ? "T" : "F") + "\t" + main + "\t" +
            Plain(t->Name1) + "\t" + (taught ? std::string() : g_found[recipe].by) + "\t" + parts);
    }

    void Remember(Player* p, std::string const& recipe)
    {
        uint8& known = g_known[p->GetGUID().GetCounter()][recipe];
        if (!known)
        {
            known = QualityOf(recipe);
            CharacterDatabase.Execute("REPLACE INTO `hearthcraft_known` (`guid`, `recipe`, `grade`) VALUES ({}, '{}', {})", p->GetGUID().GetCounter(), Sql(recipe), uint32(known));
        }
        SendDish(p, recipe);
    }

    // ---- a pot on the fire ------------------------------------------------------------------------------------------

    // ---- dishes as ingredients ---------------------------------------------------------------------------------------

    // A dish counts as itself: older ones may be there in several qualities, recipes name the one the recipe makes now.
    uint32 BaseOf(uint32 item)
    {
        if (!Ours(item))
            return item;
        std::string recipe;
        {
            std::shared_lock lock(g_dishLock);
            auto it = g_dishes.find(item);
            if (it == g_dishes.end() || it->second.dead)
                return 0;
            recipe = it->second.recipe;
            if (recipe[0] != 's' && !g_found.count(recipe))
            {
                // of a recipe nobody knows any more: the plainest there is
                uint32 least = item;
                uint8 grade = it->second.grade;
                for (auto const& [entry, d] : g_dishes)
                    if (!d.dead && d.recipe == recipe && (d.grade < grade || (d.grade == grade && entry < least)))
                        least = entry, grade = d.grade;
                return least;
            }
        }
        return DishOf(recipe);
    }

    // The simple dish first, then the better ones: the good food is the last to go into the pot.
    std::vector<uint32> VersionsOf(uint32 base)
    {
        std::vector<std::pair<uint8, uint32>> found{ { uint8(SIMPLE), base } };
        std::shared_lock lock(g_dishLock);
        std::set<std::string> recipes;
        if (Ours(base))
        {
            if (auto it = g_dishes.find(base); it != g_dishes.end())
                recipes.insert(it->second.recipe);
        }
        else
            for (Taught const& t : g_taught)
                if (t.product == base)
                    recipes.insert("s" + std::to_string(t.spell));
        if (!recipes.empty())
            for (auto const& [entry, d] : g_dishes)
                if (entry != base && !d.dead && recipes.count(d.recipe))
                    found.emplace_back(d.grade, entry);
        std::sort(found.begin(), found.end());
        std::vector<uint32> out;
        for (auto const& [grade, entry] : found) out.push_back(entry);
        return out;
    }

    bool MayGoIn(uint32 base) { return base && (Ours(base) || g_ingredients.count(base) || g_edible.count(base)); }

    // What went into a dish, in words: for the storyteller.
    std::string MadeOf(uint32 dish)
    {
        std::string recipe, out;
        {
            std::shared_lock lock(g_dishLock);
            if (auto it = g_dishes.find(dish); it != g_dishes.end())
                recipe = it->second.recipe;
        }
        if (recipe.empty())
            for (Taught const& t : g_taught)
                if (t.product == dish)
                    recipe = "s" + std::to_string(t.spell);
        if (!recipe.empty())
            for (auto const& [item, count] : NeedOf(recipe))
                if (ItemTemplate const* t = sObjectMgr->GetItemTemplate(item))
                    out += (out.empty() ? "" : ", ") + t->Name1;
        return out;
    }

    // For the other modules: what cooking makes of exactly these things.
    std::pair<uint32, uint32> KnownDish(std::vector<uint32> const& items)
    {
        if (!g.cooking)
            return { 0, 0 };
        std::vector<uint32> things;
        for (uint32 x : items)
            if (things.push_back(BaseOf(x)); !MayGoIn(things.back()))
                return { 0, 0 };
        std::sort(things.begin(), things.end());
        std::string key;
        std::map<uint32, uint32> sum;
        for (uint32 x : things)
        {
            key += (key.empty() ? "" : "+") + std::to_string(x);
            ++sum[x];
        }
        if (g_found.count(key))
            return { DishOf(key), 1 };
        for (Taught const& t : g_taught)
            if (std::map<uint32, uint32>(t.need.begin(), t.need.end()) == sum)
                return { t.product, t.count };
        return { 0, 0 };
    }

    std::string const Schema = R"({"type":"object","properties":{"sense":{"type":"boolean"},"look":{"type":"integer"},"effect":{"type":"integer"},"name":{"type":"string"},"line":{"type":"string"}},)"
        R"("required":["sense","look","effect","name","line"]})";

    struct Round
    {
        std::string recipe;                    // empty until the model has answered, for a mixture nobody tried
        std::string mixture;                   // its key
        std::map<uint32, uint32> need;         // for all portions
        uint32 portions = 1;
        std::chrono::steady_clock::time_point ready;   // it simmers so long at least
        time_t begun = 0;
        uint8 quality = SIMPLE;                // what an invention will be
        // an invention under way
        uint32 job = 0, tries = 0;
        time_t asked = 0;
        std::string prompt;
        std::vector<ItemTemplate const*> looks;
        std::vector<Meal const*> effects;
        bool nonsense = false, burnt = false;
    };
    std::unordered_map<uint32, Round> g_rounds;   // by hero; world thread
    std::set<std::pair<uint32, std::string>> g_failed;   // who burnt which new mixture: the next try works

    char const* QualityWord(uint8 q)
    {
        static char const* const words[] = { "ruined", "plain", "good", "rare", "exquisite", "legendary" };
        return words[std::min<uint8>(q, LEGENDARY)];
    }

    // How good an invention turns out. More things and better things in the pot help; most dishes are food, no more.
    uint8 RollQuality(std::vector<uint32> const& parts)
    {
        uint32 best = ITEM_QUALITY_NORMAL;
        for (uint32 x : parts)
            if (ItemTemplate const* t = sObjectMgr->GetItemTemplate(x))
                best = std::clamp<uint32>(t->Quality, best, ITEM_QUALITY_LEGENDARY);
        float const n = float(std::set<uint32>(parts.begin(), parts.end()).size()) - 1.0f, luck = g.luck / 100.0f * (1.0f + 0.5f * float(best - ITEM_QUALITY_NORMAL));
        // of a thousand
        float const legend = (3.0f + 4.0f * n) * luck, epic = (20.0f + 15.0f * n) * luck, rare = (90.0f + 40.0f * n) * luck, good = (330.0f + 60.0f * n) * luck;
        float const roll = float(Rand(0, 999));
        uint8 const q = roll < legend ? LEGENDARY : roll < legend + epic ? EPIC : roll < legend + epic + rare ? RARE : roll < legend + epic + rare + good ? FINE : SIMPLE;
        // a splendid dish that goes back into the pot does not become a poor one
        return std::max<uint8>(q, uint8(best - 1));
    }
    uint32 g_jobId = 0;

    struct Answer { uint32 hero, job; bool ok; std::string text; };
    std::mutex g_answerLock;
    std::vector<Answer> g_answers;

    void Fail(Player* p, std::string const& why) { Send(p, "FAIL\t" + why); }

    void StandUp(Player* p)
    {
        if (p->GetUInt32Value(UNIT_NPC_EMOTESTATE) == EMOTE_STATE_USE_STANDING)
            p->ClearEmoteState();
    }

    bool AskModel(uint32 hero, Round& r)
    {
        ++r.tries;
        r.asked = GameTime::GetGameTime().count();
        uint32 const job = r.job;
        auto done = [hero, job](bool ok, std::string const& text)
        {
            std::lock_guard<std::mutex> lock(g_answerLock);
            g_answers.push_back({ hero, job, ok, text });
        };
        return r.tries > 1 ? CoaChatBridge::GenerateJsonElsewhere(r.prompt, 300, Schema, done) : CoaChatBridge::GenerateJson(r.prompt, 300, Schema, done);
    }

    void Compose(Player* p, Round& r)
    {
        std::vector<uint32> const parts = PartsOf(r.mixture);
        // how strong it may be: what went in, and who cooks
        uint32 level = 1;
        for (uint32 x : parts)
            if (ItemTemplate const* t = sObjectMgr->GetItemTemplate(x))
                level = std::max<uint32>(level, t->ItemLevel);
        level = std::min<uint32>({ level, p->GetLevel(), 5u + p->GetSkillValue(COOKING) / 5u });

        // of each effect the strongest dish this cook could make
        std::map<std::string, Meal const*> best;
        for (Meal const& m : g_meals)
            if (m.item->RequiredLevel <= level)
                if (Meal const*& b = best[m.does]; !b || std::tie(m.item->RequiredLevel, m.item->ItemLevel) > std::tie(b->item->RequiredLevel, b->item->ItemLevel))
                    b = &m;
        for (auto const& [does, m] : best)
            if (m->item->RequiredLevel + 12 >= level)
                r.effects.push_back(m);
        if (r.effects.empty())
            for (auto const& [does, m] : best)
                r.effects.push_back(m);
        std::shuffle(r.effects.begin(), r.effects.end(), g_rng);
        if (r.effects.size() > 10)
            r.effects.resize(10);
        std::vector<Meal const*> all;
        for (Meal const& m : g_meals) all.push_back(&m);
        std::shuffle(all.begin(), all.end(), g_rng);
        std::set<uint32> shown;
        for (Meal const* m : all)
            if (r.looks.size() < 16 && shown.insert(m->item->DisplayInfoID).second)
                r.looks.push_back(m->item);

        static char const* const moods[] = { "hearty", "sly", "funny", "homesick", "wondrous", "tender", "gloomy", "absurd", "festive", "boastful", "suspicious", "plain" };
        std::ostringstream o;
        o << "You are the storyteller of a World of Warcraft realm. " << p->GetName() << " stands at a stone hearth and cooks something in one pot that nobody ever cooked before. You name the dish. "
             "It turns out " << QualityWord(r.quality) << (r.quality >= EPIC ? ": a dish people travel for, and its name and its line may show it. " : r.quality <= SIMPLE ? ": honest everyday food. " : ". ") <<
             "It leans towards the " << moods[Rand(0, uint32(std::size(moods)) - 1)] << ".\n\nInto the pot went:\n";
        bool again = false;
        for (uint32 x : parts)
            if (ItemTemplate const* t = sObjectMgr->GetItemTemplate(x))
            {
                std::string const from = MadeOf(x);
                again = again || !from.empty();
                o << "- " << t->Name1 << (from.empty() ? "" : " (a finished dish, made of " + from + ")") << (t->Description.empty() ? "" : ": " + t->Description.substr(0, 100)) << "\n";
            }
        if (parts.size() == 1)
            o << "Nothing else went in: the dish is this one thing, simply and well prepared, and its name adds no other ingredient.\n";
        if (again)
            o << "A finished dish went back into the pot. The new one is what becomes of it: one can still tell what it was, and what was added has changed it.\n";
        o << "\n\"look\": which of these existing dishes it looks like, by number. Take one with similar things in it:\n";
        for (size_t i = 0; i < r.looks.size(); ++i)
            o << i + 1 << ". " << r.looks[i]->Name1 << "\n";
        o << "\n\"effect\": what it does to those who eat it, by number. It should follow from what is in it:\n";
        for (size_t i = 0; i < r.effects.size(); ++i)
            o << i + 1 << ". " << (r.effects[i]->does.empty() ? "it fills the stomach, nothing more" : "it strengthens " + r.effects[i]->does) << "\n";
        o << "\n\"name\": two to four words, at most 30 letters, the name of a real dish that tells what is in it. Not a name from the lists.\n"
             "\"line\": one sentence, at most 90 letters, the yellow line under the item, about its taste, its smell or its cook, with " << (g.tone.empty() ? "a plain voice" : g.tone)
          << ". No numbers, no game terms, nothing from our world.\n"
             "\"sense\": false only when these things can never become food, not even bad food; otherwise true.\n"
             "Write in English. Answer with the JSON object only.";
        r.prompt = o.str();
    }

    uint32 CountOf(Player* p, uint32 item)
    {
        uint32 n = 0;
        for (uint32 x : VersionsOf(item)) n += p->GetItemCount(x, false);
        return n;
    }

    void TakeFrom(Player* p, uint32 item, uint32 count)
    {
        for (uint32 x : VersionsOf(item))
            if (uint32 const n = std::min(count, p->GetItemCount(x, false)))
            {
                p->DestroyItemCount(x, n, true);
                count -= n;
            }
    }

    bool HasAll(Player* p, std::map<uint32, uint32> const& need)
    {
        for (auto const& [item, count] : need)
            if (CountOf(p, item) < count)
                return false;
        return true;
    }

    // COOK <recipe or -> <portions> [thing ...]
    void Begin(Player* p, std::string const& recipe, uint32 portions, std::vector<uint32> things)
    {
        uint32 const me = p->GetGUID().GetCounter();
        if (!g.cooking) return Fail(p, "The hearth is cold on this realm.");
        if (g_rounds.count(me)) return Fail(p, "The last pot is still simmering.");
        if (!p->HasSkill(COOKING)) return Fail(p, "You have never learned to cook. A cooking trainer will show you.");
        if (p->IsInCombat() || !p->IsAlive()) return Fail(p, "Not in the middle of a fight.");
        if (p->IsMounted() || p->IsInFlight()) return Fail(p, "Not from the saddle.");
        if (g.needFire)
        {
            GameObject* fire = p->FindNearestGameObjectOfType(GAMEOBJECT_TYPE_SPELL_FOCUS, 10.0f);
            if (!fire || fire->GetGOInfo()->spellFocus.focusId != COOKING_FIRE)
                return Fail(p, "You need a cooking fire nearby.");
        }

        Round r;
        r.begun = GameTime::GetGameTime().count();
        if (recipe != "-")
        {
            if (recipe.empty() || !Knows(p, recipe)) return Fail(p, "You do not know that recipe.");
            r.recipe = recipe;
            r.portions = std::clamp<uint32>(portions, 1, g.portions);
            for (auto const& [item, count] : NeedOf(recipe)) r.need[item] += count * r.portions;
        }
        else
        {
            if (!g.invent) return Fail(p, "Only learned recipes are cooked on this realm.");
            if (things.empty() || things.size() > MAX_IN) return Fail(p, "A new dish needs one to four ingredients.");
            for (uint32& x : things) x = BaseOf(x);
            std::sort(things.begin(), things.end());
            for (uint32 x : things)
            {
                if (!MayGoIn(x)) return Fail(p, "No cook would put that into a pot.");
                ++r.need[x];
                r.mixture += (r.mixture.empty() ? "" : "+") + std::to_string(x);
            }
            if (things.size() == 1 && Ours(things[0])) return Fail(p, "A finished dish needs something added to it.");
        }
        if (!HasAll(p, r.need)) return Fail(p, "You do not have enough of everything.");
        if (recipe == "-")
        {
            if (g_found.count(r.mixture))
                r.recipe = r.mixture;          // somebody was quicker: the same comes of it
            else if (Rand(1, 100) <= g.fail && g_failed.emplace(me, r.mixture).second)
                r.burnt = true;                // what nobody has cooked yet may burn the first time
            else
            {
                uint32 const minute = uint32(r.begun / 60);
                if (g_minute[me] != minute) { g_minute[me] = minute; g_asks[me] = 0; }
                if (++g_asks[me] > g.perMinute) return Fail(p, "Let the hearth breathe for a moment.");
                r.job = ++g_jobId;
                r.quality = RollQuality(PartsOf(r.mixture));
                Compose(p, r);
                if (r.effects.empty() || r.looks.empty() || !AskModel(me, r))
                    return Fail(p, "No idea comes to you just now. Try again in a while; learned recipes always work.");
            }
        }
        float const seconds = g.simmer + g.perPortion * float(r.portions - 1);
        r.ready = std::chrono::steady_clock::now() + std::chrono::milliseconds(uint32(seconds * 1000.0f));
        Send(p, "COOKING\t" + std::to_string(uint32(std::ceil(seconds))) + "\t" + std::to_string(r.portions) + "\t" + (r.job || r.burnt ? "1" : "0") + "\t" + (r.burnt ? "1" : "0"));
        p->SetEmoteState(EMOTE_STATE_USE_STANDING);
        g_rounds[me] = std::move(r);
    }

    void Give(Player* p, uint32 entry, uint32 count, bool signedByCook)
    {
        ItemTemplate const* t = sObjectMgr->GetItemTemplate(entry);
        if (!t || !count)
            return;
        if (NeedsRow(entry))
            SendRow(p, t);
        p->GetSession()->SendItemQuerySingleResponse(entry);
        ItemPosCountVec at;
        if (p->CanStoreNewItem(NULL_BAG, NULL_SLOT, at, entry, count) == EQUIP_ERR_OK)
        {
            if (Item* item = p->StoreNewItem(at, entry, true))
            {
                if (signedByCook)
                {
                    item->SetGuidValue(ITEM_FIELD_CREATOR, p->GetGUID());
                    item->SetState(ITEM_CHANGED, p);
                }
                p->SendNewItem(item, count, false, true);
            }
            return;
        }
        for (uint32 const stack = std::max<uint32>(1, t->GetMaxStackSize()); count; count -= std::min(count, stack))
            p->SendItemRetrievalMail(entry, std::min(count, stack));
        Say(p, "Your bags are full: the food is in the mail.");
    }

    // The pot is off the fire and everybody knows what is in it.
    void Finish(Player* p, Round const& r)
    {
        StandUp(p);
        if (!HasAll(p, r.need))
            return Fail(p, "Some of the ingredients are gone. Nothing else was lost.");
        for (auto const& [item, count] : r.need)
            TakeFrom(p, item, count);

        if (r.burnt || r.nonsense || r.recipe.empty())
        {
            Give(p, MUSH, 1, false);
            Send(p, "DONE\t" + std::to_string(MUSH) + "\t1\t0\t0\t" + (r.burnt ? "A new dish can fail the first time. Try it again." : "Nobody will ever call this food."));
            return;
        }
        bool const taught = r.recipe[0] == 's';
        Taught const* t = taught ? &g_taught[g_bySpell[uint32(std::strtoul(r.recipe.c_str() + 1, nullptr, 10))]] : nullptr;
        uint32 const count = r.portions * (t ? t->count : 1), entry = DishOf(r.recipe);
        uint8 const quality = QualityOf(r.recipe);
        bool const fresh = !taught && !g_known[p->GetGUID().GetCounter()].count(r.recipe);
        Give(p, entry, count, true);
        if (t)
            for (uint32 i = 0; i < r.portions; ++i)
                p->UpdateCraftSkill(t->spell);
        else if (fresh)
            p->UpdateSkillPro(COOKING, 1000, 1);   // for the discovery; cooking it again teaches nothing
        ItemTemplate const* x = sObjectMgr->GetItemTemplate(entry);
        Send(p, "DONE\t" + std::to_string(entry) + "\t" + std::to_string(count) + "\t" + std::to_string(uint32(quality)) + "\t" + (fresh ? "1" : "0") + "\t");
        Remember(p, r.recipe);
        if (fresh && x && g_found[r.recipe].finder == p->GetGUID().GetCounter())
            CoaChatBridge::Record(p, 0, p->GetName() + " cooked " + x->Name1 + ", " + (quality >= EPIC ? "a splendid dish" : "a dish") + " nobody had ever made.", quality >= LEGENDARY ? 8 : quality >= EPIC ? 6 : 4);
    }

    void Answered(Answer const& a)
    {
        auto it = g_rounds.find(a.hero);
        if (it == g_rounds.end() || it->second.job != a.job || !it->second.recipe.empty())
            return;
        Round& r = it->second;
        Player* p = ObjectAccessor::FindPlayerByLowGUID(a.hero);
        std::string const name = Clean(JsonField(a.text, "name"), 40), line = Clean(JsonField(a.text, "line"), 130);
        bool taken = false;
        for (ItemTemplate const* t : r.looks) taken = taken || t->Name1 == name;
        if (!a.ok || name.size() < 3 || line.size() < 8 || taken)
        {
            if (r.tries < 3 && AskModel(a.hero, r))
                return;
            LOG_WARN("module", "Hearthcraft: no dish ({})", a.ok ? "unusable answer: " + a.text.substr(0, 200) : "the model did not answer");
            g_rounds.erase(it);
            if (p)
            {
                StandUp(p);
                Fail(p, "Nothing comes to mind that this could be. Nothing was lost; try again.");
            }
            return;
        }
        if (JsonField(a.text, "sense") == "false")
            r.nonsense = true;
        else if (g_found.count(r.mixture))
            r.recipe = r.mixture;              // another cook was quicker
        else
        {
            uint32 const look = uint32(std::strtoul(JsonField(a.text, "look").c_str(), nullptr, 10)), effect = uint32(std::strtoul(JsonField(a.text, "effect").c_str(), nullptr, 10));
            Found f;
            f.donor = r.effects[effect && effect <= r.effects.size() ? effect - 1 : 0]->item->ItemId;
            f.look = r.looks[look && look <= r.looks.size() ? look - 1 : 0]->ItemId;
            f.quality = r.quality;
            f.finder = a.hero;
            f.by = p ? p->GetName() : "";
            f.name = name;
            f.line = line;
            CharacterDatabase.Execute("REPLACE INTO `hearthcraft_recipe` (`recipe`, `donor`, `look`, `quality`, `finder`, `finder_name`, `name`, `line`) VALUES ('{}', {}, {}, {}, {}, '{}', '{}', '{}')",
                Sql(r.mixture), f.donor, f.look, uint32(f.quality), f.finder, Sql(f.by), Sql(f.name), Sql(f.line));
            g_found[r.mixture] = f;
            r.recipe = r.mixture;
        }                                      // Work takes it off the fire
    }

    // ---- eating -------------------------------------------------------------------------------------------------

    struct Eating { uint8 grade = SIMPLE; uint32 spell = 0; time_t until = 0; };
    std::mutex g_mealLock;
    std::unordered_map<ObjectGuid, Eating> g_eating;
    std::atomic<bool> g_anybody{ false };      // spares every other aura of the realm the lock

    uint8 GradeOf(uint32 entry)
    {
        std::shared_lock lock(g_dishLock);
        auto it = g_dishes.find(entry);
        return it == g_dishes.end() ? uint8(SIMPLE) : it->second.grade;
    }

    // Is this aura what the good food gives: the meal itself, or what it triggers a little later?
    uint8 GradeOfAura(Unit* on, SpellInfo const* s)
    {
        if (!on || !on->IsPlayer() || !g_anybody.load(std::memory_order_relaxed))
            return SIMPLE;
        std::lock_guard<std::mutex> lock(g_mealLock);
        auto it = g_eating.find(on->GetGUID());
        if (it == g_eating.end())
            return SIMPLE;
        if (GameTime::GetGameTime().count() > it->second.until)
        {
            g_eating.erase(it);
            g_anybody = !g_eating.empty();
            return SIMPLE;
        }
        if (s->Id == it->second.spell)
            return it->second.grade;
        if (SpellInfo const* food = sSpellMgr->GetSpellInfo(it->second.spell))
            for (SpellEffectInfo const& e : food->Effects)
                if (e.TriggerSpell == s->Id)
                    return it->second.grade;
        return SIMPLE;
    }

    // ---- notes from the map threads -------------------------------------------------------------------------------

    struct Note { enum { TALK, TAKE } what; ObjectGuid hero; uint32 entry = 0; std::string text; };
    std::mutex g_inboxLock;
    std::vector<Note> g_inbox;
    void Leave(Note n) { std::lock_guard<std::mutex> lock(g_inboxLock); if (g_inbox.size() < 4096) g_inbox.push_back(std::move(n)); }

    void SendBook(Player* p)
    {
        Send(p, "CLEAR\t" + std::to_string(p->GetPureSkillValue(COOKING)));
        for (Taught const& t : g_taught)
            if (p->HasSpell(t.spell))
                SendDish(p, "s" + std::to_string(t.spell));
        std::vector<std::string> own;
        for (auto const& [key, best] : g_known[p->GetGUID().GetCounter()])
            if (key[0] != 's')
                own.push_back(key);
        for (std::string const& key : own)
            if (g_found.count(key))
                SendDish(p, key);
        Send(p, "READY");
    }

    void Talk(Player* p, std::string const& text)
    {
        std::istringstream in(text);
        std::string what;
        in >> what;
        if (what == "HELLO")
        {
            Send(p, std::string("HELLO\t") + (g.cooking ? "1" : "0") + "\t" + (p->HasSkill(COOKING) ? "1" : "0") + "\t" + (g.invent ? "1" : "0") + "\t" + std::to_string(g.portions));
            std::string list;
            for (uint32 x : g_ingredients)
            {
                list += (list.empty() ? "" : ",") + std::to_string(x);
                if (list.size() > 200) { Send(p, "THINGS\t" + list); list.clear(); }
            }
            if (!list.empty())
                Send(p, "THINGS\t" + list);
        }
        else if (what == "FIT")
        {
            // which of these may go into a pot; always answered, so the window goes on asking for the rest of the bags
            std::string list;
            uint32 x = 0;
            for (uint32 n = 0; n < 25 && in >> x; ++n)
                if (!Ours(x) && MayGoIn(x))
                    list += (list.empty() ? "" : ",") + std::to_string(x);
            Send(p, "THINGS\t" + list);
        }
        else if (what == "KIN")
        {
            // which dish these are, whatever their quality
            std::string list;
            uint32 x = 0;
            for (uint32 n = 0; n < 20 && in >> x; ++n)
            {
                uint32 const base = Ours(x) ? BaseOf(x) : 0;
                if (ItemTemplate const* t = base ? sObjectMgr->GetItemTemplate(base) : nullptr)
                {
                    if (NeedsRow(base))
                        SendRow(p, t);
                    p->GetSession()->SendItemQuerySingleResponse(base);
                }
                list += (list.empty() ? "" : ",") + std::to_string(x) + ":" + std::to_string(base);
            }
            if (!list.empty())
                Send(p, "KIN\t" + list);
        }
        else if (what == "BOOK")
            SendBook(p);
        else if (what == "COOK")
        {
            std::string recipe;
            uint32 portions = 1, x = 0;
            std::vector<uint32> things;
            in >> recipe >> portions;
            while (in >> x && things.size() <= MAX_IN)
                things.push_back(x);
            Begin(p, recipe, portions, things);
        }
    }

    // What is in the bags and the bank of somebody in the world.
    void TakeDead(Player* p)
    {
        std::vector<Item*> gone;
        {
            std::shared_lock lock(g_dishLock);
            auto one = [&](Item* i)
            {
                if (!i || !Ours(i->GetEntry()))
                    return;
                if (auto it = g_dishes.find(i->GetEntry()); it != g_dishes.end() && it->second.dead)
                    gone.push_back(i);
            };
            for (uint8 s = EQUIPMENT_SLOT_START; s < BANK_SLOT_BAG_END; ++s)
            {
                Item* i = p->GetItemByPos(INVENTORY_SLOT_BAG_0, s);
                one(i);
                if (Bag* bag = i ? i->ToBag() : nullptr)
                    for (uint32 b = 0; b < bag->GetBagSize(); ++b)
                        one(bag->GetItemByPos(uint8(b)));
            }
        }
        for (Item* i : gone)
            p->DestroyItem(i->GetBagSlot(), i->GetSlot(), true);
    }

    // A game master takes a dish back (0: every dish of our own, old ones nobody has a recipe for included): the recipe is
    // open again, and copies go at once; mail, auctions and guild banks are cleaned at the next start, heroes who are away
    // lose theirs when they log in.
    uint32 TakeBack(uint32 only)
    {
        std::set<std::string> gone;
        {
            std::unique_lock lock(g_dishLock);
            if (only)
            {
                if (auto it = g_dishes.find(only); it != g_dishes.end() && it->second.recipe[0] != 's')
                    gone.insert(it->second.recipe);
            }
            else
                for (auto const& [key, f] : g_found) gone.insert(key);
            // and whatever was cooked from it
            for (bool more = true; more;)
            {
                more = false;
                for (auto const& [key, f] : g_found)
                    if (!gone.count(key))
                        for (uint32 x : PartsOf(key))
                            if (auto it = g_dishes.find(x); it != g_dishes.end() && gone.count(it->second.recipe))
                                more = gone.insert(key).second;
            }
            for (auto& [entry, d] : g_dishes)
                if (!only || gone.count(d.recipe))
                    d.dead = true;
        }
        if (!only)
            CharacterDatabase.Execute("UPDATE `hearthcraft_dish` SET `dead` = 1");
        for (std::string const& key : gone)
        {
            g_found.erase(key);
            for (auto& [hero, mine] : g_known) mine.erase(key);
            CharacterDatabase.Execute("UPDATE `hearthcraft_dish` SET `dead` = 1 WHERE `recipe` = '{}'", Sql(key));
            CharacterDatabase.Execute("DELETE FROM `hearthcraft_recipe` WHERE `recipe` = '{}'", Sql(key));
            CharacterDatabase.Execute("DELETE FROM `hearthcraft_known` WHERE `recipe` = '{}'", Sql(key));
        }
        // pots on the fire with something in them, or to come, that is gone now
        for (auto it = g_rounds.begin(); it != g_rounds.end();)
        {
            Round const& r = it->second;
            bool lost = r.recipe.empty() ? !only : r.recipe[0] != 's' && !g_found.count(r.recipe);
            {
                std::shared_lock lock(g_dishLock);
                for (auto const& [item, count] : r.need)
                    if (auto d = g_dishes.find(item); d != g_dishes.end() && d->second.dead)
                        lost = true;
            }
            if (!lost)
            {
                ++it;
                continue;
            }
            if (Player* p = ObjectAccessor::FindPlayerByLowGUID(it->first))
            {
                StandUp(p);
                Fail(p, "That recipe was just forgotten. Nothing was lost.");
            }
            it = g_rounds.erase(it);
        }
        g_failed.clear();
        for (auto const& [guid, p] : ObjectAccessor::GetPlayers())
            if (p && p->IsInWorld())
            {
                TakeDead(p);
                if (!gone.empty() && Real(p))
                    SendBook(p);
            }
        return uint32(gone.size());
    }

    void Work()
    {
        std::vector<Note> notes;
        std::vector<Answer> answers;
        { std::lock_guard<std::mutex> lock(g_inboxLock); notes.swap(g_inbox); }
        { std::lock_guard<std::mutex> lock(g_answerLock); answers.swap(g_answers); }
        for (Note const& n : notes)
        {
            if (n.what == Note::TAKE)
            {
                uint32 const count = TakeBack(n.entry);
                LOG_INFO("module", "Hearthcraft: {} dishes taken back", count);
                if (Player* gm = ObjectAccessor::FindPlayer(n.hero))
                    Say(gm, std::to_string(count) + (count == 1 ? " recipe is" : " recipes are") + " forgotten, and every copy is gone. Cooks who are away lose theirs at login; mail, auctions and guild banks are cleaned at the next start.");
            }
            else if (Player* p = ObjectAccessor::FindPlayer(n.hero))
                Talk(p, n.text);
        }
        for (Answer const& a : answers)
            Answered(a);
        time_t const now = GameTime::GetGameTime().count();
        auto const clock = std::chrono::steady_clock::now();
        for (auto it = g_rounds.begin(); it != g_rounds.end();)
        {
            Round const& r = it->second;
            Player* p = ObjectAccessor::FindPlayerByLowGUID(it->first);
            bool const thinking = r.job && r.recipe.empty() && !r.nonsense, mute = thinking && now > r.asked + time_t(g.waitSeconds);
            if (p && !mute && (thinking || clock < r.ready))
            {
                ++it;
                continue;
            }
            if (p && !mute)
            {
                Round const done = std::move(it->second);
                it = g_rounds.erase(it);
                Finish(p, done);
                continue;
            }
            if (p)
            {
                StandUp(p);
                Fail(p, "Nothing comes to mind that this could be. Nothing was lost; try again.");
            }
            it = g_rounds.erase(it);
        }
    }

    void Load()
    {
        // what a game master took back is gone everywhere now: bags, banks, mail, auctions
        static std::string const dead = "IN (SELECT `guid` FROM `item_instance` WHERE `itemEntry` IN (SELECT `entry` FROM `hearthcraft_dish` WHERE `dead` = 1))";
        CharacterDatabase.DirectExecute("DELETE FROM `character_inventory` WHERE `item` {}", dead);
        CharacterDatabase.DirectExecute("DELETE FROM `mail_items` WHERE `item_guid` {}", dead);
        CharacterDatabase.DirectExecute("DELETE FROM `auctionhouse` WHERE `itemguid` {}", dead);
        CharacterDatabase.DirectExecute("DELETE FROM `guild_bank_item` WHERE `item_guid` {}", dead);
        CharacterDatabase.DirectExecute("DELETE FROM `item_instance` WHERE `itemEntry` IN (SELECT `entry` FROM `hearthcraft_dish` WHERE `dead` = 1)");
        // a recipe nobody is left to know is lost; its dishes stay for those who still carry some
        CharacterDatabase.DirectExecute("DELETE FROM `hearthcraft_known` WHERE `guid` NOT IN (SELECT `guid` FROM `characters`)");
        CharacterDatabase.DirectExecute("DELETE FROM `hearthcraft_recipe` WHERE `recipe` NOT IN (SELECT `recipe` FROM `hearthcraft_known`)");

        std::unique_lock lock(g_dishLock);
        if (QueryResult r = CharacterDatabase.Query("SELECT MAX(`entry`) FROM `hearthcraft_dish`"); r && !(*r)[0].IsNull())
            g_next = std::max(g_next, (*r)[0].Get<uint32>() + 1);
        if (QueryResult r = CharacterDatabase.Query("SELECT `entry`, `recipe`, `grade`, `donor`, `look`, `name`, `line` FROM `hearthcraft_dish` WHERE `dead` = 0"))
            do
            {
                Field* f = r->Fetch();
                Dish d;
                d.entry = f[0].Get<uint32>(); d.recipe = f[1].Get<std::string>(); d.grade = f[2].Get<uint8>(); d.donor = f[3].Get<uint32>(); d.look = f[4].Get<uint32>();
                d.name = f[5].Get<std::string>(); d.line = f[6].Get<std::string>();
                uint32 const entry = d.entry;
                if (!d.recipe.empty())
                    g_dishes.emplace(entry, std::move(d));
            } while (r->NextRow());
        if (QueryResult r = CharacterDatabase.Query("SELECT `recipe`, `donor`, `look`, `finder`, `finder_name`, `name`, `line`, `quality` FROM `hearthcraft_recipe`"))
            do
            {
                Field* f = r->Fetch();
                Found& x = g_found[f[0].Get<std::string>()];
                x.donor = f[1].Get<uint32>(); x.look = f[2].Get<uint32>(); x.finder = f[3].Get<uint32>(); x.by = f[4].Get<std::string>(); x.name = f[5].Get<std::string>(); x.line = f[6].Get<std::string>(); x.quality = std::clamp<uint8>(f[7].Get<uint8>(), SIMPLE, LEGENDARY);
            } while (r->NextRow());
        if (QueryResult r = CharacterDatabase.Query("SELECT `guid`, `recipe`, `grade` FROM `hearthcraft_known`"))
            do g_known[(*r)[0].Get<uint32>()][(*r)[1].Get<std::string>()] = (*r)[2].Get<uint8>(); while (r->NextRow());
    }

    void SendOwned(Player* p)
    {
        SendRow(p, sObjectMgr->GetItemTemplate(MUSH));
        ItemTemplate const* last = nullptr;
        auto one = [&](Item* i) { if (i && NeedsRow(i->GetEntry())) SendRow(p, last = i->GetTemplate()); };
        for (uint8 s = EQUIPMENT_SLOT_START; s < BANK_SLOT_BAG_END; ++s)
        {
            Item* i = p->GetItemByPos(INVENTORY_SLOT_BAG_0, s);
            one(i);
            if (Bag* bag = i ? i->ToBag() : nullptr)
                for (uint32 b = 0; b < bag->GetBagSize(); ++b)
                    one(bag->GetItemByPos(uint8(b)));
        }
        if (last)
            SendRow(p, last);   // a row it already has makes the client draw its bags again
    }
}

class HearthcraftWorld : public WorldScript
{
public:
    HearthcraftWorld() : WorldScript("HearthcraftWorld", { WORLDHOOK_ON_AFTER_CONFIG_LOAD, WORLDHOOK_ON_LOAD_CUSTOM_DATABASE_TABLE, WORLDHOOK_ON_STARTUP, WORLDHOOK_ON_UPDATE }) { }

    void OnAfterConfigLoad(bool) override
    {
        g.on = sConfigMgr->GetOption<bool>("Hearthcraft.Enable", true);
        g.cooking = g.on && sConfigMgr->GetOption<bool>("Hearthcraft.Cooking", true);
        g.needFire = sConfigMgr->GetOption<bool>("Hearthcraft.Cooking.NeedFire", false);
        g.invent = sConfigMgr->GetOption<bool>("Hearthcraft.Experiments", true);
        g.simmer = std::clamp(sConfigMgr->GetOption<float>("Hearthcraft.Simmer", 4.0f), 2.0f, 120.0f);
        g.perPortion = std::clamp(sConfigMgr->GetOption<float>("Hearthcraft.Simmer.Portion", 0.5f), 0.0f, 30.0f);
        g.portions = std::clamp<uint32>(sConfigMgr->GetOption<uint32>("Hearthcraft.Portions", 20), 1, 100);
        g.fail = std::min<uint32>(sConfigMgr->GetOption<uint32>("Hearthcraft.New.Fail", 20), 100);
        g.luck = std::min<uint32>(sConfigMgr->GetOption<uint32>("Hearthcraft.New.Luck", 100), 1000);
        g.more[FINE] = std::min<uint32>(sConfigMgr->GetOption<uint32>("Hearthcraft.Uncommon", 20), 500);
        g.more[RARE] = std::min<uint32>(sConfigMgr->GetOption<uint32>("Hearthcraft.Rare", 45), 500);
        g.more[EPIC] = std::min<uint32>(sConfigMgr->GetOption<uint32>("Hearthcraft.Epic", 75), 500);
        g.more[LEGENDARY] = std::min<uint32>(sConfigMgr->GetOption<uint32>("Hearthcraft.Legendary", 110), 500);
        g.longer = std::clamp<uint32>(sConfigMgr->GetOption<uint32>("Hearthcraft.Epic.Duration", 2), 1, 10);
        g.perMinute = sConfigMgr->GetOption<uint32>("Hearthcraft.PerMinute", 6);
        g.tone = sConfigMgr->GetOption<std::string>("Hearthcraft.Tone", "a warm, homely voice with a dry joke now and then");
    }

    // Before the realm looks at any item, and even when the module is switched off: an item without a template is deleted at login.
    void OnLoadCustomDatabaseTable() override
    {
        Load();
        g_before = LocalLevelScaling::ScaledItemTemplateOwner.load();
        LocalLevelScaling::ScaledItemTemplateOwner.store(&Resolve);
    }

    void OnStartup() override
    {
        Index();
        CraftLink::Recipes().push_back(KnownDish);
        CraftLink::Resets().push_back([] { Leave({ Note::TAKE, ObjectGuid::Empty, 0, "" }); });
    }

    void OnUpdate(uint32) override
    {
        if (g.on)
            Work();
    }
};

class HearthcraftPlayer : public PlayerScript
{
public:
    HearthcraftPlayer() : PlayerScript("HearthcraftPlayer", { PLAYERHOOK_ON_LOGIN, PLAYERHOOK_ON_SEND_INITIAL_PACKETS_BEFORE_ADD_TO_MAP, PLAYERHOOK_ON_STORE_NEW_ITEM, PLAYERHOOK_ON_BEFORE_SEND_CHAT_MESSAGE }) { }

    // Before the client makes its first item: bags drawn without these rows show question marks until something moves.
    void OnPlayerSendInitialPacketsBeforeAddToMap(Player* p, WorldPacket&) override
    {
        if (Real(p))
            SendOwned(p);
    }

    void OnPlayerLogin(Player* p) override
    {
        TakeDead(p);
        if (Real(p))
            SendOwned(p);
    }

    void OnPlayerStoreNewItem(Player* p, Item* item, uint32) override
    {
        if (item && Real(p) && p->IsInWorld() && NeedsRow(item->GetEntry()))
            SendRow(p, item->GetTemplate());
    }

    void OnPlayerBeforeSendChatMessage(Player* p, uint32& type, uint32& lang, std::string& msg) override
    {
        if (p && lang == LANG_ADDON && type == CHAT_MSG_WHISPER && msg.compare(0, 6, "HCR\tQ~") == 0 && Real(p))
            Leave({ Note::TALK, p->GetGUID(), 0, msg.substr(6, 200) });
    }
};

class HearthcraftItems : public AllItemScript
{
public:
    HearthcraftItems() : AllItemScript("HearthcraftItems") { }

    // Somebody takes a bite: false lets the realm go on. Plain food ends what good food began.
    [[nodiscard]] bool CanItemUse(Player* p, Item* item, SpellCastTargets const&) override
    {
        ItemTemplate const* t = p && item ? item->GetTemplate() : nullptr;
        if (!t || t->Class != ITEM_CLASS_CONSUMABLE || t->SubClass != ITEM_SUBCLASS_FOOD || t->Spells[0].SpellId <= 0)
            return false;
        uint8 const grade = Ours(t->ItemId) ? GradeOf(t->ItemId) : uint8(SIMPLE);
        std::lock_guard<std::mutex> lock(g_mealLock);
        if (grade > SIMPLE)
            g_eating[p->GetGUID()] = { grade, uint32(t->Spells[0].SpellId), GameTime::GetGameTime().count() + 45 };
        else
            g_eating.erase(p->GetGUID());
        g_anybody = !g_eating.empty();
        return false;
    }
};

class HearthcraftUnits : public UnitScript
{
public:
    HearthcraftUnits() : UnitScript("HearthcraftUnits", true, { UNITHOOK_ON_AFTER_AURA_EFFECT_CALCULATE_AMOUNT, UNITHOOK_ON_AURA_APPLY }) { }

    void OnAfterAuraEffectCalculateAmount(AuraEffect const* e, Unit*, int32& amount) override
    {
        if (amount <= 0 || !e || !e->GetBase() || !e->GetBase()->GetOwner())
            return;
        switch (e->GetAuraType())
        {
            case SPELL_AURA_MOD_REGEN: case SPELL_AURA_MOD_POWER_REGEN: case SPELL_AURA_MOD_STAT: case SPELL_AURA_MOD_ATTACK_POWER: case SPELL_AURA_MOD_RANGED_ATTACK_POWER:
            case SPELL_AURA_MOD_DAMAGE_DONE: case SPELL_AURA_MOD_HEALING_DONE: case SPELL_AURA_MOD_RATING: case SPELL_AURA_MOD_RESISTANCE: case SPELL_AURA_MOD_INCREASE_HEALTH: break;
            default: return;
        }
        uint8 const grade = GradeOfAura(e->GetBase()->GetOwner()->ToUnit(), e->GetSpellInfo());
        if (grade > SIMPLE)
            amount = int32(std::ceil(amount * (1.0f + float(g.more[std::min<uint8>(grade, LEGENDARY)]) / 100.0f)));
    }

    void OnAuraApply(Unit* unit, Aura* aura) override
    {
        if (g.longer < 2 || !g_anybody.load(std::memory_order_relaxed) || !unit || !unit->IsPlayer() || !aura || aura->GetMaxDuration() <= 0)
            return;
        {
            std::lock_guard<std::mutex> lock(g_mealLock);
            auto it = g_eating.find(unit->GetGUID());
            if (it == g_eating.end() || it->second.grade < EPIC || it->second.spell == aura->GetId())
                return;                        // the meal itself takes as long as any
        }
        if (GradeOfAura(unit, aura->GetSpellInfo()) < EPIC)
            return;
        int32 const time = aura->GetSpellInfo()->GetMaxDuration() * int32(g.longer);
        aura->SetMaxDuration(time);
        aura->SetDuration(time);
        aura->SetNeedClientUpdateForTargets();
    }
};

class HearthcraftServer : public ServerScript
{
public:
    HearthcraftServer() : ServerScript("HearthcraftServer", { SERVERHOOK_CAN_PACKET_SEND }) { }

    // whoever asks what such an item is (a link, a trade, an auction) gets its row first
    bool CanPacketSend(WorldSession* session, WorldPacket const& packet) override
    {
        if (packet.GetOpcode() == SMSG_ITEM_QUERY_SINGLE_RESPONSE && packet.size() >= 4 && session && !session->IsBot())
            if (Player* p = session->GetPlayer(); p && p->IsInWorld())
                if (uint32 const entry = packet.read<uint32>(0); NeedsRow(entry))
                    SendRow(p, sObjectMgr->GetItemTemplate(entry));
        return true;
    }
};

using namespace Acore::ChatCommands;

// A command may run inside a map update: whatever touches recipes only leaves a note.
class HearthcraftCommands : public CommandScript
{
public:
    HearthcraftCommands() : CommandScript("HearthcraftCommands") { }

    ChatCommandTable GetCommands() const override
    {
        static ChatCommandTable const sub =
        {
            { "find",   Find,   SEC_GAMEMASTER,    Console::Yes },
            { "delete", Delete, SEC_ADMINISTRATOR, Console::Yes },
            { "reset",  Reset,  SEC_ADMINISTRATOR, Console::Yes },
        };
        static ChatCommandTable const all = { { "hearthcraft", sub } };
        return all;
    }

    static ObjectGuid Asker(ChatHandler* h) { return h->GetSession() && h->GetSession()->GetPlayer() ? h->GetSession()->GetPlayer()->GetGUID() : ObjectGuid::Empty; }

    // .hearthcraft find <part of the name>: the newest twenty, or those with these letters
    static bool Find(ChatHandler* h, Tail text)
    {
        std::string want(text);
        std::transform(want.begin(), want.end(), want.begin(), [](unsigned char c) { return char(std::tolower(c)); });
        std::vector<std::pair<uint32, std::string>> hits;
        {
            std::shared_lock lock(g_dishLock);
            for (auto const& [entry, d] : g_dishes)
            {
                std::string low = d.name;
                std::transform(low.begin(), low.end(), low.begin(), [](unsigned char c) { return char(std::tolower(c)); });
                if (!d.dead && low.find(want) != std::string::npos)
                    hits.emplace_back(entry, d.name + (d.grade > SIMPLE ? std::string(" (") + QualityWord(d.grade) + ")" : ""));
            }
        }
        std::sort(hits.rbegin(), hits.rend());
        h->PSendSysMessage("Hearthcraft: {} dishes{}", hits.size(), hits.size() > 20 ? ", the newest twenty:" : ":");
        for (size_t i = 0; i < hits.size() && i < 20; ++i)
            h->PSendSysMessage("{}  |cffffffff|Hitem:{}:0:0:0:0:0:0:0:0|h[{}]|h|r", hits[i].first, hits[i].first, hits[i].second);
        return true;
    }

    // the number, or a shift-clicked link
    static bool Delete(ChatHandler* h, Tail text)
    {
        std::string s(text);
        if (size_t const at = s.find("Hitem:"); at != std::string::npos)
            s = s.substr(at + 6);
        uint32 const entry = uint32(std::strtoul(s.c_str(), nullptr, 10));
        if (!Ours(entry) || !DishTemplate(entry))
            h->SendSysMessage("Hearthcraft: no such dish. .hearthcraft find <name>, or shift-click it into the line.");
        else
            Leave({ Note::TAKE, Asker(h), entry, "" });
        return true;
    }

    static bool Reset(ChatHandler* h, Tail text)
    {
        if (std::string(text) != "confirm")
            h->SendSysMessage("Hearthcraft: this makes the realm forget EVERY dish its cooks invented and takes it from EVERY hero. If you are sure: .hearthcraft reset confirm");
        else
            Leave({ Note::TAKE, Asker(h), 0, "" });
        return true;
    }
};

void AddSC_hearthcraft()
{
    new HearthcraftCommands();
    new HearthcraftWorld();
    new HearthcraftPlayer();
    new HearthcraftItems();
    new HearthcraftUnits();
    new HearthcraftServer();
}
