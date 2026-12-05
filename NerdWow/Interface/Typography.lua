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
local ORDER={"title","opening","name","heading","body","speech","italic","note","caption","number","initial"}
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
-- All dimensions here are plain numbers. The adapter supplies the client's
-- physical height and pixels per UI unit, including its 768-unit conversion.
function Typography.Build(physicalHeight,pixelsPerUIUnit,percent)
    if percent==nil then percent=100 end
    if not positive(physicalHeight) or not positive(pixelsPerUIUnit)
        or type(percent)~="number" or percent<80 or percent>140 or percent%5~=0 then
        return nil,"invalid_typography"
    end
    local physicalBody=math.max(Typography.MINIMUM,(3+physicalHeight/72)*percent/100)
    local result={minimum=Typography.MINIMUM/pixelsPerUIUnit,pixelsPerUIUnit=pixelsPerUIUnit,
        physicalHeight=physicalHeight,percent=percent}
    for step,ratio in pairs(STEPS) do
        result[step]=math.max(Typography.MINIMUM,physicalBody*ratio)/pixelsPerUIUnit
    end
    -- Cada papel recebe o tamanho do seu degrau: t.title, t.body, t.note...
    for role,spec in pairs(ROLES) do result[role]=result[spec.step] end
    result.unit=result.body/18
    result.line=result.body*1.45
    result.gap=result.body*.15
    return result
end
