--[[ Essai de bout en bout hors de Lightroom : Tirer.lua tourne sur un SDK simulé (sdk_simule.lua), avec la vraie
commande de SpektraLab 2.5, sur la COPIE d'un RAW (le tirage s'écrit à côté d'elle), puis les réglages sont relus par
`get_develop`.

  lua tests/test_avec_cli.lua <copie d'un RAW> [film] [sans-effets] [garder] [temperature=4300] [tint=12]

La fenêtre est validée telle quelle (choix par défaut, sauf ce qui est donné) ; l'import au catalogue est relevé.
SpektraLab doit avoir l'accès des agents activé. CFFIXED_USER_HOME, s'il est posé, isole la bibliothèque de l'essai
(le catalogue SpektraLR va alors dans ce faux dossier personnel).
]]
local dossierTests = arg[0]:gsub('[^/]*$', '')
package.path = dossierTests .. '?.lua;' .. dossierTests .. '../SpektraLR.lrplugin/?.lua;' .. package.path

local brut = arg[1]
assert(brut and io.open(brut), 'usage : lua tests/test_avec_cli.lua <copie d\'un RAW> [film] [options]')
local fenetre = {}
local developpement = { Exposure2012 = 0.3, WhiteBalance = 'As Shot', Temperature = 5100, Tint = 2 }
for i = 2, #arg do
  local cle, valeur = arg[i]:match('^(%a+)=(.+)$')
  if arg[i] == 'sans-effets' then
    fenetre.halo, fenetre.grain = false, false
  elseif arg[i] == 'garder' then
    fenetre.repartirDeZero = false  -- sans repartir des réglages par défaut
  elseif cle == 'temperature' or cle == 'tint' then
    developpement.WhiteBalance = 'Custom'
    developpement[cle == 'tint' and 'Tint' or 'Temperature'] = tonumber(valeur)
  else
    fenetre.film = arg[i]
  end
end

local releve = require('sdk_simule') {
  brut = brut, fenetre = fenetre, developpement = developpement,
  maison = os.getenv('CFFIXED_USER_HOME') or os.getenv('HOME'), temp = brut:gsub('/[^/]*$', ''),
  execute = function(ligne) local _, _, code = os.execute(ligne) return code or 1 end,
}

dofile(dossierTests .. '../SpektraLR.lrplugin/Tirer.lua')

for _, m in ipairs(releve.messages) do print('message : ' .. m) end
local choix = assert(releve.choix, 'la fenêtre ne s\'est pas ouverte')
print('choix : ' .. choix.film .. ' / papier « ' .. choix.papier .. ' » / ' .. choix.format .. ' / ' .. choix.recette)
local a = releve.ajouts[1]
assert(a, 'aucun import au catalogue')
assert(io.open(a[1]), 'le fichier importé n\'existe pas : ' .. a[1])
assert(a[2] and a[3] == 'above', 'pas empilé au-dessus de l\'original')
print('importé et empilé : ' .. a[1])

-- Relecture : ce que SpektraLab a réellement gardé
local Spektra = require 'Spektra'
local Json = require 'Json'
local source = assert(Spektra.bibliotheque())
local image = assert(Spektra.image(source, brut))
local etat = assert(Spektra.appeler('get_develop', { image = image }))
local d, dec = etat.develop, etat.decode
local lu = {
  film = etat.film, paper = etat.paper, film_exposure_ev = etat.film_exposure_ev,
  halation_active = d.halation_active, halation_amount = d.halation_amount,
  grain_active = d.grain_active, grain_amount = d.grain_amount, auto_exposure = d.auto_exposure,
  film_frame = d.film_frame, white_balance = dec.white_balance, temperature = dec.temperature, tint = dec.tint,
  lens_correction = dec.lens_correction,
}
print('relu : ' .. Json.encode(lu))
assert(etat.film == choix.film, 'film non pris')
assert(math.abs(etat.film_exposure_ev - 0.3) < 1e-6, 'exposition non prise')
assert(d.halation_active == choix.halo and d.grain_active == choix.grain, 'halo ou grain non pris')
assert(d.auto_exposure == true and dec.lens_correction == false, 'mesure ou correction d\'objectif')
if developpement.WhiteBalance == 'Custom' then
  assert(dec.white_balance == 'Custom' and math.abs(dec.temperature - developpement.Temperature) < 1
    and math.abs(dec.tint - developpement.Tint) < 0.1, 'balance des blancs non prise')
else
  assert(dec.white_balance == 'As Shot', 'balance « telle quelle » non prise')
end
