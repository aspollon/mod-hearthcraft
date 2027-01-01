/*
 * CraftLink.h - what the profession modules tell each other.
 *
 * The same file is in mod-hearthcraft and mod-everember. Neither needs the other: the list below is a static inside an
 * inline function, so the modules that are built share it, and one that is not there adds nothing. Keep the copies
 * identical. World thread only.
 */

#ifndef CRAFT_LINK_H
#define CRAFT_LINK_H

#include <cstdint>
#include <functional>
#include <utility>
#include <vector>

namespace CraftLink
{
    // What a profession makes of exactly these items (one number for each thing), and how many; 0 when it has no recipe
    // for them. The Everember Reliquary asks before it invents: the same things shall not become two different things.
    using RecipeFn = std::function<std::pair<uint32_t, uint32_t>(std::vector<uint32_t> const& items)>;
    inline std::vector<RecipeFn>& Recipes()
    {
        static std::vector<RecipeFn> fns;
        return fns;
    }

    inline std::pair<uint32_t, uint32_t> Known(std::vector<uint32_t> const& items)
    {
        for (RecipeFn const& fn : Recipes())
            if (auto const made = fn(items); made.first)
                return made;
        return { 0, 0 };
    }

    // A game master's reset: every module that lets a language model make things forgets what it made.
    using ResetFn = std::function<void()>;
    inline std::vector<ResetFn>& Resets()
    {
        static std::vector<ResetFn> fns;
        return fns;
    }
}

#endif
