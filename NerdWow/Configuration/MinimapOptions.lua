local _,addon=...
-- Capítulo Minimapa (Roadmap 3.5 e 3.11, Dev/Minimapa.md): as opções do minimapa redesenhado que têm fonte real no
-- jogo. Todos os campos são de interface e moram nos perfis (profile=true). Substitui o capítulo "em breve" da 0.19.0.
addon.MinimapOptions={Register=function(r)
    local s=addon.Settings
    r.RegisterChapter({id="map",order=4,title="Minimapa",
        description="O minimapa do jogo com o aro e a faixa do NerdWow: nome do local na cor do território, rastreamento, "
            .."calendário, correio, zoom, coordenadas e relógio. Mova e mude a escala no Modo de edição."})
    local function switch(field,default,order,group,title,description)
        s.Register(field,{type="boolean",default=default,profile=true})
        r.RegisterOption("map",{id=field,field=field,kind="switch",order=order,group=group,title=title,description=description})
    end
    local function select(field,default,values,order,group,title,description)
        s.Register(field,{type="string",default=default,values=values,profile=true})
        r.RegisterOption("map",{id=field,field=field,kind="select",order=order,group=group,title=title,description=description})
    end
    local main,parts,clock,native="Minimapa","No minimapa","Relógio e coordenadas","Botões do jogo"
    switch("minimapEnabled",true,1,main,"Minimapa do NerdWow",
        "Desligado, o minimapa da Blizzard volta exatamente como era, no lugar do Modo de edição do jogo.")
    s.Register("minimapSize",{type="number",default=100,min=70,max=150,step=5,profile=true})
    r.RegisterOption("map",{id="minimapSize",field="minimapSize",kind="slider",suffix="%",order=2,group=main,title="Tamanho do mapa",
        description="Só o disco; a faixa, o relógio e as notificações abaixo acompanham."})
    local zoom={{value="keep",text="Manter o do jogo"}}
    for level=0,5 do zoom[#zoom+1]={value=tostring(level),text=level==0 and "1 · mais longe" or level==5 and "6 · mais perto" or tostring(level+1)} end
    select("minimapZoomOnEnter","keep",zoom,3,main,"Zoom ao entrar",
        "Nível do zoom do jogo ao entrar no mundo e a cada troca de zona. O jogo tem 6 níveis.")
    switch("minimapZone",true,10,parts,"Nome do local","Na cor do território, como no jogo; clique abre o mapa.")
    switch("minimapTracking",true,11,parts,"Rastreamento","A lupa abre o menu de rastreamento do jogo.")
    switch("minimapCalendar",true,12,parts,"Calendário","Com o dia do mês; pisca quando há convites pendentes.")
    switch("minimapZoomButtons",true,13,parts,"Aproximar e afastar","Na borda do mapa. A roda do mouse continua mudando o zoom.")
    switch("minimapMail",true,14,parts,"Aviso de correio","Na borda, com os remetentes na dica do jogo (nunca gravados).")
    switch("minimapCompartment",true,15,parts,"Addons","Botão na borda com o compartimento de addons do jogo.")
    -- 0.26.2: a opção "Ondas no sinal" (minimapPing) saiu com as ondas; o sinal é o nativo do Minimap. O valor guardado
    -- em perfis antigos é ignorado (campo desconhecido, Configuration/Profiles.lua).
    switch("minimapClock",true,20,clock,"Relógio","Hora local ou do reino, como escolhido no relógio do jogo; clique abre cronômetro e alarme.")
    select("minimapClockFormat","game",{{value="game",text="Como no jogo"},{value="24",text="24 horas"},{value="12",text="12 horas"}},
        21,clock,"Formato do relógio","“Como no jogo” segue a opção de 24 horas do relógio da Blizzard.")
    switch("minimapCoords",true,22,clock,"Coordenadas","No pé do mapa. Em instâncias, onde o jogo não informa a posição, aparece um traço.")
    select("minimapCoordsFormat","game",{{value="game",text="Como no jogo"},{value="tenths",text="Com décimos"},{value="integer",text="Inteiras"}},
        23,clock,"Casas das coordenadas","“Como no jogo” segue a opção de coordenadas com décimos do jogo.")
    -- 0.26.0: o que o NerdWow troca fica escondido por transparência (SetAlpha) e sem clique (EnableMouse), nunca por
    -- Hide, reparent ou movimento. Problemas/Minimapa-botões-nativos.md acompanha a prova no Retail.
    select("minimapNatives","hide",{{value="hide",text="Escondidos"},{value="show",text="Visíveis"}},30,native,
        "Botões do jogo que o NerdWow troca","Nome da zona, rastreamento, calendário, correio, relógio, zoom, coordenadas e "
            .."compartimento de addons da Blizzard. Dificuldade da instância, pedidos de criação e a página da expansão ficam sempre.")
end}
