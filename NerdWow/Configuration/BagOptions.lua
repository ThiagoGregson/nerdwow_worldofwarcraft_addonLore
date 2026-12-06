local _, addon = ...
local Options = {}
addon.BagOptions = Options

function Options.Register(registry)
    -- Capítulo só do addon: o último da parte "A interface" do índice (VIII), depois de Propriedades.
    registry.RegisterChapter({ id = "bag", order = 8, title = "Bolsa", description = "Inventário do personagem e bolsa do vendedor." })
    local function option(field, kind, title, spec, order)
        -- A aparência da bolsa é de interface e mora nos perfis; ligar a bolsa do NerdWow, não.
        if field ~= "bagEnabled" then spec.profile = true end
        addon.Settings.Register(field, spec)
        registry.RegisterOption("bag", { id = field, field = field, kind = kind, title = title,
            order = order, protected = true })
    end
    local function switch(field, title, order)
        option(field, "switch", title, { type = "boolean", default = true }, order)
    end
    switch("bagEnabled", "Bolsa do NerdWow", 1)
    option("bagGrid", "select", "Grade", { type = "string", default = "single",
        values = {{ value = "single", text = "Única" }, { value = "categories", text = "Por categorias" }} }, 2)
    option("bagMode", "select", "Bolsas equipadas", { type = "string", default = "grouped",
        values = {{ value = "grouped", text = "Agrupadas" }, { value = "tabs", text = "Individuais em abas" },
            { value = "sections", text = "Individuais em seções" }} }, 3)
    option("bagSlotSize", "slider", "Tamanho dos espaços (%)", { type = "number", default = 100, min = 80, max = 120, step = 5 }, 4)
    option("bagColumns", "slider", "Limite de colunas", { type = "number", default = 10, min = 6, max = 12, step = 1 }, 5)
    switch("bagItemLevel", "Nível do item", 6)
    switch("bagNewItems", "Itens novos", 7)
    switch("bagJunkMark", "Marcar lixo", 8)
end
