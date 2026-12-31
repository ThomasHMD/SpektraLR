--[[ sdk_simule.lua : le strict nécessaire du SDK Lightroom pour dérouler Tirer.lua hors de Lightroom.
Sert à test_simule.lua (réponses de SpektraLab simulées) et à test_avec_cli.lua (vraie commande).

  local releve = require('sdk_simule')(o)
o : brut (chemin du RAW), execute (ligne de commande -> code de sortie), maison, temp, developpement (réglages
Lightroom de la photo), fenetre (valeurs forcées dans la fenêtre), prefs (préférences du module).
Le relevé rend les imports au catalogue, les messages et les valeurs validées de la fenêtre.
]]
return function(o)
  local releve = { ajouts = {}, messages = {} }
  local function q(s) return "'" .. (s:gsub("'", "'\\''")) .. "'" end
  local function parent(p) return (p:gsub('/[^/]*$', '')) end
  local function reussi(ligne) local _, _, code = os.execute(ligne) return code == 0 end
  local prefs = o.prefs or {}

  local SDK = {
    LrTasks = {
      -- Comme Lightroom sur Mac : le statut de wait(), soit le code de sortie × 256.
      execute = function(ligne) return o.execute(ligne) * 256 end,
      pcall = pcall,
    },
    LrFileUtils = {
      exists = function(p) return reussi('/bin/test -e ' .. q(p)) end,
      readFile = function(p) local f = assert(io.open(p)) local t = f:read('*a') f:close() return t end,
      delete = function(p) os.remove(p) end,
      move = function(a, b) return (os.rename(a, b)) == true end,
      createAllDirectories = function(p) assert(reussi('/bin/mkdir -p ' .. q(p))) end,
    },
    LrPathUtils = {
      child = function(d, n) return d .. '/' .. n end,
      parent = parent,
      leafName = function(p) return p:match('[^/]*$') end,
      removeExtension = function(p) return (p:gsub('%.[^./]*$', '')) end,
      extension = function(p) return p:match('%.([^./]*)$') or '' end,
      getStandardFilePath = function(quoi) return quoi == 'home' and o.maison or o.temp end,
    },
    LrPrefs = { prefsForPlugin = function() return prefs end },
    LrBinding = { makePropertyTable = function() return {} end },
    LrView = {
      osFactory = function()
        return setmetatable({}, { __index = function() return function(_, args) return args or {} end end })
      end,
      bind = function(k) return { bind = k } end,
      share = function(k) return k end,
    },
    LrDialogs = {
      presentModalDialog = function(t)
        local p = t.contents.bind_to_object
        for k, v in pairs(o.fenetre or {}) do p[k] = v end
        releve.choix = {}
        for k, v in pairs(p) do releve.choix[k] = v end
        return 'ok'
      end,
      message = function(m, info) releve.messages[#releve.messages + 1] = m .. ' / ' .. tostring(info) end,
      showBezel = function(m) releve.messages[#releve.messages + 1] = m end,
      attachErrorDialogToFunctionContext = function() end,
    },
    LrFunctionContext = { postAsyncTaskWithContext = function(_, f) f({}) end },
    LrProgressScope = function()
      return { isCanceled = function() return false end, setCaption = function() end,
        setPortionComplete = function() end, done = function() end }
    end,
    LrApplication = {
      activeCatalog = function()
        local photo = {
          getRawMetadata = function(_, cle) return ({ path = o.brut, fileFormat = 'RAW' })[cle] end,
          getFormattedMetadata = function() return o.brut:match('[^/]*$') end,
          getDevelopSettings = function() return o.developpement end,
        }
        return {
          getTargetPhotos = function() return { photo } end,
          findPhotoByPath = function() return nil end,
          withWriteAccessDo = function(_, _, f) f() end,
          addPhoto = function(_, chemin, pile, position)
            releve.ajouts[#releve.ajouts + 1] = { chemin, pile == photo, position }
          end,
        }
      end,
    },
  }
  _G.import = function(nom) return assert(SDK[nom], 'SDK simulé : ' .. nom .. ' manque') end
  for _, m in ipairs { 'Spektra', 'Tirage', 'Reglages', 'Json' } do package.loaded[m] = nil end
  return releve
end
