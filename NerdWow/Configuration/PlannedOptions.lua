local _,addon=...
-- Capítulos do mockup que o addon ainda não tem: os do livro aprovado na 0.19.0 (SCHEMA do livro .cfg); na
-- Tela 2 nova eles são as páginas section.cw-page[data-page] de tela-2-configuracoes.html.
-- Ficam "em breve": as linhas do mockup aparecem desativadas, com o valor de exemplo do próprio mockup,
-- sem campo salvo e sem ação. Quando um recurso chegar, o dono dele registra o campo e a opção real.
local function side(a,b) return {{value="a",text=a},{value="b",text=b}} end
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
            {"slider","Tamanho dos botões",nil,{min=80,max=130,step=5,value=100,suffix="%"}},
            {"slider","Espaço entre botões",nil,{min=0,max=300,step=25,value=100,suffix="%"}},
            {"switch","Teclas de atalho",nil,{value=true}},
            {"switch","Espaços vazios","Mostra os botões ainda sem habilidade.",{value=true}},
            {"switch","Formas",nil,{value=true}},
            {"switch","Barra de experiência","De ponta a ponta, na base da tela.",{value=true}},
            {"switch","Barra de reputação","Facção acompanhada, de ponta a ponta no alto da tela.",{value=true}}}},
        {"Alvo e conjuração",{
            {"slider","Escala do centro","Ações, conjurações e alvo juntos.",{min=70,max=130,step=5,value=100,suffix="%"}},
            {"slider","Escala do alvo no centro",nil,{min=70,max=140,step=5,value=100,suffix="%"}},
            {"slider","Altura do centro",nil,{min=0,max=20,step=.5,value=0}},
            {"switch","Conjuração do alvo",nil,{value=true}},
            {"switch","Sua conjuração",nil,{value=true}}}}}},
    {id="map",order=4,title="Minimapa",description="O minimapa no canto da tela e o mapa do mundo.",groups={
        {"Minimapa",{
            {"slider","Escala","A missão em foco e as notificações descem junto.",{min=70,max=150,step=5,value=100,suffix="%"}},
            {"select","Canto da tela",nil,{value="a",values=side("Direita","Esquerda")}},
            {"switch","Nome do local",nil,{value=true}},
            {"switch","Relógio e coordenadas",nil,{value=true}},
            {"switch","Botões no aro","Rastreamento, calendário e zoom.",{value=true}}}},
        {"Mapa do mundo",{
            {"action","Mapa do mundo","M abre e fecha; Shift+M alterna janela e tela inteira. Escala, filtros, posição e alfinete ficam salvos no próprio mapa.",
                {button="Abrir o mapa"}}}}}},
    {id="party",order=5,title="Grupo",description="Os retratos de quem joga com você.",groups={
        {"Grupo",{
            {"switch","Mostrar o grupo",nil,{value=true}},
            {"slider","Escala dos retratos",nil,{min=70,max=150,step=5,value=100,suffix="%"}},
            {"slider","Altura",nil,{min=0,max=25,step=.5,value=0}}}}}},
    {id="notifications",order=6,title="Notificações",description="Os cartões de conversa que surgem no canto da tela.",groups={
        {"Cartões de conversa",{
            {"switch","Mostrar notificações",nil,{value=true}},
            {"select","Lado da tela",nil,{value="a",values=side("Direita","Esquerda")}},
            {"slider","Tempo na tela",nil,{min=3,max=15,step=.5,value=6.5,suffix=" s"}},
            {"slider","Quantas ao mesmo tempo",nil,{min=1,max=6,step=1,value=4}}}}}},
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
        r.RegisterChapter({id=chapter.id,order=chapter.order,title=chapter.title,description=chapter.description,soon=true})
        local order=0
        for _,group in ipairs(chapter.groups) do
            for _,row in ipairs(group[2]) do
                order=order+1
                local spec={id="planned"..order,order=order,group=group[1],kind=row[1],title=row[2],description=row[3]}
                for key,value in pairs(row[4]) do spec[key]=value end
                if spec.kind=="action" then spec.action="planned."..chapter.id end
                r.RegisterOption(chapter.id,spec)
            end
        end
    end
    -- Identidade de RP (antes "Personagem"): nome e título, ainda sem recurso.
    r.RegisterChapter({id="character",order=11,title="Identidade de RP",description="Como os NPCs e o diário chamam o seu personagem.",soon=true})
    r.RegisterOption("character",{id="name",order=1,group="Nome e título",kind="text",value="",placeholder="Nome de RP",title="Nome de RP",
        description="Substitui o nome do personagem nas falas exibidas e no que o app exportar. O diário guarda o texto original."})
    r.RegisterOption("character",{id="title",order=2,group="Nome e título",kind="text",value="",placeholder="Título do personagem",title="Título",
        description="Opcional, aparece ao lado do nome na exportação."})
end}
