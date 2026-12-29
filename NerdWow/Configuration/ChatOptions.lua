local _,addon=...
local Chat=addon.Chat
Chat.Defaults={}
addon.ChatOptions={Register=function(r)
    r.RegisterChapter({id="chat",order=5.5,title="Chat",
        description="Ajuste a janela do segundo botão do canto esquerdo. As mudanças aparecem na hora."})
    local order=0
    local function option(field,title,kind,definition,description)
        order=order+1
        local group=order<=8 and "Mensagens" or order<=10 and "Destaques" or "Janela"
        if definition then
            definition.profile=true
            addon.Settings.Register(field,definition)
            Chat.Defaults[field]=definition.default
        end
        r.RegisterOption("chat",{id=field,field=field,kind=kind,title=title,group=group,order=order,
            description=description,suffix=kind=="slider" and "%" or nil,commit=kind=="text" or nil})
    end
    local function switch(field,title,default,description)
        option(field,title,"switch",{type="boolean",default=default},description)
    end
    local function selectOption(field,title,default,values)
        local list={}
        for _,item in ipairs(values) do list[#list+1]={value=item[1],text=item[2]} end
        option(field,title,"select",{type="string",default=default,values=list})
    end
    local function slider(field,title,min,max,default)
        option(field,title,"slider",{type="number",min=min,max=max,step=5,default=default})
    end
    selectOption("chatTs","Hora nas mensagens","hm",{{"off","Sem hora"},{"hm","21:04"},{"hms","21:04:33"}})
    selectOption("chatTagStyle","Estilo do canal","brackets",{{"pill","Etiqueta"},{"brackets","Colchetes"}})
    switch("chatAbbr","Abreviar canais",true)
    switch("chatBrackets","Nomes entre colchetes",false)
    switch("chatClass","Nome na cor da classe",true)
    switch("chatBright","Clarear nomes escuros",false)
    switch("chatRealm","Esconder o reino",false,"Nomes iguais de reinos diferentes continuam identificados.")
    selectOption("chatText","Cor do texto","game",{{"soft","Suave"},{"game","Como no jogo"},{"white","Branco"}})
    switch("chatMention","Destacar quando citam você",true)
    option("chatWords","Palavras destacadas","text",{type="string",default="",maxLength=120,
        validate=function(value) return not value:find("[%c|]") end},"Separe por vírgulas e pressione Enter para salvar.")
    slider("chatSize","Tamanho do texto",80,160,100)
    selectOption("chatDensity","Espaçamento das linhas","normal",{{"compact","Compacto"},{"normal","Normal"},{"wide","Amplo"}})
    slider("chatBgA","Fundo das mensagens",0,100,0)
    slider("chatFrameA","Moldura",0,100,100)
    switch("chatShadow","Sombra no texto",true)
    option("chatPinned","Manter visível (alfinete)","switch",nil,"Usa o mesmo estado do alfinete da janela.")
end}
