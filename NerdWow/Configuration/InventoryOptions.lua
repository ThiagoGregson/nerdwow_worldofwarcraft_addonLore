local _,addon=...
-- Itens da conta (Roadmap 3.8, Dev/Inventário-da-conta.md): grupo no capítulo Bolsa. As preferências de interface e os
-- filtros salvos moram nos perfis (profile=true); "Esquecer este personagem" age sobre NerdWow_Inventory pela composição
-- (chaves "inventory.*" de ReadInfo/WriteInfo e a ação inventory.forget).
addon.InventoryOptions={Register=function(r)
    local s=addon.Settings
    local group="Itens da conta"
    s.Register("invTooltip",{type="boolean",default=true,profile=true})
    r.RegisterOption("bag",{id="invTooltip",field="invTooltip",kind="switch",order=20,group=group,title="Na conta, na dica dos itens",
        description="Em qualquer dica de item (bolsas, bancos, links do chat): o total da conta e quem tem onde."})
    s.Register("invTipLines",{type="number",default=6,min=2,max=12,step=1,profile=true})
    r.RegisterOption("bag",{id="invTipLines",field="invTipLines",kind="slider",order=21,group=group,title="Lugares na dica",
        description="Quantos lugares a dica lista antes de resumir em \"+ N lugares\"."})
    local sorts={}
    for _,sort in ipairs(addon.ItemSearch.SORTS) do sorts[#sorts+1]={value=sort.key,text=sort.name} end
    s.Register("invSort",{type="string",default="name",values=sorts,profile=true})
    r.RegisterOption("bag",{id="invSort",field="invSort",kind="select",order=22,group=group,title="Ordem da janela de itens",
        description="A ordem com que a janela Itens da conta abre."})
    -- Filtros salvos (sem opção no livro: criados e abertos na própria janela).
    s.Register("invFilters",{type="string",default="",maxLength=4000,profile=true,validate=function(value) return addon.ItemSearch.ValidSaved(value) end})
    r.RegisterAction("inventory.forget",function(services) return services.Inventory("forget") end)
    r.RegisterAction("inventory.open",function(services) return services.Inventory("open") end)
    r.RegisterOption("bag",{id="invOpen",kind="action",action="inventory.open",order=23,group=group,title="Itens da conta",button="Abrir",
        description="Bolsas, bancos, Bando de Guerra e guilda de todos os personagens, com busca e filtros."})
    r.RegisterOption("bag",{id="invForgetPick",kind="select",order=24,group=group,title="Personagem guardado",valueKey="inventory.pick",
        choicesKey="inventory.characters",writeKey="inventory.pick",
        description="Os personagens da conta que o NerdWow já viu, com a última foto de cada um."})
    r.RegisterOption("bag",{id="invForget",kind="action",action="inventory.forget",order=25,group=group,title="Esquecer este personagem",
        button="Esquecer",confirm="inventoryForget",availableKey="inventory.forgettable",
        description="Tira da conta os itens dele (personagem apagado ou que você não quer ver). Volta quando ele entrar de novo."})
end}
