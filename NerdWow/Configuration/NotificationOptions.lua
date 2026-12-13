local _,addon=...
-- Capítulo Notificações (Roadmap 3.11 e 3.14, Dev/Notificações.md): a página Notificações de tela-2-configuracoes.html.
-- Todos os campos são de interface e moram nos perfis (profile=true). Substitui o capítulo "em breve" da 0.19.0.
addon.NotificationOptions={Register=function(r)
    local s=addon.Settings
    r.RegisterChapter({id="notifications",order=6,title="Notificações",
        description="Cartões breves abaixo do minimapa: conversas, missões, sussurros, itens, convites e pedidos. O mais novo entra no alto; "
            .."o mouse em cima pausa; arrastar para a direita dispensa. Tudo fica no histórico do sino, só nesta sessão."})
    local function switch(field,default,order,group,title,description)
        s.Register(field,{type="boolean",default=default,profile=true})
        r.RegisterOption("notifications",{id=field,field=field,kind="switch",order=order,group=group,title=title,description=description})
    end
    local live,types,blizzard="Cartões ao vivo","Tipos ao vivo","Alertas da Blizzard"
    switch("ntfEnabled",true,1,live,"Mostrar notificações","Desligado, o sino continua guardando tudo nesta sessão.")
    s.Register("ntfDuration",{type="number",default=6.5,min=3,max=15,step=.5,profile=true})
    r.RegisterOption("notifications",{id="ntfDuration",field="ntfDuration",kind="slider",suffix=" s",order=2,group=live,title="Tempo na tela",
        description="Sussurros, convites e pedidos ficam o dobro."})
    s.Register("ntfMax",{type="number",default=4,min=1,max=6,step=1,profile=true})
    r.RegisterOption("notifications",{id="ntfMax",field="ntfMax",kind="slider",order=3,group=live,title="Quantas ao mesmo tempo",
        description="As mais antigas vão para o histórico (+N)."})
    switch("ntfTypewriter",true,4,live,"Falas letra a letra","Como a conversa com o NPC; com “Reduzir movimento”, aparecem inteiras.")
    switch("ntfCombat",false,5,live,"Em combate, só as importantes","Sussurros, convites e pedidos; o resto espera e vira um resumo ao sair do combate.")
    switch("ntfSound",false,6,live,"Som","O som de alerta do jogo quando um cartão entra.")
    r.RegisterOption("notifications",{id="ntfPosition",order=7,group=live,kind="info",title="Posição",fullWidth=true,value="Abaixo do minimapa",
        description="Alinhadas à direita do minimapa; desviam do rastreador de objetivos e das janelas abertas do NerdWow. Sem espaço, "
            .."ficam discretas: o sino guarda e toca."})
    switch("ntfTalk",true,10,types,"Conversas","Falas de NPC fora do modo cinema (cabeça falante e sussurros de NPC).")
    switch("ntfQuest",true,11,types,"Missões","Aceita e concluída, com “Ver missão”.")
    switch("ntfWhisper",true,12,types,"Sussurros","Responde no próprio cartão quando o jogo permite enviar.")
    switch("ntfLoot",true,13,types,"Itens e conquistas","Saque na cor da qualidade; repetidos viram “×N”.")
    -- Melhoria da 0.24.0: qualidade mínima do saque (o lixo cinza não ocupa a pilha; continua no histórico).
    local qualities={}
    for index,text in ipairs({"Inferior","Comum","Incomum","Raro","Épico"}) do qualities[index]={value=tostring(index-1),text=text} end
    s.Register("ntfLootQuality",{type="string",default="1",values=qualities,profile=true})
    r.RegisterOption("notifications",{id="ntfLootQuality",field="ntfLootQuality",kind="select",order=14,group=types,title="Qualidade mínima dos itens",
        description="Itens abaixo dela vão só para o histórico."})
    switch("ntfGroup",true,15,types,"Grupo","Convites com Aceitar e Rejeitar.")
    switch("ntfProf",true,16,types,"Profissões","Pedidos de criação pessoais novos e concluídos.")
    switch("ntfExplore",true,17,types,"Exploração","“Descoberto”, com “Ver no mapa”.")
    switch("ntfLevel",true,18,types,"Nível e reputação","Subida de nível, de posição e de renome.")
    -- 0.24.0: só o alerta de conquista da Blizzard pode sair sem contaminar (AlertFrame:UnregisterEvent). Os demais ficam.
    switch("ntfHideAchievementAlert",false,30,blizzard,"Esconder o alerta de conquista da Blizzard",
        "O cartão do NerdWow substitui o alerta grande. Desligado, os dois aparecem.")
    r.RegisterOption("notifications",{id="ntfBlizzardOthers",order=31,group=blizzard,kind="info",title="Demais alertas da Blizzard",fullWidth=true,value="Visíveis",
        description="Nível, renome e as mensagens amarelas do centro da tela (missão aceita, local descoberto) passam por quadros que o jogo "
            .."usa para muitas outras coisas: escondê-los por addon contamina (taint) a interface. Ficam visíveis junto com o cartão."})
end}
