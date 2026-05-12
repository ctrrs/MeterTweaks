local addonName, ns = ...
-- Not mixing in "AceEvent-3.0": its global frame "AceEvent30Frame" gets
-- attributed to whichever addon loads it first, so every other AceEvent
-- consumer's dispatch shows up under that addon in the profiler. Use a
-- private CreateFrame shim below to keep self:RegisterEvent working without
-- touching the global frame.
local MeterTweaks = LibStub("AceAddon-3.0"):NewAddon("MeterTweaks", "AceConsole-3.0")

-- Private event-frame shim. Drop-in for the AceEvent mixin we removed above.
do
    local eventFrame = CreateFrame("Frame")
    local handlers = {}

    function MeterTweaks:RegisterEvent(event, handlerName)
        eventFrame:RegisterEvent(event)
        handlers[event] = handlerName or event
    end

    function MeterTweaks:UnregisterEvent(event)
        eventFrame:UnregisterEvent(event)
        handlers[event] = nil
    end

    eventFrame:SetScript("OnEvent", function(_, event, ...)
        local h = handlers[event]
        if h and MeterTweaks[h] then MeterTweaks[h](MeterTweaks, event, ...) end
    end)
end

local MAX_WINDOWS = 3
local LSM = LibStub("LibSharedMedia-3.0")

local defaults = {
    profile = {
        disableClamp = true,
        hideHeader = true,
        headerGap = 5,
        headerBgEnable = false,
        headerBgStyle = "Solid",
        headerBgColor = {r=0, g=0, b=0, a=1},
        headerBgX = 0, headerBgY = 0,
        windowBorderEnable = false,
        windowBorderStyle = "Ayije_Thin",
        windowBorderSize = 14,
        windowBorderOffsetX = 6,
        windowBorderOffsetY = 7,
        windowBorderX = -1,
        windowBorderY = 1,
        windowBorderColor = {r=1, g=1, b=1, a=1},
        windowBgEnable = false,
        windowBgStyle = "Blizzard Dialog Background",
        windowBgColor = {r=0, g=0, b=0, a=0.46},
        windowBgOffsetX = 0,
        windowBgOffsetY = 0,
        windowBgX = 0, windowBgY = 0,
        bigwigsAnchorWindow = 0,
        bigwigsAnchorGap = 4,
        windows = {
            ['*'] = {
                width = 240, height = 300, offsetX = 0, offsetY = 0,
                titleSize = 12, titleColor = {r=1, g=1, b=1, a=1},
                titleX = 0, titleY = 0, titleOutline = "NONE", titleShadow = false,
                hideLocalPlayer = false, hideScrollBar = false, specIconScale = 1.0,
                hideTimer = false, timerSize = 12, timerColor = {r=1, g=1, b=1, a=1},
                timerOutline = "NONE", timerShadow = false,
                timerAnchor = "LEFT", timerX = 10, timerY = 0,
                dynamicHeight = false, heightRaid = 300, heightDungeon = 300, heightWorld = 300,
                snapToPrevious = false, snapGap = 4,
            },
            [1] = {
                width = 300, height = 236, offsetX = 0, offsetY = 0,
                titleSize = 22, titleColor = {r=1, g=0.33, b=0.1},
                titleX = -136, titleY = 2, titleOutline = "OUTLINE", titleShadow = false,
                hideLocalPlayer = true, hideScrollBar = true, specIconScale = 1.05,
                hideTimer = true, timerSize = 18, timerColor = {r=0, g=0.79, b=0.03},
                timerOutline = "OUTLINE", timerShadow = false,
                timerAnchor = "LEFT", timerX = 10, timerY = 0,
            },
            [2] = {
                width = 300, height = 116, offsetX = 0, offsetY = 243,
                titleSize = 22, titleColor = {r=0, g=1, b=0.16},
                titleX = -136, titleY = 2, titleOutline = "OUTLINE", titleShadow = false,
                hideLocalPlayer = true, hideScrollBar = true, specIconScale = 1.05,
                hideTimer = true, timerSize = 22, timerColor = {r=0, g=0.79, b=0.03},
                timerOutline = "OUTLINE", timerShadow = false,
                timerAnchor = "LEFT", timerX = 210, timerY = 28,
            },
            [3] = {
                width = 221, height = 300, offsetX = -1352, offsetY = -212,
                titleSize = 18, titleColor = {r=1, g=0.2, b=0.58},
                titleX = -100, titleY = 0, titleOutline = "OUTLINE", titleShadow = false,
                hideLocalPlayer = true, hideScrollBar = true, specIconScale = 1.0,
                hideTimer = true, timerSize = 12, timerColor = {r=1, g=1, b=1, a=1},
                timerOutline = "NONE", timerShadow = false,
                timerAnchor = "LEFT", timerX = 10, timerY = 0,
            }
        }
    }
}

local isApplying = false
local previewZone = nil  -- "raid", "party", "none", or nil (use actual zone)

-- Named anchor frame BigWigs can reference as its custom anchor point.
-- User sets BigWigs Bars > Custom Anchor = "MeterTweaksBWAnchor", coords 0,0.
-- We just move this frame; BigWigs follows without any hook fighting.
local mtBWAnchor = CreateFrame("Frame", "MeterTweaksBWAnchor", UIParent)
mtBWAnchor:SetSize(1, 1)

