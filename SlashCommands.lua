-- Slash command handler for GoblinFlip.

local _, GF = ...

GF.SlashCommands = {}

local Slash = GF.SlashCommands

local COMMANDS = {
    scan = {
        func = function()
            if GF.App and GF.App.RequestScan then
                local ok, reason = GF.App:RequestScan()
                if not ok then
                    print("|cffff0000" .. GF.L["Scan failed: "] .. tostring(reason) .. "|r")
                end
            end
        end,
        help = GF.L["Start a new auction house scan"],
    },
    help = {
        func = function()
            print("|cffFFD700GoblinFlip Commands:|r")
            print("  /gf setup       - Resume setup")
            print("  /gf health      - Check feature health")
            print("  /gf scan        - " .. GF.L["Start a new scan"])
            print("  /gf help        - " .. GF.L["Show this help"])
            print("  /gf settings    - " .. GF.L["Open settings panel"])
            print("  /gf farm        - " .. GF.L["Farm sessions: start [name], stop, hud"])
            print("  /gf index       - " .. GF.L["Index all professions automatically"])
            print("  /gf status      - " .. GF.L["Show which data sources have data"])
            print("  /gf market      - " .. GF.L["Open the market page"])
            print("  /gf alert <itemId> below|above <price> - " .. GF.L["Price alert for an item"])
            print("  /gf watch <itemId> - " .. GF.L["Add or remove an item on the watchlist"])
            print("  /gf minimap     - " .. GF.L["Minimap icon: show, hide, reset"])
            print("  /gf config      - " .. GF.L["Open the AddOns settings entry"])
            print("  /gf budget      - " .. GF.L["Reset session budget"])
            print("  /gf reset       - " .. GF.L["Reset all data (DANGEROUS)"])
            print("  /gf standalone  - " .. GF.L["Toggle standalone window"])
            print("  /gf diagnostics - " .. GF.L["Print diagnostics"])
            print("  /gf de          - " .. GF.L["Show disenchant status"])
            print("  /gf market      - " .. GF.L["Show current market info"])
            print("  /gf probe [itemId] - " .. GF.L["Probe this client's APIs"])
            print("  /gf pricecheck [itemId] - " .. GF.L["Check price sources and data quality"])
            print("  /gf price <itemId> - " .. GF.L["Show the price for an item ID"])
        end,
        help = GF.L["Show help"],
    },
    settings = {
        func = function(args)
            local key, text = (args or ""):match("^(%S+)%s+(.+)$")
            if key then
                local value = text == "true" and true or text == "false" and false or tonumber(text) or text
                if text == "false" then value = false end
                GF.UI.SetSetting(key, value)
            else GF.UI.Open("options") end
        end,
        help = GF.L["Open settings panel"],
    },
    farm = {
        func = function(args)
            local sub, rest = (args or ""):match("^(%S*)%s*(.*)$")
            sub = sub:lower()
            local function report(ok, reason)
                if ok == false then GF.Util.Print(GF.App:ReasonText(reason)) end
                return ok
            end
            if sub == "start" then
                if report(GF.App:FarmStart(rest)) then GF.UI.FarmHUD.Show(); GF.Util.Print(GF.L["Farm session started."]) end
            elseif sub == "stop" then
                local ok, result = GF.App:FarmStop()
                if report(ok, result) then
                    GF.Util.Print(string.format("%s: %s / h", result.name, GF.Util.FormatMoney(result.result.perHour)))
                end
            elseif sub == "hud" then
                GF.UI.FarmHUD.Toggle()
            else
                GF.UI.Open("farm")
            end
        end,
        help = GF.L["Farm sessions: start [name], stop, hud"],
    },
    index = {
        func = function()
            local ok, reason = GF.App:IndexProfessions()
            GF.Util.Print(ok and GF.L["Indexing your professions. Windows open and close briefly."] or GF.App:ReasonText(reason))
        end,
        help = GF.L["Index all professions automatically"],
    },
    status = {
        func = function()
            for _, item in ipairs(GF.App:GetDataStatus().items) do
                GF.Util.Print(string.format("  %s %s: %s", item.ok and "OK " or "-- ", item.label, item.detail))
            end
            local pro = GF.Professions or {}
            GF.Util.Print(string.format("  professions: read %s, auto %s (%d read)", tostring(pro.status), tostring(pro.auto), pro.autoCount or 0))
        end,
        help = GF.L["Show which data sources have data"],
    },
    alert = {
        func = function(args)
            local id, kind, amount = (args or ""):match("^(%d+)%s+(%a+)%s*(.*)$")
            id = tonumber(id)
            if not id then
                GF.Util.Print("Usage: /gf alert <itemId> below|above <price, e.g. 12g 50s>   or   /gf alert <itemId> off")
                return
            end
            if kind == "off" then GF.App:SetPriceAlert(id, nil, nil); GF.Util.Print(GF.L["Alert removed."]); return end
            local copper, reason = GF.Util.ParseMoney(amount)
            if (kind ~= "below" and kind ~= "above") or not copper then GF.Util.Print(reason or "Use below or above."); return end
            local current = GF.App:PriceAlerts()[id] or {}
            GF.App:SetPriceAlert(id, kind == "below" and copper or current.below, kind == "above" and copper or current.above)
            GF.Util.Print(GF.L["Alert saved."])
        end,
        help = GF.L["Price alert for an item"],
    },
    watch = {
        func = function(args)
            local id = tonumber(args)
            if not id then GF.Util.Print("Usage: /gf watch <itemId>"); return end
            GF.App:SetWatched(id, not GF.App:IsWatched(id))
            GF.UI.Open("market")
        end,
        help = GF.L["Add or remove an item on the watchlist"],
    },
    market = {
        func = function() GF.UI.Open("market") end,
        help = GF.L["Open the market page"],
    },
    minimap = {
        func = function(args)
            local M = GF.UI.MinimapIcon
            local sub = (args or ""):lower()
            if sub == "reset" or sub == "show" then
                GF.Util.Print(M.Reset())
            elseif sub == "hide" then
                GF.Settings.db.minimapIcon.hide = true
                if M.icon then M.icon:Hide() end
            end
            GF.Util.Print(M.Status())
        end,
        help = GF.L["Minimap icon: show, hide, reset"],
    },
    config = {
        func = function()
            if not GF.UI.SettingsCategory.Open() then GF.UI.Open("options") end
        end,
        help = GF.L["Open the AddOns settings entry"],
    },
    budget = {
        func = function()
            if GF.App and GF.App.ResetSessionBudget then
                local ok, reason = GF.App:ResetSessionBudget()
                if ok == false then GF.Util.Print(reason) else GF.Util.Print(GF.L["Session budget reset"]) end
            end
        end,
        help = GF.L["Reset session budget"],
    },
    reset = {
        func = function()
            StaticPopup_Show("GOBLINFLIP_RESET_ALL")
        end,
        help = GF.L["Reset all GoblinFlip data (irreversible)"],
    },
    standalone = {
        func = function()
            if GF.UI and GF.UI.Standalone then
                GF.UI.Standalone.Toggle()
            end
        end,
        help = GF.L["Toggle standalone window"],
    },
    diagnostics = {
        func = function()
            if GF.App and GF.App.PrintDiagnostics then
                GF.App:PrintDiagnostics()
            end
        end,
        help = GF.L["Print diagnostic information"],
    },
    de = {
        func = function()
            local status = GF.App and GF.App.GetDisenchantStatus and GF.App:GetDisenchantStatus()
            if status then
                print("|cffFFD700Disenchant Status:|r")
                print("  Available: " .. tostring(status.available))
                print("  Provider: " .. tostring(status.provider))
                print("  Standalone: " .. tostring(status.standaloneMode))
                if status.skill then
                    print("  Skill Verified: " .. tostring(status.skill.verified))
                    print("  Evidence: " .. tostring(status.skill.evidence))
                end
            end
        end,
        help = GF.L["Show disenchant status"],
    },
    market = {
        func = function()
            local identity = GF.App and GF.App.identity
            if identity then
                print("|cffFFD700Market:|r")
                print("  Key: " .. tostring(identity.key))
                print("  House: " .. tostring(identity.house))
                print("  Label: " .. tostring(identity.houseLabel))
                print("  Region: " .. tostring(identity.region))
                print("  Realm: " .. tostring(identity.realm))
                print("  Verified: " .. tostring(identity.verified))
            else
                print("|cffff0000Market not detected|r")
            end
        end,
        help = GF.L["Show current market info"],
    },
    probe = {
        func = function(args)
            if GF.Probe then GF.Probe.Print(GF.Probe.Run(tonumber(args))) end
        end,
        help = GF.L["Probe this client's APIs"],
    },
    pricecheck = {
        func = function(args)
            local PC = GF.Domain.PriceCheck
            local itemId = tonumber(args)
            local function money(c) return c and GF.Util.FormatMoney(c) or "-" end
            if itemId then
                local result, readings, vendor = GF.App:CheckPrice(itemId)
                for _, r in ipairs(readings) do
                    GF.Util.Print(string.format("  %s: %s%s", r.source, money(r.copper),
                        r.age and string.format(" (%d min old)", math.floor(r.age / 60)) or ""))
                end
                GF.Util.Print(string.format("  vendor: %s", money(vendor)))
                local flags = {}
                for flag in pairs(result.flags) do flags[#flags + 1] = flag end
                table.sort(flags)
                GF.Util.Print(string.format("%d: %s via %s%s", itemId, money(result.price), tostring(result.source),
                    #flags > 0 and (" [" .. table.concat(flags, ", ") .. "]") or " [ok]"))
                return
            end
            for _, line in ipairs(GF.App:GetPriceHealthLines()) do GF.Util.Print(line) end
            for _, e in ipairs(GF.App:AuditPrices().worst) do
                local flags = {}
                for flag in pairs(e.result.flags) do flags[#flags + 1] = flag end
                table.sort(flags)
                GF.Util.Print(string.format("  check %d: %s [%s]", e.itemId, money(e.result.price), table.concat(flags, ", ")))
            end
        end,
        help = GF.L["Check price sources and data quality"],
    },
    price = {
        func = function(args)
            local itemId = tonumber(args)
            if not itemId then
                GF.Util.Print("Usage: /gf price <itemId>")
                return
            end
            if not (GF.App and GF.App.GetItemPrice) then return end
            local copper, age, source = GF.App:GetItemPrice(itemId)
            if not copper then
                GF.Util.Print("No price for " .. tostring(itemId))
                return
            end
            GF.Util.Print(string.format("%s: %s from %s, %ds old",
                tostring(itemId), GF.Util.FormatMoney(copper), tostring(source), math.floor(age or 0)))
        end,
        help = GF.L["Show the price for an item ID"],
    },
}

--- Initialize slash commands.
function Slash.Initialize()
    _G.SLASH_GOBLINFLIP1 = "/gf"
    _G.SLASH_GOBLINFLIP2 = "/goblinflip"

    _G.SlashCmdList = _G.SlashCmdList or {}
    _G.SlashCmdList["GOBLINFLIP"] = function(msg)
        msg = GF.Util.Trim(msg or "")
        local cmd, args = msg:match("^(%S+)%s*(.*)$")
        cmd = cmd and cmd:lower() or "open"

        if cmd == "open" then GF.UI.Open(); return end
        if cmd == "setup" then GF.UI.Onboarding.Show(); return end
        if cmd == "health" then GF.App:CheckDependencies(); GF.UI.Open("health"); return end

        local handler = COMMANDS[cmd]
        if handler and handler.func then
            handler.func(args)
        else
            print("|cffff0000Unknown command:|r " .. cmd)
            COMMANDS.help.func()
        end
    end

    -- Register reset confirmation popup
    StaticPopupDialogs["GOBLINFLIP_RESET_ALL"] = {
        text = GF.L["Reset all GoblinFlip data? This cannot be undone."],
        button1 = GF.L["Yes"],
        button2 = GF.L["No"],
        OnAccept = function()
            if GF.App and GF.App.ResetAllData then
                local ok, reason = GF.App:ResetAllData()
                if ok == false then GF.Util.Print(reason) else GF.Util.Print(GF.L["All data reset"]) end
            end
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }

end

--- Get command help text.
---@param cmd string
---@return string|nil
function Slash.GetHelp(cmd)
    local handler = COMMANDS[cmd]
    return handler and handler.help
end

--- List all commands.
---@return table
function Slash.ListCommands()
    local list = {}
    for cmd, handler in pairs(COMMANDS) do
        table.insert(list, { cmd = cmd, help = handler.help })
    end
    table.sort(list, function(a, b) return a.cmd < b.cmd end)
    return list
end

return Slash
