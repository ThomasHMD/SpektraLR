-- Contrôles hors de Lightroom : Json et Reglages (sans SDK). Lancer : lua tests/test_hors_lr.lua
package.path = arg[0]:gsub('[^/]*$', '') .. '../SpektraLR.lrplugin/?.lua;' .. package.path

local Json = require 'Json'
local Reglages = require 'Reglages'

local n = 0
local function verifie(condition, message)
  n = n + 1
  if not condition then error('ÉCHEC : ' .. message, 2) end
end

-- Json : une réponse de la CLI, imprimée « pretty » comme le fait SpektraLab
local r = Json.decode([[
{
  "files" : [
    "\/Photos\/Été 2026\/DSC_0001.tif"
  ],
  "n" : -1.5e2,
  "nul" : null,
  "ok" : true,
  "u" : "é😀"
}
]])
verifie(r.ok == true, 'booléen')
verifie(r.files[1] == '/Photos/Été 2026/DSC_0001.tif', 'chaîne UTF-8 et \\/')
verifie(r.n == -150, 'nombre en notation exponentielle')
verifie(r.u == 'é😀', 'échappements \\u et paire de substitution')
verifie(r.nul == Json.null, 'null')
verifie(#Json.decode('[]') == 0 and next(Json.decode('{}')) == nil, 'conteneurs vides')
verifie(not pcall(Json.decode, '{"a":1,}'), 'virgule finale refusée')
verifie(not pcall(Json.decode, '{"a":1} x'), 'texte après la valeur refusé')
verifie(not pcall(Json.decode, ''), 'texte vide refusé')

local e = Json.encode { image = 'a/b', halation_amount = 1.25, halation_active = true }
verifie(e == '{"halation_active":true,"halation_amount":1.25,"image":"a/b"}', 'encodage trié : ' .. e)
verifie(Json.decode(Json.encode { s = 'a"b\\c\n\1' }).s == 'a"b\\c\n\1', 'aller-retour des échappements')
verifie(Json.encode { 1, 2, 3 } == '[1,2,3]', 'tableau')

-- Reglages : les arguments des outils de SpektraLab 2.5
local base = { film = 'kodak_portra_400', papier = 'kodak_portra_endura', format = '135', halo = true,
  haloForce = 1.5, grain = false, grainForce = 2 }

local function lire(appels)
  local t = { ordre = {} }
  for _, a in ipairs(appels) do
    t.ordre[#t.ordre + 1] = a[1]
    t[a[1]] = a[2]
  end
  t.ordre = table.concat(t.ordre, ' ')
  return t
end

local r = lire(Reglages.appels(base, nil, false))
verifie(r.ordre == 'set_develop', 'sans remise à zéro ni réglages Lightroom : un seul appel, ' .. r.ordre)
local d = r.set_develop
verifie(d.film == 'kodak_portra_400' and d.paper == 'kodak_portra_endura' and d.film_frame == '135',
  'film, papier, format')
verifie(d.halation_active == true and d.halation_amount == 1.5, 'halo actif et sa force')
verifie(d.grain_active == false and d.grain_amount == nil, 'grain coupé : pas de force envoyée')
verifie(d.film_exposure_ev == nil and d.auto_exposure == nil and d.glare_amount == nil,
  'sans remise à zéro : les retouches de SpektraLab restent')

local sansEffet = lire(Reglages.appels({ film = 'x', halo = false, grain = false, papier = '' }, nil, false))
verifie(sansEffet.set_develop.halation_active == false and sansEffet.set_develop.grain_active == false,
  'halo et grain coupés')
verifie(sansEffet.set_develop.paper == nil, 'papier vide : celui du film, rien d\'envoyé')

local diapo = lire(Reglages.appels({ film = 'fujifilm_velvia_100', papier = 'kodak_2383', diapo = true }, nil, false))
verifie(diapo.set_develop.paper == nil, 'diapositive : pas de papier')

r = lire(Reglages.appels(base, nil, true))
verifie(r.ordre == 'set_edit set_geometry set_geometry set_decode set_develop', 'remise à zéro : ' .. r.ordre)
verifie(r.set_edit.reset == true and r.set_decode.reset == true, 'retouches et balance remises à zéro')
verifie(r.set_decode.lens_correction == false, 'correction d\'objectif coupée, comme en 1.3.4')
d = r.set_develop
verifie(d.auto_exposure == true and d.auto_exposure_method == 'balanced', 'mesure d\'exposition, comme en 1.3.4')
verifie(d.film_exposure_ev == 0 and d.couplers_amount == 1 and d.glare_amount == 1 and d.scatter_amount == 1
  and d.edr == false and d.hdr == false and d.applies_film == true, 'valeurs neutres')

local lr = { reprendreLR = true }
for k, v in pairs(base) do lr[k] = v end
r = lire(Reglages.appels(lr, { Exposure2012 = 0.7, WhiteBalance = 'Custom', Temperature = 4300, Tint = 12 }, false))
verifie(r.ordre == 'set_decode set_develop', 'décodage puis développement : ' .. r.ordre)
verifie(r.set_develop.film_exposure_ev == 0.7, 'exposition reprise')
verifie(r.set_decode.temperature == 4300 and r.set_decode.tint == 12 and r.set_decode.white_balance == nil
  and r.set_decode.reset == nil, 'balance reprise')

r = lire(Reglages.appels(lr, { Exposure2012 = 10, WhiteBalance = 'Custom', Temperature = 50000, Tint = -200 }, false))
verifie(r.set_develop.film_exposure_ev == 8 and r.set_decode.temperature == 10000 and r.set_decode.tint == -150,
  'bornes hautes')
r = lire(Reglages.appels(lr, { Exposure2012 = -10, WhiteBalance = 'Custom', Temperature = 100, Tint = 200 }, false))
verifie(r.set_develop.film_exposure_ev == -8 and r.set_decode.temperature == 2000 and r.set_decode.tint == 150,
  'bornes basses')
r = lire(Reglages.appels({ film = 'x', halo = true, haloForce = 9, grain = true, grainForce = -1 }, nil, false))
verifie(r.set_develop.halation_amount == 4 and r.set_develop.grain_amount == 0, 'bornes du halo et du grain')

r = lire(Reglages.appels(lr, { Exposure2012 = 0, WhiteBalance = 'As Shot', Temperature = 5200, Tint = 3 }, false))
verifie(r.set_decode.white_balance == 'As Shot' and r.set_decode.tint_as_shot == true
  and r.set_decode.temperature == nil and r.set_decode.tint == nil, 'balance telle quelle')

verifie(Reglages.estDiapo { positive = true } and not Reglages.estDiapo { positive = false }, 'détection diapositive')
local couleur, nb = { monochrome = false }, { monochrome = true }
verifie(Reglages.papierConvient(couleur, couleur) and Reglages.papierConvient(nb, nb), 'papiers qui conviennent')
verifie(not Reglages.papierConvient(nb, couleur) and not Reglages.papierConvient(couleur, nb), 'papiers refusés')

print(n .. ' contrôles OK')
