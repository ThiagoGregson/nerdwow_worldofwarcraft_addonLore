local _, addon = ...
local Options = {}
addon.BagOptions = Options

-- 0.53.0: a aba Bolsas da janela Bolsas e profissões substitui a bolsa do jogo (Integration/BagWindow.lua e BagsWindow.lua).
-- bagEnabled liga a troca (conta, não perfil); desligada, volta a bolsa padrão da Blizzard. As preferências de exibição
-- da aba moram nos perfis. bagGrid, bagMode e bagColumns eram da bolsa de pergaminho: continuam registrados (os perfis
-- salvos seguem válidos), sem linha no livro.
function Options.Register(registry)
    -- Capítulo só do addon: o último da parte "A interface" do índice (VIII), depois de Propriedades.
    registry.RegisterChapter({ id = "bag", order = 8, title = "Bolsa", description = "A bolsa do jogo e a janela Bolsas e profissões." })
    local function option(field, kind, title, spec, order, description, hidden)
        if field ~= "bagEnabled" then spec.profile = true end
        addon.Settings.Register(field, spec)
        if hidden then return end
        registry.RegisterOption("bag", { id = field, field = field, kind = kind, title = title, description = description,
            order = order, protected = true })
    end
    local function switch(field, title, order, description)
        option(field, "switch", title, { type = "boolean", default = true }, order, description)
    end
    switch("bagEnabled", "Substituir a bolsa do jogo", 1,
        "B, os botões de bolsa e as aberturas do jogo (vendedor, banco, correio e troca) abrem a aba Bolsas. Desligada, volta a bolsa padrão da Blizzard.")
    local modes, sorts = {}, {}
    for _, m in ipairs(addon.BagsModel.MODES) do modes[#modes + 1] = { value = m.key, text = m.name } end
    for _, s in ipairs(addon.BagsModel.SORTS) do sorts[#sorts + 1] = { value = s.key, text = s.name } end
    option("bagView", "select", "Exibição", { type = "string", default = "bag", values = modes }, 2,
        "Por bolsa, bolsa única, por categoria ou por expansão.")
    option("bagSort", "select", "Ordem", { type = "string", default = "pos", values = sorts }, 3,
        "Como estão (a posição do jogo) ou organizada só na exibição.")
    switch("bagEmpty", "Espaços vazios", 4, "Mostra os espaços livres na grade.")
    option("bagSlotSize", "slider", "Tamanho dos ícones (%)", { type = "number", default = 100, min = 80, max = 150, step = 10 }, 5)
    option("bagGrid", "select", "Grade", { type = "string", default = "single",
        values = {{ value = "single", text = "Única" }, { value = "categories", text = "Por categorias" }} }, nil, nil, true)
    option("bagMode", "select", "Bolsas equipadas", { type = "string", default = "grouped",
        values = {{ value = "grouped", text = "Agrupadas" }, { value = "tabs", text = "Individuais em abas" },
            { value = "sections", text = "Individuais em seções" }} }, nil, nil, true)
    option("bagColumns", "slider", "Limite de colunas", { type = "number", default = 10, min = 6, max = 12, step = 1 }, nil, nil, true)
    switch("bagItemLevel", "Nível do item", 6)
    switch("bagNewItems", "Itens novos", 7)
    switch("bagJunkMark", "Marcar lixo", 8)
end
