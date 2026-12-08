-- Waystone HD : menu unique (/hd). Claude MENU6, 30 nov 2026 (maquette MENU6 approuvée par Max : « ok la on parle dun beau menu »).
-- Le menu Options de For Ever, recopié pièce par pièce (cadre de métal, catégories à gauche, listes à flèches jaunes, curseurs,
-- cases, bulles d'aide) : les textures viennent des fichiers de For Ever (dossier art, converties par png2tga.py ; tailles dans
-- WaystoneHD_Art.lua). Deux onglets : Joueur (listes simples, comme les autres jeux) et Développeur (tous les réglages).
-- En haut : Français / English à cocher, et la recherche. Chaque contrôle écrit une variable de la console tout de suite.
-- Une variable absente de cette version du jeu grise son contrôle au lieu de provoquer une erreur.
-- Le menu d'avant (MENU2/MENU3) est dans sauvegarde-avant-MENU6.

-- Claude REL2 (7 déc 2026, demande de Max) : false = le menu des joueurs de la release, sans l'onglet Développeur ni les
-- réglages hors menu dans la recherche. construire_release.py écrit false dans la copie de la release ; le jeu de Max garde true.
local MODE_DEV = false

local function Read(name) local ok, v = pcall(GetCVar, name); if ok then return v end end
local function Num(name, fallback) return tonumber(Read(name) or "") or fallback end
local function Has(name) return name ~= nil and Read(name) ~= nil end
local function On(name) return Num(name, 0) ~= 0 end

local function RawSet(name, value) pcall(SetCVar, name, tostring(value)) end
local Set = RawSet
local function SetMany(t) for i = 1, #t, 2 do if Has(t[i]) then Set(t[i], t[i + 1]) end end end
-- un clic du menu : une erreur dans un réglage s'affiche sans casser le menu
local function Tracked(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
end

-- ===================================================================== langue
-- L("texte francais", "english text") : le texte de la langue choisie. Changer de langue reconstruit le menu.
local function Lang() return (WaystoneHDLangue == "en") and "en" or "fr" end
local function L(fr, en) if Lang() == "en" and en then return en end return fr end
local function Say(fr, en) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Waystone HD|r " .. L(fr, en)) end end

local panel, pages, current, updating = nil, {}, nil, false
local playerDefs = {}   -- les listes du mode Joueur qui suivent le préréglage
local searchIndex = {}  -- toutes les lignes que la recherche peut trouver
local searching = false
local OpenMenu, CloseMenu, TipShow, TipHide, UpdateBar

-- ===================================================================== apparence For Ever (Claude MENU6)
local ART = "Interface\\AddOns\\WaystoneHD\\art\\"
local FONT = "Fonts\\FRIZQT__.TTF"
local W8 = "Interface\\Buttons\\WHITE8X8"
local C = { normal = { 1, 0.82, 0 }, hi = { 1, 1, 1 }, green = { 0.1, 1, 0.1 }, dis = { 0.5, 0.5, 0.5 },
    note = { 0.8, 0.8, 0.8 }, desc = { 0.6, 0.6, 0.6 } }
local PANEL_W, PANEL_H = 920, 724
local ROOT_W = 645   -- largeur des lignes (zone qui défile)
local CTL_X = 300    -- les contrôles commencent ici
local VIEW_H = 540   -- hauteur visible de la zone qui défile
local function TierName(t)
    if t == "Bas" then return L("Bas", "Low") elseif t == "Moyen" then return L("Moyen", "Medium")
    elseif t == "Élevé" then return L("Élevé", "High") end
    return t
end
-- étiquettes vertes « optimisé » : seulement là où la preuve existe (FEFOG1, DEMI1, ADAPT1)
local function PX() return L("optimisé · image identique au pixel", "optimized · pixel-identical image") end
local function EYE() return L("optimisé · identique à l'œil d'Ultra", "optimized · looks the same as Ultra") end

-- une pièce de For Ever. rect = morceau de l'image (pixels) ; la toile est en puissance de 2 (voir WaystoneHD_Art.lua)
local function ArtSet(tx, name)
    local a = WaystoneHDArt[name]
    local r = tx.rect or { 0, 0, a[1], a[2] }
    tx:SetTexture(ART .. name .. ".tga")
    tx:SetTexCoord(r[1] / a[3], r[3] / a[3], r[2] / a[4], r[4] / a[4])
end
local function Art(parent, name, layer, x0, y0, x1, y1)
    local tx = parent:CreateTexture(nil, layer or "ARTWORK")
    if x0 then tx.rect = { x0, y0, x1, y1 } end
    ArtSet(tx, name)
    return tx
end
-- place une région : x, y depuis le coin haut gauche du parent (y vers le bas, comme la maquette)
local function At(region, parent, x, y, w, h)
    region:ClearAllPoints(); region:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    if w then region:SetWidth(w) end
    if h then region:SetHeight(h) end
    return region
end
local function Text(parent, size, color, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    fs:SetFont(FONT, size); fs:SetShadowColor(0, 0, 0, 1); fs:SetShadowOffset(1, -1)
    fs:SetTextColor(color[1], color[2], color[3]); fs:SetJustifyH("LEFT"); fs:SetJustifyV("TOP")
    return fs
end
-- cadre en 9 morceaux (coins c x c) qui dépasse le cadre de l, t, r, b pixels
local function Nine(f, name, c, l, t, r, b, layer)
    local a = WaystoneHDArt[name]
    local w, h = a[1], a[2]
    local n = { name = name, parts = {} }
    local function P(x0, y0, x1, y1) local tx = Art(f, name, layer or "BACKGROUND", x0, y0, x1, y1); table.insert(n.parts, tx); return tx end
    local tl = P(0, 0, c, c); tl:SetPoint("TOPLEFT", -l, t); tl:SetWidth(c); tl:SetHeight(c)
    local tr = P(w - c, 0, w, c); tr:SetPoint("TOPRIGHT", r, t); tr:SetWidth(c); tr:SetHeight(c)
    local bl = P(0, h - c, c, h); bl:SetPoint("BOTTOMLEFT", -l, -b); bl:SetWidth(c); bl:SetHeight(c)
    local br = P(w - c, h - c, w, h); br:SetPoint("BOTTOMRIGHT", r, -b); br:SetWidth(c); br:SetHeight(c)
    local tp = P(c, 0, w - c, c); tp:SetPoint("TOPLEFT", tl, "TOPRIGHT"); tp:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
    local bt = P(c, h - c, w - c, h); bt:SetPoint("TOPLEFT", bl, "TOPRIGHT"); bt:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
    local lf = P(0, c, c, h - c); lf:SetPoint("TOPLEFT", tl, "BOTTOMLEFT"); lf:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT")
    local rt = P(w - c, c, w, h - c); rt:SetPoint("TOPLEFT", tr, "BOTTOMLEFT"); rt:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
    local md = P(c, c, w - c, h - c); md:SetPoint("TOPLEFT", tl, "BOTTOMRIGHT"); md:SetPoint("BOTTOMRIGHT", br, "TOPLEFT")
    function n:Swap(other)
        if self.name == other then return end
        self.name = other
        for _, tx in ipairs(self.parts) do ArtSet(tx, other) end
    end
    return n
end
-- une pièce répétée (bords du cadre de métal) : tuiles de « tile » pixels, la dernière coupée
local function Tiles(f, name, x, y, total, tile, thick, vertical)
    local a = WaystoneHDArt[name]
    local done = 0
    while done < total do
        local s = math.min(tile, total - done)
        local k = s / tile
        if vertical then At(Art(f, name, "ARTWORK", 0, 0, a[1], a[2] * k), f, x, y + done, thick, s)
        else At(Art(f, name, "ARTWORK", 0, 0, a[1] * k, a[2]), f, x + done, y, s, thick) end
        done = done + s
    end
end
local function Line(label, cvar) return label .. " : " .. (Read(cvar) or L("indisponible dans cette version", "not available in this build")) end
local function RefreshAll()
    if not panel then return end
    updating = true
    if searching then
        for _, p in ipairs(pages) do for _, it in ipairs(p.items) do it.refresh() end end
    elseif current then
        for _, it in ipairs(current.items) do it.refresh() end
    end
    updating = false
    if UpdateBar then UpdateBar() end
end

-- bulle d'aide For Ever (tooltip-nineslice-*-c60)
TipShow = function(owner, text)
    if not (panel and text and text ~= "") then return end
    local tip = panel.tip
    if not tip then
        tip = CreateFrame("Frame", nil, panel)
        tip:SetFrameStrata("TOOLTIP"); tip:SetClampedToScreen(true)
        local bg = tip:CreateTexture(nil, "BACKGROUND"); bg:SetTexture(W8); bg:SetVertexColor(0, 0, 0, 0.9)
        bg:SetPoint("TOPLEFT", 2, -2); bg:SetPoint("BOTTOMRIGHT", -2, 2)
        local function P(n) return Art(tip, "tooltip-nineslice-" .. n .. "-c60", "BORDER") end
        local c1, c2, c3, c4 = P("cornertopleft"), P("cornertopright"), P("cornerbottomleft"), P("cornerbottomright")
        c1:SetPoint("TOPLEFT"); c2:SetPoint("TOPRIGHT"); c3:SetPoint("BOTTOMLEFT"); c4:SetPoint("BOTTOMRIGHT")
        for _, c in ipairs({ c1, c2, c3, c4 }) do c:SetWidth(7); c:SetHeight(7) end
        local e1, e2, e3, e4 = P("edgetop"), P("edgebottom"), P("edgeleft"), P("edgeright")
        e1:SetPoint("TOPLEFT", c1, "TOPRIGHT"); e1:SetPoint("BOTTOMRIGHT", c2, "BOTTOMLEFT")
        e2:SetPoint("TOPLEFT", c3, "TOPRIGHT"); e2:SetPoint("BOTTOMRIGHT", c4, "BOTTOMLEFT")
        e3:SetPoint("TOPLEFT", c1, "BOTTOMLEFT"); e3:SetPoint("BOTTOMRIGHT", c3, "TOPRIGHT")
        e4:SetPoint("TOPLEFT", c2, "BOTTOMLEFT"); e4:SetPoint("BOTTOMRIGHT", c4, "TOPRIGHT")
        tip.fs = Text(tip, 11, C.hi); tip.fs:SetPoint("TOPLEFT", 11, -9); tip.fs:SetSpacing(2)
        panel.tip = tip
    end
    tip.fs:SetWidth(258); tip.fs:SetText(text)
    local w = math.min(258, math.ceil(tip.fs:GetStringWidth()) + 2)
    tip.fs:SetWidth(w)
    tip:SetWidth(w + 22); tip:SetHeight(math.ceil(tip.fs:GetStringHeight()) + 18)
    tip:ClearAllPoints()
    local below = owner:GetBottom() and panel:GetBottom() and (owner:GetBottom() * owner:GetEffectiveScale() - (tip:GetHeight() + 6) * tip:GetEffectiveScale() > panel:GetBottom() * panel:GetEffectiveScale())
    if below then tip:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 20, -6) else tip:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 20, 6) end
    tip:Show()
end
TipHide = function() if panel and panel.tip then panel.tip:Hide() end end

-- ===================================================================== liste ouverte (MenuStyle2 : common-dropdown-c-bg + radios)
-- spec = { count(), label(i), desc(i), tag(i), avail(i), current() -> i | nil, apply(i) }
CloseMenu = function()
    if not panel or not panel.menu then return end
    local m = panel.menu
    m:Hide(); m.catcher:Hide()
    if m.anchor and m.anchor.nine then m.anchor.open = false; m.anchor.nine:Swap("common-dropdown-c-button-c60") end
    m.anchor = nil
end
OpenMenu = function(anchor, spec)
    if not panel then return end
    TipHide()
    local m = panel.menu
    if m and m:IsShown() and m.anchor == anchor then CloseMenu(); return end
    CloseMenu()
    if not m then
        m = CreateFrame("Frame", nil, panel)
        m:SetFrameStrata("FULLSCREEN_DIALOG"); m:EnableMouse(true); m:SetClampedToScreen(true)
        Nine(m, "common-dropdown-c-bg-c60", 30, 17, 12, 17, 22)
        m.items = {}
        local catcher = CreateFrame("Button", nil, panel)
        catcher:SetFrameStrata("FULLSCREEN"); catcher:SetAllPoints(UIParent); catcher:EnableMouse(true)
        catcher:SetScript("OnClick", function() CloseMenu() end)
        catcher:EnableMouseWheel(true); catcher:SetScript("OnMouseWheel", function() CloseMenu() end)
        catcher:Hide()
        m.catcher = catcher
        panel.menu = m
    end
    local cur = spec.current()
    local maxW = 0
    for i = 1, spec.count() do
        local it = m.items[i]
        if not it then
            it = CreateFrame("Button", nil, m)
            it:SetHeight(20)
            it.hl = it:CreateTexture(nil, "BACKGROUND"); it.hl:SetTexture(W8); it.hl:SetVertexColor(1, 1, 1, 0.12); it.hl:SetAllPoints(); it.hl:Hide()
            it.radio = At(Art(it, "common-dropdown-tickradial", "ARTWORK"), it, 4, 1, 18, 18)
            it.tick = At(Art(it, "common-dropdown-icon-radialtick-yellow", "OVERLAY"), it, 4, 1, 18, 18)
            it.fs = Text(it, 12, C.hi); it.fs:SetPoint("LEFT", 26, 0); it.fs:SetJustifyV("MIDDLE")
            it:SetScript("OnEnter", function(f) f.hl:Show() end)
            it:SetScript("OnLeave", function(f) f.hl:Hide() end)
            m.items[i] = it
        end
        local tg, ds = spec.tag(i), spec.desc(i)
        local ok = spec.avail(i)
        local s = (ok and "" or "|cff808080") .. spec.label(i) .. (ok and "" or "|r")
        if tg and tg ~= "" then s = s .. "  |cff19ff19" .. tg .. "|r" end
        if ds and ds ~= "" then s = s .. "  |cff9a9a9a" .. ds .. "|r" end
        it.fs:SetText(s)
        maxW = math.max(maxW, it.fs:GetStringWidth())
        if cur == i then it.tick:Show() else it.tick:Hide() end
        if ok then it:Enable() else it:Disable() end
        it:SetScript("OnClick", function()
            CloseMenu()
            Tracked(spec.apply, i)
            RefreshAll()
        end)
        it:Show()
    end
    for i = spec.count() + 1, #m.items do m.items[i]:Hide() end
    local w = math.max(205, math.ceil(maxW) + 26 + 14)
    for i = 1, spec.count() do At(m.items[i], m, 3, 6 + (i - 1) * 20, w - 6, 20) end
    local h = spec.count() * 20 + 12
    m:SetWidth(w); m:SetHeight(h)
    m:ClearAllPoints()
    local s = anchor:GetEffectiveScale()
    if anchor:GetBottom() and (anchor:GetBottom() * s - (h + 30) * s) > 0 then m:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -3, -6)
    else m:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", -3, 26) end
    anchor.open = true
    if anchor.nine then anchor.nine:Swap("common-dropdown-c-button-open-c60") end
    m.anchor = anchor
    m.catcher:Show(); m:Show()
end

