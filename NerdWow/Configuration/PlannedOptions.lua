local _,addon=...
-- Capítulos do mockup que o addon ainda não tem: os do livro aprovado na 0.19.0 (SCHEMA do livro .cfg); na
-- Tela 2 nova eles são as páginas section.cw-page[data-page] de tela-2-configuracoes.html.
-- Ficam "em breve": as linhas do mockup aparecem desativadas, com o valor de exemplo do próprio mockup,
-- sem campo salvo e sem ação. Quando um recurso chegar, o dono dele registra o campo e a opção real.
local function side(a,b) return {{value="a",text=a},{value="b",text=b}} end
local barFormats={{value="both",text="Valor e %"},{value="val",text="Valor"},{value="pct",text="%"},
    {value="cur-max",text="Valor / máximo"},{value="cur-max-pct",text="Valor / máximo e %"},
    {value="deficit",text="Quanto falta"},{value="none",text="Nada"}}
local barText={
    {"barTextPlayerHealth","Vida do jogador","Dentro da barra verde.","both",barFormats},
    {"barTextPlayerPower","Recurso do jogador","Mana, energia, fúria…","both",barFormats},
    {"barTextTargetHealth","Vida do alvo","Dentro da barra do alvo.","both",barFormats},
    {"barTextTargetPower","Recurso do alvo","Barra fina de baixo.","both",barFormats},
    {"barTextNumbers","Números","Curto: 184,2 mil. Completo: 184.200.","short",{{value="short",text="Curto"},{value="long",text="Completo"}}},
    {"barTextPosition","Posição","Valor e % nas pontas, ou juntos no meio.","sides",{{value="sides",text="Nas pontas"},{value="center",text="No meio"}}},
}
local chapters={
    {id="cards",order=2,title="Personagem e alvo",description="Os quadros do seu personagem e do alvo.",groups={
        {"Tamanho e lugar",{
            {"slider","Escala dos cartões",nil,{min=70,max=140,step=5,value=100,suffix="%"}},
            {"slider","Distância da borda","Os dois cartões se aproximam do centro juntos.",{min=0,max=30,step=.5,value=0}},
            {"slider","Altura","Sobe os dois cartões a partir da base da tela.",{min=0,max=30,step=.5,value=0}},
            {"switch","Alvo espelhado","O retrato do alvo fica na borda de fora.",{value=true}}}},
        {"O que mostrar",{
            {"switch","Efeitos acima dos cartões",nil,{value=true}},
            {"switch","Linha de baixo","Mana e poder astral; em quem o alvo está mirando.",{value=true}},
            {"select","Texto nas barras","Vale também para a vida do alvo no centro.",{value="both",values={{value="both",text="Valor e %"},
                {value="val",text="Valor"},{value="pct",text="%"},{value="none",text="Nada"}}}}}}}},
    {id="center",order=3,title="Ações e combate",description="Barras de ação, conjurações e o alvo no centro da tela.",groups={
        {"Barras de ação",{
            {"select","Linhas de ações",nil,{value="3",values={{value="1",text="1"},{value="2",text="2"},{value="3",text="3"}}}},

            {"switch","Formas",nil,{value=true}}}},
        {"Alvo e conjuração",{
            {"slider","Escala do centro","Ações, conjurações e alvo juntos.",{min=70,max=130,step=5,value=100,suffix="%"}},
            {"slider","Escala do alvo no centro",nil,{min=70,max=140,step=5,value=100,suffix="%"}},
            {"slider","Altura do centro",nil,{min=0,max=20,step=.5,value=0}},
            {"switch","Conjuração do alvo",nil,{value=true}},
            {"switch","Sua conjuração",nil,{value=true}}}}}},
    -- 0.26.0: Minimapa saiu daqui (Configuration/MinimapOptions.lua).
    {id="party",order=5,title="Grupo",description="Os retratos de quem joga com você.",groups={
        {"Grupo",{
            {"switch","Mostrar o grupo",nil,{value=true}},
            {"slider","Escala dos retratos",nil,{min=70,max=150,step=5,value=100,suffix="%"}},
            {"slider","Altura",nil,{min=0,max=25,step=.5,value=0}}}}}},
    -- 0.24.0: Notificações saiu daqui (Configuration/NotificationOptions.lua).
    {id="tooltip",order=7,title="Propriedades",description="A janela que aparece ao passar o mouse em personagens, NPCs, itens e magias.",groups={
        {"Posição",{
            {"select","Âncora","Em “Ponto fixo”, arraste a área tracejada na prévia.",{value="a",values=side("Seguir o mouse","Ponto fixo")}},
            {"select","Lado do mouse","Se não couber, a janela troca de lado sozinha.",{value="a",values=side("Acima à direita","Abaixo à direita")}},
            {"slider","Deslocamento horizontal",nil,{min=-60,max=60,step=1,value=18}},
            {"slider","Deslocamento vertical",nil,{min=-60,max=60,step=1,value=22}}}},
        {"Aparência",{
            {"select","Fundo",nil,{value="a",values=side("Noite","Pergaminho")}},
            {"select","Cor da borda","Jogador na cor da classe, NPC na reação, item na qualidade, magia no tema.",
                {value="b",values=side("Tema","Classe ou qualidade")}},
            {"slider","Escala",nil,{min=70,max=150,step=5,value=100,suffix="%"}},
            {"slider","Opacidade do fundo",nil,{min=40,max=100,step=2,value=94,suffix="%"}}}},
        {"Jogadores e NPCs",{
            {"switch","Nome na cor da classe",nil,{value=true}},{"switch","Guilda",nil,{value=true}},
            {"switch","Nível e raça",nil,{value=true}},{"switch","Alvo",nil,{value=true}},
            {"switch","Barra de vida",nil,{value=true}},{"switch","Barra de recurso",nil,{value=true}},
            {"switch","Valores nas barras",nil,{value=true}},{"switch","Reação","Amigo ou inimigo.",{value=true}}}},
        {"Itens e magias",{
            {"switch","Ícone",nil,{value=true}},{"switch","Nível do item",nil,{value=true}},
            {"switch","IDs","De item, magia e NPC, para relatar problemas.",{value=true}},{"switch","Preço de venda",nil,{value=true}}}}}},
}
addon.PlannedOptions={Register=function(r)
    for _,chapter in ipairs(chapters) do
        r.RegisterChapter({id=chapter.id,order=chapter.order,title=chapter.title,description=chapter.description,soon=chapter.id~="center"})
        local order=0
        if chapter.id=="center" then
            addon.Settings.Register("actionBarsEnabled",{type="boolean",default=true})
            r.RegisterOption("center",{id="actionBarsEnabled",field="actionBarsEnabled",order=1,kind="switch",group="Barras de ação",
                title="Usar as barras de ação do NerdWow",description="Desligue para voltar às barras do jogo. Em combate, a troca espera até você sair dele."})
            addon.Settings.Register("playerFrameEnabled",{type="boolean",default=true,profile=true})
            r.RegisterOption("center",{id="playerFrameEnabled",field="playerFrameEnabled",order=7.5,kind="switch",group="Janela do jogador",
                title="Usar a janela do jogador do NerdWow",description="Desligue e recarregue a interface para voltar ao retrato do jogo. Em combate, aguarde o fim da luta."})
            addon.Settings.Register("targetFrameEnabled",{type="boolean",default=true,profile=true})
            r.RegisterOption("center",{id="targetFrameEnabled",field="targetFrameEnabled",order=7.6,kind="switch",group="Janela do alvo",
                title="Usar a janela do alvo do NerdWow",description="Desligue e recarregue a interface para voltar ao alvo do jogo. Em combate, aguarde o fim da luta."})
            addon.Settings.Register("targetExtras",{type="boolean",default=false,profile=true})
            r.RegisterOption("center",{id="targetExtras",field="targetExtras",order=7.7,kind="switch",group="Janela do alvo",
                title="Usar a conjuração e o alvo do alvo do NerdWow",visibleWhen="targetFrameEnabled",
                description="No tema Nerdistórias, mostra as placas próprias, a ameaça e o aviso de chefe de missão. Um traço indica ameaça indisponível. A troca pode pedir recarga."})
            for n=1,3 do
                local prefix="actionRow"..n
                local group="Ajustes por linha • Barra "..n
                local function row(index,id,title,kind,spec,description)
                    local field=prefix..id
                    spec.profile=true
                    addon.Settings.Register(field,spec)
                    r.RegisterOption("center",{id=field,field=field,group=group,order=2+((n-1)*5+index)/20,
                        title=title,kind=kind,description=description,visibleWhen="actionBarsEnabled",
                        suffix=kind=="slider" and "%" or nil,segmented=kind=="select" or nil})
                end
                row(1,"Scale","Escala","slider",{type="number",default=100,min=70,max=130,step=5})
                row(2,"Gap","Espaço entre botões","slider",{type="number",default=100,min=0,max=300,step=25})
                row(3,"Keys","Teclas","switch",{type="boolean",default=true},"Mostra o texto dos atalhos.")
                row(4,"Empty","Vazios","select",{type="string",default="game",values={
                    {value="game",text="Jogo"},{value="show",text="Mostrar"},{value="hide",text="Ocultar"}}},
                    "Jogo segue o Modo de Edição. Ao arrastar uma habilidade, os espaços aparecem.")
                row(5,"Fade","Ao esmaecer","select",{type="string",default="follow",values={
                    {value="follow",text="Esmaece"},{value="pin",text="Fixa"}}})
            end
            -- Linha Mascote: vale para a barra de mascote e para a barra de posturas.
            for index,item in ipairs({
                {"petRowScale","Escala","slider",{type="number",default=100,min=70,max=130,step=5},
                    "Vale também para a barra de posturas. O botão para de diminuir quando a tecla deixaria de caber."},
                {"petRowGap","Espaço entre botões","slider",{type="number",default=100,min=0,max=300,step=25}},
                {"petRowKeys","Teclas","switch",{type="boolean",default=true},"Mostra o texto dos atalhos."},
                {"petRowEmpty","Vazios","select",{type="string",default="hide",values={
                    {value="show",text="Mostrar"},{value="hide",text="Ocultar"}}},
                    "Ocultar guarda o lugar do botão. Ao arrastar uma habilidade, os espaços aparecem."},
                {"petRowFade","Ao esmaecer","select",{type="string",default="follow",values={
                    {value="follow",text="Esmaece"},{value="pin",text="Fixa"}}}},
            }) do
                local field,title,kind,spec,description=item[1],item[2],item[3],item[4],item[5]
                spec.profile=true
                addon.Settings.Register(field,spec)
                r.RegisterOption("center",{id=field,field=field,group="Ajustes por linha • Mascote",order=2+(15+index)/20,
                    title=title,kind=kind,description=description,visibleWhen="actionBarsEnabled",
                    suffix=kind=="slider" and "%" or nil,segmented=kind=="select" or nil})
            end
            r.RegisterOption("center",{id="petRowFloor",group="Ajustes por linha • Mascote",order=3.05,kind="info",
                title="Tamanho mínimo",valueKey="bars.petRowFloor",visibleWhen="petRowFloor",fullWidth=true})
            -- Até a 0.84.0, Vazios vinha do Modo de Edição do jogo. false pede a leitura única desse valor, feita por
            -- PetBar quando a barra do jogo responder. Perfis novos nascem com a escolha do NerdWow.
            addon.Settings.Register("petEmptyRead",{type="boolean",default=true,profile=true})
            addon.Settings.RegisterMigration(function(root)
                local function mark(values)
                    if type(values)=="table" and values.petEmptyRead==nil and values.petRowEmpty==nil then values.petEmptyRead=false end
                end
                mark(root)
                if type(root.profiles)=="table" then
                    for _,profile in pairs(root.profiles) do if type(profile)=="table" then mark(profile.values) end end
                end
            end)
            for i,row in ipairs(barText) do
                local field,title,description,default,values=row[1],row[2],row[3],row[4],row[5]
                addon.Settings.Register(field,{type="string",default=default,values=values,profile=true})
                r.RegisterOption("center",{id=field,field=field,order=20+i,kind="select",group="Texto das barras",
                    title=title,description=description})
            end
        end
        for _,group in ipairs(chapter.groups) do
            for _,row in ipairs(group[2]) do
                order=order+1
                local spec={id="planned"..order,order=order,group=group[1],kind=row[1],title=row[2],description=row[3]}
                for key,value in pairs(row[4]) do spec[key]=value end
                if spec.kind=="action" then spec.action="planned."..chapter.id end
                if chapter.id=="center" then
                    spec.order=order==1 and 2 or order+5
                    if order==1 then
                        spec.id,spec.field,spec.value="actionRows","actionRows",nil
                        spec.description="A primeira linha fica embaixo. Em combate, a mudança espera até você sair dele."
                        addon.Settings.Register(spec.field,{type="string",default="3",values=spec.values,profile=true})
                    else spec.soon=true end
                end
                r.RegisterOption(chapter.id,spec)
            end
        end
    end
    r.RegisterChapter({id="pet",order=3.4,title="Barra de mascote",description="Dez espaços: seis comandos e até quatro habilidades."})
    addon.Settings.Register("petBar",{type="string",default="on",profile=true,
        values={{value="on",text="Mostrar"},{value="off",text="Ocultar"}}})
    r.RegisterOption("pet",{id="petBar",field="petBar",order=1,kind="select",group="Exibição",title="Barra de mascote",
        description="Aparece no topo das barras quando o personagem tem mascote. Ao ocultar, a barra do jogo não volta, mas os atalhos continuam comandando o mascote."})
    r.RegisterOption("pet",{id="petPlace",order=2,kind="select",group="Exibição",title="Posição",readOnly=true,value="top",
        values={{value="top",text="No topo"}},
        description="Encaixada na aba de cima do bloco."})
    r.RegisterChapter({id="stance",order=3.45,title="Barra de posturas",
        description="Posturas, formas, auras, furtividade e harmonizações do personagem."})
    addon.Settings.Register("stanceBar",{type="string",default="on",profile=true,
        values={{value="on",text="Mostrar"},{value="off",text="Ocultar"}}})
    r.RegisterOption("stance",{id="stanceBar",field="stanceBar",order=1,kind="select",group="Exibição",title="Barra de posturas",
        description="Aparece no topo das barras quando o personagem tem posturas. Ocultar tira os botões da tela, e os atalhos do jogo continuam trocando a postura. Em combate, a mudança espera você sair dele."})
    r.RegisterOption("stance",{id="stancePlace",order=2,kind="select",group="Exibição",title="Posição",readOnly=true,value="top",
        values={{value="top",text="No topo"}},
        description="Encaixada na aba de cima do bloco, à esquerda. A barra de mascote fica à direita quando as duas aparecem."})
    r.RegisterAction("stance.row",function(services) return services.OpenChapter("center") end)
    r.RegisterOption("stance",{id="stanceRow",order=3,kind="action",action="stance.row",group="Exibição",
        title="Tamanho, teclas e esmaecer",button="Ver a linha Mascote",description="Seguem a linha Mascote dos ajustes por linha."})
    r.RegisterChapter({id="visibility",order=3.5,title="Visibilidade",description="Esmaecer o bloco central conforme a situação."})
    local function option(order,field,title,description,spec,suffix)
        spec.profile=true
        addon.Settings.Register(field,spec)
        local kind=spec.type=="boolean" and "switch" or spec.type=="string" and "select" or "slider"
        r.RegisterOption("visibility",{id=field,field=field,order=order,kind=kind,title=title,description=description,
            group=order<=5 and "Esmaecer" or "Volta e transição",suffix=suffix})
    end
    option(1,"fade","Esmaecer conforme a situação","O bloco continua clicável.",{type="boolean",default=false})
    option(2,"fadeCombat","Fora de combate","Esmaece quando você sai de combate.",{type="boolean",default=true})
    option(3,"fadeTarget","Sem alvo","Esmaece quando você está sem alvo.",{type="boolean",default=true})
    option(4,"fadeJoin","Juntar as condições","Como combinar as condições ligadas.",
        {type="string",default="any",values={{value="any",text="Qualquer uma"},{value="all",text="Todas"}}})
    option(5,"fadeWhat","O que esmaece","Barras mantêm as janelas inteiras. Fundo mantém botões e janelas.",
        {type="string",default="all",values={{value="all",text="Tudo"},{value="bars",text="Barras"},{value="art",text="Fundo"}}})
    option(6,"fadeHover","Mostrar ao passar o mouse","O bloco volta enquanto o mouse estiver sobre ele.",{type="boolean",default=true})
    option(7,"fadeAlpha","Transparência esmaecida","Quanto do bloco continua visível.",{type="number",default=25,min=0,max=90,step=5},"%")
    option(8,"fadeTime","Duração da transição","Tempo para esmaecer e voltar.",{type="number",default=400,min=0,max=1500,step=100}," ms")
    option(9,"fadeDelay","Espera para esmaecer","A volta começa sem espera.",{type="number",default=1.5,min=0,max=5,step=.5}," s")
    r.RegisterChapter({id="character",order=11,title="Personagem",description="Barras de experiência e reputação, nome e título do personagem."})
    for order,option in ipairs({
        {"statusXP","Barra de experiência","Mostra a experiência do personagem e a previsão do descanso."},
        {"statusRep","Barra de reputação","Segue a facção marcada em “Mostrar como barra” na janela Reputação."},
        {"statusXPText","Sempre mostrar o texto de experiência","Com a opção desligada, o texto aparece sob o mouse ou conforme a opção do jogo."},
        {"statusNarrate","Narrar o progresso das barras","Lê valores e porcentagem ao passar o mouse sobre a barra."},
    }) do
        local field,title,description=option[1],option[2],option[3]
        addon.Settings.Register(field,{type="boolean",default=false,profile=true})
        r.RegisterOption("character",{id=field,field=field,order=order,group="Barras de status",kind="switch",title=title,description=description})
    end
    r.RegisterOption("character",{id="name",order=6,group="Nome e título",kind="text",value="",soon=true,placeholder="Nome de RP",title="Nome de RP",
        description="Substitui o nome do personagem nas falas exibidas e no que o app exportar. O diário guarda o texto original."})
    r.RegisterOption("character",{id="title",order=7,group="Nome e título",kind="text",value="",soon=true,placeholder="Título do personagem",title="Título",
        description="Opcional, aparece ao lado do nome na exportação."})
end}
