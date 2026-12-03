-- Companion addon detection: OneForAll and MasterCrafter are used for their
-- profession data, not for their internals. Presence is read from the client's
-- loaded-addons list; we never depend on their code or API.

local _, GF = ...

GF.CompanionAddons = {
    initialized = false,
}

local COMPANIONS = {
    {
        id = "oneforall",
        name = "OneForAll - Forever",
        command = "/ofa",
        tocCandidates = {"oneforall", "oneforallforever", "one_for_all"},
        description = "Professions, skill-up routes, profit, crafting list, who-knows-a-recipe.",
    },
    {
        id = "mastercrafter",
        name = "MasterCrafter Forever",
        command = "/mcf",
        tocCandidates = {"mastercrafter", "mastercrafterforever", "master_crafter"},
        description = "Profession book: every recipe, skill-up chance, reagent AH prices, profit.",
    },
}

local function loadedAddons()
    local out = {}
    if type(_G.GetAddOnList) == "function" then
        local count = type(_G.GetNumAddOns) == "function" and _G.GetNumAddOns() or 0
        for i = 1, count do
            local name = _G.GetAddOnList(i)
            if type(name) == "string" then out[name:lower()] = true end
        end
    end
    return out
end

local function isInstalled(candidates)
    local loaded = loadedAddons()
    for _, candidate in ipairs(candidates) do
        if loaded[candidate] then return true end
    end
    -- Fall back to a substring match on loaded names, which tolerates TOC name variants.
    for name in pairs(loaded) do
        for _, candidate in ipairs(candidates) do
            if name:find(candidate, 1, true) then return true end
        end
    end
    return false
end

--- @return table[] {id, name, command, description, installed}
function GF.CompanionAddons.GetStatus()
    local status = {}
    for _, companion in ipairs(COMPANIONS) do
        status[#status + 1] = {
            id = companion.id,
            name = companion.name,
            command = companion.command,
            description = companion.description,
            installed = isInstalled(companion.tocCandidates),
        }
    end
    return status
end

--- @return string[] lines for the health tab
function GF.CompanionAddons.GetHealthLines()
    local lines = {}
    for _, companion in ipairs(GF.CompanionAddons.GetStatus()) do
        if companion.installed then
            lines[#lines + 1] = string.format("%s: installed (%s) - %s", companion.name, companion.command,
                companion.description)
        else
            lines[#lines + 1] = string.format("%s: not installed - %s", companion.name, companion.description)
        end
    end
    return lines
end

function GF.CompanionAddons.Initialize()
    if GF.CompanionAddons.initialized then return end
    GF.CompanionAddons.initialized = true
end