-- ===================================================================== constructeur de page
-- Une page = des lignes l'une sous l'autre, comme For Ever. p:Card(titre) = un titre de section.
local function NewPage(key, title, parent, build)
    local page = { key = key, title = title, items = {}, rows = {}, drops = {}, resetExtra = nil, y = 0 }
    page.build = build

    -- une ligne : nom (jaune) à gauche, petite ligne dessous (étiquette verte ou note grise), contrôle à x = 300
    local function NewRow(self, def, tall)
        local f = CreateFrame("Frame", nil, self.root)
        local h = tall and 34 or 26
        At(f, self.root, 0, self.y, ROOT_W, h)
        local hl1 = f:CreateTexture(nil, "BACKGROUND"); hl1:SetTexture(W8)
        hl1:SetPoint("TOPLEFT", 20, 3); hl1:SetPoint("BOTTOMRIGHT", f, "BOTTOM", 0, -3)
        hl1:SetGradientAlpha("HORIZONTAL", 1, 1, 1, 0, 1, 1, 1, 0.07)
        local hl2 = f:CreateTexture(nil, "BACKGROUND"); hl2:SetTexture(W8)
        hl2:SetPoint("TOPLEFT", f, "TOP", 0, 3); hl2:SetPoint("BOTTOMRIGHT", -4, -3)
        hl2:SetGradientAlpha("HORIZONTAL", 1, 1, 1, 0.07, 1, 1, 1, 0)
        hl1:Hide(); hl2:Hide()
        local lab = Text(f, 12, C.normal); At(lab, f, 37, 6, 258, 14)
        lab:SetText((def.name or "") .. (def.isNew and (" |cffff8040" .. L("(nouveau)", "(new)") .. "|r") or ""))
        local sub = Text(f, 10, C.green); At(sub, f, 37, 21, 258, 12)
        local row = { frame = f, def = def, page = self, y = self.y, h = h, lab = lab, sub = sub,
            name = def.name, hint = def.hint, cvar = def.cvar or (def.cvars and def.cvars[1]) }
        function row.Tip()
            local t = "|cffffffff" .. (def.name or "") .. "|r"
            if def.hint then t = t .. "\n|cffcfcfcf" .. def.hint .. "|r" end
            if def.tip then t = t .. "\n|cffcfcfcf" .. def.tip .. "|r" end
            local sp = row.spec
            if sp then
                t = t .. "\n"
                for i = 1, sp.count() do
                    local ds, tg = sp.desc(i), sp.tag(i)
                    t = t .. "\n|cffffd100" .. sp.label(i) .. "|r" .. ((ds and ds ~= "") and (" |cffcfcfcf: " .. ds .. "|r") or "")
                        .. ((tg and tg ~= "") and ("\n   |cff19ff19" .. tg .. "|r") or "")
                end
            end
            if row.tipExtra then local x = row.tipExtra(); if x then t = t .. "\n\n" .. x end end
            if row.cvar then t = t .. "\n\n|cff808080" .. row.cvar .. "|r" end
            return t
        end
        function row.Enter() hl1:Show(); hl2:Show(); TipShow(f, row.Tip()) end
        function row.Leave() hl1:Hide(); hl2:Hide(); TipHide() end
        function row.SetEnabled(ok) if ok then lab:SetTextColor(C.normal[1], C.normal[2], C.normal[3]) else lab:SetTextColor(C.dis[1], C.dis[2], C.dis[3]) end end
        -- petite ligne : étiquette verte (optimisé) ou note grise
        function row.SetSub(tag, note)
            if note and note ~= "" then sub:SetTextColor(C.desc[1], C.desc[2], C.desc[3]); sub:SetText(note)
            elseif tag and tag ~= "" then sub:SetTextColor(C.green[1], C.green[2], C.green[3]); sub:SetText("(" .. tag .. ")")
            else sub:SetText("") end
        end
        f:EnableMouse(true)
        f:SetScript("OnEnter", row.Enter); f:SetScript("OnLeave", row.Leave)
        self.y = self.y + h + 6
        table.insert(self.rows, row)
        table.insert(searchIndex, row)
        return row
    end
    local function Hover(b, row)
        b:HookScript("OnEnter", row.Enter); b:HookScript("OnLeave", row.Leave)
    end

    -- flèche jaune For Ever (WowStyle2IconButton : common-dropdown-c-button + icône)
    local function Arrow(row, kind, x, onClick)
        local b = CreateFrame("Button", nil, row.frame)
        At(b, row.frame, CTL_X + x, 0, 26, 25)
        local bg = At(Art(b, "common-dropdown-c-button-c60", "BACKGROUND"), b, -6, -7, 39, 39)
        local ic = At(Art(b, "common-dropdown-icon-" .. kind, "ARTWORK"), b, 4, 4, 17, 17)
        b:SetScript("OnEnter", function() if b.on then ArtSet(bg, "common-dropdown-c-button-hover-2-c60") end end)
        b:SetScript("OnLeave", function() ArtSet(bg, "common-dropdown-c-button-c60") end)
        b:SetScript("OnMouseDown", function() if b.on then At(ic, b, 6, 5, 17, 17) end end)
        b:SetScript("OnMouseUp", function() At(ic, b, 4, 4, 17, 17) end)
        b:SetScript("OnClick", function() if b.on and not updating then onClick() end end)
        function b:SetOn(on) self.on = on; ic:SetAlpha(on and 1 or 0.35) end
        Hover(b, row)
        return b
    end

    -- la liste à flèches : < [ choix ] >
    page.Dropdown = function(self, def, spec, tall)
        local row = NewRow(self, def, tall)
        row.spec = spec
        local function Find(from, dir)
            local i = from + dir
            while i >= 1 and i <= spec.count() do
                if spec.avail(i) then return i end
                i = i + dir
            end
        end
        local function Step(dir)
            local cur = spec.current() or (dir > 0 and 0 or spec.count() + 1)
            local i = Find(cur, dir)
            if i then Tracked(spec.apply, i); RefreshAll() end
        end
        local back = Arrow(row, "back", 0, function() Step(-1) end)
        local nxt = Arrow(row, "next", 213, function() Step(1) end)
        local dd = CreateFrame("Button", nil, row.frame)
        At(dd, row.frame, CTL_X + 34, 0, 171, 25)
        dd.nine = Nine(dd, "common-dropdown-c-button-c60", 12, 7, 7, 7, 7)
        local fs = Text(dd, 12, C.hi); fs:SetPoint("CENTER", 0, 0); fs:SetWidth(160); fs:SetHeight(14)
        fs:SetJustifyH("CENTER"); fs:SetJustifyV("MIDDLE")
        dd:SetScript("OnEnter", function() if not dd.open then dd.nine:Swap("common-dropdown-c-button-hover-1-c60") end end)
        dd:SetScript("OnLeave", function() if not dd.open then dd.nine:Swap("common-dropdown-c-button-c60") end end)
        dd:SetScript("OnClick", function() if spec.enabled() then OpenMenu(dd, spec) end end)
        Hover(dd, row)
        table.insert(self.items, { refresh = function()
            local ok = spec.enabled()
            local cur = ok and spec.current() or nil
            fs:SetText(cur and spec.label(cur) or spec.none())
            if ok then fs:SetTextColor(C.hi[1], C.hi[2], C.hi[3]) else fs:SetTextColor(C.dis[1], C.dis[2], C.dis[3]) end
            back:SetOn(ok and Find(cur or (spec.count() + 1), -1) ~= nil)
            nxt:SetOn(ok and Find(cur or 0, 1) ~= nil)
            row.SetEnabled(ok)
            row.SetSub(cur and spec.tag(cur), spec.note and spec.note(cur))
        end })
        return row
    end

    page.Card = function(self, text)
        if not text then return end
        local fs = Text(self.root, 16, C.hi); At(fs, self.root, 7, self.y + 16); fs:SetText(text)
        self.y = self.y + 45
    end

    -- réglage à niveaux. def = { name, hint, tip, cvar | cvars | get+set, levels = { {"Moyen", valeur, label = texte, tip = ...}, ... }, tags, isNew }
    page.Level = function(self, def)
        local names = def.cvars or { def.cvar }
        local function get() if def.get then return def.get() end return Num(names[1], nil) end
        local function set(v) if def.set then def.set(v) else for _, nm in ipairs(names) do Set(nm, v) end end end
        local function avail() return def.get ~= nil or Has(names[1]) end
        self:Dropdown(def, {
            count = function() return #def.levels end,
            label = function(i) local l = def.levels[i]; return l.label or TierName(l[1]) end,
            desc = function(i) return def.levels[i].tip end,
            tag = function(i) return def.tags and def.tags[i] end,
            avail = function() return avail() end,
            enabled = avail,
            current = function()
                local v = get()
                if v == nil then return nil end
                for i, l in ipairs(def.levels) do if math.abs(v - l[2]) < 0.001 then return i end end
            end,
            none = function() local v = Read(names[1]); return v and (L("Autre : ", "Other: ") .. v) or L("Indisponible", "Unavailable") end,
            apply = function(i) set(def.levels[i][2]) end,
        }, def.tags ~= nil)
    end

    -- oui / non : la case For Ever. def = { name, hint, tip, cvar | cvars | get+on, tagOn = étiquette quand c'est coché }
    page.Toggle = function(self, def)
        local names = def.cvars or { def.cvar }
        local function get() if def.get then return def.get() and true or false end; return Num(names[1], 0) ~= 0 end
        local function set(on) if def.on then def.on(on) else for _, nm in ipairs(names) do Set(nm, on and 1 or 0) end end end
        local function avail() return def.get ~= nil or Has(names[1]) end
        local row = NewRow(self, def, def.tagOn ~= nil)
        local cb = CreateFrame("Button", nil, row.frame)
        At(cb, row.frame, CTL_X, -2, 30, 29)
        local box = Art(cb, "checkbox-minimal-c60", "BACKGROUND"); box:SetAllPoints()
        local mark = Art(cb, "checkmark-minimal", "ARTWORK"); mark:SetAllPoints()
        cb:SetScript("OnClick", function() if avail() and not updating then Tracked(set, not get()); RefreshAll() end end)
        Hover(cb, row)
        if def.tagOn then row.tipExtra = function() return "|cff19ff19" .. L("Activé : ", "On: ") .. def.tagOn .. "|r" end end
        table.insert(self.items, { refresh = function()
            local ok = avail()
            local on = ok and get()
            if on then mark:Show() else mark:Hide() end
            cb:SetAlpha(ok and 1 or 0.4)
            row.SetEnabled(ok)
            row.SetSub(on and def.tagOn)
        end })
    end

    -- choix entre plusieurs versions. def = { name, hint, tip, options = { {text, apply, avail, tip} }, current = fn -> index (0 = mélange) }
    page.Choice = function(self, def)
        self:Dropdown(def, {
            count = function() return #def.options end,
            label = function(i) return def.options[i].text end,
            desc = function(i) return def.options[i].tip end,
            tag = function() end,
            avail = function(i) local o = def.options[i]; return (not o.avail) or o.avail() end,
            enabled = function() return true end,
            current = function() local i = def.current(); if i and i > 0 then return i end end,
            none = function() return "—" end,
            apply = function(i) def.options[i].apply() end,
            note = def.note,
        }, def.note ~= nil)
    end

    -- le curseur For Ever (minimal_sliderbar), avec ses deux petites flèches. def = { cvar, name, hint, tip, min, max, step, default, release, fmt, forever }
    local function SliderParts(row)
        local box = CreateFrame("Frame", nil, row.frame)
        At(box, row.frame, CTL_X, -7, 250, 40)
        At(Art(box, "minimal_sliderbar_left-c60", "BACKGROUND"), box, 19, 12, 11, 17)
        At(Art(box, "minimal_sliderbar_middle-c60", "BACKGROUND"), box, 30, 12, 190, 17)
        At(Art(box, "minimal_sliderbar_right-c60", "BACKGROUND"), box, 220, 12, 11, 17)
        local s = CreateFrame("Slider", nil, box)
        At(s, box, 19, 8, 212, 25)
        s:SetOrientation("HORIZONTAL")
        local th = Art(s, "minimal_sliderbar_button-c60", "OVERLAY"); th:SetWidth(20); th:SetHeight(19)
        s:SetThumbTexture(th)
        s:EnableMouse(true)
        local function Btn(name, x, y, w, h)
            local b = CreateFrame("Button", nil, box)
            At(b, box, x, y, w, h)
            local t = Art(b, name, "ARTWORK"); t:SetAllPoints()
            b:SetScript("OnMouseDown", function() t:SetVertexColor(0.8, 0.8, 0.8) end)
            b:SetScript("OnMouseUp", function() t:SetVertexColor(1, 1, 1) end)
            Hover(b, row)
            return b
        end
        local bk = Btn("minimal_sliderbar_button_left-c60", 4, 11, 11, 19)
        local fw = Btn("minimal_sliderbar_button_right-c60", 235, 11, 9, 18)
        local value = Text(box, 12, C.hi); At(value, box, 256, 13)
        Hover(s, row)
        return s, bk, fw, value
    end

    page.Slider = function(self, def)
        local row = NewRow(self, def, false)
        local s, bk, fw, value = SliderParts(row)
        s:SetMinMaxValues(def.min, def.max); s:SetValueStep(def.step)
        local function Show()
            local v = s:GetValue()
            if def.fmt then value:SetText(string.format(def.fmt, v)) elseif def.step >= 1 then value:SetText(string.format("%d", v)) else value:SetText(string.format("%.2f", v)) end
        end
        local function Send() if Has(def.cvar) then Tracked(Set, def.cvar, math.floor(s:GetValue() / def.step + 0.5) * def.step) end end
        s.dragging = false
        s:SetScript("OnValueChanged", function() Show(); if not updating and not def.release then Send() end end)
        s:SetScript("OnMouseDown", function() s.dragging = true end)
        s:SetScript("OnMouseUp", function() s.dragging = false; if not updating and def.release then Send() end end)
        local function Nudge(d)
            if updating or not Has(def.cvar) then return end
            s:SetValue(math.min(def.max, math.max(def.min, s:GetValue() + d * def.step)))
            if def.release then Send() end
        end
        bk:SetScript("OnClick", function() Nudge(-1) end)
        fw:SetScript("OnClick", function() Nudge(1) end)
        table.insert(self.items, { def = def, refresh = function()
            if s.dragging then return end
            local ok = Has(def.cvar)
            s:SetValue(Num(def.cvar, def.default or def.min)); Show()
            if ok then s:Enable(); s:SetAlpha(1) else s:Disable(); s:SetAlpha(0.35) end
            row.SetEnabled(ok)
        end })
        if def.forever then pages.foreverSliders = pages.foreverSliders or {}; table.insert(pages.foreverSliders, def) end
    end

    -- Claude 2026-11-16 (demande de Max) : l'heure. Le curseur suit l'heure : heure forcée (hdTime 0..24) ou, en heure réelle (-1),
    -- l'heure du jeu ; il bouge tout seul. Tout à gauche (-1) = revenir à l'heure réelle. Les petites flèches = 30 min, tout de suite.
    page.Time = function(self, def)
        local row = NewRow(self, def, false)
        local s, bk, fw, value = SliderParts(row)
        s:SetMinMaxValues(def.min, def.max); s:SetValueStep(def.step)
        local real = L("réelle", "real")
        local function GameHour() local hh, mm = 12, 0; if GetGameTime then hh, mm = GetGameTime() end; return (hh + mm / 60) % 24 end
        local function Shown() local v = Num(def.cvar, -1); if v < 0 then return GameHour(), true end; return v % 24, false end
        local function Fmt(x) local hh = math.floor(x); local mm = math.floor((x - hh) * 60 + 0.5); if mm == 60 then hh = (hh + 1) % 24; mm = 0 end; return string.format("%d:%02d", hh, mm) end
        local function Show()
            local x, isReal = Shown()
            if s.dragging then local v = s:GetValue(); value:SetText(v < 0 and real or Fmt(v)); return end
            value:SetText(isReal and (real .. " " .. Fmt(x)) or Fmt(x))
        end
        local function Jump(step)
            if not Has(def.cvar) then return end
            local x = (math.floor((Shown() + step) / def.step + 0.5) * def.step) % 24
            Tracked(Set, def.cvar, string.format("%.4f", x))
            if Has("hdDayNightSnap") then RawSet("hdDayNightSnap", (Num("hdDayNightSnap", 0) + 1) % 1000) end -- Claude HEURE1 : saut instantané
            RefreshAll()
        end
        bk:SetScript("OnClick", function() Jump(-0.5) end)
        fw:SetScript("OnClick", function() Jump(0.5) end)
        s.dragging = false
        s:SetScript("OnValueChanged", function()
            if updating or not s.dragging then return end
            local v = math.floor(s:GetValue() / def.step + 0.5) * def.step
            if v < 0 then v = -1 end
            if Has(def.cvar) then Tracked(Set, def.cvar, v) end
            Show()
        end)
        s:SetScript("OnMouseDown", function() s.dragging = true end)
        s:SetScript("OnMouseUp", function() s.dragging = false; Show() end)
        table.insert(self.items, { refresh = function()
            if not s.dragging then local x = Shown(); s:SetValue(x); Show() end
            row.SetEnabled(Has(def.cvar))
        end })
    end

    -- rangée de boutons rouges (UIPanelButtonTemplate). list = { {texte, fonction, explication} }
    page.Buttons = function(self, list)
        local f = CreateFrame("Frame", nil, self.root)
        local x, y = 37, 0
        for _, d in ipairs(list) do
            local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
            b:SetText(d[1]); b:SetHeight(22)
            local w = math.max(96, math.floor(b:GetFontString():GetStringWidth() + 36))
            b:SetWidth(w)
            if x > 37 and x + w > ROOT_W - 30 then x = 37; y = y + 28 end
            At(b, f, x, y); x = x + w + 6
            b:SetScript("OnClick", function() Tracked(d[2]); RefreshAll() end)
            if d[3] then
                b:SetScript("OnEnter", function() TipShow(b, d[3]) end)
                b:SetScript("OnLeave", function() TipHide() end)
            end
        end
        At(f, self.root, 0, self.y, ROOT_W, y + 22)
        self.y = self.y + y + 22 + 8
    end

    -- texte d'état mis à jour en direct. fn() renvoie une chaîne
    page.Info = function(self, fn, lines)
        local fs = Text(self.root, 10, C.note)
        At(fs, self.root, 37, self.y, ROOT_W - 67); fs:SetSpacing(1)
        self.y = self.y + ((lines or 2) * 13) + 8
        table.insert(self.items, { refresh = function() fs:SetText(fn()) end })
    end

    page.Note = function(self, text)
        local fs = Text(self.root, 10, C.note)
        At(fs, self.root, 37, self.y, ROOT_W - 67); fs:SetSpacing(1); fs:SetText(text)
        self.y = self.y + math.ceil(fs:GetStringHeight()) + 8
    end

    -- « Par défaut » : curseurs à leur valeur de départ + ces réglages (nom, valeur, ...) ; mode Joueur : les listes en Ultra
    page.ResetList = function(self, extra) self.resetExtra = extra or {} end
    page.DoReset = function(self)
        for _, it in ipairs(self.items) do
            if it.def and it.def.default ~= nil and Has(it.def.cvar) then Set(it.def.cvar, it.def.default) end
        end
        for _, d in ipairs(self.drops) do
            local k = d.preset and d.preset[4]
            if k and d.Available(k) then d.Apply(k) end
        end
        SetMany(self.resetExtra or {})
    end

    -- Claude MENU3 : une liste du mode Joueur.
    -- def = { name, opts = { { label, tier, desc, set = { cvar, valeur, ... }, apply = fn, avail = fn, tag } },
    --         current = fn -> index (sinon : la première option dont toutes les valeurs de set sont en place),
    --         preset = { Bas, Moyen, Élevé, Ultra } (index d'option ; absent = hors préréglage), note = fn(i) -> texte, isNew }
    page.Drop = function(self, def)
        local function Matches(set)
            local any = false
            for k = 1, #set, 2 do
                if Has(set[k]) then
                    any = true
                    local v = Num(set[k], nil)
                    if v == nil or math.abs(v - set[k + 1]) > 0.001 then return false end
                end
            end
            return any
        end
        def.Current = def.current or function()
            for i, o in ipairs(def.opts) do if o.set and Matches(o.set) then return i end end
        end
        def.Apply = function(i)
            local o = def.opts[i]
            if o.set then SetMany(o.set) end
            if o.apply then o.apply() end
        end
        def.Available = function(i) local o = def.opts[i]; return o and ((not o.avail) or o.avail()) end
        if def.preset then table.insert(playerDefs, def); table.insert(self.drops, def) end
        local hasTag = false
        for _, o in ipairs(def.opts) do if o.tag then hasTag = true end end
        self:Dropdown(def, {
            count = function() return #def.opts end,
            label = function(i) return def.opts[i].label end,
            desc = function(i) return def.opts[i].desc end,
            tag = function(i) return def.opts[i].tag end,
            avail = def.Available,
            enabled = function() return true end,
            current = function() return def.Current() end,
            none = function() return L("Personnalisé", "Custom") end,
            note = def.note,
            apply = def.Apply,
        }, hasTag or def.note ~= nil)
    end

    -- Claude MENU3 : le préréglage du mode Joueur (Bas, Moyen, Élevé, Ultra ; Personnalisé s'allume tout seul)
    page.PlayerPreset = function(self)
        local names = { "Bas", "Moyen", "Élevé", "Ultra" }
        local function Which()
            for i = 1, 4 do
                local all = true
                for _, d in ipairs(playerDefs) do
                    local want = d.preset[i]
                    if want and d.Available(want) and d.Current() ~= want then all = false; break end
                end
                if all then return i end
            end
            return 5
        end
        self:Dropdown({ name = L("Préréglage", "Preset"), hint = L("Un clic règle toutes les listes du mode Joueur.", "One click sets every Player list.") }, {
            count = function() return 5 end,
            label = function(i) return names[i] and TierName(names[i]) or L("Personnalisé", "Custom") end,
            desc = function(i) if i == 5 then return L("S'allume quand tu changes une ligne toi-même", "Lights up when you change a line yourself") end end,
            tag = function() end,
            avail = function(i) return i <= 4 end,
            enabled = function() return true end,
            current = Which,
            none = function() return L("Personnalisé", "Custom") end,
            apply = function(i)
                for _, d in ipairs(playerDefs) do
                    local k = d.preset[i]
                    if k and d.Available(k) then d.Apply(k) end
                end
            end,
        })
    end

    page.Build = function(self)
        local scroll = CreateFrame("ScrollFrame", nil, parent.cont)
        At(scroll, parent.cont, 0, 56, ROOT_W, VIEW_H)
        local root = CreateFrame("Frame", nil, scroll)
        root:SetWidth(ROOT_W); root:SetHeight(10)
        scroll:SetScrollChild(root)
        self.scroll, self.root, self.y = scroll, root, 0
        self.build(self)
        root:SetHeight(self.y + 20)
        if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(sf, d)
            CloseMenu(); TipHide()
            local m = sf:GetVerticalScrollRange()
            sf:SetVerticalScroll(math.min(m, math.max(0, sf:GetVerticalScroll() - d * 60)))
            UpdateBar()
        end)
        self.built = true
        scroll:Hide()
    end
    return page
end


-- ===================================================================== reglages avances Lumenveil
local ADVANCED = {
 {"hdLvCfg_Banks","Banks",0,2,1,1},
 {"hdLvCfg_Density","Density",0,10,0.05,0.37},
 {"hdLvCfg_FogCeiling","FogCeiling",0,300,0.1,40},
 {"hdLvCfg_Haze","Haze",0,10,0.05,1.19},
 {"hdLvCfg_GroundFog","GroundFog",0,10,0.05,1.86},
 {"hdLvCfg_FarFog","FarFog",0,10,0.05,0.71},
 {"hdLvCfg_FarFogStretch","FarFogStretch",0,1,0.005,1},
 {"hdLvCfg_AerialPerspective","AerialPerspective",0,1,0.005,1},
 {"hdLvCfg_SunScatter","SunScatter",0,10,0.05,1},
 {"hdLvCfg_Ambient","Ambient",0,10,0.05,1},
 {"hdLvCfg_HazeFromSky","HazeFromSky",0,1,0.005,1},
 {"hdLvCfg_HazeSkyLevel","HazeSkyLevel",0.25,1.5,0.00625,0.850000024},
 {"hdLvCfg_Shafts","Shafts",0,4,0.02,1},
 {"hdLvCfg_LowSunShafts","LowSunShafts",0,3,0.015,1},
 {"hdLvCfg_ShaftGlare","ShaftGlare",0.0199999996,4,0.019900000002,0.150000006},
 {"hdLvCfg_ShaftFocus","ShaftFocus",0,0.949999988,0.00474999994,0.699999988},
 {"hdLvCfg_MoonShafts","MoonShafts",0,8,0.04,2},
 {"hdLvCfg_MoonShaftFocus","MoonShaftFocus",0,0.949999988,0.00474999994,0.5},
 {"hdLvCfg_ShaftHaze","ShaftHaze",0,10,0.05,1},
 {"hdLvCfg_ShaftRange","ShaftRange",30,600,0.1,200},
 {"hdLvCfg_ShaftLength","ShaftLength",10,300,0.1,250},
 {"hdLvCfg_ShaftDepth","ShaftDepth",0.100000001,4,0.019499999995,1.5},
 {"hdLvCfg_Drift","Drift",0,2,0.01,0.600000024},
 {"hdLvCfg_DriftSize","DriftSize",10,300,0.1,60},
 {"hdLvCfg_DriftDetail","DriftDetail",0,1,0.005,0.649999976},
 {"hdLvCfg_DriftSwirl","DriftSwirl",0,3,0.015,1},
 {"hdLvCfg_BankCover","BankCover",0,1,0.005,0.550000012},
 {"hdLvCfg_BankHeight","BankHeight",5,300,0.1,60},
 {"hdLvCfg_BankPool","BankPool",0,3,0.015,1},
 {"hdLvCfg_BankShadow","BankShadow",0,3,0.015,1},
 {"hdLvCfg_WindSpeed","WindSpeed",0,10,0.05,2},
 {"hdLvCfg_StormWind","StormWind",0,20,0.1,7},
 {"hdLvCfg_WindDirection","WindDirection",0,360,0.1,60},
 {"hdLvCfg_MorningMist","MorningMist",0,8,0.04,2},
 {"hdLvCfg_MistHeight","MistHeight",2,60,0.1,12},
 {"hdLvCfg_EveningHaze","EveningHaze",0,2,0.01,0.400000006},
 {"hdLvCfg_WeatherFog","WeatherFog",0,4,0.02,0.25},
 {"hdLvCfg_WeatherShafts","WeatherShafts",0,1,0.005,0.349999994},
 {"hdLvCfg_Twilight","Twilight",0,2,0.01,1},
 {"hdLvCfg_DustHaze","DustHaze",0,3,0.015,1},
 {"hdLvCfg_HumidHaze","HumidHaze",0,3,0.015,1},
 {"hdLvCfg_HorizonFog","HorizonFog",0,1,0.005,1},
 {"hdLvCfg_CloudShadows","CloudShadows",0,1,0.005,0.600000024},
 {"hdLvCfg_CloudCover","CloudCover",0,2,0.01,1},
 {"hdLvCfg_CloudSize","CloudSize",100,2000,0.1,400},
 {"hdLvCfg_FarLights","FarLights",0,4,0.02,1},
 {"hdLvCfg_LampFog","LampFog",0,4,0.02,0.17},
 {"hdLvCfg_LampFlicker","LampFlicker",0,2,0.01,1},
 {"hdLvCfg_FireStrength","FireStrength",0,2,0.01,1},
 {"hdLvCfg_LampIndoors","LampIndoors",0,2,0.01,1},
 {"hdLvCfg_LampLight","LampLight",0,4,0.02,2},
 {"hdLvCfg_LampDayLight","LampDayLight",0,1,0.005,0.349999994},
 {"hdLvCfg_LampShadows","LampShadows",0,1,0.005,1},
 {"hdLvCfg_WindowLight","WindowLight",0,4,0.02,2},
 {"hdLvCfg_EffectLight","EffectLight",0,4,0.02,1},
 {"hdLvCfg_LanternLight","LanternLight",0,4,0.02,1},
 {"hdLvCfg_LanternHalo","LanternHalo",0,2,0.01,0.300000012},
 {"hdLvCfg_LanternSwing","LanternSwing",0,2,0.01,1},
}

-- ===================================================================== modes (versions For Ever / Lumenveil / Seyris)
local function FogMode()
    local fe, lv = On("hdFog"), Has("hdLvFog") and On("hdLvFog")
    -- AR1 : sans Lumenveil, le brouillard For Ever reste allume meme si hdFog vaut 0 (jamais de brouillard WotLK)
    if not lv then return 1 elseif not fe then return 2 end
    return 3
end

local function LampMode()
    -- AR1 : les lampes For Ever sont toujours allumees (hdLights 0 = WotLK, retire)
    local classes = Num("hdLvLampClasses", 4)
    if not (Has("hdLvLamps") and On("hdLvLamps")) then return 1 end
    local forever = Num("hdLvLampForever", 1) ~= 0
    if classes == 4 and forever then return 2 end
    if classes == 28 and not forever then return 3 end
    return 0
end

local function ClassBit(bit)
    return math.floor(Num("hdLvLampClasses", 4) / bit) % 2 == 1
end
local function SetClassBit(bit, on)
    local v = Num("hdLvLampClasses", 4)
    local has = math.floor(v / bit) % 2 == 1
    if on and not has then v = v + bit elseif not on and has then v = v - bit end
    Set("hdLvLampClasses", v)
end

local function UpscalerMode()
    if Has("hdDLSS") and On("hdDLSS") then return 3 end
    if On("hdFSR") then return 2 end
    return 1
end

local function ApplyFsrMode()
    -- 7 dec 2026 (DLSSC1) : le DLSS est un vrai mode de jeu, plus le test 2 ; FSR et generation d'images gardent le test 2.
    local want = (On("hdFSR") or On("hdFSRFrameGeneration")) and 2 or 0
    if Has("hdFSRTest") and Num("hdFSRTest", 0) ~= want then Set("hdFSRTest", want) end
    -- 3 nov 2026 (Max) : FSR, DLSS ou generation d'images allume = les mouvements contre les trainees vont avec.
    if want == 2 or (Has("hdDLSS") and On("hdDLSS")) then
        -- 7 dec 2026 (DLSSC1) : le mouvement de l'herbe au vent (M4) va avec ; avant il etait force a 0 (trainees sur l'herbe).
        for _, name in ipairs({ "hdFSRObjectMotion", "hdFSRRigidMotion", "hdFSRSkeletalMotion", "hdFSRWindMotion", "hdFSRReactiveMasks" }) do
            if Has(name) and not On(name) then Set(name, 1) end
        end
    end
end

local function Gm(text) if SendChatMessage then pcall(SendChatMessage, text, "SAY") end end
local function LanternMode() return math.min(2, math.max(0, math.floor(Num("hdLvLantern", 0)))) + 1 end
local function QualityMode() return math.min(4, math.max(0, math.floor(Num("hdFSRQuality", 1)))) + 1 end -- DLSSC1 : 4 = Ultra Performance
local function FourWay(fe, lv)
    return function()
        local a, b = On(fe), Has(lv) and On(lv)
        if not a and not b then return 1 elseif a and not b then return 2 elseif b and not a then return 3 end
        return 4
    end
end
local function ValueIs(cvar, list) return function() local v = Num(cvar, nil); for i, x in ipairs(list) do if v and math.abs(v - x) < 0.001 then return i end end; return 0 end end

-- ===================================================================== "Mes reglages" (3 nov 2026, demande de Max)
-- Un preset personnel : le bouton "Rétablir mes réglages" remet tout ce qui est dans la liste ci-dessous ; le bouton
-- "Sauver" relit les valeurs du jeu et les garde dans WaystoneHDMine (WTF\...\SavedVariables\WaystoneHD.lua),
-- donc elles survivent au redemarrage. Tant que rien n'est sauve, c'est MINE_DEFAUT (les reglages de Max du 3 nov).
-- hdTime n'y est pas : c'est l'heure du jeu, pas un reglage d'image.
local MINE_DEFAUT = {
    "farclip", "2500",
    "specular", "1",
    "groundEffectDensity", "128",
    "projectedTextures", "1",
    "textureFilteringMode", "5",
    "componentTextureLevel", "9",
    "shadowLevel", "0",
    "environmentDetail", "1.5",
    "extShadowQuality", "5",
    "weatherDensity", "3",
    "groundEffectDist", "280",
    "particleDensity", "1",
    "shadowMode", "3",
    "shadowTextureSize", "2048",
    "ambientOcclusion", "1",
    "postBloom", "1",
    "aerialFog", "1",
    "hdFogGround", "2",
    "hdFogHorizon", "1",
    "hdFogTest", "7",
    "hdLightHorizon", "0.75",
    "hdLightGround", "0.8",
    "hdWaterWaves", "0",
    "hdGI", "1",
    "hdContactShadow", "1",
    "hdAONormals", "1",
    "hdCataViewDistance", "1",
    "hdCataViewQuality", "4",
    "hdSunShadows", "1",
    "hdRays", "1",
    "hdLvLampForever", "0",
    "hdAO", "1",
    "hdLvSpellGround", "1",
    "hdLvSpellGain", "4",
    "hdLvLamps", "1",
    "hdLvFog", "1",
    "hdLvHalos", "1",
    "hdLvSpells", "1",
    "hdLvTerrain", "0", -- 9 nov 2026 (lot RM3) : plus d'ombre des collines dans le brouillard
    "hdLvLampClasses", "28",
    "hdLvCfg_FarLights", "0.3",
    "hdLvHaloGain", "0.6",
    "hdBloom", "1",
    "hdGrassBuffers", "4096",
    "hdLvCfg_ShaftGlare", "0.05",
    "hdLvTemporal", "0.85",
    "hdBloomStrength", "0",
    "hdBloomThreshold", "1",
    "hdLvShaftGain", "0.35",
    "hdFog", "0",
    -- 3 nov 2026 20:18 : valeurs choisies par Max apres le branchement L18
    "hdLvCfg_SunScatter", "1",
    "hdLvCfg_ViewLight", "1",
    "hdLvCfg_AntiGlare", "1",
    -- 6 nov 2026 : reglages du pack (HD-Settings.txt) qui manquaient ici
    "hwPCF", "0",
    "hdFogDensity", "1",
    "hdFogAmbient", "1",
    "hdSunContact", "1",
    "hdShadowFarEvery", "4",
    "hdTerrainPool", "4",
    "hdGrassKeep", "2000",
    "hdLampsDay", "0",
    "hdCataWaterPlaneRange", "2",
    "hdAOHalfRes", "1",
    "hdLvQuality", "2",
    -- 6 nov 2026 : interrupteurs du rendu Azeroth Remastered, a leur valeur du pack (valeur par defaut du code)
    "hdSky", "1",
    "hdTerrainLight", "1",
    "hdWmoLight", "1",
    "hdGrassLight", "1",
    "hdLights", "1",
    "hdGrassWind", "1",
    "hdGrassReact", "1",
    "hdExtraLamps", "1",
    "hdLvShafts", "0",
    "hdLvMemory", "0",
    "hdLvAmbiance", "0",
    "hdLvLantern", "0",
    "hdSxWind", "0",
    -- 10 nov 2026 : decisions des lots RM (memes valeurs que le lanceur et HD-Settings.txt du pack)
    "mapShadows", "1",            -- 24 nov 2026 (choix de Max) : ombre "cuite" de Blizzard toujours allumee
    "hdSunContactStrength", "1",
    -- 13 nov 2026 (lot LV9, choix de Max au lot LV8) : distance de vue de 1250 partout dehors
    "hdFogEndMin", "1250",
    "hdCataViewFar", "1250",
}

local function MineList()
    if type(WaystoneHDMine) == "table" and #WaystoneHDMine >= 2 then return WaystoneHDMine, true end
    return MINE_DEFAUT, false
end
local function MineApply()
    local list = MineList()
    SetMany(list)
    SetMany({ "mapShadows", "1" })   -- 24 nov 2026 : toujours allumee, meme avec une liste sauvee avant (elle avait 0)
    WaystoneHDPicture = nil
end
-- reglages ajoutes plus tard : "Sauver" les garde aussi, meme s'ils ne sont pas dans la liste de depart.
-- Claude MENU2 : avec les reglages a niveaux du nouveau menu (qualite des ombres, AO, cubes, DEMI1, ADAPT1...).
local MINE_SUIVIS = { "hdLvDensityAdapt", "hdLvCfg_ViewLight", "hdLvCfg_SunScatter", "hdLvCfg_AntiGlare", "hdLvCfg_ScatterDawn",
    "hdLvCfg_ScatterDay", "hdLvCfg_ScatterDusk", "hdLvCfg_ScatterNight", "hdLvSpellSource", "hdLvMissileLight",
    "hdLvMissileReach", "hdLvMissileImpact", "hdLvShafts",
    "hdSunQuality", "hdAOQuality", "hdLvLampCubeSize", "hdLvCubePersos", "hdLvLampCount", "hdObjDist", "hdLitObjDist",
    "hdSunHalf", "hdLvLampHalf", "hdSunAdapt", "hdLvLampAdapt", "hdWaterPlanar" }
local function MineSave()
    local list = MineList()
    local out, n, seen = {}, 0, {}
    local function keep(name)
        if seen[name] then return end
        seen[name] = true
        local v = Read(name)
        if v ~= nil then out[#out + 1] = name; out[#out + 1] = v; n = n + 1 end
    end
    for i = 1, #list, 2 do keep(list[i]) end
    for i = 1, #MINE_DEFAUT, 2 do keep(MINE_DEFAUT[i]) end
    for _, name in ipairs(MINE_SUIVIS) do keep(name) end
    WaystoneHDMine = out
    return n
end
local function MineCount()
    local list, saved = MineList()
    return math.floor(#list / 2), saved
end

-- ===================================================================== Azeroth Remastered (reglages du pack)
-- "Azeroth Remastered" = les reglages du pack (MINE_DEFAUT ci-dessus = HD-Settings.txt). Claude AR1 (19 nov 2026) :
-- le mode "WotLK d'origine" est retire. Claude 2026-11-09 : "Azeroth Remastered" doit TOUT remettre : chaque variable
-- que les menus peuvent changer revient d'abord a sa valeur par defaut du code (GetCVarDefault), puis MINE_DEFAUT
-- met les valeurs du pack par-dessus. Hors du lot : FSR/DLSS (hdFSR*, hdDLSS*), l'heure (hdTime), les variables en lecture seule.
local RESET_REMASTERED = {
    "hdSunCasters", "hdSunBuriedSlope", "hdSunBigRock", "hdSunBuriedRock", "hdForeverIntensity", -- Claude OB1/INT1
    "hdBloomStrength", "hdBloomThreshold", "hdCataHorizonVerify", "hdCataRenderPerf", "hdCataWaterLog",
    "hdFogAmbient", "hdFogDebug", "hdFogDensity", "hdFogShadow", "hdFogSun",
    "hdFogFe", "hdFogFeDensity", "hdFogFeDistance", "hdFogFeSun", "hdFogFeColor", -- Claude FOG2
    "hdGradeStrength", "hdGrassBuffers", "hdGrassFillBudget", "hdGrassKeep",
    "hdGrassLight", "hdGrassPack", "hdGrassReact", "hdGrassReactRadius", "hdGrassWindDirection",
    "hdGrassWindSpeed", "hdGrassWindStrength", "hdLightAmbient", "hdLights", "hdLightsLog", "hdLvAmbiance",
    "hdLvBlur", "hdLvCfg_AerialPerspective", "hdLvCfg_Ambient", "hdLvCfg_AntiGlare", "hdLvCfg_BankCover",
    "hdLvCfg_BankHeight", "hdLvCfg_BankPool", "hdLvCfg_BankShadow", "hdLvCfg_Banks", "hdLvCfg_CloudCover",
    "hdLvCfg_CloudShadows", "hdLvCfg_CloudSize", "hdLvCfg_Density", "hdLvCfg_Drift", "hdLvCfg_DriftDetail",
    "hdLvCfg_DriftSize", "hdLvCfg_DriftSwirl", "hdLvCfg_DustHaze", "hdLvCfg_EffectLight", "hdLvCfg_EveningHaze",
    "hdLvCfg_FarFog", "hdLvCfg_FarFogStretch", "hdLvCfg_FarLights", "hdLvCfg_FireStrength", "hdLvCfg_FogCeiling",
    "hdLvCfg_GroundFog", "hdLvCfg_Haze", "hdLvCfg_HazeFromSky", "hdLvCfg_HazeSkyLevel", "hdLvCfg_HorizonFog",
    "hdLvCfg_HumidHaze", "hdLvCfg_LampDayLight", "hdLvCfg_LampsAlwaysOn", "hdLvCfg_LampFlicker", "hdLvCfg_LampFog", "hdLvCfg_LampIndoors",
    "hdLvCfg_LampLight", "hdLvCfg_LampShadows", "hdLvCfg_LanternHalo", "hdLvCfg_LanternLight",
    "hdLvCfg_LanternSwing", "hdLvCfg_LowSunShafts", "hdLvCfg_MistHeight", "hdLvCfg_MoonShaftFocus",
    "hdLvCfg_MoonShafts", "hdLvCfg_MorningMist", "hdLvCfg_ShaftDepth", "hdLvCfg_ShaftFocus", "hdLvCfg_ShaftGlare",
    "hdLvCfg_ShaftHaze", "hdLvCfg_ShaftLength", "hdLvCfg_ShaftRange", "hdLvCfg_Shafts", "hdLvCfg_StormWind",
    "hdLvCfg_SunScatter", "hdLvCfg_Twilight", "hdLvCfg_ViewLight", "hdLvCfg_WeatherFog", "hdLvCfg_WeatherShafts",
    "hdLvCfg_WindDirection", "hdLvCfg_WindSpeed", "hdLvCfg_WindowLight", "hdLvDensity", "hdLvFog", "hdLvFogLog",
    "hdLvHaloGain", "hdLvHalos", "hdLvLampClasses", "hdLvLampCount", "hdLvLampForever", "hdLvLampGain",
    "hdLvLampScan", "hdLvLamps", "hdLvLantern", "hdLvLanternB", "hdLvLanternG", "hdLvLanternR", "hdLvMemory",
    "hdLvQuality", "hdLvShaftGain", "hdLvShafts", "hdLvSpellGain", "hdLvSpells", "hdLvTemporal", "hdLvTerrain",
    "hdLvTerrainWmo", "hdLvTiles", "hdRaysStrength", "hdSunTelemetry", "hdSxWind", "hdTerrainLight",
    "hdTerrainSunFix", "hdTerrainSunFixSharp", "hdWaterBody", "hdWaterDebug", "hdWaterReflect",
    "hdWmoLight", "hdObjDist", "hdLitObjDist", -- Claude LV11
}
local function ResetToCodeDefaults(list)
    local n = 0
    for _, name in ipairs(list) do
        if Has(name) then
            local ok, def = pcall(GetCVarDefault, name)
            if ok and def ~= nil and Read(name) ~= def then Set(name, def); n = n + 1 end
        end
    end
    return n
end
local function PictureApply()
    local reset = ResetToCodeDefaults(RESET_REMASTERED); SetMany(MINE_DEFAUT)
    WaystoneHDPicture = "remastered"
    Say(": Azeroth Remastered (réglages du pack ; " .. reset .. " réglage(s) du menu remis par défaut).",
        ": Azeroth Remastered (pack settings; " .. reset .. " menu setting(s) reset to default).")
    RefreshAll()
end
local function PictureText()
    return L("Actif : ", "Active: ") .. (WaystoneHDPicture == "remastered" and "Azeroth Remastered" or L("tes réglages", "your settings"))
        .. "\n" .. L("Commande : /hd remastered", "Command: /hd remastered")
end

-- Claude 2026-11-05 lot R2 : le OK du menu Video de Blizzard ramene ces reglages au maximum de SES curseurs.
-- Si une de ces valeurs exactes apparait alors que "Mes reglages" veut plus, on remet la valeur de Max.
local VIDEO_CLAMPS = { groundEffectDist = 140, groundEffectDensity = 64, farclip = 1277 }
local function MineValue(name)
    local list = MineList()
    for i = 1, #list, 2 do if list[i] == name then return tonumber(list[i + 1]) end end
    for i = 1, #MINE_DEFAUT, 2 do if MINE_DEFAUT[i] == name then return tonumber(MINE_DEFAUT[i + 1]) end end
end
-- Claude REL2 (7 déc 2026) : la garde ne regarde que pendant 3 s après la fermeture du menu Vidéo. Avant, elle tournait
-- toujours et défaisait les choix du mode Joueur qui tombent sur ces valeurs (Herbe Bas = densité 64, Moyen = distance 140).
local guard, guardWait, guardLeft = CreateFrame("Frame"), 0, 0
guard:Hide()
if VideoOptionsFrame then VideoOptionsFrame:HookScript("OnHide", function() guardLeft = 3; guardWait = 0; guard:Show() end) end
guard:SetScript("OnUpdate", function(self, elapsed)
    guardLeft = guardLeft - elapsed
    if guardLeft <= 0 then self:Hide() end
    guardWait = guardWait + elapsed
    if guardWait < 0.25 then return end
    guardWait = 0
    for name, clamp in pairs(VIDEO_CLAMPS) do
        local now, mine = Num(name, nil), MineValue(name)
        if now and mine and mine > clamp and math.abs(now - clamp) < 0.01 then
            RawSet(name, mine)
            Say(name .. " remis à " .. mine .. " (le menu Vidéo l'avait mis à " .. clamp .. ")",
                name .. " set back to " .. mine .. " (the Video menu had set it to " .. clamp .. ")")
        end
    end
end)

-- ===================================================================== mesure A/B (OPT2, 4 nov 2026)
-- Mesure le temps de chaque image pendant des phases alternees A/B. A = outils de mesure/journaux allumes, B = tous fermes.
-- Resultats dans le chat et dans WaystoneHDMesures.
local AB_OUTILS = { "hdCataRenderPerf", "hdSunTelemetry", "hdLvLampScan", "hdCataWaterLog", "hdCataHorizonVerify" }
local AB_ORDRE = { "A", "B", "A", "B", "A", "B" }
local AB_CHAUFFE, AB_DUREE = 5, 20
local ab = { actif = false }
local abFrame = CreateFrame("Frame")
local function AbStats(t)
    local n = #t
    if n == 0 then return nil end
    table.sort(t)
    local sum, lent33, lent50 = 0, 0, 0
    for _, v in ipairs(t) do sum = sum + v; if v > 33.4 then lent33 = lent33 + 1 end; if v > 50 then lent50 = lent50 + 1 end end
    local function q(p) return t[math.max(1, math.min(n, math.ceil(p * n)))] end
    return { n = n, fps = 1000 * n / sum, p50 = q(0.5), p95 = q(0.95), p99 = q(0.99), lent33 = lent33, lent50 = lent50 }
end
local function AbMediane(list)
    table.sort(list)
    local n = #list
    if n == 0 then return 0 end
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return (list[n / 2] + list[n / 2 + 1]) / 2
end
local function AbAppliquer(mode)
    for _, c in ipairs(AB_OUTILS) do if Has(c) then RawSet(c, mode == "A" and 1 or 0) end end
end
local function AbFin()
    abFrame:SetScript("OnUpdate", nil)
    ab.actif = false
    for c, v in pairs(ab.avant) do RawSet(c, v) end
    local fa, fb, pa, pb, res = {}, {}, {}, {}, {}
    for i, r in ipairs(ab.resultats) do
        if r.mode ~= "B" then table.insert(fa, r.fps); table.insert(pa, r.p95) else table.insert(fb, r.fps); table.insert(pb, r.p95) end
        table.insert(res, string.format("%d%s %.1f FPS p50 %.2f p95 %.2f p99 %.2f ms >33ms %d >50ms %d (%d images)", i, r.mode, r.fps, r.p50, r.p95, r.p99, r.lent33, r.lent50, r.n))
    end
    local mA, mB = AbMediane(fa), AbMediane(fb)
    local simple = #ab.ordre == 1
    local gain = mA > 0 and (mB - mA) / mA * 100 or 0
    if simple then
        ab.texte = string.format(L("Mesure simple 60 s : %.1f FPS, p50 %.2f ms, p95 %.2f ms, p99 %.2f ms", "Simple 60 s measure: %.1f FPS, p50 %.2f ms, p95 %.2f ms, p99 %.2f ms"),
            ab.resultats[1].fps, ab.resultats[1].p50, ab.resultats[1].p95, ab.resultats[1].p99)
    else
        ab.texte = string.format(L("Médiane A (outils allumés) %.1f FPS, p95 %.2f ms | Médiane B (tout fermé) %.1f FPS, p95 %.2f ms | écart B/A %+.1f %%",
            "Median A (tools on) %.1f FPS, p95 %.2f ms | Median B (all off) %.1f FPS, p95 %.2f ms | B/A gap %+.1f %%"),
            mA, AbMediane(pa), mB, AbMediane(pb), gain)
    end
    if type(WaystoneHDMesures) ~= "table" then WaystoneHDMesures = {} end
    table.insert(WaystoneHDMesures, { quand = date("%Y-%m-%d %H:%M:%S"), zone = GetZoneText and GetZoneText() or "?",
        resume = ab.texte, phases = res, outils = table.concat(AB_OUTILS, ",") })
    if DEFAULT_CHAT_FRAME then
        for _, l in ipairs(res) do DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Waystone HD|r " .. l) end
        DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Waystone HD|r " .. ab.texte)
    end
end
local function AbPhase(i)
    ab.i, ab.t, ab.samples = i, 0, {}
    if ab.ordre[i] ~= "M" then AbAppliquer(ab.ordre[i]) end
end
local function AbDemarrer(simple)
    if ab.actif then return end
    ab.actif, ab.resultats, ab.avant = true, {}, {}
    ab.ordre = simple and { "M" } or AB_ORDRE
    ab.duree = simple and 60 or AB_DUREE
    for _, c in ipairs(AB_OUTILS) do local v = Read(c); if v ~= nil then ab.avant[c] = v end end
    AbPhase(1)
    abFrame:SetScript("OnUpdate", function(_, elapsed)
        ab.t = ab.t + elapsed
        if ab.t > AB_CHAUFFE then table.insert(ab.samples, elapsed * 1000) end
        ab.texte = string.format(L("Mesure en cours : phase %d/%d (%s), %d s sur %d. Ne bouge pas la caméra.", "Measuring: phase %d/%d (%s), %d s of %d. Do not move the camera."),
            ab.i, #ab.ordre, ab.ordre[ab.i], math.floor(ab.t), AB_CHAUFFE + ab.duree)
        if ab.t >= AB_CHAUFFE + ab.duree then
            local s = AbStats(ab.samples) or { n = 0, fps = 0, p50 = 0, p95 = 0, p99 = 0, lent33 = 0, lent50 = 0 }
            s.mode = ab.ordre[ab.i]
            table.insert(ab.resultats, s)
            if ab.i < #ab.ordre then AbPhase(ab.i + 1) else AbFin() end
        end
    end)
end

-- ===================================================================== profil GPU (OPT4, 4 nov 2026)
-- Coupe un effet a la fois, 150 s chacun, pour lire son cout GPU dans Logs\Vulkan.log. Tout est remis a la fin.
local GPU_PHASES = {
    { "reference", {} },
    { "sans rayons de contact du soleil", { "hdSunContact", 0 } },
    { "soleil qualite 0 (8/16 echantillons)", { "hdSunQuality", 0 } },
    { "sans ombres du soleil HD", { "hdSunShadows", 0 } },
    { "sans AO", { "hdAO", 0 } },
    { "sans brume Lumenveil", { "hdLvFog", 0 } },
    { "sans terrain Lumenveil", { "hdLvTerrain", 0 } },
    { "sans lampes ni halos Lumenveil", { "hdLvLamps", 0, "hdLvHalos", 0 } },
    { "sans rayons Azeroth Remastered", { "hdRays", 0 } },
}
local GPU_DUREE = 150
local gpu = { actif = false }
local gpuFrame = CreateFrame("Frame")
local function GpuRemettre() for c, v in pairs(gpu.avant) do RawSet(c, v) end end
local function GpuPhase(i)
    GpuRemettre()
    gpu.i, gpu.t = i, 0
    local s = GPU_PHASES[i][2]
    for k = 1, #s, 2 do if Has(s[k]) then RawSet(s[k], s[k + 1]) end end
    table.insert(gpu.journal, string.format("%s phase %d : %s", date("%H:%M:%S"), i, GPU_PHASES[i][1]))
end
local function GpuDemarrer()
    if gpu.actif or ab.actif then return end
    gpu.actif, gpu.avant, gpu.journal = true, {}, {}
    for _, p in ipairs(GPU_PHASES) do
        for k = 1, #p[2], 2 do local v = Read(p[2][k]); if v ~= nil and gpu.avant[p[2][k]] == nil then gpu.avant[p[2][k]] = v end end
    end
    GpuPhase(1)
    gpuFrame:SetScript("OnUpdate", function(_, elapsed)
        gpu.t = gpu.t + elapsed
        gpu.texte = string.format(L("Profil GPU : phase %d/%d (%s), %d s sur %d. Ne bouge pas la caméra.", "GPU profile: phase %d/%d (%s), %d s of %d. Do not move the camera."),
            gpu.i, #GPU_PHASES, GPU_PHASES[gpu.i][1], math.floor(gpu.t), GPU_DUREE)
        if gpu.t >= GPU_DUREE then
            if gpu.i < #GPU_PHASES then GpuPhase(gpu.i + 1) else
                gpuFrame:SetScript("OnUpdate", nil)
                GpuRemettre()
                table.insert(gpu.journal, date("%H:%M:%S") .. " fin, reglages remis")
                gpu.actif = false
                gpu.texte = L("Profil GPU terminé, réglages remis. Quitte le jeu normalement pour que Vulkan.log soit complet.",
                    "GPU profile done, settings restored. Quit the game normally so Vulkan.log is complete.")
                if type(WaystoneHDMesures) ~= "table" then WaystoneHDMesures = {} end
                table.insert(WaystoneHDMesures, { quand = date("%Y-%m-%d %H:%M:%S"), zone = GetZoneText and GetZoneText() or "?", resume = "profil GPU", phases = gpu.journal })
                if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Waystone HD|r " .. gpu.texte) end
            end
        end
    end)
end

-- ===================================================================== les onglets
-- Les niveaux : Bas / Moyen / Eleve / Ultra (cles internes en francais, affichage selon la langue).
local function Q4(a, b, c, d) return { { "Bas", a }, { "Moyen", b }, { "Élevé", c }, { "Ultra", d } } end

local PAGEDEFS = {
{ "general", "Général", "General", function(p)
    p:Card("Azeroth Remastered")
    p:Note(L("Remet tous les réglages du pack. Ne change ni FSR/DLSS, ni les images générées, ni l'heure.",
        "Restores every pack setting. Does not change FSR/DLSS, frame generation or the time of day."))
    p:Buttons({ { L("Réglages du pack", "Pack settings"), function() PictureApply() end } })
    p:Info(PictureText, 2)

    p:Card(L("Mes réglages", "My settings"))
    p:Note(L("Ton préréglage à toi. « Rétablir » remet ce qui est sauvé ici.",
        "Your own preset. \"Restore\" brings back what is saved here."))
    p:Buttons({
        { L("Rétablir", "Restore"), function() MineApply() end },
        { L("Sauver les réglages actuels", "Save current settings"), function()
            local n = MineSave()
            Say(": " .. n .. " réglages gardés dans « Mes réglages ».", ": " .. n .. " settings saved in \"My settings\".")
        end },
    })
    p:Info(function()
        local n, saved = MineCount()
        return (saved and L("Tes réglages sauvés : ", "Your saved settings: ") or L("Réglages de départ (3 nov) : ", "Starting settings (Nov 3): "))
            .. n .. L(" valeurs. L'heure du jeu n'en fait pas partie.", " values. The time of day is not included.")
    end, 2)

    p:Card(L("Heure de la journée", "Time of day"))
    p:Time({ cvar = "hdTime", name = L("Heure", "Time"), hint = L("Tout à gauche = heure réelle du jeu", "Far left = real game time"),
        min = -1, max = 24, step = 0.05 })
    -- Claude HEURE1 : vitesse du lissage quand l'heure change par le curseur (les fleches, elles, sautent tout de suite)
    p:Slider({ cvar = "hdDayNightMaxRate", name = L("Vitesse max du lissage", "Max transition speed"), hint = L("Minutes de jeu par seconde", "Game minutes per second"),
        min = 1, max = 1440, step = 1, default = 10 })
    p:Slider({ cvar = "hdDayNightHalfLife", name = L("Douceur du lissage", "Transition smoothness"), hint = L("Demi-vie en secondes", "Half-life in seconds"),
        min = 0.1, max = 30, step = 0.1, default = 6 })

    p:Card(L("Deux rendus complets", "Two complete looks"))
    p:Note(L("Ne change ni le FSR/DLSS, ni l'eau, ni la distance de vue.", "Does not change FSR/DLSS, water or view distance."))
    p:Buttons({
        { L("Tout Azeroth Remastered", "All Azeroth Remastered"), function()
            SetMany({ "hdLvFog", 0, "hdLvShafts", 0, "hdLvMemory", 0, "hdLvHalos", 0, "hdLvTerrain", 0, "hdLvLamps", 0,
                      "hdLvSpells", 0, "hdLvLantern", 0, "hdLvAmbiance", 0, "hdSxWind", 0, "hdLvLampClasses", 4,
                      "hdFog", 1, "hdRays", 1, "hdBloom", 1, "hdGrassWind", 1 })
        end, L("Brouillard, rayons et halo Azeroth Remastered, Lumenveil éteint.", "Azeroth Remastered fog, rays and bloom, Lumenveil off.") },
        { L("Tout Lumenveil", "All Lumenveil"), function()
            SetMany({ "hdFog", 0, "hdRays", 0, "hdBloom", 0,
                      "hdLvFog", 1, "hdLvShafts", 1, "hdLvMemory", 1, "hdLvHalos", 1, "hdLvTerrain", 1, "hdLvLamps", 1,
                      "hdLvLampClasses", 30, "hdLvSpells", 1, "hdLvLantern", 1, "hdSxWind", 1, "hdGrassWind", 1 })
        end, L("Brouillard, rayons, halo et lampes Lumenveil.", "Lumenveil fog, rays, bloom and lamps.") },
        { L("Valeurs Azeroth Remastered d'origine", "Original Azeroth Remastered values"), function()
            for _, def in ipairs(pages.foreverSliders or {}) do if Has(def.cvar) then Set(def.cvar, def.default) end end
            SetMany({ "hdBloomDebug", 0, "hdWmoLight", 1, "hdGrassLight", 1, "hdWaterReflect", 1 })
        end, L("Curseurs et interrupteurs Azeroth Remastered à leur valeur d'origine.", "Azeroth Remastered sliders and switches back to their original values.") },
    })

    p:Card(L("Météo (commande GM envoyée au serveur)", "Weather (GM command sent to the server)"))
    p:Choice({ name = L("Choisir une météo", "Pick a weather"), current = function() return 0 end, options = {
        { text = L("Beau temps", "Clear"), apply = function() Gm(".wchange 1 0") end },
        { text = L("Pluie légère", "Light rain"), apply = function() Gm(".wchange 1 0.3") end },
        { text = L("Pluie", "Rain"), apply = function() Gm(".wchange 1 0.6") end },
        { text = L("Forte pluie", "Heavy rain"), apply = function() Gm(".wchange 1 1") end },
        { text = L("Neige", "Snow"), apply = function() Gm(".wchange 2 0.6") end },
        { text = L("Sable", "Sandstorm"), apply = function() Gm(".wchange 3 0.6") end },
    } })

    p:Card(L("État en direct", "Live status"), true)
    p:Info(function()
        return Line(L("Brouillard", "Fog"), "hdFogInfo") .. "\n" .. Line(L("Sol", "Ground"), "hdTerrainInfo") .. "\n" .. Line(L("Eau", "Water"), "hdWaterInfo")
            .. "\n" .. Line("Lumenveil", "hdLvInfo") .. "\n" .. Line(L("Lampes Lumenveil", "Lumenveil lamps"), "hdLvLampInfo")
            .. "\n" .. Line(L("Herbe Seyris", "Seyris grass"), "hdSxInfo")
            .. "\n" .. Line(L("Mise à l'échelle", "Upscaling"), (Has("hdDLSS") and On("hdDLSS")) and "hdDLSSInfo" or "hdFSRInfo")
            .. "\n" .. Line(L("Images générées", "Generated frames"), "hdFSRFrameGenerationInfo")
    end, 12)
    p:ResetList({})
end },

-- Claude RENDU1 (28 nov, demande de Max) : deux rendus complets. « Ma version » = le rendu de Max, rien ne change ;
-- « For Ever exact » = la copie de For Ever, avec ses propres valeurs dans le moteur (aucun reglage de Max n'est reecrit).
{ "rendu", "Rendu", "Look", function(p)
    p:Card(L("Rendu", "Look"), true)
    p:Note(L("« Ma version » : ton rendu, exactement comme avant. « For Ever exact » : la copie de For Ever (sa brume en volume et sa brume classique, à ses valeurs). Tes réglages ne sont jamais modifiés : revenir sur « Ma version » remet tout comme avant.",
        "\"My version\": your look, exactly as before. \"For Ever exact\": the copy of For Ever (its volume fog and classic fog, at its own values). Your settings are never changed: going back to \"My version\" restores everything."))
    p:Choice({ name = L("Rendu actif", "Active look"), hint = L("Bascule tout de suite, sans redémarrer", "Switches at once, no restart"),
        options = {
            { text = L("Ma version", "My version"), apply = function() Set("hdRendu", 0) end, avail = function() return Has("hdRendu") end },
            { text = L("For Ever exact", "For Ever exact"), apply = function() Set("hdRendu", 1) end, avail = function() return Has("hdRendu") end },
        },
        current = function() local v = Num("hdRendu", 0); return (v == 1) and 2 or 1 end })
    p:Buttons({ { L("Remettre ma version", "Back to my version"), function() Set("hdRendu", 0); Say(": « Ma version » remise.", ": \"My version\" restored.") end } })
    p:Info(function()
        if Num("hdRendu", 0) ~= 1 then return L("Actif : Ma version.", "Active: My version.") end
        return L("Actif : For Ever exact. Brume : ", "Active: For Ever exact. Fog: ") .. (Read("hdFogInfo") or "?")
    end, 2)

    p:Card(L("For Ever exact : essais", "For Ever exact: tests"), true)
    p:Note(L("Pour comparer avec tes captures For Ever. Sans effet sur « Ma version ».", "To compare with your For Ever captures. No effect on \"My version\"."))
    p:Toggle({ cvar = "hdRenduClassique", name = L("Brume classique For Ever", "For Ever classic fog"),
        hint = L("La brume « sur chaque pixel » des tables de lumière (absente à Tirisfal)", "The per-pixel fog of the light tables (none in Tirisfal)") })
end },

{ "ombres", "Ombres", "Shadows", function(p)
    p:Card(L("Ombres du soleil", "Sun shadows"))
    p:Choice({ name = L("Filtre des ombres", "Shadow filter"), hint = L("Rendu For Ever exact · PCF : ombres nettes de For Ever · PCSS : pénombre qui s'élargit", "For Ever exact look · PCF: For Ever's crisp shadows · PCSS: widening penumbra"),
        current = function() return (Num("hdSunFiltreFe", 1) ~= 0) and 1 or 2 end, options = {
        { text = L("PCF For Ever", "For Ever PCF"), apply = function() SetMany({ "hdSunFiltreFe", 1 }) end, avail = function() return Has("hdSunFiltreFe") end },
        { text = "PCSS", apply = function() SetMany({ "hdSunFiltreFe", 0 }) end, avail = function() return Has("hdSunFiltreFe") end },
    } })
    p:Level({ cvar = "hdSunQuality", name = L("Ombres douces du soleil", "Soft sun shadows"),
        hint = L("Ultra : 12/24 lectures par pixel · Élevé : 8/16", "Ultra: 12/24 samples per pixel · High: 8/16"),
        levels = { { "Élevé", 0 }, { "Ultra", 1 } }, rec = "Ultra", tier = true })
    p:Toggle({ cvar = "hdContactShadow", name = L("Ombres de contact", "Contact shadows"),
        hint = L("Petites ombres au pied des objets", "Small shadows where objects touch the ground"), rec = true, offTier = "Moyen", onTier = "Ultra" })
    p:Toggle({ cvar = "hdSunContact", name = L("Rayons de contact du soleil", "Sun contact rays"),
        hint = L("Ombres fines sur l'herbe et les petits reliefs", "Fine shadows on grass and small bumps"), rec = true })
    p:Toggle({ cvar = "hdSunDebruit", name = L("Pénombre sans grain", "Grain-free penumbra"),
        hint = L("DEBRUIT1 · lisse le bord des ombres douces (ombre du personnage)", "DEBRUIT1 · smooths soft shadow edges (character shadow)"), rec = true })

    p:Card(L("Ombres des lampes", "Lamp shadows"))
    p:Level({ cvar = "hdLvLampCubeSize", name = L("Netteté des ombres de lampe", "Lamp shadow sharpness"),
        hint = L("Pixels par face : 128 · 256 · 512", "Pixels per face: 128 · 256 · 512"),
        levels = { { "Moyen", 128 }, { "Élevé", 256 }, { "Ultra", 512 } }, rec = "Ultra", tier = true })
    p:Toggle({ cvar = "hdLvCubePersos", name = L("Personnages dans la lumière", "Characters in lamp light"),
        hint = L("Les personnages font de l'ombre aux lampes", "Characters cast shadows from lamps"), rec = true, offTier = "Moyen", onTier = "Ultra" })

    p:Card(L("Occlusion ambiante (AO)", "Ambient occlusion (AO)"))
    -- Claude SSAO1 : un seul type d'AO a la fois ; en SSAO, la passe GTAO n'est plus calculee du tout
    p:Choice({ name = L("Type d'AO", "AO type"), hint = L("SSAO : l'occlusion de For Ever (ASSAO), le GTAO n'est plus calculé", "SSAO: For Ever's occlusion (ASSAO), GTAO is not computed"),
        current = function() if Num("hdAO", 0) == 0 then return 1 end; return (Num("hdAOSsao", 0) == 1) and 3 or 2 end, options = {
        { text = L("Aucune", "None"), apply = function() SetMany({ "hdAO", 0 }) end },
        { text = "GTAO", apply = function() SetMany({ "hdAO", 1, "hdAOSsao", 0 }) end },
        { text = L("SSAO For Ever", "For Ever SSAO"), apply = function() SetMany({ "hdAO", 1, "hdAOSsao", 1 }) end, avail = function() return Has("hdAOSsao") end },
    } })
    p:Level({ cvar = "hdAOQuality", name = L("Qualité du GTAO", "GTAO quality"),
        hint = L("Ombre douce dans les coins et sous les objets", "Soft shading in corners and under objects"),
        levels = Q4(0, 1, 2, 3), rec = "Ultra", tier = true })
    p:Level({ cvar = "hdAOHalfRes", name = L("Résolution de l'AO", "AO resolution"),
        hint = L("Pleine : herbe sans grain, plus coûteux", "Full: no grain on grass, costs more"),
        levels = { { "Élevé", 1, label = L("Demi", "Half") }, { "Ultra", 0, label = L("Pleine", "Full") } }, rec = "Ultra", tier = true })


    p:Card(L("Optimisations identiques à l'œil", "Optimizations (same look)"))
    p:Toggle({ cvars = { "hdSunHalf", "hdLvLampHalf" }, name = L("Ombres en demi-résolution", "Half-resolution shadows"), tagOn = EYE(),
        hint = L("DEMI1 · +12 fps à minuit à Duskwood", "DEMI1 · +12 fps at midnight in Duskwood"), rec = true })
    p:Toggle({ cvars = { "hdSunAdapt", "hdLvLampAdapt" }, name = L("Lectures adaptatives", "Adaptive sampling"), tagOn = EYE(),
        hint = L("ADAPT1 · +9 fps à 18 h à Duskwood", "ADAPT1 · +9 fps at 6 pm in Duskwood"), rec = true })

    p:Card(L("Ombres lointaines", "Distant shadows"))
    -- AR1 : les ombres For Ever du soleil sont toujours la (hdShadowSun retire) ; seul Lumenveil se choisit
    p:Choice({ name = L("Relief dans la brume", "Terrain in the fog"), hint = L("Les collines coupent les rayons", "Hills block the light rays"),
        current = function() return (Has("hdLvTerrain") and On("hdLvTerrain")) and 2 or 1 end, options = {
        { text = "Azeroth Remastered", apply = function() SetMany({ "hdLvTerrain", 0 }) end },
        { text = "+ Lumenveil", apply = function() SetMany({ "hdLvTerrain", 1, "hdLvFog", 1 }) end, avail = function() return Has("hdLvTerrain") end,
          tip = L("Allume aussi la brume Lumenveil.", "Also turns on Lumenveil fog.") },
    } })
    p:Toggle({ cvar = "hdLvTerrainWmo", name = L("Bâtiments inclus", "Include buildings"), hint = L("Non : le sol seul", "Off: ground only") })
    p:ResetList({ "hdLvTerrain", 0, "hdLvTerrainWmo", 1 })
end },

{ "lumiere", "Lumière et brume", "Light and fog", function(p)
    p:Card(L("Brume", "Fog"))
    p:Choice({ name = L("Brouillard", "Fog"), current = FogMode, options = {
        { text = "Azeroth Remastered", apply = function() SetMany({ "hdFog", 1, "hdLvFog", 0, "hdLvShafts", 0, "hdLvMemory", 0 }) end },
        { text = "Lumenveil", apply = function() SetMany({ "hdFog", 0, "hdLvFog", 1 }) end, avail = function() return Has("hdLvFog") end },
        { text = L("Les deux", "Both"), apply = function() SetMany({ "hdFog", 1, "hdLvFog", 1 }) end, avail = function() return Has("hdLvFog") end },
    } })
    p:Level({ cvar = "hdLvQuality", name = L("Qualité de la brume", "Fog quality"),
        hint = L("Moyen : 1/4 de résolution, 16 pas · Élevé : 1/2, 24 pas · Ultra : 1/2, 32 pas", "Medium: 1/4 res, 16 steps · High: 1/2, 24 steps · Ultra: 1/2, 32 steps"),
        levels = { { "Moyen", 1 }, { "Élevé", 2 }, { "Ultra", 3 } }, rec = "Ultra", tier = true })
    p:Toggle({ cvar = "hdLvMemory", name = L("Mémoire des obstacles", "Obstacle memory"),
        hint = L("La brume se souvient des murs et des arbres", "The fog remembers walls and trees"), tip = L("Demande le brouillard et les rayons Lumenveil.", "Needs Lumenveil fog and rays.") })
    -- Claude 2026-11-13 lot LV10 : la densite suit la journee du lieu
    p:Toggle({ cvar = "hdLvDensityAdapt", name = L("Densité selon l'heure", "Density follows the time of day"),
        hint = L("Le matin plus brumeux que midi", "Mornings mistier than noon"),
        tip = L("Oui : la densité s'applique au moment le plus clair de la journée du lieu, et x1 au moment le plus brumeux (le matin), avec une transition douce. Non : la même densité à toute heure.",
            "On: the density applies at the clearest time of day for the place, and x1 at the mistiest (morning), with a smooth transition. Off: the same density at every hour.") })

    p:Card(L("Rayons et halos", "Rays and bloom"))
    p:Choice({ name = L("Rayons du soleil", "Sun rays"), current = FourWay("hdRays", "hdLvShafts"), options = {
        { text = L("Aucun", "None"), apply = function() SetMany({ "hdRays", 0, "hdLvShafts", 0 }) end },
        { text = "Azeroth Remastered", apply = function() SetMany({ "hdRays", 1, "hdLvShafts", 0 }) end },
        { text = "Lumenveil", apply = function() SetMany({ "hdRays", 0, "hdLvShafts", 1, "hdLvFog", 1 }) end, avail = function() return Has("hdLvShafts") end,
          tip = L("Allume aussi la brume Lumenveil.", "Also turns on Lumenveil fog.") },
        { text = L("Les deux", "Both"), apply = function() SetMany({ "hdRays", 1, "hdLvShafts", 1, "hdLvFog", 1 }) end, avail = function() return Has("hdLvShafts") end },
    } })
    p:Choice({ name = L("Halo (bloom)", "Bloom"), current = FourWay("hdBloom", "hdLvHalos"), options = {
        { text = L("Aucun", "None"), apply = function() SetMany({ "hdBloom", 0, "hdLvHalos", 0 }) end },
        { text = "Azeroth Remastered", apply = function() SetMany({ "hdBloom", 1, "hdLvHalos", 0 }) end },
        { text = "Lumenveil", apply = function() SetMany({ "hdBloom", 0, "hdLvHalos", 1, "hdLvFog", 1 }) end, avail = function() return Has("hdLvHalos") end,
          tip = L("Allume aussi la brume Lumenveil.", "Also turns on Lumenveil fog.") },
        { text = L("Les deux", "Both"), apply = function() SetMany({ "hdBloom", 1, "hdLvHalos", 1, "hdLvFog", 1 }) end, avail = function() return Has("hdLvHalos") end },
    } })

    p:Card(L("Lampes", "Lamps"))
    p:Choice({ name = L("Qui éclaire autour des lampes", "Who lights around lamps"), current = LampMode, options = {
        { text = "Azeroth Remastered", apply = function() SetMany({ "hdLights", 1, "hdLvLamps", 0 }) end },
        { text = L("+ murs Lumenveil", "+ Lumenveil walls"), apply = function() SetMany({ "hdLights", 1, "hdLvLamps", 1, "hdLvLampClasses", 4, "hdLvLampForever", 1 }) end,
          avail = function() return Has("hdLvLamps") end, tip = L("Azeroth Remastered + Lumenveil sur les murs des bâtiments.", "Azeroth Remastered + Lumenveil on building walls.") },
        { text = L("Sol Azeroth Remastered + Lumenveil", "Azeroth Remastered ground + Lumenveil"), apply = function() SetMany({ "hdLights", 1, "hdLvLamps", 1, "hdLvLampClasses", 28, "hdLvLampForever", 0 }) end,
          avail = function() return Has("hdLvLampForever") end, tip = L("Sol Azeroth Remastered + vraie lumière Lumenveil.", "Azeroth Remastered ground + real Lumenveil light.") },
    } })
    p:Level({ cvar = "hdLvLampCount", name = L("Nombre de lampes", "Number of lamps"), hint = L("Lampes Lumenveil allumées en même temps", "Lumenveil lamps lit at once"),
        levels = Q4(32, 64, 96, 128), rec = "Ultra", tier = true })
    p:Toggle({ cvar = "hdLvLampForever", name = L("Couleurs Azeroth Remastered", "Azeroth Remastered colors"),
        hint = L("Lumenveil prend les couleurs Azeroth Remastered", "Lumenveil uses the Azeroth Remastered colors"),
        tip = L("Non : les lampes Lumenveil gardent leurs propres couleurs.", "Off: Lumenveil lamps keep their own colors.") })
    p:Choice({ name = L("Lampes du sol", "Ground lamps"), current = ValueIs("hdLights", { 1, 3 }), options = {
        { text = "Azeroth Remastered", apply = function() SetMany({ "hdLights", 1 }) end },
        { text = L("Vue test", "Test view"), apply = function() SetMany({ "hdLights", 3 }) end },
    } })
    p:Slider({ cvar = "hdLvLampGain", name = L("Intensité Lumenveil", "Lumenveil intensity"), min = 0, max = 4, step = 0.05, default = 1 })
    -- Claude HALOLV (7 dec 2026, demande de Max) : chacun choisit ses halos de lampe ; Lumenveil par defaut.
    p:Choice({ name = L("Halos des lampes", "Lamp halos"), isNew = true, current = ValueIs("hdRenduFeLampes", { 0, 2, 1 }),
        hint = L("La lueur des lampes dans le brouillard", "The lamps' glow in the fog"),
        note = function() if Num("hdRendu", 0) ~= 1 then return L("Actif seulement dans le rendu For Ever", "Only active in the For Ever look") end end,
        options = {
        { text = "Lumenveil", apply = function() SetMany({ "hdRenduFeLampes", 0 }) end, avail = function() return Has("hdRenduFeLampes") end,
          tip = L("Les halos Lumenveil (conseillé).", "Lumenveil halos (advised).") },
        { text = "For Ever", apply = function() SetMany({ "hdRenduFeLampes", 2 }) end, avail = function() return Has("hdRenduFeLampes") end,
          tip = L("La lumière des lampes diffusée dans le brouillard, comme For Ever.", "Lamp light scattered in the fog, like For Ever.") },
        { text = L("Les deux", "Both"), apply = function() SetMany({ "hdRenduFeLampes", 1 }) end, avail = function() return Has("hdRenduFeLampes") end },
    } })
    -- Claude LAMPE1 (28 nov 2026, demande de Max) : lampes, fenetres, lanternes et lumieres lointaines allumees a toute heure
    -- (comme Blizzard) ou selon l'heure (Azeroth Remastered : 22 h a 6 h, fondu 6-7 h et 21 h 30-22 h).
    p:Toggle({ cvar = "hdLvCfg_LampsAlwaysOn", name = L("Lampes toujours allumées (comme Blizzard)", "Lamps always lit (like Blizzard)"), hint = L("Non = selon l'heure (Azeroth Remastered)", "Off = by the hour (Azeroth Remastered)") })

    p:Card(L("Ce que Lumenveil éclaire", "What Lumenveil lights"))
    p:Toggle({ name = L("Murs des bâtiments", "Building walls"), get = function() return ClassBit(4) end, on = function(c) SetClassBit(4, c) end })
    p:Toggle({ name = L("Sol (déjà éclairé)", "Ground (already lit)"), get = function() return ClassBit(2) end, on = function(c) SetClassBit(2, c) end })
    p:Toggle({ name = L("Intérieurs", "Interiors"), get = function() return ClassBit(8) end, on = function(c) SetClassBit(8, c) end })
    p:Toggle({ name = L("Modèles (déjà éclairés)", "Models (already lit)"), get = function() return ClassBit(16) end, on = function(c) SetClassBit(16, c) end })

    p:Card(L("Lanterne et sorts", "Lantern and spells"))
    p:Choice({ name = L("Lanterne du joueur", "Player lantern"), current = LanternMode, options = {
        { text = L("Éteinte", "Off"), apply = function() SetMany({ "hdLvLantern", 0 }) end },
        { text = L("La nuit", "At night"), apply = function() SetMany({ "hdLvLantern", 1 }) end, avail = function() return Has("hdLvLantern") end },
        { text = L("Toujours", "Always"), apply = function() SetMany({ "hdLvLantern", 2 }) end, avail = function() return Has("hdLvLantern") end },
    } })
    p:Choice({ name = L("Lumière des sorts", "Spell light"), hint = L("Couleur du sort", "Spell color"), current = function()
        if not On("hdLvSpells") then return 1 end
        return (Has("hdLvSpellGround") and On("hdLvSpellGround")) and 3 or 2
    end, options = {
        { text = L("Aucune", "None"), apply = function() SetMany({ "hdLvSpells", 0, "hdLvSpellGround", 0 }) end },
        { text = "Lumenveil", apply = function() SetMany({ "hdLvSpells", 1, "hdLvSpellGround", 0 }) end, avail = function() return Has("hdLvSpells") end,
          tip = L("Selon les réglages des lampes.", "Follows the lamp settings.") },
        { text = L("Partout", "Everywhere"), apply = function() SetMany({ "hdLvSpells", 1, "hdLvSpellGround", 1 }) end, avail = function() return Has("hdLvSpellGround") end,
          tip = L("Lumenveil partout, sol compris.", "Lumenveil everywhere, ground included.") },
    } })
    p:Slider({ cvar = "hdLvSpellGain", name = L("Intensité des sorts", "Spell intensity"), min = 0, max = 4, step = 0.05, default = 1 })
    p:Slider({ cvar = "hdLvLanternR", name = L("Lanterne : rouge", "Lantern: red"), min = 0, max = 4, step = 0.01, default = 1 })
    p:Slider({ cvar = "hdLvLanternG", name = L("Lanterne : vert", "Lantern: green"), min = 0, max = 4, step = 0.01, default = 0.55 })
    p:Slider({ cvar = "hdLvLanternB", name = L("Lanterne : bleu", "Lantern: blue"), min = 0, max = 4, step = 0.01, default = 0.2 })

    p:Card(L("Réglages de la brume", "Fog settings"))
    -- Claude TRANCHES1 (6 déc) : la grille For Ever (GRILLE1) ignore hdRenduFeEchelle ; ses 4 qualités = ses tranches
    p:Level({ cvar = "hdRenduFeTranches", name = L("Brouillard For Ever", "For Ever fog"), isNew = true,
        hint = L("Le brouillard en volume du rendu For Ever : tranches de sa grille, ses 4 qualités.", "The volume fog of the For Ever look: slices of its grid, its 4 qualities."),
        levels = { { "Bas", 64, tip = L("64 tranches", "64 slices") },
            { "Moyen", 96, tip = L("96 tranches", "96 slices") },
            { "Élevé", 128, tip = L("128 tranches", "128 slices") },
            { "Ultra", 192, tip = L("192 tranches", "192 slices") } },
        tags = { EYE(), EYE(), EYE(), false } })
    -- Claude FOG2 (28 nov 2026) : les 4 valeurs que Wow.exe For Ever envoie a ses shaders de brouillard et qu'aucun
    -- fichier ne contient. Elles valent pour toutes les zones : on les cherche a l'oeil contre les images For Ever.
    p:Toggle({ cvar = "hdFogFe", name = L("Brume For Ever : formule exacte (64 tranches)", "For Ever fog: exact formula (64 slices)"), forever = true })
    p:Slider({ cvar = "hdFogFeDensity", name = L("For Ever : échelle de densité", "For Ever: density scale"), hint = L("Par mètre, pour une densité 1", "Per yard, for a density of 1"), min = 0, max = 0.05, step = 0.0005, default = 0.01, fmt = "%.4f", forever = true })
    p:Slider({ cvar = "hdFogFeDistance", name = L("For Ever : distance maximale", "For Ever: far distance"), hint = L("Mètres", "Yards"), min = 100, max = 5000, step = 50, default = 1000, forever = true })
    p:Slider({ cvar = "hdFogFeSun", name = L("For Ever : force du soleil", "For Ever: sun strength"), min = 0, max = 5, step = 0.05, default = 1, forever = true })
    p:Slider({ cvar = "hdFogFeColor", name = L("For Ever : niveau de la couleur", "For Ever: color level"), min = 0, max = 3, step = 0.02, default = 1, forever = true })
    p:Slider({ cvar = "hdFogDensity", name = L("Azeroth Remastered : densité", "Azeroth Remastered: density"), min = 0, max = 3, step = 0.05, default = 1, forever = true })
    p:Slider({ cvar = "hdFogSun", name = L("Azeroth Remastered : couleur du soleil", "Azeroth Remastered: sun color"), min = 0, max = 3, step = 0.05, default = 1, forever = true })
    p:Slider({ cvar = "hdFogAmbient", name = L("Azeroth Remastered : couleur de base", "Azeroth Remastered: base color"), min = 0, max = 5, step = 0.05, default = 1, forever = true })
    p:Toggle({ cvar = "hdFogShadow", name = L("Azeroth Remastered : rayons dans la brume", "Azeroth Remastered: rays in the fog") })
    p:Slider({ cvar = "hdLvDensity", name = L("Lumenveil : densité", "Lumenveil: density"), min = 0, max = 4, step = 0.05, default = 1 })
    p:Slider({ cvar = "hdLvTemporal", name = L("Lumenveil : stabilisation", "Lumenveil: stabilization"), min = 0, max = 0.95, step = 0.01, default = 0.85 })

    p:Card(L("Force des rayons et des halos", "Ray and bloom strength"))
    p:Slider({ cvar = "hdRaysStrength", name = L("Rayons Azeroth Remastered", "Azeroth Remastered rays"), min = 0, max = 3, step = 0.05, default = 1, forever = true })
    p:Slider({ cvar = "hdLvShaftGain", name = L("Rayons Lumenveil", "Lumenveil rays"), min = 0, max = 4, step = 0.05, default = 1 })
    p:Slider({ cvar = "hdBloomStrength", name = L("Halo Azeroth Remastered : force", "Azeroth Remastered bloom: strength"), min = 0, max = 3, step = 0.05, default = 1, forever = true })
    p:Slider({ cvar = "hdBloomThreshold", name = L("Halo Azeroth Remastered : seuil", "Azeroth Remastered bloom: threshold"), min = 0, max = 1, step = 0.01, default = 0.7, forever = true })
    p:Slider({ cvar = "hdLvHaloGain", name = L("Halo Lumenveil dans la brume", "Lumenveil bloom in the fog"), min = 0, max = 4, step = 0.05, default = 1 })
    p:Slider({ cvar = "hdLvCfg_LampFog", name = L("Lumière des lampes dans la brume", "Lamp light in the fog"), min = 0, max = 4, step = 0.02, default = 0.17 })
    p:Slider({ cvar = "hdLvCfg_FarLights", name = L("Lampes lointaines", "Distant lamps"), min = 0, max = 4, step = 0.02, default = 1 })

    p:Card(L("Lumière et couleurs Azeroth Remastered", "Azeroth Remastered light and colors"))
    p:Info(function() return Line(L("Lumière du monde", "World light"), "foreverWorldInfo") end, 2)
    p:Info(function() return Line(L("Tables de lumière (converties)", "Light tables (converted)"), "arLightInfo") end, 2)
    p:Choice({ name = L("Lumière du sol", "Ground light"), current = ValueIs("hdTerrainLight", { 1, 3 }), options = {
        { text = "Azeroth Remastered", apply = function() SetMany({ "hdTerrainLight", 1 }) end },
        { text = L("Soleil seul (test)", "Sun only (test)"), apply = function() SetMany({ "hdTerrainLight", 3 }) end },
    } })
    p:Slider({ cvar = "hdLightAmbient", name = L("Sol : force de l'ambiance", "Ground: ambient strength"), min = 0, max = 1.5, step = 0.05, default = 1, forever = true })
    p:Slider({ cvar = "hdGradeStrength", name = L("Étalonnage : force", "Color grading: strength"), min = 0, max = 2, step = 0.05, default = 1, forever = true })
    p:ResetList({ "hdLvFog", 0, "hdLvShafts", 0, "hdLvMemory", 0, "hdLvHalos", 0, "hdWmoLight", 1,
        "hdLvSpellGround", 0, "hdLvLampForever", 1, "hdLvLamps", 0, "hdLvLampClasses", 4, "hdLvSpells", 0, "hdLvLantern", 0, "hdLights", 1 })
end },

{ "distances", "Distances", "Distances", function(p)
    p:Card(L("Distance de vue", "View distance"))
    p:Level({ cvar = "hdCataViewQuality", name = L("Détail au loin", "Far detail"), hint = L("Qualité du décor lointain", "Quality of distant scenery"),
        levels = Q4(1, 2, 3, 4), rec = "Ultra", tier = true })
    p:Level({ cvar = "hdCataViewFar", name = L("Distance d'affichage", "Draw distance"), hint = L("Dehors : 600 · 900 · 1250 · 1580", "Outdoors: 600 · 900 · 1250 · 1580"),
        levels = Q4(600, 900, 1250, 1580), rec = "Ultra", tier = true })
    -- Claude 2026-11-13 lot LV9 : le brouillard ne se ferme jamais avant cette distance
    p:Slider({ cvar = "hdFogEndMin", name = L("Brouillard : jamais avant", "Fog: never closer than"), hint = L("0 = Blizzard. Au relâchement.", "0 = Blizzard. Applied on release."),
        min = 0, max = 1580, step = 10, default = 1250, release = true })
    p:Slider({ cvar = "farclip", name = L("Distance de vue Blizzard", "Blizzard view distance"), hint = L("Ne compte pas tant que la vue Cata est active", "Ignored while the Cata view is active"),
        min = 200, max = 2500, step = 25, default = 1277, release = true })
    p:Note(L("Dehors, Royaumes de l'Est et Kalimdor : le brouillard ne se ferme jamais avant cette distance (au plus la distance d'affichage). Le lanceur remet 1250 et 1250 à chaque démarrage.",
        "Outdoors in the Eastern Kingdoms and Kalimdor the fog never closes before this distance (at most the draw distance). The launcher sets 1250 and 1250 at each start."))

    -- Claude 2026-11-14 lot LV11 : distance des petits objets et des objets lumineux
    p:Card(L("Objets", "Objects"))
    p:Level({ cvar = "hdObjDist", name = L("Distance des objets", "Object distance"), hint = L("Élevé : 100/300/600 · Ultra : 250/600/1250", "High: 100/300/600 · Ultra: 250/600/1250"),
        levels = { { "Moyen", 0, label = L("Normal", "Normal") }, { "Élevé", 1 }, { "Ultra", 2 } }, rec = "Élevé", tier = true, presetMax = "Élevé",
        tip = L("Moyen = jeu d'origine. Les ombres suivent ces distances. Ultra coûte des FPS : le préréglage Ultra s'arrête à Élevé.",
            "Medium = original game. Shadows follow these distances. Ultra costs FPS: the Ultra preset stops at High.") })
    p:Level({ cvar = "hdLitObjDist", name = L("Distance des objets lumineux", "Lit object distance"), hint = L("Élevé : 500 · Ultra : 1250", "High: 500 · Ultra: 1250"),
        levels = { { "Moyen", 0, label = L("Normal", "Normal") }, { "Élevé", 1 }, { "Ultra", 2 } }, rec = "Élevé", tier = true, presetMax = "Élevé",
        tip = L("Leur lumière reste allumée hors écran et derrière un mur. Le préréglage Ultra s'arrête à Élevé.",
            "Their light stays on off screen and behind walls. The Ultra preset stops at High.") })

    p:Card(L("Textures et météo", "Textures and weather"))
    p:Level({ cvar = "textureFilteringMode", name = L("Filtrage des textures", "Texture filtering"), hint = L("Anisotrope 2x · 4x · 8x · 16x", "Anisotropic 2x · 4x · 8x · 16x"),
        levels = Q4(2, 3, 4, 5), rec = "Ultra", tier = true })
    p:Level({ cvar = "weatherDensity", name = L("Densité de la météo", "Weather density"), hint = L("Pluie et neige", "Rain and snow"),
        levels = Q4(0, 1, 2, 3), rec = "Ultra", tier = true })
    p:ResetList({})
end },

{ "nature", "Eau et herbe", "Water and grass", function(p)
    p:Card(L("Herbe", "Grass"))
    p:Level({ cvar = "groundEffectDensity", name = L("Densité de l'herbe", "Grass density"), hint = "64 · 128 · 192 · 256",
        levels = Q4(64, 128, 192, 256), rec = "Ultra", tier = true })
    p:Level({ cvar = "groundEffectDist", name = L("Distance de l'herbe", "Grass distance"), hint = L("140 = maximum du jeu de base", "140 = base game maximum"),
        levels = Q4(70, 140, 210, 280), rec = "Ultra", tier = true })
    p:Toggle({ cvar = "hdGrassLight", name = L("Lumière Azeroth Remastered sur l'herbe", "Azeroth Remastered light on grass"), rec = true })
    p:Toggle({ cvar = "hdGrassReact", name = L("L'herbe s'écarte", "Grass bends away"), hint = L("Autour du joueur", "Around the player"), rec = true })
    p:Slider({ cvar = "hdGrassReactRadius", name = L("Écartement : rayon", "Bend radius"), min = 0, max = 10, step = 0.5, default = 2 })

    p:Card(L("Vent", "Wind"))
    p:Choice({ name = L("Vent de l'herbe", "Grass wind"), current = function()
        local wind, sx = On("hdGrassWind"), Has("hdSxWind") and On("hdSxWind")
        if not wind then return 1 elseif not sx then return 2 else return 3 end
    end, options = {
        { text = L("Aucun", "None"), apply = function() SetMany({ "hdGrassWind", 0, "hdSxWind", 0 }) end },
        { text = "Waystone", apply = function() SetMany({ "hdGrassWind", 1, "hdSxWind", 0 }) end, tip = L("Ton vent actuel.", "Your current wind.") },
        { text = "Seyris", apply = function() SetMany({ "hdGrassWind", 1, "hdSxWind", 1 }) end, avail = function() return Has("hdSxWind") end,
          tip = L("Règle la force du vent selon la zone et la météo.", "Sets wind strength from the zone and the weather.") },
    } })
    p:Slider({ cvar = "hdGrassWindStrength", name = L("Force", "Strength"), min = 0, max = 5, step = 0.05, default = 1 })
    p:Slider({ cvar = "hdGrassWindSpeed", name = L("Vitesse des vagues", "Wave speed"), min = 0, max = 10, step = 0.1, default = 3 })
    p:Slider({ cvar = "hdGrassWindDirection", name = L("Direction (degrés)", "Direction (degrees)"), min = 0, max = 360, step = 5, default = 45 })
    p:Info(function() return Line("Seyris", "hdSxInfo") end, 2)

    p:Card(L("Eau", "Water"))
    p:Toggle({ cvar = "hdWaterReflect", name = L("Reflets de l'eau", "Water reflections"), rec = true })
    p:Toggle({ cvar = "hdWaterWaves", name = L("Vagues", "Waves"), hint = L("Le lanceur les éteint au démarrage", "The launcher turns them off at start") })
    p:Toggle({ cvar = "hdWaterPlanar", name = L("Reflet plan", "Planar reflection") })
    p:Slider({ cvar = "hdWaterBody", name = L("Couleur propre", "Own color"), hint = L("1 = Azeroth Remastered", "1 = Azeroth Remastered"), min = 0, max = 3, step = 0.05, default = 1, forever = true })
    p:Info(function() return Line(L("État", "Status"), "hdWaterInfo") end, 3)

    p:Card(L("Herbe : mémoire", "Grass: memory"))
    p:Slider({ cvar = "hdGrassBuffers", name = L("Tampons", "Buffers"), hint = L("0 = aucun. Au relâchement.", "0 = none. Applied on release."), min = 0, max = 4096, step = 128, default = 1536, release = true })
    p:Toggle({ cvar = "hdGrassPack", name = L("Tampons à la bonne taille", "Right-sized buffers") })
    p:Slider({ cvar = "hdGrassFillBudget", name = L("Remplissages par image", "Fills per frame"), min = 0, max = 200, step = 5, default = 60, release = true })
    p:Slider({ cvar = "hdGrassKeep", name = L("Garder hors écran", "Keep off screen"), min = 0, max = 2000, step = 20, default = 600, release = true })
    p:ResetList({ "hdSxWind", 0, "hdGrassWind", 1, "hdWaterReflect", 1, "hdGrassLight", 1 })
end },

{ "fluidite", "Fluidité", "Smoothness", function(p)
    p:Card(L("Mise à l'échelle", "Upscaling"))
    p:Choice({ name = L("Méthode", "Method"), current = UpscalerMode, options = {
        { text = L("Aucune", "None"), apply = function() SetMany({ "hdFSR", 0, "hdDLSS", 0 }); ApplyFsrMode() end },
        { text = "FSR 3.1", apply = function() SetMany({ "hdFSR", 1, "hdDLSS", 0 }); ApplyFsrMode() end, avail = function() return Has("hdFSR") end, tip = "AMD" },
        { text = "DLSS", apply = function() SetMany({ "hdFSR", 0, "hdDLSS", 1 }); ApplyFsrMode() end, avail = function() return Has("hdDLSS") end,
          tip = L("NVIDIA RTX, à la place du FSR.", "NVIDIA RTX, instead of FSR.") },
    } })
    p:Choice({ name = L("Qualité", "Quality"), current = QualityMode, options = {
        { text = L("Natif / DLAA", "Native / DLAA"), apply = function() SetMany({ "hdFSRQuality", 0 }) end, tip = L("Sans réduction : le plus beau (DLAA en DLSS).", "No downscaling: the best image (DLAA with DLSS).") },
        { text = L("Qualité", "Quality"), apply = function() SetMany({ "hdFSRQuality", 1 }) end },
        { text = L("Équilibré", "Balanced"), apply = function() SetMany({ "hdFSRQuality", 2 }) end },
        { text = "Performance", apply = function() SetMany({ "hdFSRQuality", 3 }) end },
        { text = "Ultra Performance", apply = function() SetMany({ "hdFSRQuality", 4 }) end, tip = L("Le plus de FPS, image la plus douce.", "Most FPS, softest image.") },
    } })
    p:Toggle({ cvar = "hdFSRFrameGeneration", name = L("Génération d'images", "Frame generation"), hint = L("Environ x2", "About x2"),
        on = function(c) Set("hdFSRFrameGeneration", c and 1 or 0); ApplyFsrMode() end })

    p:Card(L("Netteté", "Sharpness"))
    p:Slider({ cvar = "hdFSRSharpness", name = "FSR", hint = L("0 aucune, 1 max", "0 none, 1 max"), min = 0, max = 1, step = 0.05, default = 0.2, release = true })
    p:Slider({ cvar = "hdDLSSSharpness", name = "DLSS", hint = L("0 = aucune (conseillé), 1 = max FSR", "0 = none (advised), 1 = FSR max"), min = 0, max = 2, step = 0.05, default = 0, release = true })

    p:Card(L("Mouvement (contre les traînées)", "Motion (against ghosting)"))
    p:Toggle({ cvar = "hdFSRObjectMotion", name = L("Mouvement des objets", "Object motion") })
    p:Toggle({ cvar = "hdFSRRigidMotion", name = L("Objets rigides", "Rigid objects") })
    p:Toggle({ cvar = "hdFSRSkeletalMotion", name = L("Personnages, créatures", "Characters, creatures") })
    p:Toggle({ cvar = "hdFSRReactiveMasks", name = L("Masques des transparences", "Transparency masks") })
    p:Toggle({ cvar = "hdFSRDebugCheck", name = L("Contrôle AMD", "AMD check"), hint = L("Coûte des FPS", "Costs FPS") })

    p:Card(L("État", "Status"))
    p:Info(function()
        return Line(L("Mise à l'échelle", "Upscaling"), (Has("hdDLSS") and On("hdDLSS")) and "hdDLSSInfo" or "hdFSRInfo") .. "\n" .. Line(L("Images générées", "Generated frames"), "hdFSRFrameGenerationInfo")
    end, 4)
    p:ResetList({})
end },

{ "outils", "Outils", "Tools", function(p)
    p:Card(L("Journaux de performance", "Performance logs"))
    p:Note(L("Chaque outil mesure ou écrit un journal dans Logs. Ils coûtent du CPU ou du disque : laisse-les fermés pour jouer.",
        "Each tool measures or writes a log in Logs. They cost CPU or disk: keep them off while playing."))
    p:Buttons({
        { L("Tout fermer", "All off"), function()
            SetMany({ "hdCataRenderPerf", 0, "hdSunTelemetry", 0, "hdLvLampScan", 0, "hdCataWaterLog", 0, "hdLvFogLog", 0,
                      "hdCataHorizonVerify", 0, "hdLightsLog", 0, "hdFSRDebugCheck", 0 })
        end, L("Jouer sans aucun coût de mesure.", "Play with no measuring cost.") },
        { L("FPS seulement", "FPS only"), function()
            SetMany({ "hdSunTelemetry", 0, "hdLvLampScan", 0, "hdCataWaterLog", 0, "hdLvFogLog", 0,
                      "hdCataHorizonVerify", 0, "hdLightsLog", 0, "hdFSRDebugCheck", 0, "hdCataRenderPerf", 1 })
        end, L("Compteur CPU, rien d'autre.", "CPU counter, nothing else.") },
    })
    p:Toggle({ cvar = "hdCataRenderPerf", name = L("Compteur CPU par étape", "CPU counter per stage"),
        tip = L("Temps de chaque étape de l'image (Logs\\CataRenderPerf.log toutes les 2 s, pics dans CataRenderSpikes.log). Coûte un peu de CPU.",
            "Time of each frame stage (Logs\\CataRenderPerf.log every 2 s, spikes in CataRenderSpikes.log). Costs a little CPU.") })
    p:Info(function()
        if not On("hdCataRenderPerf") then return L("Compteur CPU fermé.", "CPU counter off.") end
        return L("Dernières 2 s : ", "Last 2 s: ") .. (Read("hdCataRenderPerfInfo") or "?")
    end, 4)
    p:Toggle({ cvar = "hdSunTelemetry", name = L("Diagnostic du soleil", "Sun diagnostics"),
        tip = L("Ligne détaillée des ombres du soleil + Logs\\hdSunDiag.txt. Ne change pas les ombres.", "Detailed sun shadow line + Logs\\hdSunDiag.txt. Does not change shadows.") })
    p:Toggle({ cvar = "hdLvLampScan", name = L("Lampes manquantes", "Missing lamps"),
        tip = L("Compare chaque lumière au catalogue Lumenveil et écrit Logs\\lumen-lampes-manquantes.txt. Coûteux.", "Compares each light to the Lumenveil catalog and writes Logs\\lumen-lampes-manquantes.txt. Costly.") })
    p:Toggle({ cvar = "hdCataWaterLog", name = L("Journal de l'eau", "Water log"), tip = "Logs\\hd-eau.txt" })
    p:Toggle({ cvar = "hdLvFogLog", name = L("Journal de la brume", "Fog log"), tip = "Logs\\lumen-brume.txt" })
    p:Toggle({ cvar = "hdCataHorizonVerify", name = L("Vérification de l'horizon", "Horizon check"),
        tip = L("Compare l'index d'horizon Cata à la sélection du jeu (coût de debug).", "Compares the Cata horizon index to the game selection (debug cost).") })
    p:Toggle({ cvar = "hdLightsLog", name = L("Journal des lumières (20 s)", "Light log (20 s)"), tip = "Logs\\HdLights.log" })
    p:Note(L("Les compteurs Vulkan (Vulkan.log) se règlent dans Vulkan\\Vulkan.cfg (WXL_VK_STATS) et demandent de relancer le jeu.",
        "Vulkan counters (Vulkan.log) are set in Vulkan\\Vulkan.cfg (WXL_VK_STATS) and need a game restart."))

    p:Card(L("Prouver le gain : test A/B", "Prove the gain: A/B test"))
    p:Note(L("Caméra immobile, ne touche à rien pendant 2 min 30. 6 phases de 25 s : A = outils de mesure allumés, B = tout fermé. Tes réglages d'avant sont remis à la fin.",
        "Camera still, touch nothing for 2 min 30. 6 phases of 25 s: A = measuring tools on, B = all off. Your settings are restored at the end."))
    p:Buttons({
        { L("Test A/B (2 min 30)", "A/B test (2 min 30)"), function() AbDemarrer() end },
        { L("Mesure simple 60 s", "Simple 60 s measure"), function() AbDemarrer(true) end },
    })
    p:Info(function() return ab.texte or L("Pas encore de mesure dans cette session.", "No measure yet in this session.") end, 3)

    p:Card(L("Profil GPU (pour Claude)", "GPU profile (for Claude)"))
    p:Note(L("Avec le lanceur -Compteurs. Coupe un effet à la fois pendant 2 min 30 (9 phases, 23 min), puis remet tout. Caméra immobile.",
        "With the -Compteurs launcher. Turns off one effect at a time for 2 min 30 (9 phases, 23 min), then restores everything. Camera still."))
    p:Buttons({ { L("Lancer le profil GPU (23 min)", "Start GPU profile (23 min)"), function() GpuDemarrer() end } })
    p:Info(function() return gpu.texte or L("Pas de profil GPU dans cette session.", "No GPU profile in this session.") end, 2)

    p:Card(L("Vues test", "Test views"))
    p:Slider({ cvar = "hdFogDebug", name = L("Brume Azeroth Remastered", "Azeroth Remastered fog"), hint = L("0 normal, 3 brume, 4 ombres", "0 normal, 3 fog, 4 shadows"), min = 0, max = 4, step = 1, default = 0, forever = true })
    p:Slider({ cvar = "hdWaterDebug", name = L("Eau", "Water"), hint = L("0 normal, 1 profondeur, 3 reflets, 4 écume", "0 normal, 1 depth, 3 reflections, 4 foam"), min = 0, max = 7, step = 1, default = 0, forever = true })
    p:Info(function() return Line("Azeroth Remastered", "hdFogInfo") .. "\n" .. Line("Lumenveil", "hdLvInfo") end, 2)

    local half = math.ceil(#ADVANCED / 2)
    for part = 1, 2 do
        p:Card(L("Lumenveil avancé", "Lumenveil advanced") .. " (" .. part .. "/2)")
        if part == 1 then p:Note(L("Pour expérimenter. Sans effet tant que l'effet Lumenveil correspondant est éteint.", "For experimenting. No effect while the matching Lumenveil effect is off.")) end
        for i = (part - 1) * half + 1, math.min(#ADVANCED, part * half) do
            local d = ADVANCED[i]
            p:Slider({ cvar = d[1], name = d[2], min = d[3], max = d[4], step = d[5], default = d[6] })
        end
    end
    p:ResetList({})
end },
}

-- ===================================================================== Claude MENU3/MENU6 : mode Joueur (Graphismes, Monde, Affichage)
-- Comme les autres jeux : un préréglage, puis une liste par reglage. Le joueur choisit le filtre
-- (PCF ou PCSS, SSAO ou GTAO) a part de la qualite. Tout le detail reste dans le mode Developpeur.
local raysMemo = nil  -- Rayons et halos : ce qui etait allume avant « Desactive »
local RAYS = { "hdRays", "hdBloom", "hdLvShafts", "hdLvHalos" }
local function O(tier, label, desc, set, extra)
    local o = { tier = tier, label = label, desc = desc, set = set }
    if extra then for k, v in pairs(extra) do o[k] = v end end
    return o
end
local function B(t) return TierName(t) end
local OFF = function() return L("Désactivé", "Off") end

local function BuildPlayer(p)
    p:Card(L("Qualité graphique", "Graphics quality"), true)
    p:PlayerPreset()
    if MODE_DEV then
        p:Note(L("Un clic règle toutes les listes ci-dessous. Tu peux ensuite changer une ligne : « Personnalisé » s'allume. Tout le détail est dans le mode Développeur (en haut).",
            "One click sets every list below. You can then change a line: \"Custom\" lights up. All the details are in Developer mode (top)."))
    else
        p:Note(L("Un clic règle toutes les listes des pages Graphismes et Monde. Tu peux ensuite changer une ligne : « Personnalisé » s'allume.",
            "One click sets every list on the Graphics and World pages. You can then change a line: \"Custom\" lights up."))
    end

    p:Card(L("Lumière et ombres", "Light and shadows"))
    p:Drop({ name = L("Ombres du soleil : filtre", "Sun shadows: filter"), preset = { 1, 1, 2, 2 },
        note = function(i)
            if Num("hdRendu", 0) ~= 1 then return L("Ma version : toujours PCSS (le PCF sert au style For Ever)", "My version: always PCSS (PCF is for the For Ever look)") end
        end,
        opts = {
            O("Moyen", "PCF", L("Ombres nettes, comme For Ever", "Crisp shadows, like For Ever"), { "hdSunFiltreFe", 1 }),
            O("Ultra", "PCSS", L("Pénombre qui s'élargit avec la distance", "Penumbra widens with distance"), { "hdSunFiltreFe", 0 }),
        } })
    -- Claude REL2 : hdContactShadow ne sert qu'au rendu DirectX 9 ; en Vulkan l'ancien Bas et l'ancien Moyen étaient la même
    -- image. Trois niveaux vrais : Moyen (Bas et Moyen du préréglage), Élevé, Ultra.
    p:Drop({ name = L("Ombres du soleil : qualité", "Sun shadows: quality"), preset = { 1, 1, 2, 3 }, opts = {
        O("Moyen", B("Moyen"), L("Demi-résolution, sans rayons de contact", "Half resolution, no contact rays"),
            { "hdSunContact", 0, "hdSunQuality", 0, "hdSunHalf", 1 }),
        O("Élevé", B("Élevé"), L("+ rayons de contact sur l'herbe", "+ contact rays on grass"),
            { "hdSunContact", 1, "hdSunQuality", 0, "hdSunHalf", 1 }),
        O("Ultra", "Ultra", L("Pleine résolution, 12/24 lectures", "Full resolution, 12/24 samples"),
            { "hdSunContact", 1, "hdSunQuality", 1, "hdSunHalf", 0 }),
    } })
    p:Drop({ name = L("Ombres des lampes : filtre", "Lamp shadows: filter"), preset = { 2, 2, 2, 2 },
        current = function()
            if Num("hdLvCfg_LampShadows", 1) < 0.001 then return 1 end
            if not Has("hdLvLampPcf") then return 3 end
            return On("hdLvLampPcf") and 2 or 3
        end,
        note = function(i)
            if i ~= 1 and not Has("hdLvLampPcf") then return L("PCF : arrive avec le prochain exe (LAMPEPCF1)", "PCF: comes with the next exe (LAMPEPCF1)") end
        end,
        opts = {
            O("Non", OFF(), L("Pas d'ombre de lampe", "No lamp shadows"), nil, { apply = function() SetMany({ "hdLvCfg_LampShadows", 0 }) end }),
            O("Élevé", "PCF", L("Bord stable, sans bruit", "Stable edge, no noise"), nil, {
                avail = function() return Has("hdLvLampPcf") end,
                apply = function()
                    if Num("hdLvCfg_LampShadows", 1) < 0.001 then SetMany({ "hdLvCfg_LampShadows", 1 }) end
                    SetMany({ "hdLvLampPcf", 1 })
                end }),
            O("Ultra", "PCSS", L("Pénombre douce qui s'élargit", "Soft widening penumbra"), nil, {
                apply = function()
                    if Num("hdLvCfg_LampShadows", 1) < 0.001 then SetMany({ "hdLvCfg_LampShadows", 1 }) end
                    SetMany({ "hdLvLampPcf", 0 })
                end }),
        } })
    p:Drop({ name = L("Ombres des lampes : qualité", "Lamp shadows: quality"), preset = { 1, 2, 3, 4 }, opts = {
        O("Bas", B("Bas"), L("128 pixels par face, sans personnages", "128 pixels per face, no characters"), { "hdLvLampCubeSize", 128, "hdLvCubePersos", 0 }),
        O("Moyen", B("Moyen"), L("256 pixels par face, sans personnages", "256 pixels per face, no characters"), { "hdLvLampCubeSize", 256, "hdLvCubePersos", 0 }),
        O("Élevé", B("Élevé"), L("256 pixels, les personnages font de l'ombre", "256 pixels, characters cast shadows"), { "hdLvLampCubeSize", 256, "hdLvCubePersos", 1 }),
        O("Ultra", "Ultra", L("512 pixels, les personnages font de l'ombre", "512 pixels, characters cast shadows"), { "hdLvLampCubeSize", 512, "hdLvCubePersos", 1 }),
    } })
    p:Drop({ name = L("Occlusion ambiante : type", "Ambient occlusion: type"), preset = { 2, 2, 3, 3 },
        current = function() if Num("hdAO", 0) == 0 then return 1 end; return (Num("hdAOSsao", 0) == 1) and 2 or 3 end,
        opts = {
            O("Non", OFF(), L("Pas d'ombre dans les coins", "No corner shading"), { "hdAO", 0 }),
            O("Moyen", "SSAO", L("L'occlusion de For Ever", "For Ever's occlusion"), { "hdAO", 1, "hdAOSsao", 1 }, { avail = function() return Has("hdAOSsao") end }),
            O("Ultra", "GTAO", L("Plus précise, un peu plus coûteuse", "More accurate, costs a little more"), { "hdAO", 1, "hdAOSsao", 0 }),
        } })
    p:Drop({ name = L("Occlusion ambiante : qualité", "Ambient occlusion: quality"), preset = { 1, 2, 3, 4 }, opts = {
        O("Bas", B("Bas"), L("Demi-résolution", "Half resolution"), { "hdAOQuality", 0, "hdAOHalfRes", 1 }),
        O("Moyen", B("Moyen"), L("Demi-résolution", "Half resolution"), { "hdAOQuality", 1, "hdAOHalfRes", 1 }),
        O("Élevé", B("Élevé"), L("Demi-résolution", "Half resolution"), { "hdAOQuality", 2, "hdAOHalfRes", 1 }),
        O("Ultra", "Ultra", L("Pleine résolution, herbe sans grain", "Full resolution, no grain on grass"), { "hdAOQuality", 3, "hdAOHalfRes", 0 }),
    } })
    p:Drop({ name = L("Lampes et lumières", "Lamps and lights"), preset = { 2, 3, 4, 4 }, opts = {
        O("Bas", B("Bas"), L("32 lampes Lumenveil à la fois", "32 Lumenveil lamps at once"), { "hdLvLampCount", 32 }),
        O("Moyen", B("Moyen"), L("64 lampes à la fois", "64 lamps at once"), { "hdLvLampCount", 64 }),
        O("Élevé", B("Élevé"), L("96 lampes à la fois", "96 lamps at once"), { "hdLvLampCount", 96 }),
        O("Ultra", "Ultra", L("128 lampes à la fois", "128 lamps at once"), { "hdLvLampCount", 128 }),
    } })
    p:Drop({ name = L("Brouillard et brume", "Fog and mist"), preset = { 1, 2, 3, 4 }, opts = {
        O("Bas", B("Bas"), L("Quart de résolution, le moins coûteux", "Quarter resolution, cheapest"), { "hdLvQuality", 1, "hdLvFogQuarter", 1 }),
        O("Moyen", B("Moyen"), L("16 pas", "16 steps"), { "hdLvQuality", 1, "hdLvFogQuarter", 0 }),
        O("Élevé", B("Élevé"), L("Demi-résolution, 24 pas", "Half resolution, 24 steps"), { "hdLvQuality", 2, "hdLvFogQuarter", 0 }),
        O("Ultra", "Ultra", L("Demi-résolution, 32 pas", "Half resolution, 32 steps"), { "hdLvQuality", 3, "hdLvFogQuarter", 0 }),
    } })
    -- Claude MENU6 : le brouillard For Ever optimisé (FEFOG1)
    p:Drop({ name = L("Brouillard For Ever", "For Ever fog"), isNew = true, preset = { 1, 2, 3, 4 },
        hint = L("Le brouillard en volume du rendu For Ever : tranches de sa grille, ses 4 qualités.", "The volume fog of the For Ever look: slices of its grid, its 4 qualities."),
        note = function() if Num("hdRendu", 0) ~= 1 then return L("Actif seulement dans le rendu For Ever", "Only active in the For Ever look") end end,
        opts = {
            O("Bas", B("Bas"), L("64 tranches", "64 slices"), { "hdRenduFeTranches", 64 }, { tag = EYE() }),
            O("Moyen", B("Moyen"), L("96 tranches", "96 slices"), { "hdRenduFeTranches", 96 }, { tag = EYE() }),
            O("Élevé", B("Élevé"), L("128 tranches", "128 slices"), { "hdRenduFeTranches", 128 }, { tag = EYE() }),
            O("Ultra", "Ultra", L("192 tranches", "192 slices"), { "hdRenduFeTranches", 192 }),
        } })
    p:Drop({ name = L("Rayons et halos", "Rays and bloom"), preset = { 2, 2, 2, 2 },
        current = function()
            for _, n in ipairs(RAYS) do if Has(n) and On(n) then return 2 end end
            return 1
        end,
        opts = {
            O("Non", OFF(), L("Ni rayons du soleil, ni halo", "No sun rays, no bloom"), nil, { apply = function()
                local memo, any = {}, false
                for _, n in ipairs(RAYS) do if Has(n) and On(n) then memo[n] = Read(n); any = true end end
                if any then raysMemo = memo end
                for _, n in ipairs(RAYS) do SetMany({ n, 0 }) end
            end }),
            O("Ultra", L("Activés", "On"), L("Rayons du soleil et halo, comme tu les as réglés", "Sun rays and bloom, as you set them"), nil, { apply = function()
                local any = false
                for _, n in ipairs(RAYS) do if Has(n) and On(n) then any = true end end
                if any then return end
                if raysMemo then for n, v in pairs(raysMemo) do SetMany({ n, v }) end
                else SetMany({ "hdRays", 1, "hdBloom", 1 }) end
            end }),
        } })

    p:ResetList({})
end

local function BuildPlayerMonde(p)
    p:Drop({ name = L("Distance de vue", "View distance"), preset = { 1, 2, 3, 4 }, opts = {
        O("Bas", B("Bas"), L("600 mètres", "600 yards"), { "hdCataViewQuality", 1, "hdCataViewFar", 600 }),
        O("Moyen", B("Moyen"), L("900 mètres", "900 yards"), { "hdCataViewQuality", 2, "hdCataViewFar", 900 }),
        O("Élevé", B("Élevé"), L("1 250 mètres", "1,250 yards"), { "hdCataViewQuality", 3, "hdCataViewFar", 1250 }),
        O("Ultra", "Ultra", L("1 580 mètres", "1,580 yards"), { "hdCataViewQuality", 4, "hdCataViewFar", 1580 }),
    } })
    p:Drop({ name = L("Détail des objets", "Object detail"), preset = { 1, 1, 2, 2 }, opts = {
        O("Moyen", L("Normal", "Normal"), L("Distances du jeu d'origine", "Original game distances"), { "hdObjDist", 0, "hdLitObjDist", 0 }),
        O("Élevé", B("Élevé"), L("Objets plus loin (100/300/600)", "Objects further (100/300/600)"), { "hdObjDist", 1, "hdLitObjDist", 1 }),
        O("Ultra", "Ultra", L("Très loin, coûte des FPS", "Very far, costs FPS"), { "hdObjDist", 2, "hdLitObjDist", 2 }),
    } })
    p:Drop({ name = L("Herbe", "Grass"), preset = { 1, 2, 3, 4 }, opts = {
        O("Bas", B("Bas"), L("Clairsemée, proche", "Sparse, close"), { "groundEffectDensity", 64, "groundEffectDist", 70 }),
        O("Moyen", B("Moyen"), L("Comme le jeu de base", "Like the base game"), { "groundEffectDensity", 128, "groundEffectDist", 140 }),
        O("Élevé", B("Élevé"), L("Dense, plus loin", "Dense, further"), { "groundEffectDensity", 192, "groundEffectDist", 210 }),
        O("Ultra", "Ultra", L("Très dense, très loin", "Very dense, very far"), { "groundEffectDensity", 256, "groundEffectDist", 280 }),
    } })
    p:Drop({ name = L("Textures", "Textures"), preset = { 1, 2, 3, 4 }, opts = {
        O("Bas", B("Bas"), L("Bilinéaire", "Bilinear"), { "textureFilteringMode", 0 }),
        O("Moyen", B("Moyen"), L("Trilinéaire", "Trilinear"), { "textureFilteringMode", 1 }),
        O("Élevé", B("Élevé"), L("Anisotrope 4x", "Anisotropic 4x"), { "textureFilteringMode", 3 }),
        O("Ultra", "Ultra", L("Anisotrope 16x", "Anisotropic 16x"), { "textureFilteringMode", 5 }),
    } })
    p:Drop({ name = L("Météo", "Weather"), preset = { 2, 3, 4, 4 }, opts = {
        O("Non", OFF(), L("Ni pluie ni neige", "No rain or snow"), { "weatherDensity", 0 }),
        O("Bas", B("Bas"), L("Peu de gouttes", "Few drops"), { "weatherDensity", 1 }),
        O("Moyen", B("Moyen"), L("Normale", "Normal"), { "weatherDensity", 2 }),
        O("Ultra", "Ultra", L("Pleine densité", "Full density"), { "weatherDensity", 3 }),
    } })

    -- Claude REL2 (7 déc 2026, demande de Max) : l'heure de la journée dans le mode Joueur (même curseur que le mode Développeur).
    -- Le lanceur remet l'heure réelle à chaque démarrage ; « Par défaut » aussi.
    p:Card(L("Heure de la journée", "Time of day"))
    p:Time({ cvar = "hdTime", name = L("Heure", "Time"),
        hint = L("Tout à gauche = heure réelle du jeu. Les petites flèches avancent de 30 minutes. Revient à l'heure réelle au prochain lancement.",
            "Far left = real game time. The small arrows move 30 minutes. Goes back to real time at the next launch."),
        min = -1, max = 24, step = 0.05 })

    p:ResetList({ "hdTime", -1 })
end

local function BuildPlayerAffichage(p)
    p:Drop({ name = L("Style de rendu", "Look"), opts = {
        O(nil, L("Ma version", "My version"), L("Ton rendu, exactement comme avant", "Your look, exactly as before"), { "hdRendu", 0 }),
        O(nil, "For Ever", L("La copie exacte de For Ever", "The exact copy of For Ever"), { "hdRendu", 1 }),
    } })
    p:Drop({ name = L("Mise à l'échelle", "Upscaling"), current = UpscalerMode, opts = {
        O(nil, L("Aucune", "None"), L("Image native", "Native image"), nil, { apply = function() SetMany({ "hdFSR", 0, "hdDLSS", 0 }); ApplyFsrMode() end }),
        O(nil, "FSR 3.1", "AMD", nil, { avail = function() return Has("hdFSR") end, apply = function() SetMany({ "hdFSR", 1, "hdDLSS", 0 }); ApplyFsrMode() end }),
        O(nil, "DLSS", L("NVIDIA RTX", "NVIDIA RTX"), nil, { avail = function() return Has("hdDLSS") end, apply = function() SetMany({ "hdFSR", 0, "hdDLSS", 1 }); ApplyFsrMode() end }),
    } })
    p:Drop({ name = L("Qualité de l'image", "Image quality"), current = QualityMode, opts = {
        O(nil, L("Natif / DLAA", "Native / DLAA"), L("Le plus beau, sans réduction", "Best image, no downscaling"), { "hdFSRQuality", 0 }),
        O(nil, L("Qualité", "Quality"), L("Légère réduction", "Slight downscaling"), { "hdFSRQuality", 1 }),
        O(nil, L("Équilibré", "Balanced"), L("Réduction moyenne", "Medium downscaling"), { "hdFSRQuality", 2 }),
        O(nil, "Performance", L("Beaucoup de FPS", "Many FPS"), { "hdFSRQuality", 3 }),
        O(nil, "Ultra Performance", L("Le plus de FPS", "Most FPS"), { "hdFSRQuality", 4 }),
    } })
    p:Drop({ name = L("Génération d'images", "Frame generation"), opts = {
        O("Non", OFF(), L("Images réelles seulement", "Real frames only"), { "hdFSRFrameGeneration", 0 }, { apply = ApplyFsrMode }),
        O(nil, L("Activée", "On"), L("Environ x2 FPS", "About x2 FPS"), { "hdFSRFrameGeneration", 1 }, { apply = ApplyFsrMode }),
    } })
    p:ResetList({})
end

-- ===================================================================== recherche
-- Tape un mot (ombre, lampe, brume...) ou le nom exact d'une cvar : les vraies lignes du menu viennent dans la page
-- « Recherche », rangées par mode et par catégorie, et marchent comme d'habitude. Les cvars hors menu ont une case à remplir.
local searchQuery = ""
local SetMode
local EXTRA = {
    { "hdSunDebug", { "Vue de diagnostic : ombres du soleil", "Debug view: sun shadows" } },
    { "hdLvLampView", { "Vue de diagnostic : lampes Lumenveil", "Debug view: Lumenveil lamps" } },
    { "hdAODebug", { "Vue de diagnostic : occlusion ambiante", "Debug view: ambient occlusion" } },
    { "hdLvLampPcf", { "Ombres de lampe en PCF (LAMPEPCF1)", "Lamp shadows in PCF (LAMPEPCF1)" } },
    { "hdLvLampHalf", { "Ombres de lampe en demi-résolution", "Half-resolution lamp shadows" } },
    { "hdLvLampAdapt", { "Ombres de lampe : lectures adaptatives", "Lamp shadows: adaptive sampling" } },
    { "hdLvLampTemporal", { "Ombres de lampe : stabilisation", "Lamp shadows: stabilization" } },
    { "hdLvLampCubes", { "Cubes d'ombre des lampes", "Lamp shadow cubes" } },
    { "hdSunHalfPente", { "Demi-résolution : pente", "Half resolution: slope" } },
    { "hdSunHalfBruit", { "Demi-résolution : bruit", "Half resolution: noise" } },
    { "hdSunHalfFlou", { "Demi-résolution : flou", "Half resolution: blur" } },
    { "hdOmbre160Fine", { "Ombres : finesse de la carte (FIN160)", "Shadows: map fineness (FIN160)" } },
    { "hdShadowTexelSnap", { "Ombres : calage sur les texels", "Shadows: texel snapping" } },
    { "hdRenduCielBrume", { "For Ever : ciel dans la brume", "For Ever: sky in the fog" } },
    { "hdRenduFeLignes", { "For Ever : lignes", "For Ever: lines" } },
    { "hdLvCfg_LampShadowDayLight", { "Ombres de lampe le jour", "Lamp shadows by day" } },
    { "hdLvCfg_LampShadowNightLight", { "Ombres de lampe la nuit", "Lamp shadows at night" } },
    { "hdLvFogQuarter", { "Brume en quart de résolution", "Quarter-resolution fog" } },
}

local modePages = { joueur = {}, dev = {} }
local lastPage = {}
local searchPage
local moved, heads, loose = {}, {}, {}

-- remet chaque ligne empruntée par la recherche dans sa page
local function SearchRestore()
    for _, row in ipairs(moved) do
        row.frame:SetParent(row.page.root)
        At(row.frame, row.page.root, 0, row.y, ROOT_W, row.h)
    end
    moved = {}
    for _, h in ipairs(heads) do h:Hide() end
    for _, g in ipairs(loose) do g.frame:Hide() end
end

-- une ligne pour une cvar hors menu : nom + case (Entrée = changer)
local function Loose(i)
    local g = loose[i]
    if g then return g end
    local root = searchPage.root
    local f = CreateFrame("Frame", nil, root)
    f:SetWidth(ROOT_W); f:SetHeight(26)
    local lab = Text(f, 12, C.normal); At(lab, f, 37, 6, 258, 14)
    local eb = CreateFrame("EditBox", nil, f)
    At(eb, f, CTL_X + 34, 0, 171, 25)
    Nine(eb, "common-dropdown-c-button-c60", 12, 7, 7, 7, 7)
    eb:SetFont(FONT, 12); eb:SetTextColor(1, 1, 1); eb:SetJustifyH("CENTER")
    eb:SetAutoFocus(false); eb:EnableMouse(true); eb:SetTextInsets(6, 6, 0, 0)
    eb:SetScript("OnEditFocusGained", function(e) e.editing = true; e:HighlightText() end)
    eb:SetScript("OnEditFocusLost", function(e) e.editing = false; e:HighlightText(0, 0) end)
    eb:SetScript("OnEscapePressed", function(e) e:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(e)
        if g.cvar and Has(g.cvar) then Tracked(Set, g.cvar, e:GetText()) end
        e:ClearFocus(); RefreshAll()
    end)
    g = { frame = f, lab = lab, eb = eb }
    f:EnableMouse(true)
    f:SetScript("OnEnter", function() TipShow(f, "|cffffffff" .. (g.name or "") .. "|r\n|cffcfcfcf" .. L("Hors menu : tape une valeur puis Entrée.", "Not in the menu: type a value then Enter.") .. "|r\n\n|cff808080" .. (g.cvar or "") .. "|r") end)
    f:SetScript("OnLeave", function() TipHide() end)
    loose[i] = g
    return g
end

local function SearchLayout()
    SearchRestore()
    local root = searchPage.root
    local q = string.lower(searchQuery or "")
    local y, nh, nl = 0, 0, 0
    local function Head(text)
        nh = nh + 1
        local h = heads[nh]
        if not h then h = Text(root, 16, C.hi); heads[nh] = h end
        At(h, root, 7, y + 16); h:SetText(text); h:Show()
        y = y + 45
    end
    local function Hit(...)
        for i = 1, select("#", ...) do
            local s = select(i, ...)
            if s and string.find(string.lower(s), q, 1, true) then return true end
        end
    end
    local any = false
    for _, m in ipairs(MODE_DEV and { "joueur", "dev" } or { "joueur" }) do
        for _, p in ipairs(modePages[m]) do
            local first = true
            for _, row in ipairs(p.rows) do
                if Hit(row.name, row.hint, row.cvar) then
                    if first then Head((m == "joueur" and L("Joueur", "Player") or L("Développeur", "Developer")) .. " · " .. p.title); first = false end
                    row.frame:SetParent(root)
                    At(row.frame, root, 0, y, ROOT_W, row.h)
                    y = y + row.h + 6
                    table.insert(moved, row)
                    any = true
                end
            end
        end
    end
    local extra = {}
    if MODE_DEV then   -- Claude REL2 : les réglages hors menu restent dans le jeu de Max
        for _, x in ipairs(EXTRA) do
            local nm = L(x[2][1], x[2][2])
            if Has(x[1]) and Hit(x[1], nm) then table.insert(extra, { cvar = x[1], name = nm }) end
        end
        local known = false
        for _, row in ipairs(moved) do if row.cvar == searchQuery then known = true end end
        for _, e in ipairs(extra) do if e.cvar == searchQuery then known = true end end
        if not known and Has(searchQuery) then table.insert(extra, { cvar = searchQuery, name = searchQuery }) end
    end
    if #extra > 0 then
        Head(L("Hors menu", "Not in the menu"))
        for _, e in ipairs(extra) do
            nl = nl + 1
            local g = Loose(nl)
            g.cvar, g.name = e.cvar, e.name
            g.lab:SetText(e.name)
            if not g.eb.editing then g.eb:SetText(Read(e.cvar) or "") end
            At(g.frame, root, 0, y); g.frame:Show()
            y = y + 32
            any = true
        end
    end
    if not any then Head(L("Aucun réglage ne correspond.", "No setting matches.")) end
    root:SetHeight(y + 20)
    if searchPage.scroll.UpdateScrollChildRect then searchPage.scroll:UpdateScrollChildRect() end
    searchPage.scroll:SetVerticalScroll(0)
end

-- ===================================================================== fenêtre
local function ShowPage(p)
    CloseMenu(); TipHide()
    current = p
    for _, x in ipairs(pages) do if x ~= p then x.scroll:Hide() end end
    searchPage.scroll:Hide()
    p.scroll:Show()
    panel.title:SetText(p.title)
    if p ~= searchPage then lastPage[WaystoneHDMode] = p.key; panel.defaults:Show() else panel.defaults:Hide() end
    if panel.DrawCats then panel.DrawCats() end
    RefreshAll()
end

local Open
local function BuildPanel()
    pages, current, searching, searchQuery = {}, nil, false, ""
    playerDefs, searchIndex = {}, {}
    modePages = { joueur = {}, dev = {} }
    moved, heads, loose = {}, {}, {}
    panel = CreateFrame("Frame", "WaystoneHDPanel", UIParent)
    panel:SetWidth(PANEL_W); panel:SetHeight(PANEL_H); panel:SetPoint("CENTER")
    panel:SetFrameStrata("DIALOG"); panel:SetToplevel(true)
    panel:EnableMouse(true); panel:SetMovable(true); panel:SetClampedToScreen(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
    panel:Hide()
    tinsert(UISpecialFrames, "WaystoneHDPanel")

    -- fond noir, cadre intérieur, cadre de métal (UI-Frame-Metal c60, 2x affiché à 95 px), titre, croix rouge
    local bg = panel:CreateTexture(nil, "BACKGROUND"); bg:SetTexture(W8); bg:SetVertexColor(0, 0, 0, 0.8)
    bg:SetPoint("TOPLEFT", 7, -18); bg:SetPoint("BOTTOMRIGHT", -3, 3)
    At(Art(panel, "options_innerframe-c60", "BORDER"), panel, 17, 64, 886, 618)
    Tiles(panel, "ui-frame-metal-edgetop-c60-2x", 87, -16, PANEL_W - 87 - 93, 128, 95)
    Tiles(panel, "ui-frame-metal-edgebottom-c60-2x", 87, PANEL_H + 8 - 100, PANEL_W - 87 - 93, 128, 100)
    Tiles(panel, "ui-frame-metal-edgeleft-c60-2x", -8, 79, PANEL_H - 79 - 92, 128, 95, true)
    Tiles(panel, "ui-frame-metal-edgeright-c60-2x", PANEL_W + 2 - 95, 79, PANEL_H - 79 - 92, 128, 95, true)
    At(Art(panel, "ui-frame-metal-cornertopleft-c60-2x"), panel, -8, -16, 95, 95)
    At(Art(panel, "ui-frame-metal-cornertopright-c60-2x"), panel, PANEL_W + 2 - 95, -16, 95, 95)
    At(Art(panel, "ui-frame-metal-cornerbottomleft-c60-2x"), panel, -8, PANEL_H + 8 - 100, 95, 100)
    At(Art(panel, "ui-frame-metal-cornerbottomright-c60-2x"), panel, PANEL_W + 2 - 95, PANEL_H + 8 - 100, 95, 100)
    local title = Text(panel, 12, C.normal); title:SetPoint("TOP", panel, "TOP", 0, 1); title:SetJustifyH("CENTER")
    title:SetText(L("Options HD", "HD Options"))
    local exit = CreateFrame("Button", nil, panel)
    At(exit, panel, PANEL_W + 6 - 32, -8, 32, 32)
    local exitTx = Art(exit, "128-redbutton-exit-c60", "ARTWORK"); exitTx:SetAllPoints()
    exit:SetScript("OnMouseDown", function() exitTx:SetVertexColor(0.8, 0.8, 0.8) end)
    exit:SetScript("OnMouseUp", function() exitTx:SetVertexColor(1, 1, 1) end)
    exit:SetScript("OnClick", function() panel:Hide() end)

    -- onglets Joueur / Développeur (MinimalTab : options_tab_*-c60)
    local function Tab(x, w, label, mode)
        local b = CreateFrame("Button", nil, panel)
        At(b, panel, x, 27, w, 37)
        local l = b:CreateTexture(nil, "BACKGROUND"); local m = b:CreateTexture(nil, "BACKGROUND"); local r = b:CreateTexture(nil, "BACKGROUND")
        l:SetPoint("BOTTOMLEFT"); l:SetWidth(7); r:SetPoint("BOTTOMRIGHT"); r:SetWidth(7)
        m:SetPoint("BOTTOMLEFT", 7, 0); m:SetPoint("BOTTOMRIGHT", -7, 0)
        local fs = Text(b, 12, C.normal); fs:SetJustifyH("CENTER"); fs:SetText(label)
        function b:SetOn(on)
            self.on = on
            local pre, h = on and "options_tab_active_" or "options_tab_", on and 26 or 23
            ArtSet(l, pre .. "left-c60"); ArtSet(m, pre .. "middle-c60"); ArtSet(r, pre .. "right-c60")
            l:SetHeight(h); m:SetHeight(h); r:SetHeight(h)
            fs:ClearAllPoints(); fs:SetPoint("BOTTOM", 0, on and 8 or 6)
            if on then fs:SetTextColor(1, 1, 1) else fs:SetTextColor(C.normal[1], C.normal[2], C.normal[3]) end
        end
        b:SetScript("OnEnter", function() fs:SetTextColor(1, 1, 1) end)
        b:SetScript("OnLeave", function() b:SetOn(b.on) end)
        b:SetScript("OnClick", function() SetMode(mode) end)
        b:SetOn(false)
        return b
    end
    local tabJ = Tab(32, 100, L("Joueur", "Player"), "joueur")
    local tabD = MODE_DEV and Tab(137, 110, L("Développeur", "Developer"), "dev")   -- Claude REL2 : pas d'onglet dans la release

    -- Français / English à cocher (demande de Max, 30 nov)
    local function LangBox(x, lang, label)
        local b = CreateFrame("Button", nil, panel)
        At(b, panel, x, 33, 24, 23)
        local box = Art(b, "checkbox-minimal-c60", "BACKGROUND"); box:SetAllPoints()
        local mark = Art(b, "checkmark-minimal", "ARTWORK"); mark:SetAllPoints()
        if Lang() ~= lang then mark:Hide() end
        local fs = Text(b, 12, C.normal); fs:SetPoint("LEFT", b, "RIGHT", 3, 0); fs:SetJustifyV("MIDDLE"); fs:SetText(label)
        b:SetHitRectInsets(0, -(fs:GetStringWidth() + 6), 0, 0)
        b:SetScript("OnEnter", function() fs:SetTextColor(1, 1, 1) end)
        b:SetScript("OnLeave", function() fs:SetTextColor(C.normal[1], C.normal[2], C.normal[3]) end)
        b:SetScript("OnClick", function()
            if Lang() == lang then return end
            WaystoneHDLangue = lang
            local key = current and current ~= searchPage and current.key
            panel:Hide(); panel = nil
            Open(key)
        end)
    end
    LangBox(282, "fr", "Français")
    LangBox(400, "en", "English")

    -- recherche (common-search-border-*-c60)
    local sb = CreateFrame("EditBox", "WaystoneHDSearch", panel)
    At(sb, panel, 552, 34, 350, 22)
    At(Art(sb, "common-search-border-left-c60", "BACKGROUND"), sb, -5, -9, 16, 40)
    At(Art(sb, "common-search-border-middle-c60", "BACKGROUND"), sb, 11, -9, 350 - 22, 40)
    At(Art(sb, "common-search-border-right-c60", "BACKGROUND"), sb, 350 - 11, -9, 16, 40)
    At(Art(sb, "common-search-magnifyingglass", "ARTWORK"), sb, 4, 5, 10, 10)
    sb:SetFont(FONT, 12); sb:SetTextColor(1, 1, 1); sb:SetTextInsets(20, 8, 0, 0)
    sb:SetAutoFocus(false); sb:EnableMouse(true)
    local sbHint = Text(sb, 12, { 0.43, 0.43, 0.43 }); sbHint:SetPoint("LEFT", 20, 0); sbHint:SetJustifyV("MIDDLE")
    sbHint:SetText(L("Rechercher", "Search"))
    sb:SetScript("OnEscapePressed", function(f) f:SetText(""); f:ClearFocus() end)
    sb:SetScript("OnEnterPressed", function(f) f:ClearFocus() end)
    sb:SetScript("OnTextChanged", function(f)
        local q = string.gsub(f:GetText() or "", "^%s+", "")
        q = string.gsub(q, "%s+$", "")
        searchQuery = q
        if q == "" then sbHint:Show() else sbHint:Hide() end
        if q ~= "" then
            searching = true
            SearchLayout()
            ShowPage(searchPage)
            panel.title:SetText(L("Recherche", "Search"))
        elseif searching then
            searching = false
            SearchRestore()
            SetMode(WaystoneHDMode)
        end
    end)

    -- catégories à gauche (options_categoryheader, options_list_active / hover)
    local cats = CreateFrame("Frame", nil, panel)
    At(cats, panel, 18, 76, 199, 602)
    local hdrBg = At(Art(cats, "options_categoryheader_1-c60", "BACKGROUND"), cats, 0, 0, 199, 144)
    local hdr = Text(cats, 14, C.hi); At(hdr, cats, 20, 7)
    local catButtons = {}
    local function Cat(i)
        local b = catButtons[i]
        if b then return b end
        b = CreateFrame("Button", nil, cats)
        At(b, cats, 0, 30 + (i - 1) * 20, 175, 20)
        b.sel = At(Art(b, "options_list_active", "BACKGROUND"), b, -6, 0, 187, 21)
        b.hov = At(Art(b, "options_list_hover-c60", "BACKGROUND"), b, -6, 0, 187, 21)
        b.sel:Hide(); b.hov:Hide()
        b.fs = Text(b, 12, C.normal); At(b.fs, b, 36, 3)
        b:SetScript("OnEnter", function() if not b.on then b.hov:Show() end end)
        b:SetScript("OnLeave", function() b.hov:Hide() end)
        b:SetScript("OnClick", function()
            if searching then sb:SetText("") end
            ShowPage(b.page); b.page.scroll:SetVerticalScroll(0); UpdateBar()
        end)
        catButtons[i] = b
        return b
    end
    panel.DrawCats = function()
        local m = WaystoneHDMode
        ArtSet(hdrBg, m == "dev" and "options_categoryheader_2-c60" or "options_categoryheader_1-c60")
        hdr:SetText(m == "dev" and L("Développeur", "Developer") or L("Joueur", "Player"))
        local list = modePages[m]
        for i, p in ipairs(list) do
            local b = Cat(i)
            b.page = p; b.fs:SetText(p.title)
            b.on = (p == current)
            if b.on then b.sel:Show(); b.fs:SetTextColor(1, 1, 1) else b.sel:Hide(); b.fs:SetTextColor(C.normal[1], C.normal[2], C.normal[3]) end
            b:Show()
        end
        for i = #list + 1, #catButtons do catButtons[i]:Hide() end
    end

    -- contenu : titre de la page, « Par défaut », trait, lignes qui défilent, barre de défilement For Ever
    local cont = CreateFrame("Frame", nil, panel)
    At(cont, panel, 233, 76, 665, 602)
    panel.cont = cont
    panel.title = Text(cont, 20, C.hi); At(panel.title, cont, 7, 15)
    local defaults = CreateFrame("Button", nil, cont, "UIPanelButtonTemplate")
    At(defaults, cont, 665 - 36 - 96, 16, 96, 22)
    defaults:SetText(L("Par défaut", "Defaults"))
    panel.defaults = defaults
    defaults:SetScript("OnClick", function() if current and current ~= searchPage then Tracked(current.DoReset, current); RefreshAll() end end)
    defaults:SetScript("OnEnter", function() TipShow(defaults, L("Remet les réglages de cette catégorie à leur valeur de départ.", "Puts this category's settings back to their starting values.")) end)
    defaults:SetScript("OnLeave", function() TipHide() end)
    At(Art(cont, "options_horizontaldivider-c60", "ARTWORK"), cont, 17, 50, 630, 1)

    local bar = CreateFrame("Frame", nil, cont)
    At(bar, cont, 651, 56, 8, VIEW_H)
    At(Art(bar, "minimal-scrollbar-track-top-c60", "BACKGROUND"), bar, 0, 0, 8, 8)
    At(Art(bar, "minimal-scrollbar-track-middle-c60", "BACKGROUND"), bar, 0, 8, 8, VIEW_H - 16)
    At(Art(bar, "minimal-scrollbar-track-bottom-c60", "BACKGROUND"), bar, 0, VIEW_H - 8, 8, 8)
    local thumb = CreateFrame("Button", nil, bar)
    thumb:SetWidth(8)
    local t1 = Art(thumb, "minimal-scrollbar-thumb-top-c60", "ARTWORK"); t1:SetPoint("TOPLEFT"); t1:SetWidth(8); t1:SetHeight(8)
    local t3 = Art(thumb, "minimal-scrollbar-thumb-bottom-c60", "ARTWORK", 0, 28, 8, 36); t3:SetPoint("BOTTOMLEFT"); t3:SetWidth(8); t3:SetHeight(8)
    local t2 = Art(thumb, "minimal-scrollbar-thumb-middle-c60", "ARTWORK"); t2:SetPoint("TOPLEFT", t1, "BOTTOMLEFT"); t2:SetPoint("BOTTOMRIGHT", t3, "TOPRIGHT")
    local function Scroll() return current and current.scroll end
    UpdateBar = function()
        local sf = Scroll()
        if not sf then thumb:Hide(); return end
        local range = sf:GetVerticalScrollRange() or 0
        if range <= 0 then thumb:Hide(); return end
        local tH = math.max(24, VIEW_H * VIEW_H / (VIEW_H + range))
        thumb:SetHeight(tH)
        At(thumb, bar, 0, (VIEW_H - tH) * sf:GetVerticalScroll() / range)
        thumb.tH = tH
        thumb:Show()
    end
    local function ScrollTo(v)
        local sf = Scroll(); if not sf then return end
        CloseMenu(); TipHide()
        local range = sf:GetVerticalScrollRange() or 0
        sf:SetVerticalScroll(math.min(range, math.max(0, v)))
        UpdateBar()
    end
    thumb:SetScript("OnMouseDown", function(self)
        local sf = Scroll(); if not sf then return end
        local _, cy = GetCursorPosition()
        self.drag = { y = cy / self:GetEffectiveScale(), v = sf:GetVerticalScroll() }
    end)
    thumb:SetScript("OnMouseUp", function(self) self.drag = nil end)
    thumb:SetScript("OnUpdate", function(self)
        if not self.drag then return end
        local sf = Scroll(); if not sf then return end
        local _, cy = GetCursorPosition()
        local dy = self.drag.y - cy / self:GetEffectiveScale()
        local range = sf:GetVerticalScrollRange() or 0
        ScrollTo(self.drag.v + dy * range / math.max(1, VIEW_H - (self.tH or 24)))
    end)
    local function BarArrow(name, y, d)
        local b = CreateFrame("Button", nil, bar)
        At(b, bar, -4.5, y, 17, 11)
        local t = Art(b, name, "ARTWORK"); t:SetAllPoints()
        b:SetScript("OnClick", function() local sf = Scroll(); if sf then ScrollTo(sf:GetVerticalScroll() + d) end end)
    end
    BarArrow("minimal-scrollbar-arrow-top-c60", -14, -60)
    BarArrow("minimal-scrollbar-arrow-bottom-c60", VIEW_H + 3, 60)

    -- les pages : Joueur (3 catégories) et Développeur (8), plus la page de recherche
    for _, d in ipairs({
        { "j-graph", L("Graphismes", "Graphics"), BuildPlayer },
        { "j-monde", L("Monde", "World"), BuildPlayerMonde },
        { "j-affichage", L("Affichage", "Display"), BuildPlayerAffichage },
    }) do
        local p = NewPage(d[1], d[2], panel, d[3])
        table.insert(pages, p); table.insert(modePages.joueur, p)
    end
    for _, d in ipairs(MODE_DEV and PAGEDEFS or {}) do   -- Claude REL2 : la release ne construit pas les pages Développeur
        local p = NewPage(d[1], L(d[2], d[3]), panel, d[4])
        table.insert(pages, p); table.insert(modePages.dev, p)
    end
    for _, p in ipairs(pages) do p:Build() end
    searchPage = NewPage("recherche", L("Recherche", "Search"), panel, function() end)
    searchPage:Build()

    -- bouton Fermer
    local close = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    At(close, panel, PANEL_W - 16 - 96, PANEL_H - 16 - 22, 96, 22)
    close:SetText(L("Fermer", "Close"))
    close:SetScript("OnClick", function() panel:Hide() end)

    -- Joueur / Développeur (gardé dans WaystoneHDMode) ; chaque mode se souvient de sa dernière catégorie
    SetMode = function(m, key)
        WaystoneHDMode = (MODE_DEV and m == "dev") and "dev" or "joueur"
        tabJ:SetOn(WaystoneHDMode == "joueur"); if tabD then tabD:SetOn(WaystoneHDMode == "dev") end
        if searching then sb:SetText("") end
        sb:ClearFocus()
        local list = modePages[WaystoneHDMode]
        local want = key or lastPage[WaystoneHDMode]
        local p = list[1]
        for _, x in ipairs(list) do if x.key == want then p = x end end
        ShowPage(p)
        UpdateBar()
    end
    -- Échap avec une liste ouverte : ferme la liste seulement (le reste du menu se cache sous la liste, seul Échap peut le fermer)
    panel:SetScript("OnHide", function(self)
        TipHide()
        if self.menu and self.menu:IsShown() then CloseMenu(); self:Show() end
    end)

    local wait = 0
    panel:SetScript("OnUpdate", function(self, elapsed)
        wait = wait - elapsed
        if wait > 0 then return end
        wait = 0.5
        RefreshAll()
    end)
    panel:SetScript("OnShow", function(self)
        -- petit écran : le menu se réduit pour tenir
        self:SetScale(math.min(1, (UIParent:GetHeight() * 0.96) / (PANEL_H + 24), (UIParent:GetWidth() * 0.98) / (PANEL_W + 12)))
    end)
end

local DEV_KEYS = {}
for _, d in ipairs(PAGEDEFS) do DEV_KEYS[d[1]] = true end
Open = function(key)
    if not panel then BuildPanel() end
    if not panel:IsShown() then panel:Show() end
    if key == "joueur" then SetMode("joueur")
    elseif key and DEV_KEYS[key] then SetMode("dev", key)
    elseif key and string.sub(key, 1, 2) == "j-" then SetMode("joueur", key)
    else SetMode(WaystoneHDMode == "dev" and "dev" or "joueur") end
end

SLASH_WAYSTONEHD1 = "/hd"
SlashCmdList["WAYSTONEHD"] = function(msg)
    local cmd = string.lower(string.match(msg or "", "^%s*(%S*)") or "")
    if cmd == "remastered" or cmd == "azeroth" then PictureApply() return end
    if cmd == "en" or cmd == "english" then WaystoneHDLangue = "en"; if panel then panel:Hide(); panel = nil end; Open() return end
    if cmd == "fr" or cmd == "francais" then WaystoneHDLangue = "fr"; if panel then panel:Hide(); panel = nil end; Open() return end
    if panel and panel:IsShown() then panel:Hide() else Open() end
end
SLASH_WAYSTONEHDLV1 = "/hdlumen"
SlashCmdList["WAYSTONEHDLV"] = function() Open("lumiere") end
SLASH_WAYSTONEHDLAMP1 = "/hdlampes"
SlashCmdList["WAYSTONEHDLAMP"] = function() Open("lumiere") end

-- Au chargement : remet le mode FSR/DLSS coherent avec les cases sauvegardees (mouvements des objets et de l'herbe compris).
local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", function() ApplyFsrMode() end)
-- Claude AR1 : un ancien mode "wotlk" sauvegarde ne veut plus rien dire.
if WaystoneHDPicture == "wotlk" then WaystoneHDPicture = nil end
