--[[ Tirage.lua : le tirage d'une photo, sans fenêtre (Tirer.lua pour la fenêtre et la boucle). ]]
local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'
local LrTasks = import 'LrTasks'

local Reglages = require 'Reglages'
local Spektra = require 'Spektra'

local Tirage = { TITRE = 'SpektraLR' }

-- SpektraLab nomme l'export d'après la recette ; les recettes de la 2.5 ne gardent que le nom du RAW. On y ajoute le
-- film et le papier, comme avant (<nom>_<film>_<papier>.tif). Un nom déjà composé par une recette est laissé tel quel.
function Tirage.nommer(fichier, brut, developpement)
  local origine = LrPathUtils.removeExtension(LrPathUtils.leafName(brut))
  local ecrit = LrPathUtils.removeExtension(LrPathUtils.leafName(fichier))
  local suffixe = ecrit:sub(1, #origine) == origine and ecrit:sub(#origine + 1)
  if suffixe ~= '' and not (suffixe and suffixe:match('^%-%d+$')) then return fichier end
  local nom = origine .. '_' .. developpement.film
  if type(developpement.paper) == 'string' then nom = nom .. '_' .. developpement.paper end
  local dossier, extension = LrPathUtils.parent(fichier), '.' .. LrPathUtils.extension(fichier)
  local cible, n = LrPathUtils.child(dossier, nom .. extension), 1
  while LrFileUtils.exists(cible) do
    n = n + 1
    cible = LrPathUtils.child(dossier, nom .. '-' .. n .. extension)
  end
  if LrFileUtils.move(fichier, cible) then return cible end
  return fichier
end

-- Une photo : la retrouver dans SpektraLab, la régler, exporter, puis importer en pile. Renvoie le fichier écrit, ou
-- nil et l'erreur. `choix.source` : le catalogue SpektraLab, ouvert ici s'il n'est pas donné.
function Tirage.tirer(catalogue, photo, choix)
  local chemin = photo:getRawMetadata('path')
  local source, erreur = choix.source, nil
  if not source then
    source, erreur = Spektra.bibliotheque()
    if not source then return nil, erreur end
  end
  local image, erreurImage = Spektra.image(source, chemin)
  if not image then return nil, erreurImage end

  -- Un négatif jamais ouvert dans SpektraLab part toujours de nos réglages neutres.
  local repartir = choix.repartirDeZero
  if not repartir then
    local etat, erreurEtat = Spektra.appeler('get_develop', { image = image })
    if not etat then return nil, erreurEtat end
    repartir = etat.has_frame == false
  end

  local dev = choix.reprendreLR and photo:getDevelopSettings() or nil
  local developpement
  for _, appel in ipairs(Reglages.appels(choix, dev, repartir)) do
    appel[2].image = image
    local resultat, erreurAppel = Spektra.appeler(appel[1], appel[2])
    if not resultat then return nil, erreurAppel end
    if appel[1] == 'set_develop' then developpement = resultat end
  end

  local fichier, erreurExport = Spektra.exporter(image, choix.recette, LrPathUtils.parent(chemin))
  if not fichier then return nil, erreurExport end
  fichier = Tirage.nommer(fichier, chemin, developpement)
  if not catalogue:findPhotoByPath(fichier) then
    local importe, erreurImport = LrTasks.pcall(function()
      catalogue:withWriteAccessDo(Tirage.TITRE, function() catalogue:addPhoto(fichier, photo, 'above') end)
    end)
    if not importe then return nil, 'Écrit mais pas importé (' .. fichier .. ') : ' .. tostring(erreurImport) end
  end
  return fichier
end

return Tirage
