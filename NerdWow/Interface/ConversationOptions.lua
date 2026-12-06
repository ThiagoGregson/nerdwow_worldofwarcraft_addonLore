local _,addon=...
addon.ConversationOptions={Register=function(r)
    local s=addon.Settings
    s.Register("dialogEnabled",{type="boolean",default=true})
    s.Register("speechSpeed",{type="number",default=addon.Conversation.DEFAULT_SPEED,min=20,max=120,step=1})
    s.Register("numberHotkeys",{type="boolean",default=true})
    r.RegisterChapter({id="dialogue",order=9,part="A história",title="Diálogo",description="A conversa em modo cinema, o pergaminho de missão e a janela de comércio."})
    r.RegisterOption("dialogue",{id="cinema",order=1,group="Conversa",kind="switch",field="dialogEnabled",title="Modo cinema",
        description="Substitui as janelas de conversa e de missão da Blizzard. Desligado, o jogo usa as janelas originais."})
    r.RegisterOption("dialogue",{id="speed",order=2,group="Conversa",kind="slider",field="speechSpeed",title="Velocidade da fala",
        description="Letras por segundo. Espaço sempre mostra a fala inteira."})
    r.RegisterOption("dialogue",{id="numbers",order=3,group="Conversa",kind="switch",field="numberHotkeys",title="Atalhos 1 a 9",
        description="Escolhe opções e recompensas pelo teclado. Espaço e Esc continuam disponíveis."})
    s.Register("merchantEnabled",{type="boolean",default=true})
    r.RegisterOption("dialogue",{id="merchant",order=4,group="Conversa",kind="switch",field="merchantEnabled",title="Janela de comércio",
        description="Substitui a janela de vendedor da Blizzard por um pergaminho ao lado da cena. Vale com o modo cinema ligado. Para vender, use o botão direito nas suas bolsas."})
end}
