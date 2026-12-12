local _,addon=...
addon.GeneralOptions={Register=function(r)
    local s=addon.Settings
    s.Register("minimapHidden",{type="boolean",default=false})
    s.Register("minimapAngle",{type="number",default=225,min=0,max=360,exclusiveMax=true})
    -- Campos de interface (profile=true) moram nos perfis (Peças-e-Perfis.md).
    s.Register("textSize",{type="number",default=100,min=85,max=130,step=5,profile=true})
    -- Tema: chave "Tema automático" (zona > facção do NPC > Neutro) e escolha manual dos sete temas, na ordem dos
    -- cartões da Tela 2 (Themes.ORDER: Nerdistórias, Neutro, Quel'Thalas, Aliança, Horda, Druida, Caçador).
    local themes={}
    for _,key in ipairs(addon.DialogueThemes.ORDER) do
        if addon.DialogueThemes.Exists(key) then themes[#themes+1]={value=key,text=addon.DialogueThemes.NAMES[key]} end
    end
    s.Register("themeAuto",{type="boolean",default=true,profile=true})
    s.Register("theme",{type="string",default="neutral",values=themes,profile=true})
    -- Animações (reduzir movimento) e pó de fada do tema Nerdistórias (Componentes-visuais.md).
    s.Register("reduceMotion",{type="boolean",default=false,profile=true})
    s.Register("fairyDust",{type="boolean",default=true,profile=true})
    -- Peças da interface (Interface/Pieces.lua): escala e opacidade gerais, grade e par do Modo de edição.
    -- 70–130% como no mockup; Pieces.Place reduz a escala de uma peça que não caiba na área dela.
    s.Register("interfaceScale",{type="number",default=100,min=70,max=130,step=5,profile=true})
    s.Register("pieceAlpha",{type="number",default=100,min=40,max=100,step=5,profile=true})
    s.Register("gridSnap",{type="boolean",default=true,profile=true})
    s.Register("pairMove",{type="boolean",default=true,profile=true})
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
    r.RegisterOption("general",{id="windowScale",order=7,group="NerdWow no jogo",kind="slider",soon=true,min=80,max=130,step=5,value=100,suffix="%",
        title="Escala das janelas",description="Aumenta ou diminui a conversa, o pergaminho e estas configurações."})
    r.RegisterOption("general",{id="pairMove",order=8,group="Modo de edição",kind="switch",field="pairMove",title="Mover em par",
        description="Peças que dividem o mesmo lugar andam juntas: o pergaminho de missão e o comércio."})
    r.RegisterOption("general",{id="gridSnap",order=9,group="Modo de edição",kind="switch",field="gridSnap",title="Encaixar na grade",
        description="As peças param alinhadas ao soltar."})
    r.RegisterOption("general",{id="resetPieces",order=10,group="Modo de edição",kind="action",action="pieces.reset",title="Posições",
        stamp="configStampPieces",button="Voltar posições",description="Devolve todas as peças ao lugar original."})
    -- Página Temas da Tela 2 (section.cw-page[data-page="temas"]): cartões dos sete temas, efeito fada e automático.
    r.RegisterChapter({id="themes",order=12.5,part="Aparência",title="Temas",description="Couro, metal e selo de cada tema, em todo o NerdWow."})
    r.RegisterOption("themes",{id="theme",order=1,group="Tema",kind="select",field="theme",turnsOff="themeAuto",swatches=true,fullWidth=true,
        title="Tema",description="Escolher um tema desliga o Tema automático."})
    r.RegisterOption("themes",{id="fairyDust",order=2,group="Efeito fada",kind="switch",field="fairyDust",title="Pó de fada",
        description="Brilhos sobem do aro da janela. Só no tema Nerdistórias; some com as Animações desligadas."})
    r.RegisterOption("themes",{id="themeAuto",order=3,group="Automático",kind="switch",field="themeAuto",title="Tema automático",
        description="Escolhe o tema pela zona (Quel'Thalas em Luaprata, por exemplo) e, sem tema de zona, pela facção do NPC."})
end}
