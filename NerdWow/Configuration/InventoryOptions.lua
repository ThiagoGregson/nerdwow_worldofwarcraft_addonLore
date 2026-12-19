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
    -- 0.53.0: ordens da aba Itens (mockup BG_ISORT); "ilvl" e "place" (da janela de antes) seguem válidas nos perfis.
    local sorts={{value="type",text="Por tipo"},{value="name",text="Nome"},{value="total",text="Quantidade na conta"},
        {value="q",text="Qualidade"},{value="exp",text="Expansão"},{value="ilvl",text="Nível do item"},{value="place",text="Lugar"}}
    s.Register("invSort",{type="string",default="type",values=sorts,profile=true})
    r.RegisterOption("bag",{id="invSort",field="invSort",kind="select",order=22,group=group,title="Ordem da aba Itens",
        description="A ordem com que a aba Itens da janela Bolsas e profissões abre."})
    -- Itens rastreados (estrela da aba Itens e da aba Bolsas): lista compacta de IDs, da conta.
    s.Register("invTracked",{type="string",default="",maxLength=2000,validate=function(value) return not value:find("[^%d,]") end})
    -- Filtros salvos (sem opção no livro: criados e abertos na própria janela).
    s.Register("invFilters",{type="string",default="",maxLength=4000,profile=true,validate=function(value) return addon.ItemSearch.ValidSaved(value) end})
    r.RegisterAction("inventory.forget",function(services) return services.Inventory("forget") end)
    r.RegisterAction("inventory.open",function(services) return services.Inventory("open") end)
    r.RegisterOption("bag",{id="invOpen",kind="action",action="inventory.open",order=23,group=group,title="Bolsas e profissões",button="Abrir",
        description="Bolsas, bancos, Bando de Guerra e guilda de todos os personagens, com busca e filtros (aba Itens)."})
    r.RegisterOption("bag",{id="invForgetPick",kind="select",order=24,group=group,title="Personagem guardado",valueKey="inventory.pick",
        choicesKey="inventory.characters",writeKey="inventory.pick",
        description="Os personagens da conta que o NerdWow já viu, com a última foto de cada um."})
    r.RegisterOption("bag",{id="invForget",kind="action",action="inventory.forget",order=25,group=group,title="Esquecer este personagem",
        button="Esquecer",confirm="inventoryForget",availableKey="inventory.forgettable",
        description="Tira da conta os itens dele (personagem apagado ou que você não quer ver). Volta quando ele entrar de novo."})
    -- O modo usa o mesmo alcance das regras das abas. O seletor também está no Mapa dos bancos.
    r.RegisterOption("bag",{id="invGuildMode",kind="select",order=26,group=group,title="O organizador no banco da guilda",valueKey="inventory.guildMode",
        choicesKey="inventory.guildModes",writeKey="inventory.guildMode",availableKey="inventory.hasGuild",
        description="Não mexer: nada muda na guilda e o que iria para ela vai para o Bando de Guerra. Só depositar: nunca tira nem move o que já está lá; só põe nos espaços vazios das abas que aceitam. Organizar tudo: as abas da guilda são organizadas como as do banco."})
    r.RegisterOption("bag",{id="invGuildScope",kind="select",order=25.5,group=group,title="Regras do banco da guilda",
        valueKey="inventory.guildScope",choicesKey="inventory.guildScopes",writeKey="inventory.guildScope",
        availableKey="inventory.hasGuild",description="Define de quem são as regras das abas e o modo do organizador nesta guilda."})
    r.RegisterAction("inventory.guildCopy",function(services) return services.Inventory("guildCopy") end)
    r.RegisterOption("bag",{id="invGuildCopy",kind="action",action="inventory.guildCopy",order=25.6,group=group,
        title="Começar com as regras da guilda",button="Copiar",availableKey="inventory.guildCopyAvailable",
        description="Copia as abas e o modo compartilhados para as regras próprias vazias deste personagem."})
    -- Campos legados destinados apenas à leitura da migração. As preferências abaixo continuam no perfil.
    local O=addon.BankOrganizer
    local org="Organizar os bancos"
    -- 0.31.0: categorias exclusivas (Roadmap 3.25). orgCats guarda só as diferenças do padrão (edições, personalizadas,
    -- "fica comigo" e a ordem dos bancos por categoria); vazio = ainda não migrado: os grupos próprios de orgGroups (0.28.0 a
    -- 0.30.0, só lido) viram categorias personalizadas. orgTabs: a lista ordenada de categorias de cada aba (as regras antigas
    -- continuam válidas e migram ao ler). orgGather: a tabela de coleta aprendida no saque, da conta (só itemIDs).
    s.Register("orgGroups",{type="string",default="",maxLength=8000,validate=function(value) return O.ValidGroups(value) end})
    s.Register("orgCats",{type="string",default="",maxLength=12000,validate=function(value) return O.ValidModel(value) end})
    s.Register("orgTabs",{type="string",default="",maxLength=8000,validate=function(value) return O.ValidTabs(value) end})
    s.Register("orgGather",{type="string",default="",maxLength=16000,validate=function(value) return O.ValidGather(value) end})
    -- 0.34.0: organizador da guilda por guilda (só o que difere de "Não mexer"; "v 1" marca a migração feita), ordem manual
    -- das categorias (lista de itemIDs das categorias reordenadas) e o jeito de levar para a guilda (bolsas ou só a lista).
    s.Register("orgGuildModes",{type="string",default="",maxLength=4000,validate=function(value) return O.ValidGuildModes(value) end})
    s.Register("orgOrder",{type="string",default="",maxLength=30000,validate=function(value) return O.ValidOrder(value) end})
    s.Register("orgCarry",{type="string",default="bolsas",profile=true,values={{value="bolsas",text="Pegar no banco"},{value="lista",text="Prefiro levar na mão (mostrar a lista)"}}})
    s.Register("orgStepMode",{type="string",default="auto",profile=true,values={{value="auto",text="Seguido, com Pausar"},{value="click",text="Um clique por passo"}}})
    r.RegisterOption("bag",{id="orgStepMode",field="orgStepMode",kind="select",order=30,group=org,title="Execução",
        description="Seguido: os movimentos saem um depois do outro, com Pausar e Cancelar. Um clique por passo: você clica em cada movimento."})
    -- 0.30.0: respiro entre um movimento e o seguinte, depois da confirmação do servidor (cresce sozinho se o jogo demorar).
    s.Register("orgPace",{type="number",default=.35,min=.2,max=2,step=.05,profile=true})
    r.RegisterOption("bag",{id="orgPace",field="orgPace",kind="slider",order=30.5,group=org,title="Intervalo entre itens (bancos)",
        description="Segundos de respiro depois que o servidor confirma cada movimento no banco e no Bando de Guerra. Cresce sozinho se o jogo demorar e volta depois."})
    s.Register("orgPaceGuild",{type="number",default=.8,min=.3,max=2,step=.05,profile=true})
    r.RegisterOption("bag",{id="orgPaceGuild",field="orgPaceGuild",kind="slider",order=30.6,group=org,title="Intervalo entre itens (guilda)",
        description="O mesmo para o banco da guilda, que responde mais devagar."})
    s.Register("orgButton",{type="boolean",default=true,profile=true})
    r.RegisterOption("bag",{id="orgButton",field="orgButton",kind="switch",order=31,group=org,title="Botão no banco aberto",
        description="\"Organizar com o NerdWow\" sobre o banco e o banco da guilda da Blizzard."})
    -- 0.29.0: nome e ícone do grupo nas abas da Blizzard (desligado; some sozinho se o jogo bloquear na primeira aplicação).
    s.Register("orgTabLook",{type="boolean",default=false,profile=true})
    s.Register("orgTabLookBlocked",{type="string",default="",maxLength=120})
    r.RegisterOption("bag",{id="orgTabLook",field="orgTabLook",kind="switch",order=32,group=org,title="Nome e ícone das abas no jogo",
        availableKey="inventory.tabLookAvailable",
        description="Desligado. Ligado, \"Aplicar no jogo\" (Editar a aba) e \"Renomear N no jogo\" (Mapa) dão às abas o nome e o ícone escolhidos, recomendado ou personalizado. Se o jogo bloquear na primeira vez, a opção fica indisponível."})
    -- 0.33.0: o rótulo do controle em foco na janela do organizador, lido na voz do jogo (C_VoiceChat.SpeakText).
    s.Register("orgSpeak",{type="boolean",default=false,profile=true})
    r.RegisterOption("bag",{id="orgSpeak",field="orgSpeak",kind="switch",order=32.5,group=org,title="Ler o foco em voz alta",
        description="Na janela do organizador, lê com a voz do jogo o controle escolhido pelo teclado (o rótulo também aparece na dica)."})
    r.RegisterAction("inventory.organize",function(services) return services.Inventory("organize") end)
    r.RegisterOption("bag",{id="orgOpen",kind="action",action="inventory.organize",order=33,group=org,title="Organizador dos bancos",button="Abrir",
        description="Cada aba de banco recebe uma lista ordenada de categorias (a ordem é a prioridade) e a direção da ordem."})
end}
