-- Waystone HD : ombres et brume Lumenveil par zone (OMBRE1 + BANCSOMBRE, 30 nov 2026, demandes de Max).
-- Rendu For Ever exact seulement (hdRendu 1). /ombre ouvre un petit menu : la zone où tu es et deux curseurs.
--   Ombres          : +50 % = ombres deux fois plus sombres (ambiance x 0,5), 0 = ombres de Ma version, -50 % = plus claires.
--   Brume Lumenveil : +50 % = bancs Lumenveil deux fois moins lumineux, 0 = tels quels, -50 % = plus clairs.
--                     Le brouillard For Ever ne change jamais.
-- Chaque zone garde ses réglages (SavedVariables WaystoneHDOmbres et WaystoneHDBancs). En changeant de zone, les valeurs
-- glissent doucement vers celles de la nouvelle zone (pas de saut). Le moteur lit les cvars hdRenduFeOmbre et hdLvBancSombre.

local DEMI_VIE = 0.6   -- secondes : moitié du chemin vers la valeur de la nouvelle zone

local function Zone()
    local z = GetRealZoneText and GetRealZoneText() or nil
    if not z or z == "" then z = GetZoneText and GetZoneText() or "?" end
    return z
end

-- un réglage par zone : sa cvar, sa table sauvegardée, ses valeurs de départ
local function NouveauReglage(cvar, nomTable, defauts)
    local r = { cvar = cvar, pose = nil }
    function r.Base()
        if type(_G[nomTable]) ~= "table" then
            local t = {}
            for k, v in pairs(defauts) do t[k] = v end
            _G[nomTable] = t
        end
        return _G[nomTable]
    end
    function r.Cible() return r.Base()[Zone()] or 0 end
    function r.Poser(v)
        r.pose = v
        pcall(SetCVar, cvar, string.format("%.2f", v))
    end
    function r.Glisser(step)
        local cible = r.Cible()
        if r.pose == nil then r.Poser(cible) return end
        if r.pose == cible then return end
        local x = r.pose + (cible - r.pose) * (1 - 0.5 ^ (step / DEMI_VIE))
        if math.abs(cible - x) < 0.25 then x = cible end
        r.Poser(x)
    end
    return r
end

local ombres = NouveauReglage("hdRenduFeOmbre", "WaystoneHDOmbres", { ["Tirisfal Glades"] = 50, ["Felwood"] = 25 })
local bancs = NouveauReglage("hdLvBancSombre", "WaystoneHDBancs", { ["Felwood"] = 25 })   -- choix de Max (30 nov)

local moteur = CreateFrame("Frame")
local accu = 0
moteur:SetScript("OnUpdate", function(_, dt)
    accu = accu + dt
    if accu < 0.05 then return end
    local step = accu; accu = 0
    ombres.Glisser(step)
    bancs.Glisser(step)
end)

-- le menu
local f = CreateFrame("Frame", "WaystoneHDOmbresFrame", UIParent)
f:SetSize(380, 290)
f:SetPoint("CENTER", 0, 120)
f:SetFrameStrata("DIALOG")
f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 } })
f:EnableMouse(true)
f:SetMovable(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", f.StartMoving)
f:SetScript("OnDragStop", f.StopMovingOrSizing)
f:Hide()
tinsert(UISpecialFrames, "WaystoneHDOmbresFrame")   -- Échap ferme le menu

local titre = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
titre:SetPoint("TOP", 0, -18)
titre:SetText("Réglages de la zone")

local fermer = CreateFrame("Button", nil, f, "UIPanelCloseButton")
fermer:SetPoint("TOPRIGHT", -6, -6)

local zone = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
zone:SetPoint("TOP", titre, "BOTTOM", 0, -6)

local note = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
note:SetPoint("BOTTOM", 0, 18)

-- une section : titre, texte de la valeur, curseur, boutons -/+ et « Remettre à 0 »
local function Section(reglage, nom, haut, plusClair, plusSombre, Texte)
    local entete = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    entete:SetPoint("TOP", 0, haut)
    entete:SetText(nom)

    local valeur = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    valeur:SetPoint("TOP", entete, "BOTTOM", 0, -4)

    local nomSlider = "WaystoneHDSlider" .. reglage.cvar
    local slider = CreateFrame("Slider", nomSlider, f, "OptionsSliderTemplate")
    slider:SetWidth(220)
    slider:SetPoint("TOP", valeur, "BOTTOM", -40, -10)
    slider:SetMinMaxValues(-100, 100)
    slider:SetValueStep(1)
    _G[nomSlider .. "Low"]:SetText(plusClair)
    _G[nomSlider .. "High"]:SetText(plusSombre)
    _G[nomSlider .. "Text"]:SetText("")

    local remplir = false
    slider:SetScript("OnValueChanged", function(_, v)
        if remplir then return end
        v = math.floor(v + 0.5)
        if v < -100 then v = -100 elseif v > 100 then v = 100 end
        reglage.Base()[Zone()] = v
        valeur:SetText(Texte(v))
    end)

    local function Petit(texte, delta, point, rel, x)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(26, 20)
        b:SetText(texte)
        b:SetPoint(point, slider, rel, x, 0)
        b:SetScript("OnClick", function() slider:SetValue(math.floor(slider:GetValue() + 0.5) + delta) end)
        return b
    end
    Petit("-", -1, "RIGHT", "LEFT", -8)
    local plus = Petit("+", 1, "LEFT", "RIGHT", 8)

    local zero = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    zero:SetSize(70, 20)
    zero:SetPoint("LEFT", plus, "RIGHT", 8, 0)
    zero:SetText("À 0")
    zero:SetScript("OnClick", function() slider:SetValue(0) end)

    return function()
        local v = reglage.Cible()
        valeur:SetText(Texte(v))
        remplir = true
        slider:SetValue(v)
        remplir = false
    end
end

local RafraichirOmbres = Section(ombres, "Ombres", -64, "plus claires", "plus sombres", function(v)
    if v > 0 then return string.format("|cffff9f40+%d %%|r  ombres plus sombres", v) end
    if v < 0 then return string.format("|cff80d0ff%d %%|r  ombres plus claires", v) end
    return "|cffffffff0 %|r  ombres de Ma version"
end)

local RafraichirBancs = Section(bancs, "Brume Lumenveil (bancs)", -160, "plus claire", "plus sombre", function(v)
    if v > 0 then return string.format("|cffff9f40+%d %%|r  bancs plus sombres", v) end
    if v < 0 then return string.format("|cff80d0ff%d %%|r  bancs plus clairs", v) end
    return "|cffffffff0 %|r  bancs tels quels"
end)

local function Rafraichir()
    zone:SetText(Zone())
    RafraichirOmbres()
    RafraichirBancs()
    local ok, r = pcall(GetCVar, "hdRendu")
    if ok and r == "1" then
        note:SetText("Réglages gardés pour cette zone. Le brouillard For Ever ne change pas.")
    else
        note:SetText("|cffff6060Actif seulement en rendu For Ever exact (hdRendu 1).|r")
    end
end
f:SetScript("OnShow", Rafraichir)

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
ev:SetScript("OnEvent", function()
    ombres.Base()
    bancs.Base()
    if f:IsShown() then Rafraichir() end
end)

SLASH_WAYSTONEHDOMBRE1 = "/ombre"
SlashCmdList["WAYSTONEHDOMBRE"] = function()
    if f:IsShown() then f:Hide() else f:Show() end
end
