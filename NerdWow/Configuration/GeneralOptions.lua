local _,addon=...
addon.GeneralOptions={Register=function(r)
    local s=addon.Settings
    s.Register("minimapHidden",{type="boolean",default=false})
    s.Register("minimapAngle",{type="number",default=225,min=0,max=360,exclusiveMax=true})
    -- Campos de interface (profile=true) moram nos perfis (Peças-e-Perfis.md).
    s.Register("textSize",{type="number",default=100,min=80,max=140,step=5,profile=true})
    -- Tema: chave "Tema automático" (zona > facção do NPC > Neutro) e escolha manual dos seis temas.
    local themes={}
    for _,key in ipairs(addon.DialogueThemes.ORDER) do themes[#themes+1]={value=key,text=addon.DialogueThemes.NAMES[key]} end
    s.Register("themeAuto",{type="boolean",default=true,profile=true})
    s.Register("theme",{type="string",default="neutral",values=themes,profile=true})
    -- Peças da interface (Interface/Pieces.lua): escala e opacidade gerais, grade e par do Modo de edição.
    -- 80–120%: acima disso o pergaminho deixaria de caber em 1280×720 com o texto a 140%.
    s.Register("interfaceScale",{type="number",default=100,min=80,max=120,step=5,profile=true})
    s.Register("pieceAlpha",{type="number",default=100,min=40,max=100,step=5,profile=true})
    s.Register("gridSnap",{type="boolean",default=true,profile=true})
    s.Register("pairMove",{type="boolean",default=true,profile=true})
    -- Até a 0.16.x, theme guardava "auto" ou o tema fixo: vira themeAuto + theme, sem aviso.
    s.RegisterMigration(function(root)
        if root.themeAuto~=nil or type(root.theme)~="string" then return end
        if root.theme=="auto" then root.themeAuto=true; root.theme=nil
        elseif addon.DialogueThemes.Exists(root.theme) then root.themeAuto=false end
    end)
    r.RegisterAction("pieces.edit",function(services) return services.EditMode() end)
    r.RegisterAction("pieces.reset",function(services) return services.ResetPieces() end)
    r.RegisterChapter({id="general",order=1,part="A interface",title="Geral",description="Como o NerdWow aparece no seu jogo."})
    r.RegisterOption("general",{id="interfaceScale",order=1,group="Tamanho",kind="slider",field="interfaceScale",suffix="%",title="Escala da interface",
        description="Aumenta ou diminui o pergaminho, o comércio e a bolsa de uma vez, sem mudar o texto."})
    r.RegisterOption("general",{id="textSize",order=2,group="Tamanho",kind="slider",field="textSize",title="Tamanho do texto",suffix="%",
        description="Ajusta o texto da conversa, do pergaminho, do vendedor, da bolsa e deste livro. As mudanças valem na hora."})
    r.RegisterOption("general",{id="themeAuto",order=3,group="Aparência",kind="switch",field="themeAuto",title="Tema automático",
        description="Escolhe o tema pela zona e, sem tema de zona, pela facção do NPC; sem facção, usa Neutro. Neste livro e na bolsa, usa a facção do personagem."})
    r.RegisterOption("general",{id="theme",order=4,group="Aparência",kind="select",field="theme",turnsOff="themeAuto",title="Tema",
        description="Escolher um tema desliga o Tema automático e o aplica em todas as janelas. Troca cores, brasão, selo e tom do papel."})
    r.RegisterOption("general",{id="pieceAlpha",order=5,group="Aparência",kind="slider",field="pieceAlpha",suffix="%",title="Opacidade das peças",
        description="Quanto do mundo aparece atrás do papel e das faixas da conversa. O texto continua inteiro."})
    r.RegisterOption("general",{id="minimap",order=6,group="NerdWow no jogo",kind="switch",field="minimapHidden",inverted=true,title="Botão no minimapa",
        description="Mostra o livro na borda do minimapa. Clique esquerdo sincroniza; botão direito abre estas configurações."})
    r.RegisterOption("general",{id="pairMove",order=7,group="Modo de edição",kind="switch",field="pairMove",title="Mover em par",
        description="Peças que dividem o mesmo lugar andam juntas: o pergaminho de missão e o comércio."})
    r.RegisterOption("general",{id="gridSnap",order=8,group="Modo de edição",kind="switch",field="gridSnap",title="Encaixar na grade",
        description="As peças param alinhadas à grade ao soltar."})
    r.RegisterOption("general",{id="editMode",order=9,group="Modo de edição",kind="action",action="pieces.edit",protected=true,title="Modo de edição",
        button="Abrir",description="Arraste as peças na tela; dois cliques devolvem a peça ao lugar; Esc sai. Só fora de combate."})
    r.RegisterOption("general",{id="resetPieces",order=10,group="Modo de edição",kind="action",action="pieces.reset",title="Posições",
        button="Voltar posições",description="Devolve todas as peças ao lugar original."})
end}