-- Función para identificar de forma 100% precisa el número de ventana
local function GetWindowIndex(w)
    if not w then return 1 end
    if w.sessionWindowIndex then return w.sessionWindowIndex end
    if w == DamageMeterSessionWindow1 or w == DamageMeter or w == DamageMeterFrame then return 1 end
    
    local name = w.GetName and w:GetName()
    if name then
        local idx = name:match("DamageMeterSessionWindow(%d+)")
        if idx then return tonumber(idx) end
    end
    
    local dm = DamageMeter or DamageMeterFrame
    if dm and dm.sessionWindows then
        for idx, win in pairs(dm.sessionWindows) do
            if win == w then return idx end
        end
    end
    
    return 1
end

local function GetEffectiveHeight(idx)
    local db = MeterTweaks.db.profile.windows[idx]
    if db.dynamicHeight then
        local instanceType = previewZone or select(2, IsInInstance())
        if instanceType == "raid" then return db.heightRaid or db.height end
        if instanceType == "party" then return db.heightDungeon or db.height end
        return db.heightWorld or db.height
    end
    return db.height
end

local function GetEffectiveOffsetY(idx)
    local db = MeterTweaks.db.profile.windows[idx]
    if db.snapToPrevious and idx > 1 then
        return GetEffectiveOffsetY(idx - 1) + GetEffectiveHeight(idx - 1) + (db.snapGap or 4)
    end
    return db.offsetY
end

local function ApplyBigWigsAnchor()
    local genDb = MeterTweaks.db.profile
    local winIdx = genDb.bigwigsAnchorWindow
    if not winIdx or winIdx == 0 then return end

    local winDb = genDb.windows[winIdx]
    local top = GetEffectiveOffsetY(winIdx) + GetEffectiveHeight(winIdx) + (genDb.bigwigsAnchorGap or 4)
    mtBWAnchor:SetWidth(winDb.width)
    mtBWAnchor:ClearAllPoints()
    mtBWAnchor:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", winDb.offsetX, top)
end

-- Función maestra de posicionamiento
local function ApplyPosition(window, x, y)
    if not window or not window.SetPoint or isApplying then return end
    isApplying = true
    window:ClearAllPoints()
    window:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", x, y)
    isApplying = false
end

