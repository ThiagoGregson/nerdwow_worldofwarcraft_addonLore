local _,addon=...
-- Papéis tipográficos e escala única (Fase 3.0a, Tipografia.md). Lua puro: recebe a altura
-- física da tela, os pixels por unidade UI e o percentual do controle "Tamanho do texto".
-- Os renderizadores escolhem só o papel; face (peso da Noto Sans) e tamanho saem daqui.
local Typography={MINIMUM=13}
addon.Typography=Typography
-- Escala de quatro tamanhos do mockup, mais a abertura (títulos de cinema e nomes de local)
-- e a capitular, que ocupa duas linhas do corpo.
local STEPS={small=.85,normal=1,medium=1.15,large=1.3,opening=1.6,initial=2}
-- face: regular, italic, semibold ou bold. step: um dos degraus acima.
local ROLES={
    title={face="bold",step="large"},        -- títulos: missão, capítulo, bolsa, NPC no pergaminho
    opening={face="semibold",step="opening"},-- nome do local no cinema
    name={face="semibold",step="medium"},    -- nomes: interlocutor, item em destaque
    heading={face="semibold",step="normal"}, -- seções, abas e botões
    body={face="regular",step="normal"},     -- texto corrido, listas e campos
    speech={face="regular",step="normal"},   -- fala da legenda
    italic={face="italic",step="normal"},    -- texto corrido em itálico (sabor, espera)
    note={face="regular",step="small"},      -- notas, descrições e dicas
    caption={face="italic",step="small"},    -- chamadas e subtítulos em itálico
    number={face="semibold",step="small"},   -- teclas, tempos, contagens e números em barras
    initial={face="bold",step="initial"},    -- capitular
}
-- Janelas do NerdWow (Componentes-visuais.md). REGRA OBRIGATÓRIA de 19/12/2026 (Decisões-confirmadas.md, "Usabilidade e
-- texto"): todo texto usa um degrau da escala única (nota, corpo, médio, título e a abertura para um número em destaque).
-- O mockup define a composição, não o tamanho da letra: nenhum papel tem razão própria abaixo da nota.
local WINDOW={
    winTitle={face="bold",step="large"},          -- título da janela
    winSubtitle={face="italic",step="small"},     -- subtítulo
    winClose={face="regular",step="large"},       -- "×" de fechar (mesma altura do título)
    winSearch={face="regular",step="normal"},     -- campo de busca
    winSearchHint={face="italic",step="normal"},  -- dica do campo de busca
    winNavGroup={face="semibold",step="small"},   -- grupo do índice (caixa alta)
    winNav={face="medium",step="normal"},         -- item do índice, aba e título de linha
    winNavCurrent={face="semibold",step="normal"},-- item atual do índice
    winCount={face="semibold",step="small"},      -- contador
    winPage={face="bold",step="large"},           -- título da página
    winLead={face="regular",step="small"},        -- frase da página
    winGroup={face="semibold",step="small"},      -- título de grupo (caixa alta)
    winRow={face="semibold",step="normal"},       -- título da linha: o corpo das janelas
    winRowNote={face="regular",step="small"},     -- descrição da linha
    winBadge={face="bold",step="small"},          -- selo "em breve" (caixa alta)
    winSegment={face="semibold",step="normal"},   -- seleção segmentada e filtros
    winButton={face="semibold",step="normal"},    -- botões
    winValue={face="semibold",step="normal"},     -- valor de controle
    winStatic={face="semibold",step="normal"},    -- valor de informação
    winCode={face="medium",step="small"},         -- código
    winCardTitle={face="semibold",step="medium"}, -- título de cartão e de detalhe
    winCardNote={face="regular",step="small"},    -- nota de cartão
    winStat={face="semibold",step="large"},       -- indicador (número grande)
    winEconomyGold={face="bold",step="opening"},  -- saldo em destaque na aba Personagem
    winStatNote={face="regular",step="small"},    -- legenda do indicador
    winSaved={face="italic",step="small"},        -- aviso de salvo
    winProfile={face="regular",step="small"},     -- perfil
    winProfileName={face="semibold",step="small"},-- nome do perfil
    winEmpty={face="italic",step="normal"},       -- lista vazia
    -- Carimbo do modo de edição e etiqueta do modo de edição.
    bookStamp={face="bold",step="small"},
    editLabel={face="bold",step="small"},
}
local ORDER={"title","opening","name","heading","body","speech","italic","note","caption","number","initial"}
for _,role in ipairs({"winTitle","winSubtitle","winClose","winSearch","winSearchHint","winNavGroup","winNav","winNavCurrent",
    "winCount","winPage","winLead","winGroup","winRow","winRowNote","winBadge","winSegment","winButton","winValue","winStatic",
    "winCode","winCardTitle","winCardNote","winStat","winEconomyGold","winStatNote","winSaved","winProfile","winProfileName","winEmpty",
    "bookStamp","editLabel"}) do ROLES[role]=WINDOW[role]; ORDER[#ORDER+1]=role end
Typography.STEPS=STEPS
local function positive(value)
    return type(value)=="number" and value>0 and value<math.huge
end
-- Lista dos papéis, em ordem estável, com face e degrau (cópia).
function Typography.Roles()
    local result={}
    for _,role in ipairs(ORDER) do result[#result+1]={role=role,face=ROLES[role].face,step=ROLES[role].step} end
    return result
end
-- Face do papel, ou nil quando o papel não existe (o adaptador recusa).
function Typography.Face(role)
    local spec=ROLES[role]
    return spec and spec.face or nil
end
-- Referência de leitura (REGRA OBRIGATÓRIA de 19/12/2026): o corpo do Menu do jogo (Integration/Corners.lua,
-- UI.LayoutMenu: max(15p, .52u), com u = 32 px CSS e p = altura/1080) vale .52·32/1080 da altura física. O corpo da escala
-- nunca fica abaixo dele; em 4K ele supera a fórmula linear (33,28 px contra 33 px).
Typography.READING=.52*32/1080
-- Corpo físico (px) para a altura física e o percentual do "Tamanho do texto".
function Typography.PhysicalBody(physicalHeight,percent)
    return math.max(Typography.MINIMUM,math.max(3+physicalHeight/72,Typography.READING*physicalHeight)*(percent or 100)/100)
end
-- Corpo físico (px) do Menu do jogo na mesma altura e no mesmo "Tamanho do texto" (max(15p, .52u)).
function Typography.MenuBody(physicalHeight,percent)
    return math.max(15/1080,Typography.READING)*physicalHeight*(percent or 100)/100
end
-- Área de clique mínima (autoteste, verificação click_area): cada lado de um controle visível e clicável mede pelo
-- menos CLICK vezes o corpo físico da escala.
Typography.CLICK=1.25
-- Todas as medidas aqui são números simples. O adaptador fornece a altura física do cliente e os pixels por unidade de
-- UI, já com a conversão de 768 unidades.
function Typography.Build(physicalHeight,pixelsPerUIUnit,percent)
    if percent==nil then percent=100 end
    if not positive(physicalHeight) or not positive(pixelsPerUIUnit)
        or type(percent)~="number" or percent<80 or percent>140 or percent%5~=0 then
        return nil,"invalid_typography"
    end
    local physicalBody=Typography.PhysicalBody(physicalHeight,percent)
    local result={minimum=Typography.MINIMUM/pixelsPerUIUnit,pixelsPerUIUnit=pixelsPerUIUnit,
        physicalHeight=physicalHeight,percent=percent,physicalBody=physicalBody}
    for step,ratio in pairs(STEPS) do
        result[step]=math.max(Typography.MINIMUM,physicalBody*ratio)/pixelsPerUIUnit
    end
    -- Cada papel recebe o tamanho do seu degrau: t.title, t.body, t.note, t.winRow...
    for role,spec in pairs(ROLES) do result[role]=result[spec.step] end
    result.unit=result.body/18
    result.line=result.body*1.45
    result.gap=result.body*.15
    return result
end
