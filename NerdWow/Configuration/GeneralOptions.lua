local _,addon=...
addon.GeneralOptions={Register=function(r)
    local s=addon.Settings
    s.Register("minimapHidden",{type="boolean",default=false})
    s.Register("minimapAngle",{type="number",default=225,min=0,max=360,exclusiveMax=true})
    s.Register("textSize",{type="number",default=100,min=80,max=140,step=5})
    -- Tema: chave "Tema automático" (zona > facção do NPC > Neutro) e escolha manual dos seis temas.
    local themes={}
    for _,key in ipairs(addon.DialogueThemes.ORDER) do themes[#themes+1]={value=key,text=addon.DialogueThemes.NAMES[key]} end
    s.Register("themeAuto",{type="boolean",default=true})
    s.Register("theme",{type="string",default="neutral",values=themes})
    -- Até a 0.16.x, theme guardava "auto" ou o tema fixo: vira themeAuto + theme, sem aviso.
    s.RegisterMigration(function(root)
        if root.themeAuto~=nil or type(root.theme)~="string" then return end
        if root.theme=="auto" then root.themeAuto=true; root.theme=nil
        elseif addon.DialogueThemes.Exists(root.theme) then root.themeAuto=false end
    end)
    r.RegisterChapter({id="general",order=1,title="Geral",description="Como o NerdWow aparece no seu jogo."})
    r.RegisterOption("general",{id="minimap",order=1,kind="switch",field="minimapHidden",inverted=true,title="Botão no minimapa",
        description="Mostra o livro na borda do minimapa. Clique esquerdo sincroniza; botão direito abre estas configurações."})
    r.RegisterOption("general",{id="themeAuto",order=2,kind="switch",field="themeAuto",title="Tema automático",
        description="Escolhe o tema pela zona e, sem tema de zona, pela facção do NPC; sem facção, usa Neutro. Neste livro e na bolsa, usa a facção do personagem."})
    r.RegisterOption("general",{id="theme",order=3,kind="select",field="theme",turnsOff="themeAuto",title="Tema",
        description="Escolher um tema desliga o Tema automático e o aplica em todas as janelas. Troca cores, brasão, selo e tom do papel."})
    r.RegisterOption("general",{id="textSize",order=4,kind="slider",field="textSize",title="Tamanho do texto",suffix="%",
        description="Ajusta o texto da conversa, do pergaminho, do vendedor, da bolsa e deste livro. As mudanças valem na hora."})
end}