function MeterTweaks:ApplyToWindow(window)
    if not window then return end
    
    local idx = GetWindowIndex(window)
    local genDb = self.db.profile
    local db = self.db.profile.windows[idx]

    -- Bloqueo de movimiento de Blizzard
    if not window.mtHooked then
        hooksecurefunc(window, "SetPoint", function()
            if not isApplying then self:ApplyAll() end
        end)
        window.mtHooked = true
    end

    -- 1. Clamp
    local isClamped = not genDb.disableClamp
    if window.IsClampedToScreen and window:IsClampedToScreen() ~= isClamped then
        window:SetClampedToScreen(isClamped)
    end

    -- 2. Header Global
    local alpha = genDb.hideHeader and 0 or 1
    if window.Header then
        if window.Header:GetAlpha() ~= alpha then window.Header:SetAlpha(alpha) end
        if window.Header.NineSlice and window.Header.NineSlice:GetAlpha() ~= alpha then 
            window.Header.NineSlice:SetAlpha(alpha) 
        end
    end

    -- 2a. Header Background Texture
    if window.Header then
        if genDb.headerBgEnable and not genDb.hideHeader then
            if not window.mtHeaderBgTex then
                window.mtHeaderBgTex = window:CreateTexture(nil, "BACKGROUND")
            end
            local path = LSM:Fetch("background", genDb.headerBgStyle)
            if path and path ~= "" then
                local bx, by = genDb.headerBgX, genDb.headerBgY
                window.mtHeaderBgTex:ClearAllPoints()
                window.mtHeaderBgTex:SetPoint("TOPLEFT", window.Header, "TOPLEFT", bx, by)
                window.mtHeaderBgTex:SetPoint("BOTTOMRIGHT", window.Header, "BOTTOMRIGHT", bx, by)
                window.mtHeaderBgTex:SetTexture(path)
                local c = genDb.headerBgColor
                window.mtHeaderBgTex:SetVertexColor(c.r, c.g, c.b, c.a)
                window.mtHeaderBgTex:Show()
                if window.Header.NineSlice then window.Header.NineSlice:SetAlpha(0) end
            end
        else
            if window.mtHeaderBgTex then window.mtHeaderBgTex:Hide() end
            if not genDb.hideHeader and window.Header.NineSlice then
                window.Header.NineSlice:SetAlpha(1)
            end
        end
    end

    -- 3. Dimensions & Pos
    local effectiveHeight = GetEffectiveHeight(idx)
    local effectiveOffsetY = GetEffectiveOffsetY(idx)
    if window:GetWidth() ~= db.width then window:SetWidth(db.width) end
    if window:GetHeight() ~= effectiveHeight then window:SetHeight(effectiveHeight) end
    ApplyPosition(window, db.offsetX, effectiveOffsetY)

    -- 4. Ajustar distancia del Header a las barras
    if window.Header and window.MinimizeContainer then
        local container = window.MinimizeContainer
        container:ClearAllPoints()
        container:SetPoint("TOPLEFT", window.Header, "BOTTOMLEFT", 0, genDb.headerGap)
        container:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", 0, 0)
        
        if container.ScrollBox then
            if db.hideScrollBar then
                container.ScrollBox:ClearAllPoints()
                container.ScrollBox:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
                container.ScrollBox:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", 0, 0)
            else
                container.ScrollBox.mtMoving = true
                container.ScrollBox:ClearAllPoints()
                container.ScrollBox:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
                container.ScrollBox:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -16, 0)
                container.ScrollBox.mtMoving = false
            end
            
            -- Hook anti-achatamiento al cambiar de combate
            if not container.ScrollBox.mtHooked then
                hooksecurefunc(container.ScrollBox, "SetPoint", function(self)
                    if not self.mtMoving then
                        local w_parent = self:GetParent() and self:GetParent():GetParent()
                        if w_parent then
                            local w_idx = GetWindowIndex(w_parent)
                            if MeterTweaks.db.profile.windows[w_idx].hideScrollBar then
                                self.mtMoving = true
                                self:ClearAllPoints()
                                self:SetPoint("TOPLEFT", self:GetParent(), "TOPLEFT", 0, 0)
                                self:SetPoint("BOTTOMRIGHT", self:GetParent(), "BOTTOMRIGHT", 0, 0)
                                self.mtMoving = false
                            end
                        end
                    end
                end)
                container.ScrollBox.mtHooked = true
            end
        end
    end

    -- 5. Header Title Font, Color, Pos & Outline
    local titleText = window.Header and window.Header.Title
    local titleParent = window.Header
    
    if window.DamageMeterTypeDropdown then
        -- Desanclar el dropdown y atarlo al centro del header
        if not window.DamageMeterTypeDropdown.mtHookedPos then
            hooksecurefunc(window.DamageMeterTypeDropdown, "SetPoint", function(self)
                if not self.mtMoving then
                    -- Utilizamos la variable dinámica 'db' para leer de forma segura
                    local dropX = MeterTweaks.db.profile.windows[idx].titleX
                    local dropY = MeterTweaks.db.profile.windows[idx].titleY
                    
                    self.mtMoving = true
                    self:ClearAllPoints()
                    self:SetPoint("CENTER", window.Header, "CENTER", dropX, dropY)
                    self.mtMoving = false
                end
            end)
            window.DamageMeterTypeDropdown.mtHookedPos = true
        end
        
        window.DamageMeterTypeDropdown.mtMoving = true
        window.DamageMeterTypeDropdown:ClearAllPoints()
        window.DamageMeterTypeDropdown:SetPoint("CENTER", window.Header, "CENTER", db.titleX, db.titleY)
        window.DamageMeterTypeDropdown.mtMoving = false

        if window.DamageMeterTypeDropdown.TypeName then
            titleText = window.DamageMeterTypeDropdown.TypeName
            titleParent = window.DamageMeterTypeDropdown
        end
    end

    if titleText and titleText.GetFont then
        local font, _, _ = titleText:GetFont()
        if font then
            local flags = (db.titleOutline == "NONE") and "" or db.titleOutline
            titleText:SetFont(font, db.titleSize, flags)
            local tc = db.titleColor or {r=1, g=1, b=1, a=1}
            titleText:SetTextColor(tc.r or 1, tc.g or 1, tc.b or 1, tc.a or 1)
            
            if db.titleShadow then
                titleText:SetShadowColor(0, 0, 0, 1)
                titleText:SetShadowOffset(1, -1)
            else
                titleText:SetShadowColor(0, 0, 0, 0)
            end

            -- Si es TypeName, ya se ancló su padre (Dropdown). Si es Title normal, lo anclamos aquí.
            if not window.DamageMeterTypeDropdown then
                titleText:ClearAllPoints()
                titleText:SetPoint("CENTER", titleParent, "CENTER", db.titleX, db.titleY)
            end
        end
    end

    -- 6. Hide Local Player Entry (Ghost bar)
    if window.MinimizeContainer and window.MinimizeContainer.LocalPlayerEntry then
        local entry = window.MinimizeContainer.LocalPlayerEntry
        if db.hideLocalPlayer then
            entry:SetAlpha(0)
            entry:EnableMouse(false)
            if not entry.mtHooked then
                hooksecurefunc(entry, "Show", function(self)
                    local p = self:GetParent() and self:GetParent():GetParent()
                    if p then
                        local w_idx = GetWindowIndex(p)
                        if MeterTweaks.db.profile.windows[w_idx].hideLocalPlayer then self:Hide() end
                    end
                end)
                entry.mtHooked = true
            end
            entry:Hide()
        else
            entry:SetAlpha(1)
            entry:EnableMouse(true)
        end
    end

    -- 7. Hide ScrollBar
    if window.MinimizeContainer and window.MinimizeContainer.ScrollBar then
        local scrollBar = window.MinimizeContainer.ScrollBar
        if db.hideScrollBar then
            scrollBar:SetAlpha(0)
            scrollBar:EnableMouse(false)
            if scrollBar.Track then scrollBar.Track:SetAlpha(0) end
            if scrollBar.Track and scrollBar.Track.Thumb then scrollBar.Track.Thumb:SetAlpha(0) end
            
            if not scrollBar.mtHooked then
                local function KeepHidden(self)
                    local p = self:GetParent() and self:GetParent():GetParent()
                    if p then
                        local w_idx = GetWindowIndex(p)
                        if MeterTweaks.db.profile.windows[w_idx].hideScrollBar then 
                            self:Hide() 
                            self:SetAlpha(0)
                        end
                    end
                end

                hooksecurefunc(scrollBar, "Show", KeepHidden)
                hooksecurefunc(scrollBar, "SetShown", KeepHidden)
                hooksecurefunc(scrollBar, "SetAlpha", function(self, alpha)
                    if alpha > 0 then KeepHidden(self) end
                end)
                scrollBar.mtHooked = true
            end
            scrollBar:Hide()
        else
            scrollBar:SetAlpha(1)
            scrollBar:EnableMouse(true)
            if scrollBar.Track then scrollBar.Track:SetAlpha(1) end
            if scrollBar.Track and scrollBar.Track.Thumb then scrollBar.Track.Thumb:SetAlpha(1) end
            scrollBar:Show()
        end
    end

    -- 8. Spec Icon Scale
    local scrollTarget = window.MinimizeContainer and
                         window.MinimizeContainer.ScrollBox and
                         window.MinimizeContainer.ScrollBox.ScrollTarget
    if scrollTarget then
        for _, child in ipairs({scrollTarget:GetChildren()}) do
            if child.Icon then
                child.Icon:SetScale(db.specIconScale)
            end
        end
    end

    -- 9. Session Timer Customization
    if window.SessionTimer then
        local timerText = window.SessionTimer
        
        if db.hideTimer then
            timerText:SetAlpha(0)
        else
            timerText:SetAlpha(1)
            
            local font, _, _ = timerText:GetFont()
            if font then
                local flags = (db.timerOutline == "NONE") and "" or db.timerOutline
                timerText:SetFont(font, db.timerSize, flags)
                local tmc = db.timerColor or {r=1, g=1, b=1, a=1}
                timerText:SetTextColor(tmc.r or 1, tmc.g or 1, tmc.b or 1, tmc.a or 1)
                if db.timerShadow then
                    timerText:SetShadowColor(0, 0, 0, 1)
                    timerText:SetShadowOffset(1, -1)
                else
                    timerText:SetShadowColor(0, 0, 0, 0)
                end
            end
            
            if not timerText.mtHookedPos then
                hooksecurefunc(timerText, "SetPoint", function(self)
                    if not self.mtMoving then
                        -- Usamos el índice de la ventana madre capturada de forma segura
                        local w_db = MeterTweaks.db.profile.windows[idx]
                        
                        self.mtMoving = true
                        self:ClearAllPoints()
                        if w_db.timerAnchor:find("RIGHT") then
                            self:SetJustifyH("RIGHT")
                        elseif w_db.timerAnchor:find("LEFT") then
                            self:SetJustifyH("LEFT")
                        else
                            self:SetJustifyH("CENTER")
                        end
                        self:SetPoint(w_db.timerAnchor, window.Header, w_db.timerAnchor, w_db.timerX, w_db.timerY)
                        self.mtMoving = false
                    end
                end)
                timerText.mtHookedPos = true
            end
            
            timerText.mtMoving = true
            timerText:ClearAllPoints()
            if db.timerAnchor:find("RIGHT") then
                timerText:SetJustifyH("RIGHT")
            elseif db.timerAnchor:find("LEFT") then
                timerText:SetJustifyH("LEFT")
            else
                timerText:SetJustifyH("CENTER")
            end
            timerText:SetPoint(db.timerAnchor, window.Header, db.timerAnchor, db.timerX, db.timerY)
            timerText.mtMoving = false
        end
    end
    -- 10. Window Background Texture
    if genDb.windowBgEnable then
        if not window.mtBgTex then
            window.mtBgTex = window:CreateTexture(nil, "BACKGROUND")
        end
        local path = LSM:Fetch("background", genDb.windowBgStyle)
        if path and path ~= "" then
            local ox, oy = genDb.windowBgOffsetX, genDb.windowBgOffsetY
            local px, py = genDb.windowBgX, genDb.windowBgY
            window.mtBgTex:ClearAllPoints()
            window.mtBgTex:SetPoint("TOPLEFT", window, "TOPLEFT", -ox + px, oy + py)
            window.mtBgTex:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", ox + px, -oy + py)
            window.mtBgTex:SetTexture(path)
            local c = genDb.windowBgColor
            window.mtBgTex:SetVertexColor(c.r, c.g, c.b, c.a)
            window.mtBgTex:Show()
        end
    elseif window.mtBgTex then
        window.mtBgTex:Hide()
    end

    -- 11. Window Border
    if genDb.windowBorderEnable then
        if not window.mtBorder then
            window.mtBorder = CreateFrame("Frame", nil, window, "BackdropTemplate")
            window.mtBorder:SetFrameLevel(window:GetFrameLevel() + 10)
        end
        local path = LSM:Fetch("border", genDb.windowBorderStyle)
        if path and path ~= "" then
            local ox, oy = genDb.windowBorderOffsetX, genDb.windowBorderOffsetY
            local px, py = genDb.windowBorderX, genDb.windowBorderY
            window.mtBorder:ClearAllPoints()
            window.mtBorder:SetPoint("TOPLEFT", window, "TOPLEFT", -ox + px, oy + py)
            window.mtBorder:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", ox + px, -oy + py)
            window.mtBorder:SetBackdrop({ edgeFile = path, edgeSize = genDb.windowBorderSize })
            local c = genDb.windowBorderColor
            window.mtBorder:SetBackdropBorderColor(c.r, c.g, c.b, c.a)
            window.mtBorder:Show()
        else
            window.mtBorder:Hide()
        end
    elseif window.mtBorder then
        window.mtBorder:Hide()
    end
