local _, addon = ...
-- Detalhe por permanência do mouse (0.58.0; Dev/Decisões-confirmadas.md, "Detalhe de item ao passar o mouse", 21/12/2026).
-- Regra única das grades e listas com painel de detalhe (Bolsas, Itens, Profissões e Organizador):
--   * o item sob o mouse só vira o selecionado do painel depois que o mouse fica parado sobre ele por Dwell.Delay
--     segundos (padrão 0,6 s; 0,2 a 2 s nas Configurações, campo detailDwell). Passar de passagem não troca;
--   * o clique comum seleciona na hora (é uma escolha do jogador, não uma passagem);
--   * Alt+clique fixa o item: o painel mantém o fixado até outro ser fixado ou a fixação ser desfeita (Alt+clique de
--     novo no mesmo item). Com um item fixado, passar o mouse e clicar não trocam o painel;
--   * a dica do jogo (tooltip) é das janelas e continua imediata: esta regra só decide o painel.
-- Sem relógio próprio: o temporizador vem de quem usa (options.timer, um C_Timer.NewTimer com Cancel) e só existe
-- enquanto o mouse está sobre a casa (Leave o cancela). Nada de OnUpdate, nada em repouso. As chaves são valores simples
-- (texto ou número) que a janela escolhe; payload vai junto para quem seleciona.
local Dwell = {}
addon.Dwell = Dwell

Dwell.DEFAULT = .6
Dwell.MIN = .2
Dwell.MAX = 2

-- Segundos válidos para o tempo de permanência (valor fora do intervalo ou não numérico: o padrão).
function Dwell.Delay(value)
    if type(value) ~= "number" or value ~= value then return Dwell.DEFAULT end
    return math.max(Dwell.MIN, math.min(Dwell.MAX, value))
end

-- options = {
--   timer(seconds, callback) -> objeto com Cancel() (obrigatório),
--   delay() -> segundos (opcional; padrão Dwell.DEFAULT),
--   select(key, payload, reason) (obrigatório; reason: "dwell", "click", "pin" ou "unpin"),
-- }
-- Devolve o seletor da janela: Enter, Leave, Click, Pin, Pinned, Waiting, Clear.
function Dwell.New(options)
    if type(options) ~= "table" or type(options.timer) ~= "function" or type(options.select) ~= "function" then
        error("Dwell.New exige timer e select")
    end
    local self = {}
    local pending, pendingKey, pinned, pinnedPayload
    local function cancel()
        if pending and pending.Cancel then pending:Cancel() end
        pending, pendingKey = nil, nil
    end
    -- Mouse entrou na casa: espera o tempo de permanência. Com item fixado, nada (o painel é do fixado).
    function self.Enter(key, payload)
        cancel()
        if key == nil or pinned ~= nil then return false end
        pendingKey = key
        local handle
        handle = options.timer(Dwell.Delay(options.delay and options.delay() or nil), function()
            if pending ~= handle or pinned ~= nil then return end
            pending, pendingKey = nil, nil
            options.select(key, payload, "dwell")
        end)
        pending = handle
        return true
    end
    -- Mouse saiu: a espera acaba (passagem de caminho não troca o painel).
    function self.Leave(key)
        if key == nil or key == pendingKey then cancel() end
    end
    -- Clique comum: seleciona na hora, menos com item fixado.
    function self.Click(key, payload)
        cancel()
        if key == nil or pinned ~= nil then return false end
        options.select(key, payload, "click")
        return true
    end
    -- Alt+clique: fixa; no item já fixado, desfaz. Devolve true quando fixou.
    function self.Pin(key, payload)
        cancel()
        if key == nil then return false end
        if pinned == key then
            pinned, pinnedPayload = nil, nil
            options.select(key, payload, "unpin")
            return false
        end
        pinned, pinnedPayload = key, payload
        options.select(key, payload, "pin")
        return true
    end
    function self.Pinned() return pinned, pinnedPayload end
    function self.Waiting() return pendingKey end
    -- Fecha a janela, troca de aba ou de dono: nada fixado nem esperando.
    function self.Clear()
        cancel()
        pinned, pinnedPayload = nil, nil
    end
    return self
end
