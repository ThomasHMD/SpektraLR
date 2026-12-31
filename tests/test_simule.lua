--[[ Tirer.lua déroulé de bout en bout sans Lightroom ni SpektraLab : la commande est simulée, avec la forme des
réponses de SpektraLab 2.5.1 (AgentClient.swift, AgentExecutor.swift). Lancer : lua tests/test_simule.lua
]]
local dossierTests = arg[0]:gsub('[^/]*$', '')
package.path = dossierTests .. '?.lua;' .. dossierTests .. '../SpektraLR.lrplugin/?.lua;' .. package.path

local n = 0
local function verifie(condition, message)
  n = n + 1
  if not condition then error('ÉCHEC : ' .. message, 2) end
end

local racine = os.tmpname() .. '-spektralr'
local dossier = racine .. '/Côte d\'Azur'
local function q(s) return "'" .. (s:gsub("'", "'\\''")) .. "'" end
assert(os.execute('/bin/mkdir -p ' .. q(dossier)))
local brut = dossier .. '/DSCF0001.RAF'
local function ecrire(chemin, texte) local f = assert(io.open(chemin, 'w')) f:write(texte) f:close() end
local function existe(chemin) local f = io.open(chemin) if f then f:close() return true end return false end
ecrire(brut, 'raw')
local commande = racine .. '/spektralab'
ecrire(commande, '')