end

function MeterTweaks:ApplyAll()
    local dm = DamageMeter or DamageMeterFrame
    if not dm then return end
    
    self:ApplyToWindow(dm)
    
    if dm.ForEachSessionWindow then
        dm:ForEachSessionWindow(function(w) self:ApplyToWindow(w) end)
    else
        if DamageMeterSessionWindow1 then self:ApplyToWindow(DamageMeterSessionWindow1) end
        if DamageMeterSessionWindow2 then self:ApplyToWindow(DamageMeterSessionWindow2) end
    end

    ApplyBigWigsAnchor()
end

-- Constructor de opciones dinámico para AceConfig
local function GetGenColor(info)
    local c = MeterTweaks.db.profile[info[#info]]
    return c.r, c.g, c.b, c.a
end

local function SetGenColor(info, r, g, b, a)
    local c = MeterTweaks.db.profile[info[#info]]
    c.r, c.g, c.b, c.a = r, g, b, a
    MeterTweaks:ApplyAll()
end

local function GetColor(info)
    local idx = tonumber(info[1]:match("%d+"))
    local c = MeterTweaks.db.profile.windows[idx][info[#info]]
    return c.r, c.g, c.b, c.a
end

local function SetColor(info, r, g, b, a)
    local idx = tonumber(info[1]:match("%d+"))
    local c = MeterTweaks.db.profile.windows[idx][info[#info]]
    c.r, c.g, c.b, c.a = r, g, b, a
    MeterTweaks:ApplyAll()
end

local options = {
    name = "Meter Tweaks",
    handler = MeterTweaks,
    type = 'group',
    childGroups = "tab",
    args = {
        general = {
            type = 'group', name = "General", order = 1,
            get = function(info) return MeterTweaks.db.profile[info[#info]] end,
            set = function(info, value) MeterTweaks.db.profile[info[#info]] = value; MeterTweaks:ApplyAll() end,
            args = {
                globalHeader = { type = "header", name = "Global Tweaks", order = 2 },
                disableClamp = { type = 'toggle', name = "Unlock Screen Edges", desc = "Allows windows to be moved off-screen.", order = 3 },
                hideHeader = { type = 'toggle', name = "Hide Header Background", desc = "Removes the background texture of the header.", order = 4 },
                headerGap = { type = 'range', name = "Header to Bars Gap", desc = "Adjust the vertical spacing between the header and the damage bars.", min = -50, max = 50, step = 1, order = 5, width = "double" },
                headerBgHeader = { type = "header", name = "Header Background", order = 20 },
                headerBgEnable = { type = 'toggle', name = "Enable", order = 21, width = "full" },
                headerBgStyle = {
                    type = 'select', name = "Texture", order = 22,
                    dialogControl = "LSM30_Background",
                    values = function() return LSM:HashTable("background") end,
                    disabled = function() return not MeterTweaks.db.profile.headerBgEnable end,
                },
                headerBgColor = {
                    type = 'color', name = "Color & Opacity", hasAlpha = true, order = 23,
                    get = GetGenColor, set = SetGenColor,
                    disabled = function() return not MeterTweaks.db.profile.headerBgEnable end,
                },
                headerBgX = {
                    type = 'range', name = "X Offset", min = -200, max = 200, step = 1, order = 24,
                    disabled = function() return not MeterTweaks.db.profile.headerBgEnable end,
                },
                headerBgY = {
                    type = 'range', name = "Y Offset", min = -200, max = 200, step = 1, order = 25,
                    disabled = function() return not MeterTweaks.db.profile.headerBgEnable end,
                },
                windowBorderHeader = { type = "header", name = "Window Border", order = 30 },
                windowBorderEnable = { type = 'toggle', name = "Enable", order = 31, width = "full" },
                windowBorderStyle = {
                    type = 'select', name = "Border Style", order = 32,
                    dialogControl = "LSM30_Border",
                    values = function() return LSM:HashTable("border") end,
                    disabled = function() return not MeterTweaks.db.profile.windowBorderEnable end,
                },
                windowBorderSize = {
                    type = 'range', name = "Edge Size", min = 1, max = 64, step = 1, order = 33,
                    disabled = function() return not MeterTweaks.db.profile.windowBorderEnable end,
                },
                windowBorderOffsetX = {
                    type = 'range', name = "Width Expansion", min = -20, max = 100, step = 1, order = 34,
                    disabled = function() return not MeterTweaks.db.profile.windowBorderEnable end,
                },
                windowBorderOffsetY = {
                    type = 'range', name = "Height Expansion", min = -20, max = 100, step = 1, order = 35,
                    disabled = function() return not MeterTweaks.db.profile.windowBorderEnable end,
                },
                windowBorderColor = {
                    type = 'color', name = "Border Color", hasAlpha = true, order = 36,
                    get = GetGenColor, set = SetGenColor,
                    disabled = function() return not MeterTweaks.db.profile.windowBorderEnable end,
                },
                windowBorderX = {
                    type = 'range', name = "X Offset", min = -200, max = 200, step = 1, order = 37,
                    disabled = function() return not MeterTweaks.db.profile.windowBorderEnable end,
                },
                windowBorderY = {
                    type = 'range', name = "Y Offset", min = -200, max = 200, step = 1, order = 38,
                    disabled = function() return not MeterTweaks.db.profile.windowBorderEnable end,
                },
                windowBgHeader = { type = "header", name = "Window Background", order = 40 },
                windowBgEnable = { type = 'toggle', name = "Enable", order = 41, width = "full" },
                windowBgStyle = {
                    type = 'select', name = "Texture", order = 42,
                    dialogControl = "LSM30_Background",
                    values = function() return LSM:HashTable("background") end,
                    disabled = function() return not MeterTweaks.db.profile.windowBgEnable end,
                },
                windowBgColor = {
                    type = 'color', name = "Color & Opacity", hasAlpha = true, order = 43,
                    get = GetGenColor, set = SetGenColor,
                    disabled = function() return not MeterTweaks.db.profile.windowBgEnable end,
                },
                windowBgOffsetX = {
                    type = 'range', name = "Width Expansion", min = -20, max = 100, step = 1, order = 44,
                    disabled = function() return not MeterTweaks.db.profile.windowBgEnable end,
                },
                windowBgOffsetY = {
                    type = 'range', name = "Height Expansion", min = -20, max = 100, step = 1, order = 45,
                    disabled = function() return not MeterTweaks.db.profile.windowBgEnable end,
                },
                windowBgX = {
                    type = 'range', name = "X Offset", min = -200, max = 200, step = 1, order = 46,
                    disabled = function() return not MeterTweaks.db.profile.windowBgEnable end,
                },
                windowBgY = {
                    type = 'range', name = "Y Offset", min = -200, max = 200, step = 1, order = 47,
                    disabled = function() return not MeterTweaks.db.profile.windowBgEnable end,
                },
                bigwigsHeader = { type = "header", name = "BigWigs Anchor", order = 80 },
                bigwigsAnchorDesc = {
                    type = "description", order = 80.5,
                    name = "Attach BigWigs bars to the top of a meter window so they reposition automatically when Dynamic Height or Snap changes the layout.\n\n"
                        .. "|cffffd100Setup (one-time):|r\n"
                        .. "1. Select a window below to enable the anchor frame.\n"
                        .. "2. Open BigWigs \226\134\146 Bars \226\134\146 Exact Positioning.\n"
                        .. "3. At the bottom, under |cffffd100Advanced: Custom Anchor Point|r, enter |cffffd100MeterTweaksBWAnchor|r.\n\n"
                        .. "After that, the bars follow this window automatically — no further setup needed.",
                },
                bigwigsAnchorWindow = {
                    type = 'select', name = "Track Window", order = 81, width = "double",
                    desc = "MeterTweaksBWAnchor will follow the top edge of this window, accounting for Dynamic Height and Snap.",
                    values = (function()
                        local t = { [0] = "Disabled" }
                        for i = 1, MAX_WINDOWS do t[i] = "Window " .. i end
                        return t
                    end)(),
                    get = function() return MeterTweaks.db.profile.bigwigsAnchorWindow end,
                    set = function(_, v) MeterTweaks.db.profile.bigwigsAnchorWindow = v; MeterTweaks:ApplyAll() end,
                },
                bigwigsAnchorGap = {
                    type = 'range', name = "Gap", order = 82, min = -100, max = 100, step = 1,
                    disabled = function() return MeterTweaks.db.profile.bigwigsAnchorWindow == 0 end,
                    get = function() return MeterTweaks.db.profile.bigwigsAnchorGap end,
                    set = function(_, v) MeterTweaks.db.profile.bigwigsAnchorGap = v; MeterTweaks:ApplyAll() end,
                },
                previewHeader = { type = "header", name = "Dynamic Height Preview", order = 90 },
                previewDesc = { type = "description", name = "Temporarily simulate a zone type to preview dynamic height values. Resets on zone change or reload.", order = 91 },
                previewRaid = {
                    type = 'execute', name = "Raid", order = 92, width = 0.7,
                    func = function() previewZone = "raid"; MeterTweaks:ApplyAll() end,
                },
                previewDungeon = {
                    type = 'execute', name = "Dungeon / M+", order = 93, width = 0.9,
                    func = function() previewZone = "party"; MeterTweaks:ApplyAll() end,
                },
                previewWorld = {
                    type = 'execute', name = "Open World", order = 94, width = 0.8,
                    func = function() previewZone = "none"; MeterTweaks:ApplyAll() end,
                },
                previewReset = {
                    type = 'execute', name = "Use Actual Zone", order = 95, width = 1.0,
                    func = function() previewZone = nil; MeterTweaks:ApplyAll() end,
                },
                resetHeader = { type = "header", name = "Danger Zone", order = 100 },
                reset = {
                    type = 'execute',
                    name = "Reset to Defaults",
                    desc = "Revert all settings to the factory defaults.",
                    order = 101,
                    func = function()
                        MeterTweaks.db:ResetProfile()
                        MeterTweaks:ApplyAll()
                    end,
                    confirm = true,
                },
            },
        },
    },
}

-- Auto-generar hasta 10 paneles de configuración de ventanas
for i = 1, MAX_WINDOWS do
    options.args["window"..i] = {
        type = 'group',
        name = i == 1 and "Window 1 (Main)" or ("Window " .. i),
        order = i + 1,
        childGroups = "tree",
        get = function(info) return MeterTweaks.db.profile.windows[i][info[#info]] end,
        set = function(info, value) MeterTweaks.db.profile.windows[i][info[#info]] = value; MeterTweaks:ApplyAll() end,
        args = {
            layout = {
                type = 'group', name = "Layout & Sizing", order = 1,
                args = {
                    width = { type = 'range', name = "Width", min = 100, max = 1000, step = 1, order = 1 },
                    height = {
                        type = 'range', name = "Height", min = 50, max = 1000, step = 1, order = 2,
                        disabled = function() return MeterTweaks.db.profile.windows[i].dynamicHeight end,
                    },
                    offsetX = { type = 'range', name = "X Offset", min = -2500, max = 500, step = 1, order = 3 },
                    offsetY = {
                        type = 'range', name = "Y Offset", min = -500, max = 2000, step = 1, order = 4,
                        disabled = function() return i > 1 and MeterTweaks.db.profile.windows[i].snapToPrevious end,
                    },
                    dynamicHeightHeader = { type = "header", name = "Dynamic Height", order = 10 },
                    dynamicHeight = { type = 'toggle', name = "Enable Dynamic Height", desc = "Override height based on current zone type.", order = 11, width = "full" },
                    heightRaid = {
                        type = 'range', name = "Height (Raid)", min = 50, max = 1000, step = 1, order = 12,
                        disabled = function() return not MeterTweaks.db.profile.windows[i].dynamicHeight end,
                    },
                    heightDungeon = {
                        type = 'range', name = "Height (Dungeon / M+)", min = 50, max = 1000, step = 1, order = 13,
                        disabled = function() return not MeterTweaks.db.profile.windows[i].dynamicHeight end,
                    },
                    heightWorld = {
                        type = 'range', name = "Height (Open World)", min = 50, max = 1000, step = 1, order = 14,
                        disabled = function() return not MeterTweaks.db.profile.windows[i].dynamicHeight end,
                    },
                    snapHeader = {
                        type = "header", name = "Snap Anchor", order = 20,
                        hidden = function() return i == 1 end,
                    },
                    snapToPrevious = {
                        type = 'toggle', name = "Snap to Window Below",
                        desc = "Pins this window's bottom edge to the top of the previous window, following its height automatically.",
                        order = 21, width = "full",
                        hidden = function() return i == 1 end,
                    },
                    snapGap = {
                        type = 'range', name = "Snap Gap", desc = "Extra spacing between this window and the one below it.", min = -100, max = 100, step = 1, order = 22,
                        hidden = function() return i == 1 end,
                        disabled = function() return not MeterTweaks.db.profile.windows[i].snapToPrevious end,
                    },
                },
            },
            title = {
                type = 'group', name = "Title Text", order = 2,
                args = {
                    titleSize = { type = 'range', name = "Font Size", min = 8, max = 40, step = 1, order = 1 },
                    titleColor = { type = 'color', name = "Text Color", hasAlpha = true, order = 2, get = GetColor, set = SetColor },
                    titleOutline = { type = 'select', name = "Outline", order = 3, values = { ["NONE"] = "None", ["OUTLINE"] = "Thin", ["THICKOUTLINE"] = "Thick", ["MONOCHROME"] = "Monochrome" } },
                    titleShadow = { type = 'toggle', name = "Text Shadow", order = 4 },
                    posHeader = { type = "header", name = "Positioning", order = 5 },
                    titleX = { type = 'range', name = "X Offset", min = -500, max = 500, step = 1, order = 6 },
                    titleY = { type = 'range', name = "Y Offset", min = -500, max = 500, step = 1, order = 7 },
                },
            },
            timer = {
                type = 'group', name = "Session Timer", order = 3,
                args = {
                    hideTimer = { type = 'toggle', name = "Hide Session Timer", order = 1, width = "full" },
                    timerSize = { type = 'range', name = "Font Size", min = 8, max = 40, step = 1, order = 2 },
                    timerColor = { type = 'color', name = "Text Color", hasAlpha = true, order = 3, get = GetColor, set = SetColor },
                    timerOutline = { type = 'select', name = "Outline", order = 4, values = { ["NONE"] = "None", ["OUTLINE"] = "Thin", ["THICKOUTLINE"] = "Thick", ["MONOCHROME"] = "Monochrome" } },
                    timerShadow = { type = 'toggle', name = "Text Shadow", order = 5 },
                    posHeader = { type = "header", name = "Positioning", order = 6 },
                    timerAnchor = { type = 'select', name = "Anchor Point", order = 7, values = { ["TOPLEFT"] = "Top Left", ["LEFT"] = "Left", ["BOTTOMLEFT"] = "Bottom Left", ["TOP"] = "Top", ["CENTER"] = "Center", ["BOTTOM"] = "Bottom", ["TOPRIGHT"] = "Top Right", ["RIGHT"] = "Right", ["BOTTOMRIGHT"] = "Bottom Right" } },
                    timerX = { type = 'range', name = "X Offset", min = -500, max = 500, step = 1, order = 8 },
                    timerY = { type = 'range', name = "Y Offset", min = -500, max = 500, step = 1, order = 9 },
                },
            },
            visibility = {
                type = 'group', name = "Visibility & Elements", order = 4,
                args = {
                    hideLocalPlayer = { type = 'toggle', name = "Hide Local Player Bar", desc = "Hides the ghost bar of your character that overlaps the meter.", order = 1, width = "full" },
                    hideScrollBar = { type = 'toggle', name = "Hide Scroll Bar", desc = "Hides the scrollbar and extends the bars to fill the space.", order = 2, width = "full" },
                    specIconScale = { type = 'range', name = "Spec Icon Scale", desc = "Scale of the spec/role icon on each bar.", min = 0.5, max = 3.0, step = 0.05, order = 3, width = "double" },
                },
            },
        }
    }
end

function MeterTweaks:OnInitialize()
    self.db = LibStub("AceDB-3.0"):New("MeterTweaksDB", defaults, true)
    
    -- Migración inteligente: Si existían los ajustes de la V1 (planos), los mueve a la nueva estructura de tablas anidadas
    if self.db.profile.width1 then
        for i = 1, 2 do
            if self.db.profile["width"..i] then
                self.db.profile.windows[i].width = self.db.profile["width"..i]
                self.db.profile.windows[i].height = self.db.profile["height"..i]
                self.db.profile.windows[i].offsetX = self.db.profile["offsetX"..i]
                self.db.profile.windows[i].offsetY = self.db.profile["offsetY"..i]
                self.db.profile.windows[i].titleSize = self.db.profile["titleSize"..i]
                self.db.profile.windows[i].titleColor = self.db.profile["titleColor"..i]
                self.db.profile.windows[i].titleX = self.db.profile["titleX"..i]
                self.db.profile.windows[i].titleY = self.db.profile["titleY"..i]
                self.db.profile.windows[i].titleOutline = self.db.profile["titleOutline"..i]
                self.db.profile.windows[i].titleShadow = self.db.profile["titleShadow"..i]
                self.db.profile.windows[i].hideLocalPlayer = self.db.profile["hideLocalPlayer"..i]
                self.db.profile.windows[i].hideScrollBar = self.db.profile["hideScrollBar"..i]
                self.db.profile.windows[i].hideTimer = self.db.profile["hideTimer"..i]
                self.db.profile.windows[i].timerSize = self.db.profile["timerSize"..i]
                self.db.profile.windows[i].timerColor = self.db.profile["timerColor"..i]
                self.db.profile.windows[i].timerOutline = self.db.profile["timerOutline"..i]
                self.db.profile.windows[i].timerShadow = self.db.profile["timerShadow"..i]
                
                -- Sólo copiar si existía el anchor antiguo (las v1 no lo tenían, las v1.1 sí)
                if self.db.profile["timerAnchor"..i] then
                    self.db.profile.windows[i].timerAnchor = self.db.profile["timerAnchor"..i]
                    self.db.profile.windows[i].timerX = self.db.profile["timerX"..i]
                    self.db.profile.windows[i].timerY = self.db.profile["timerY"..i]
                end

                -- Limpiar el DB antiguo para ahorrar memoria
                self.db.profile["width"..i] = nil
                self.db.profile["height"..i] = nil
                self.db.profile["offsetX"..i] = nil
                self.db.profile["offsetY"..i] = nil
                self.db.profile["titleSize"..i] = nil
                self.db.profile["titleColor"..i] = nil
                self.db.profile["titleX"..i] = nil
                self.db.profile["titleY"..i] = nil
                self.db.profile["titleOutline"..i] = nil
                self.db.profile["titleShadow"..i] = nil
                self.db.profile["hideLocalPlayer"..i] = nil
                self.db.profile["hideScrollBar"..i] = nil
                self.db.profile["hideTimer"..i] = nil
                self.db.profile["timerSize"..i] = nil
                self.db.profile["timerColor"..i] = nil
                self.db.profile["timerOutline"..i] = nil
                self.db.profile["timerShadow"..i] = nil
                self.db.profile["timerAnchor"..i] = nil
                self.db.profile["timerX"..i] = nil
                self.db.profile["timerY"..i] = nil
            end
        end
    end

    LibStub("AceConfig-3.0"):RegisterOptionsTable("MeterTweaks", options)
    self:RegisterChatCommand("meter", "OpenConfig")
    self:RegisterChatCommand("metertweaks", "OpenConfig")
end

function MeterTweaks:OpenConfig() 
    LibStub("AceConfigDialog-3.0"):Open("MeterTweaks") 
end

function MeterTweaks:OnEnable()
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED", "ApplyAll")
    self:RegisterEvent("ADDON_LOADED")

    if DamageMeterSessionWindowMixin and DamageMeterSessionWindowMixin.UpdateStyle then
        hooksecurefunc(DamageMeterSessionWindowMixin, "UpdateStyle", function(window)
            self:ApplyToWindow(window)
        end)
    end

    local IsLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if IsLoaded and IsLoaded("Blizzard_DamageMeter") then self:ApplyAll() end
end

function MeterTweaks:PLAYER_ENTERING_WORLD()
    previewZone = nil
    self:ApplyAll()
end

function MeterTweaks:ADDON_LOADED(_, addon)
    if addon == "Blizzard_DamageMeter" then
        self:ApplyAll()
    end
    if addon == "BigWigs_Core" then
        ApplyBigWigsAnchor()
    end
end
