--[[ PluginInfo.lua : réglage du module dans Fichier ▸ Gestionnaire de modules externes. ]]
local LrPrefs = import 'LrPrefs'
local LrView = import 'LrView'

local Spektra = require 'Spektra'

return {
  sectionsForTopOfDialog = function(f)
    local prefs = LrPrefs.prefsForPlugin()
    return {
      {
        title = 'SpektraLab',
        f:row {
          f:static_text { title = 'Commande :' },
          f:edit_field { value = LrView.bind { key = 'commande', bind_to_object = prefs }, width_in_chars = 50 },
        },
        f:static_text {
          title = 'Vide = ' .. Spektra.commandeParDefaut()
            .. ' (SpektraLab 2.5 ou plus ; activer l\'accès dans ses Réglages ▸ Général ▸ Agents).',
          width_in_chars = 70, height_in_lines = 2,
        },
      },
    }
  end,
}
