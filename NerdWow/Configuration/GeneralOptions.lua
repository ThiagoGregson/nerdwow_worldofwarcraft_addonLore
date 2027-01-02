local _,addon=...
addon.GeneralOptions={Register=function(r)
    local s=addon.Settings
    s.Register("minimapHidden",{type="boolean",default=false})
    s.Register("minimapAngle",{type="number",default=225,min=0,max=360,exclusiveMax=true})
    -- Campos de interface (profile=true) moram nos perfis (Peças-e-Perfis.md).
    s.Register("chatTab",{type="number",default=1,min=1,max=#addon.Chat.Tabs,step=1,profile=true})
    s.Register("chatPinned",{type="boolean",default=false,profile=true})
    -- 0.86.0: o lugar padrão do chat mudou. false pede a conversão única da posição salva, feita por ChatUI com a tela à
    -- mão. Perfil novo nasce convertido; perfil gravado antes disso não tem o campo.
    s.Register("chatPlaced",{type="boolean",default=true,profile=true})
    s.RegisterMigration(function(root)
        if type(root.profiles)~="table" then return end
        for _,profile in pairs(root.profiles) do
            if type(profile)=="table" then
                if type(profile.values)~="table" then profile.values={} end
                if profile.values.chatPlaced==nil then profile.values.chatPlaced=false end
            end
        end
    end)
    s.Register("textSize",{type="number",default=100,min=85,max=130,step=5,profile=true})
    -- Tema: chave "Tema automático" (zona > facção do NPC > Neutro) e escolha manual dos sete temas, na ordem dos
    -- cartões da Tela 2 (Themes.ORDER: Nerdistórias, Neutro, Quel'Thalas, Aliança, Horda, Druida, Caçador).
    local themes={}
    for _,key in ipairs(addon.DialogueThemes.ORDER) do
        if addon.DialogueThemes.Exists(key) then themes[#themes+1]={value=key,text=addon.DialogueThemes.NAMES[key]} end
    end
    -- 0.22.0: o Nerdistórias (único tema aprovado) é o padrão, com o automático desligado e disponível.
    s.Register("themeAuto",{type="boolean",default=false,profile=true})
    s.Register("theme",{type="string",default="nerdistorias",values=themes,profile=true})
    -- Geração dos padrões de tema já aplicada a estas configurações: 1 = até a 0.21.0 (Neutro com automático),
    -- 2 = desde a 0.22.0 (Nerdistórias fixo). Ausente = gravado antes da 0.22.0 ou instalação nova.
    s.Register("themeDefaults",{type="number",default=2,min=1,max=2,step=1})
    -- Animações (reduzir movimento) e pó de fada do tema Nerdistórias (Componentes-visuais.md).
    s.Register("reduceMotion",{type="boolean",default=false,profile=true})
    s.Register("fairyDust",{type="boolean",default=true,profile=true})
    local glass=addon.DialogueThemes.Resolve(nil,nil,"nerdistorias")
    local glassFields={"glassOpacity","glassFrost"}
    s.Register("glassOpacity",{type="number",default=glass.glassOpacity,min=0,max=100,step=1,profile=true})
    s.Register("glassFrost",{type="string",default=glass.glassFrost,profile=true,values={
        {value="off",text="Desligado"},{value="light",text="Leve"},{value="medium",text="Médio"},{value="strong",text="Forte"}}})
    r.RegisterAction("glass.reset",function(services) return services.ResetGlass(glassFields) end)
    -- Peças da interface (Interface/Pieces.lua): escala e opacidade gerais, grade e par do Modo de edição.
    -- 70–130% como no mockup; Pieces.Place reduz a escala de uma peça que não caiba na área dela.
    s.Register("interfaceScale",{type="number",default=100,min=70,max=130,step=5,profile=true})
    s.Register("pieceAlpha",{type="number",default=100,min=40,max=100,step=5,profile=true})
    s.Register("gridSnap",{type="boolean",default=true,profile=true})
    s.Register("pairMove",{type="boolean",default=true,profile=true})
    -- 0.58.0: tempo com o mouse parado sobre um item para ele virar o selecionado do painel de detalhe (Interface/Dwell.lua).
    s.Register("detailDwell",{type="number",default=.6,min=.2,max=2,step=.1,profile=true})
    -- 0.55.0: estado das janelas (aba, filtros, seleção, rolagem) por perfil, em texto compacto (WindowLayout.EncodeState).
    s.Register("winState",{type="string",default="",maxLength=4000,profile=true,
        validate=function(value) return addon.WindowLayout.DecodeState(value)~=nil end})
    -- Até a 0.16.x, theme guardava "auto" ou o tema fixo: vira themeAuto + theme, sem aviso.
    s.RegisterMigration(function(root)
        if root.themeAuto~=nil or type(root.theme)~="string" then return end
        if root.theme=="auto" then root.themeAuto=true; root.theme=nil
        elseif addon.DialogueThemes.Exists(root.theme) then root.themeAuto=false end
    end)
    -- 0.19.0: textSize passou de 80–140 a 85–130 e interfaceScale de 80–120 a 70–130. Um valor salvo fora
    -- da faixa nova é levado ao limite mais próximo (na raiz e em cada perfil), em vez de voltar ao padrão.
    local LIMITS={textSize={85,130},interfaceScale={70,130}}
    local function clamp(values)
        if type(values)~="table" then return end
        for key,range in pairs(LIMITS) do
            local value=values[key]
            if type(value)=="number" and value==value then
                if value<range[1] then values[key]=range[1] elseif value>range[2] then values[key]=range[2] end
            end
        end
    end
    s.RegisterMigration(function(root)
        clamp(root)
        if type(root.profiles)=="table" then
            for _,profile in pairs(root.profiles) do if type(profile)=="table" then clamp(profile.values) end end
        end
    end)
    -- 0.22.0: troca do padrão de tema (Configuração-e-Minimapa.md, esquema themeDefaults). Roda uma vez, na raiz
    -- e em cada perfil, depois da migração "auto" acima. Ausência valia o padrão antigo (automático ligado, Neutro):
    -- quem está no padrão antigo passa ao Nerdistórias fixo; quem escolheu um tema ou ligou o automático com outro
    -- tema mantém a escolha, que fica gravada por extenso para o padrão novo não a alterar.
    local function moveDefaults(values)
        if type(values)~="table" then return end
        local auto=values.themeAuto; if type(auto)~="boolean" then auto=true end
        -- Tema ausente ou inválido não é escolha: vale o Neutro do padrão antigo. O inválido não é reescrito
        -- aqui; segue para o reparo com aviso de Settings.Open, que aplica o padrão novo.
        local theme=addon.DialogueThemes.Exists(values.theme) and values.theme or "neutral"
        if auto==true and theme=="neutral" then
            values.themeAuto=false
            if values.theme==nil or values.theme=="neutral" then values.theme="nerdistorias" end
        else
            values.themeAuto=auto
            if values.theme==nil then values.theme=theme end
        end
    end
    s.RegisterMigration(function(root)
        if root.themeDefaults==2 then return end
        moveDefaults(root)
        if type(root.profiles)=="table" then
            for _,profile in pairs(root.profiles) do if type(profile)=="table" then moveDefaults(profile.values) end end
        end
        root.themeDefaults=2
    end)
    s.RegisterMigration(function(root)
        if root.voiceOptIn==1 then return end
        local function silence(values)
            if type(values)=="table" then values.statusNarrate=false; values.orgSpeak=false end
        end
        silence(root)
        if type(root.profiles)=="table" then
            for _,p in pairs(root.profiles) do if type(p)=="table" then silence(p.values) end end
        end
        root.voiceOptIn=1
    end)
    r.RegisterAction("windows.reset",function(services) return services.ResetWindows() end)
    r.RegisterAction("windows.resetSize",function(services) return services.ResetWindowSizes() end)
    r.RegisterAction("pieces.reset",function(services) return services.ResetPieces() end)
    -- Grupos, ordem e textos do mockup: página Geral da Tela 2 (tela-2-configuracoes.html,
    -- section.cw-page[data-page="geral"]: "Tamanho e posição", "Aparência" e "NerdWow no jogo").
    -- O modo de edição abre pelo botão do rodapé das Configurações e por /nerdwow editar.
    r.RegisterChapter({id="general",order=1,part="Interface",title="Geral",description="Tamanho, transparência e presença do NerdWow no jogo."})
    r.RegisterOption("general",{id="interfaceScale",order=1,group="Tamanho e posição",kind="slider",field="interfaceScale",suffix="%",title="Escala da interface",
        description="Aumenta ou diminui todas as peças de uma vez."})
    r.RegisterOption("general",{id="textSize",order=2,group="Tamanho e posição",kind="slider",field="textSize",title="Tamanho do texto",suffix="%",
        description="Só as letras, sem mudar o tamanho das peças."})
    r.RegisterOption("general",{id="pieceAlpha",order=3,group="Aparência",kind="slider",field="pieceAlpha",suffix="%",title="Opacidade das peças",
        description="Quanto do mundo aparece atrás do papel e das faixas da conversa. O texto continua inteiro."})
    r.RegisterOption("general",{id="motion",order=4,group="Aparência",kind="switch",field="reduceMotion",inverted=true,title="Animações",
        description="Brilhos da janela, borda que gira e virada de página. Desligue para reduzir o movimento."})
    r.RegisterOption("general",{id="minimap",order=5,group="NerdWow no jogo",kind="switch",field="minimapHidden",inverted=true,title="Botão no minimapa",
        description="Mostra o livro do NerdWow na borda do minimapa. Clique para sincronizar; botão direito abre estas configurações."})
    r.RegisterOption("general",{id="detailDwell",order=6.5,group="NerdWow no jogo",kind="slider",field="detailDwell",suffix=" s",
        title="Detalhe ao parar o mouse",description="Tempo com o mouse parado sobre um item para ele aparecer no painel de detalhe. Passar de passagem não troca o item; Alt+clique fixa o item no painel."})
    r.RegisterOption("general",{id="windowScale",order=7,group="NerdWow no jogo",kind="slider",soon=true,min=80,max=130,step=5,value=100,suffix="%",
        title="Escala das janelas",description="Aumenta ou diminui a conversa, o pergaminho e estas configurações."})
    r.RegisterOption("general",{id="pairMove",order=8,group="Modo de edição",kind="switch",field="pairMove",title="Mover em par",
        description="Peças que dividem o mesmo lugar andam juntas: o pergaminho de missão e o comércio."})
    r.RegisterOption("general",{id="gridSnap",order=9,group="Modo de edição",kind="switch",field="gridSnap",title="Encaixar na grade",
        description="As peças param alinhadas ao soltar."})
    r.RegisterOption("general",{id="resetPieces",order=10,group="Modo de edição",kind="action",action="pieces.reset",title="Posições",
        stamp="configStampPieces",button="Voltar posições",description="Devolve todas as peças ao lugar original."})
    r.RegisterOption("general",{id="resetWindows",order=11,group="Modo de edição",kind="action",action="windows.reset",title="Janelas",
        stamp="configStampPieces",button="Restaurar posição",description="Devolve as janelas ao lugar original sem mover os cantos e o minimapa."})
    -- 0.55.0 (Roadmap 3.12): as janelas redimensionáveis voltam ao tamanho padrão; o lugar fica.
    r.RegisterOption("general",{id="resetWindowSizes",order=12,group="Modo de edição",kind="action",action="windows.resetSize",title="Tamanho das janelas",
        stamp="configStampSizes",button="Restaurar tamanho",description="Devolve as janelas ao tamanho original. Para mudar o tamanho, arraste uma borda ou um canto da janela."})
    -- Página Temas da Tela 2 (section.cw-page[data-page="temas"]): cartões dos sete temas, efeito fada e automático.
    r.RegisterChapter({id="themes",order=12.5,part="Aparência",title="Temas",description="Couro, metal e selo de cada tema, em todo o NerdWow."})
    r.RegisterOption("themes",{id="theme",order=1,group="Tema",kind="select",field="theme",turnsOff="themeAuto",swatches=true,fullWidth=true,
        title="Tema",description="Escolher um tema desliga o Tema automático."})
    r.RegisterOption("themes",{id="fairyDust",order=2,group="Efeito fada",kind="switch",field="fairyDust",title="Pó de fada",
        description="Brilhos sobem do aro da janela. Só no tema Nerdistórias; some com as Animações desligadas."})
    r.RegisterOption("themes",{id="themeAuto",order=3,group="Automático",kind="switch",field="themeAuto",title="Tema automático",
        description="Escolhe o tema pela zona (Quel'Thalas em Luaprata, por exemplo) e, sem tema de zona, pela facção do NPC."})
    r.RegisterOption("themes",{id="glassOpacity",order=4,group="Vidro",kind="slider",field="glassOpacity",suffix="%",title="Opacidade do vidro",
        visibleWhen="glass",protected=true,description="Controla a transparência do fundo das janelas de vidro."})
    r.RegisterOption("themes",{id="glassFrost",order=5,group="Vidro",kind="select",field="glassFrost",fullWidth=true,title="Intensidade do fosco",
        visibleWhen="glass",protected=true,description="Ajusta a textura fosca das janelas de vidro."})
    r.RegisterOption("themes",{id="glassReset",order=6,group="Vidro",kind="action",action="glass.reset",title="Padrões do vidro",button="Restaurar",
        visibleWhen="glass",protected=true,description="Restaura a opacidade e a intensidade do vidro no perfil em uso."})
end}
