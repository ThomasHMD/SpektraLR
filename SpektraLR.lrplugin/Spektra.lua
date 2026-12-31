--[[ Spektra.lua : appelle la commande de SpektraLab 2.5 (`spektralab <outil> '<json>'`) et lit sa réponse.

Chaque appel est exécuté par l'application elle-même (ouverte masquée si elle ne tourne pas), sur sa bibliothèque : on
importe donc le RAW dans un catalogue SpektraLab à nous, puis on le désigne par l'identifiant que rend la
bibliothèque. La réponse est un objet JSON { ok, result } ou { ok, refused, error } ; code de sortie 0 = fait,
1 = échec, 2 = refusé (accès coupé dans SpektraLab ▸ Réglages ▸ Général ▸ Agents, valeur hors plage).
Sources : AgentClient.swift, AgentTools.swift, AgentExecutor.swift du dépôt JamesQiu2005/SpektraLab (2.5.1).
]]
local LrFileUtils = import 'LrFileUtils'
local LrPathUtils = import 'LrPathUtils'
local LrPrefs = import 'LrPrefs'
local LrTasks = import 'LrTasks'

local Json = require 'Json'

local Spektra = {}

local EXECUTABLE = '/Applications/SpektraLab.app/Contents/MacOS/SpektraLab'
local TROP_ANCIEN = 'SpektraLR demande SpektraLab 2.5 ou plus récent.'

local function maison(chemin)
  return LrPathUtils.child(LrPathUtils.getStandardFilePath('home'), chemin)
end

-- Le script `~/.local/bin/spektralab` (posé par SpektraLab 1.x, il marche toujours) s'il est là, sinon l'exécutable de
-- l'application : SpektraLab 2.5 n'installe plus de commande.
function Spektra.commandeParDefaut()
  local script = maison('.local/bin/spektralab')
  if LrFileUtils.exists(script) then return script end
  return EXECUTABLE
end

function Spektra.commande()
  local p = LrPrefs.prefsForPlugin().commande
  if p and p ~= '' then return p end
  return Spektra.commandeParDefaut()
end

local function guillemets(s)
  return "'" .. (tostring(s):gsub("'", "'\\''")) .. "'"
end

local compteur = 0
local function fichierTemporaire(suffixe)
  compteur = compteur + 1
  return LrPathUtils.child(LrPathUtils.getStandardFilePath('temp'),
    string.format('spektralr-%d-%d%s', os.time(), compteur, suffixe))
end

local function lireEtEffacer(chemin)
  if not LrFileUtils.exists(chemin) then return '' end
  local texte = LrFileUtils.readFile(chemin) or ''
  LrFileUtils.delete(chemin)
  return texte
end

-- Sur Mac, LrTasks.execute rend le statut de wait() : le code de sortie × 256.
local function executer(ligne)
  local code = LrTasks.execute(ligne)
  if code and code > 255 then code = math.floor(code / 256) end
  return code
end

