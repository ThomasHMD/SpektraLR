--[[ Reglages.lua : les réglages envoyés à SpektraLab, d'après les choix de la fenêtre et ceux de Lightroom pour la
photo.

Sans appel au SDK, pour être testé hors de Lightroom (tests/test_hors_lr.lua). Les noms et les bornes viennent des
outils set_develop, set_decode, set_edit et set_geometry de SpektraLab 2.5 (`spektralab tools`, AgentTools.swift) :
  film, paper, film_frame, halation_active, halation_amount (0 à 4 × le halo du film), grain_active, grain_amount
  (0 à 2 × le grain du film), film_exposure_ev (-8 à +8 IL, ajoutés à la mesure) ; en décodage, white_balance,
  temperature (2000 à 10000 K), tint (-150 à +150, la même échelle que Lightroom).
]]
local Reglages = {}

Reglages.HALO = { min = 0, max = 4 }
Reglages.GRAIN = { min = 0, max = 2 }
-- Les formats de négatif que SpektraLab offre pour tout film.
Reglages.FORMATS = { '8mm', '110', 'APS', '135', '120', '4x5', '5x7', '8x10' }

local function borne(v, min, max)
  return math.max(min, math.min(max, v))
end

-- Un film inversible (diapositive) est scanné, pas tiré : SpektraLab refuse alors un papier.
-- `list_stocks` le marque "positive": true (Provia, Velvia, Ektachrome, Kodachrome…).
function Reglages.estDiapo(stock)
  return stock.positive == true
end

-- Un film noir et blanc ne se tire que sur un papier noir et blanc, un film couleur que sur un papier couleur.
function Reglages.papierConvient(film, papier)
  return Reglages.estDiapo(film) or (film.monochrome == true) == (papier.monochrome == true)
end

-- L'état d'un négatif neuf tel que SpektraLR le veut : celui que donnait SpektraLab 1.3.4. La 2.5 a changé deux
-- valeurs par défaut, reprises ici : la mesure d'exposition (désormais coupée) et la correction d'objectif
-- (désormais active, voir `appels`).
local function neutre()
  return {
    applies_film = true, auto_exposure = true, auto_exposure_method = 'balanced', film_exposure_ev = 0,
    grain_softness_um = 0, grain_layered = true, scatter_amount = 1, antihalation_removed = false,
    couplers_active = true, couplers_amount = 1, glare_active = true, glare_amount = 1,
    print_brightness_stops = 0, y_filter_shift = 0, m_filter_shift = 0, preflash_exposure = 0, print_effects = true,
    edr = false, hdr = false,
  }
end

--[[ choix :
  film, papier (nil ou vide = celui que conseille le film), format, diapo,
  halo, haloForce, grain, grainForce, reprendreLR
dev : photo:getDevelopSettings(), ou nil
repartir : repartir des réglages par défaut (retouches de SpektraLab oubliées)
Renvoie les appels à faire dans l'ordre, { outil, arguments sans "image" }. ]]
function Reglages.appels(choix, dev, repartir)
  local developpement = repartir and neutre() or {}
  developpement.film = choix.film
  developpement.halation_active = choix.halo == true
  developpement.grain_active = choix.grain == true
  if choix.halo and tonumber(choix.haloForce) then
    developpement.halation_amount = borne(tonumber(choix.haloForce), Reglages.HALO.min, Reglages.HALO.max)
  end
  if choix.grain and tonumber(choix.grainForce) then
    developpement.grain_amount = borne(tonumber(choix.grainForce), Reglages.GRAIN.min, Reglages.GRAIN.max)
  end
  if choix.format and choix.format ~= '' then developpement.film_frame = choix.format end
  if not choix.diapo and choix.papier and choix.papier ~= '' then developpement.paper = choix.papier end

  local decodage = repartir and { reset = true, lens_correction = false } or {}
  if choix.reprendreLR and dev then
    -- L'exposition de Lightroom devient celle du film à la prise de vue (le tirage suit, comme au labo).
    developpement.film_exposure_ev = borne(tonumber(dev.Exposure2012) or 0, -8, 8)
    if dev.WhiteBalance == 'As Shot' or not tonumber(dev.Temperature) then
      decodage.white_balance = 'As Shot'
      decodage.tint_as_shot = true
    else
      decodage.temperature = borne(tonumber(dev.Temperature), 2000, 10000)
      decodage.tint = borne(tonumber(dev.Tint) or 0, -150, 150)
    end
  end

  local appels = {}
  if repartir then
    appels = {
      { 'set_edit', { reset = true } },
      { 'set_geometry', { target = 'print', reset = true } },
      { 'set_geometry', { target = 'develop', reset = true } },
    }
  end
  if next(decodage) then appels[#appels + 1] = { 'set_decode', decodage } end
  appels[#appels + 1] = { 'set_develop', developpement }
  return appels
end

return Reglages