-- Les mots d'une ligne de commande écrite par Spektra.lua (tous entre apostrophes), et le fichier de sortie.
local function mots(ligne)
  local liste = {}
  for m in ligne:gsub("'\\''", '\1'):gmatch("'([^']*)'") do liste[#liste + 1] = (m:gsub('\1', "'")) end
  local erreurs = table.remove(liste)
  local sortie = table.remove(liste)
  return liste, sortie, erreurs
end

local FILMS = {
  { id = 'kodak_portra_400', name = 'Kodak Portra 400', kind = 'colour negative', positive = false, monochrome = false },
  { id = 'fujifilm_velvia_100', name = 'Fujifilm Velvia 100', kind = 'slide (positive)', positive = true,
    monochrome = false },
}
local PAPIERS = {
  { id = 'kodak_portra_endura', name = 'Portra Endura', kind = 'colour paper', positive = false, monochrome = false },
  { id = 'ilford_multigrade_iv_rc', name = 'Multigrade', kind = 'b&w paper', positive = false, monochrome = true },
}

-- Lance Tirer.lua. s : version ancienne, accès coupé, has_frame, export en échec ; fenetre, developpement.
local function derouler(s)
  local Json -- relu après le SDK
  local appels, etat = {}, { film = 'kodak_portra_400' }
  local function repondre(outil, a)
    local Json = require 'Json'
    if outil == 'tools' then
      if s.ancien then return { ok = false, error = 'usage' }, 2 end
      return { { name = 'set_develop', inputSchema = { properties = { grain_softness_um = { type = 'number' } } } } }, 0
    end
    if s.coupe then
      return { ok = false, refused = true, error = 'Agent access is off: turn it on in Settings › General › Agents' }, 2
    end
    local resultat
    if outil == 'list_stocks' then resultat = { films = FILMS, papers = PAPIERS }
    elseif outil == 'list_recipes' then
      resultat = { recipes = { { name = 'JPEG · sRGB', format = 'JPEG' }, { name = 'TIFF 16-bit · ProPhoto', format = 'TIFF' } } }
    elseif outil == 'create_catalog' then
      assert(os.execute('/bin/mkdir -p ' .. q(a.folder .. '/' .. a.name .. '.spkcatalog')))
      resultat = { source = { id = 'SRC' } }
    elseif outil == 'open_source' then resultat = { source = { id = 'SRC' } }
    elseif outil == 'import_images' then resultat = { added = 1 }
    elseif outil == 'list_images' then
      -- un homonyme d'un autre dossier, puis le bon fichier sous une autre écriture du même chemin
      resultat = { total = 2, images = {
        { id = 'SRC/AUTRE', path = racine .. '/ailleurs/DSCF0001.RAF' },
        { id = 'SRC/BON', path = dossier .. '/./DSCF0001.RAF' } } }
    elseif outil == 'get_develop' then resultat = { has_frame = s.has_frame ~= false }
    elseif outil == 'set_develop' then
      etat.film = a.film
      local diapo = a.film == 'fujifilm_velvia_100'
      resultat = { film = a.film, paper = diapo and Json.null or a.paper or 'kodak_portra_endura', scanned = diapo }
    elseif outil == 'export_images' then
      if s.echecExport then
        resultat = { saved = 0, pictures = { { state = 'failed', problem = 'disque plein' } } }
      else
        local fichier, i = a.folder .. '/DSCF0001.tif', 1
        while existe(fichier) do i = i + 1 fichier = a.folder .. '/DSCF0001-' .. i .. '.tif' end
        ecrire(fichier, 'tif')
        resultat = { saved = 1, pictures = { { state = 'saved', file = fichier } } }
      end
    else resultat = {} end
    return { ok = true, result = resultat }, 0
  end

  local releve = require('sdk_simule') {
    brut = brut, maison = racine, temp = racine, prefs = { commande = commande },
    fenetre = s.fenetre, developpement = s.developpement,
    execute = function(ligne)
      if ligne:match('^/bin/test ') then local _, _, code = os.execute(ligne) return code end
      local liste, sortie = mots(ligne)
      assert(liste[1] == commande, 'commande inattendue : ' .. ligne)
      local Json = require 'Json'
      local outil, a = liste[2], liste[3] and Json.decode(liste[3])
      appels[#appels + 1] = { outil, a }
      local reponse, code = repondre(outil, a)
      ecrire(sortie, Json.encode(reponse))
      return code
    end,
  }
  dofile(dossierTests .. '../SpektraLR.lrplugin/Tirer.lua')
  local noms, par = {}, {}
  for _, a in ipairs(appels) do
    noms[#noms + 1] = a[1]
    par[a[1]] = a[2] or true
  end
  releve.noms, releve.par = table.concat(noms, ' '), par
  releve.message = table.concat(releve.messages, '\n')
  return releve
end

-- 1. Négatif couleur, premier tirage : catalogue créé, remise à zéro, export renommé, importé en pile
local r = derouler { developpement = { Exposure2012 = 0.5, WhiteBalance = 'As Shot' } }
verifie(r.noms == 'tools list_stocks list_recipes create_catalog import_images list_images set_edit set_geometry '
  .. 'set_geometry set_decode set_develop export_images', 'suite des appels : ' .. r.noms)
verifie(r.par.create_catalog.name == 'SpektraLR'
  and r.par.create_catalog.folder == racine .. '/Library/Application Support/SpektraLR', 'catalogue du module')
verifie(r.par.import_images.paths[1] == brut and r.par.import_images.mode == 'reference', 'RAW référencé, pas copié')
verifie(r.par.list_images.text == 'DSCF0001.RAF', 'filtre sur le nom')
verifie(r.par.set_develop.image == 'SRC/BON', 'le bon fichier, pas son homonyme')
verifie(r.par.export_images.images[1] == 'SRC/BON' and r.par.export_images.folder == dossier
  and r.par.export_images.recipe == 'TIFF 16-bit · ProPhoto', 'export à côté du RAW, recette TIFF')
local attendu = dossier .. '/DSCF0001_kodak_portra_400_kodak_portra_endura.tif'
verifie(r.ajouts[1] and r.ajouts[1][1] == attendu and r.ajouts[1][2] and r.ajouts[1][3] == 'above',
  'fichier renommé et empilé : ' .. tostring(r.ajouts[1] and r.ajouts[1][1]))
verifie(existe(attendu) and not existe(dossier .. '/DSCF0001.tif'), 'fichier sur le disque')
verifie(r.message:find('1 tirage(s) fait(s) sur 1 RAW', 1, true), 'bilan : ' .. r.message)

-- 2. Le même à nouveau : catalogue rouvert, pas d'écrasement
r = derouler { developpement = { WhiteBalance = 'As Shot' } }
verifie(r.noms:find('open_source', 1, true) and not r.noms:find('create_catalog', 1, true), 'catalogue rouvert')
verifie(r.ajouts[1][1] == dossier .. '/DSCF0001_kodak_portra_400_kodak_portra_endura-2.tif', 'second tirage en -2')

-- 3. Diapositive : pas de papier envoyé ni dans le nom, un DSCF0001.tif déjà là est laissé
ecrire(dossier .. '/DSCF0001.tif', 'à Thomas')
r = derouler { fenetre = { film = 'fujifilm_velvia_100' }, developpement = { WhiteBalance = 'As Shot' } }
verifie(r.par.set_develop.paper == nil, 'diapositive sans papier')
verifie(r.ajouts[1][1] == dossier .. '/DSCF0001_fujifilm_velvia_100.tif', 'nom sans papier : ' .. r.ajouts[1][1])
verifie(existe(dossier .. '/DSCF0001.tif') and io.open(dossier .. '/DSCF0001.tif'):read('*a') == 'à Thomas',
  'fichier déjà là intact')

-- 4. Sans « repartir des réglages par défaut » : un négatif déjà réglé garde ses retouches, un neuf est préparé
local garde = { repartirDeZero = false }
r = derouler { fenetre = garde, developpement = { WhiteBalance = 'As Shot' } }
verifie(r.noms:find('get_develop', 1, true) and not r.noms:find('set_edit', 1, true), 'retouches gardées : ' .. r.noms)
verifie(r.par.set_develop.auto_exposure == nil, 'aucune valeur neutre imposée')
r = derouler { fenetre = garde, has_frame = false, developpement = { WhiteBalance = 'As Shot' } }
verifie(r.noms:find('set_edit', 1, true) and r.par.set_develop.auto_exposure == true, 'négatif neuf préparé')

-- 5. Refus et échecs
r = derouler { ancien = true }
verifie(r.message:find('SpektraLab 2.5 ou plus récent', 1, true) and r.noms == 'tools', 'version trop ancienne')
r = derouler { coupe = true }
verifie(r.message:find('accès des agents est coupé', 1, true) and not r.ajouts[1], 'accès coupé : ' .. r.message)
r = derouler { fenetre = { papier = 'ilford_multigrade_iv_rc' } }
verifie(r.message:find('Ce papier ne tire pas ce film', 1, true) and not r.par.export_images, 'papier refusé')
r = derouler { echecExport = true, developpement = { WhiteBalance = 'As Shot' } }
verifie(r.message:find('disque plein', 1, true) and not r.ajouts[1], 'échec d\'export dit : ' .. r.message)

assert(os.execute('/bin/rm -rf ' .. q(racine)))
os.remove((racine:gsub('%-spektralr$', '')))
print(n .. ' contrôles OK')