-- Lance `spektralab <mot> [<json>]`. Renvoie le JSON décodé (ou nil), le code de sortie et la fin de stderr.
local function lancer(mot, json)
  local commande = Spektra.commande()
  if not LrFileUtils.exists(commande) then
    return nil, nil, 'Commande SpektraLab introuvable : ' .. commande .. '\n' .. TROP_ANCIEN
  end
  local sortie, journal = fichierTemporaire('.json'), fichierTemporaire('.log')
  local morceaux = { guillemets(commande) }
  -- L'exécutable de l'application attend `cli` devant ; le script le met déjà.
  if commande:match('/Contents/MacOS/SpektraLab$') then morceaux[#morceaux + 1] = 'cli' end
  morceaux[#morceaux + 1] = guillemets(mot)
  if json then morceaux[#morceaux + 1] = guillemets(json) end
  local code = executer(table.concat(morceaux, ' ') .. ' >' .. guillemets(sortie) .. ' 2>' .. guillemets(journal))
  local texte, erreurs = lireEtEffacer(sortie), lireEtEffacer(journal)
  local lu, reponse = pcall(Json.decode, texte)
  if not lu or type(reponse) ~= 'table' then reponse = nil end
  return reponse, code, erreurs:sub(-600)
end

-- Appelle un outil de SpektraLab. Renvoie son "result", ou nil et un message d'erreur.
function Spektra.appeler(outil, arguments)
  local reponse, code, erreurs = lancer(outil, arguments and Json.encode(arguments))
  if not reponse then
    if not code then return nil, erreurs end
    return nil, string.format('Réponse illisible de SpektraLab (code %s).\n%s', tostring(code), erreurs)
  end
  if code ~= 0 or reponse.ok ~= true then
    local erreur = tostring(reponse.error or ('SpektraLab a échoué (code ' .. tostring(code) .. ').'))
    if erreur:find('Agent access is off', 1, true) then
      erreur = 'L\'accès des agents est coupé : SpektraLab ▸ Réglages ▸ Général ▸ Agents, '
        .. '« Allow agents to use SpektraLab ».'
    end
    return nil, erreur
  end
  return reponse.result
end

-- `tools` répond sans ouvrir l'application : la liste des outils avec leur schéma. Vrai si la commande est celle de
-- SpektraLab 2.5 ou plus (le champ `grain_softness_um` est apparu en 2.5.0), sinon nil et le message.
function Spektra.verifierVersion()
  local outils, code, erreurs = lancer('tools')
  for _, outil in ipairs(outils or {}) do
    local proprietes = outil.name == 'set_develop' and outil.inputSchema and outil.inputSchema.properties
    if proprietes and proprietes.grain_softness_um then return true end
  end
  if not code then return nil, erreurs end
  return nil, TROP_ANCIEN .. '\nCommande : ' .. Spektra.commande()
end

-- Le catalogue SpektraLab du module : des références vers les RAW, rien n'est copié. Une ligne par RAW tiré (un
-- nouveau tirage du même RAW n'en ajoute pas). Renvoie l'identifiant de la source, ou nil et l'erreur.
function Spektra.bibliotheque()
  local dossier = maison('Library/Application Support/SpektraLR')
  local catalogue = LrPathUtils.child(dossier, 'SpektraLR.spkcatalog')
  local resultat, erreur
  if LrFileUtils.exists(catalogue) then
    resultat, erreur = Spektra.appeler('open_source', { path = catalogue })
  else
    LrFileUtils.createAllDirectories(dossier)
    resultat, erreur = Spektra.appeler('create_catalog', { name = 'SpektraLR', folder = dossier })
  end
  if not resultat then return nil, erreur end
  return resultat.source.id
end

-- Vrai si les deux chemins désignent le même fichier. SpektraLab les rend avec les accents décomposés, et sans
-- `/private` devant : la comparaison des textes ne suffit pas.
local function memeFichier(a, b)
  return a == b or executer('/bin/test ' .. guillemets(a) .. ' -ef ' .. guillemets(b)) == 0
end

-- L'identifiant du RAW `chemin` dans la source (importé au besoin), ou nil et l'erreur.
function Spektra.image(source, chemin)
  local ajoute, erreur = Spektra.appeler('import_images', { paths = { chemin }, source = source, mode = 'reference' })
  if not ajoute then return nil, erreur end
  -- "text" filtre sur le nom : on n'en garde que le plus long morceau sans accent.
  local motif = ''
  for morceau in LrPathUtils.leafName(chemin):gmatch('[\32-\126]+') do
    if #morceau > #motif then motif = morceau end
  end
  local debut = 0
  repeat
    local page, erreurListe = Spektra.appeler('list_images',
      { source = source, text = motif ~= '' and motif or nil, offset = debut, limit = 500 })
    if not page then return nil, erreurListe end
    for _, image in ipairs(page.images) do
      if memeFichier(image.path, chemin) then return image.id end
    end
    debut = debut + 500
  until debut >= page.total
  return nil, 'Introuvable dans le catalogue SpektraLR de SpektraLab (à sa corbeille ?) : ' .. chemin
end

-- Exporte avec une recette de SpektraLab dans `dossier` ; renvoie le fichier écrit, ou nil et l'erreur.
function Spektra.exporter(image, recette, dossier)
  local resultat, erreur = Spektra.appeler('export_images',
    { images = { image }, recipe = recette ~= '' and recette or nil, folder = dossier })
  if not resultat then return nil, erreur end
  local photo = resultat.pictures and resultat.pictures[1]
  if not photo or photo.state ~= 'saved' then
    return nil, 'SpektraLab n\'a écrit aucun fichier. ' .. tostring(photo and photo.problem or '')
  end
  return photo.file
end

return Spektra
