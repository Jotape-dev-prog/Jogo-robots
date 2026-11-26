--!strict
-- Valores de economia. Todos os números de balanceamento ficam aqui para a planilha de balanceamento.

local Rarity = require(script.Parent.Rarity)
local Items = require(script.Parent.Items)

local Economy = {}

Economy.StartingCash = 250
Economy.RollCost = 100 -- custo por giro da roleta
Economy.MaxSimultaneousRolls = 5
-- Preço das peças e armas (é o valor de venda e o valor mostrado nos pedestais e no inventário).
-- Preço do tier t = Base × Growth^(t-1), arredondado para 2 algarismos ($4, $14, $49, $170, $600,
-- $2.1K, $7.4K, $26K, $90K). Growth > 3: fundir 3 peças vale ~17% mais que vender as 3.
-- Com estes números um giro de $100 vale em média $44 (sorte ×1) e nunca passa de $100, nem com
-- a sorte no limite (×25): girar com Auto-Vender não dá lucro. Conta em docs/precificacao_pecas.py.
Economy.ItemPrice = { Base = 4, Growth = 3.5 }

Economy.DefeatCashLossPercent = 0.10 -- perda ao sofrer 3 invasões
Economy.PvpDeathCashLossPercent = 0.05

-- Upgrades base: custo = Base × Growth^nível
Economy.Upgrades = {
	KillValue = { Base = 300, Growth = 1.6, Max = 50, PerLevel = 0.10 }, -- +10% valor por abate
	Rolls = { Base = 1500, Growth = 4, Max = 4, PerLevel = 1 }, -- +1 giro simultâneo (1 → 5)
	Luck = { Base = 1000, Growth = 1.8, Max = 30, PerLevel = 0.10 }, -- +10% sorte
	Grid = { Base = 800, Growth = 3, Max = 5, PerLevel = 1 }, -- +1 coluna no grid (2 → 7 colunas = 8 → 28 robôs)
}

Economy.RebirthCashMultiplier = 0.5 -- +50% moeda por rebirth

-- Rebirth: zera dinheiro, hordas, upgrades e fábrica; mantém inventário e robôs.
-- Requisito do rebirth nº n (0 = primeiro): chegar à horda Wave e ter Cost de dinheiro.
Economy.Rebirth = {
	BaseWave = 20,
	WavePerRebirth = 10,
	BaseCost = 20000,
	CostGrowth = 4,
	-- Loot extra: giros grátis com sorte multiplicada
	BonusRollsBase = 5,
	BonusRollsPerRebirth = 2,
	BonusLuck = 3,
}

function Economy.RebirthRequirement(rebirths: number): (number, number)
	local r = Economy.Rebirth
	return r.BaseWave + r.WavePerRebirth * rebirths, math.floor(r.BaseCost * r.CostGrowth ^ rebirths)
end

function Economy.RebirthBonusRolls(rebirths: number): number
	-- rebirths = quantos já tinha ANTES deste
	return Economy.Rebirth.BonusRollsBase + Economy.Rebirth.BonusRollsPerRebirth * rebirths
end

function Economy.CashMultiplier(rebirths: number): number
	return 1 + rebirths * Economy.RebirthCashMultiplier
end

-- Fábrica: 3 andares × 2 linhas. Linhas são compradas em ordem; andares altos multiplicam a renda.
Economy.Factory = {
	Floors = 3,
	LinesPerFloor = 2,
	LineBaseCost = 500,
	LineCostGrowth = 3, -- linha n custa Base × Growth^(n-1) (Beta: era 4; o 3º andar levava horas para se pagar)
	FloorMultiplier = { 1, 4, 16 }, -- Beta: era {1, 3, 9}
	BaseIncomePerSecond = 2, -- linha sem trabalhador
	-- peso de cada peça do trabalhador: renda × Multiplier(tier)^peso
	WorkerWeights = {
		-- Beta: pesos menores (soma 0,8; era 1,25) para a fábrica não superar as hordas cedo demais
		Torso = 0.3, -- capacidade de carga
		Arms = 0.25, -- velocidade de montagem
		Legs = 0.15, -- velocidade de locomoção
		Head = 0.1, -- eficiência de navegação
	},
}

function Economy.FactoryLineIds(): { string }
	local ids = {}
	for floor = 1, Economy.Factory.Floors do
		for line = 1, Economy.Factory.LinesPerFloor do
			table.insert(ids, `{floor}-{line}`)
		end
	end
	return ids
end

function Economy.FactoryLineCost(lineId: string): number
	local ids = Economy.FactoryLineIds()
	local index = table.find(ids, lineId) or 1
	return math.floor(Economy.Factory.LineBaseCost * Economy.Factory.LineCostGrowth ^ (index - 1))
end

-- Renda por segundo de uma linha (sem rebirth). worker = { Head, Torso, Arms, Legs } com chaves de peças.
function Economy.LineIncome(lineId: string, worker: { [string]: any }): number
	if not worker.Unlocked then
		return 0
	end
	local floor = tonumber(string.match(lineId, "^(%d+)")) or 1
	local income = Economy.Factory.BaseIncomePerSecond * (Economy.Factory.FloorMultiplier[floor] or 1)
	for slot, weight in Economy.Factory.WorkerWeights do
		local item = Items.Parse(worker[slot])
		if item and item.Slot == slot then
			income *= Rarity.Multiplier(item.Tier) ^ weight
		end
	end
	return income
end

function Economy.FactoryIncome(lines: { [string]: any }): number
	local total = 0
	for lineId, worker in lines do
		total += Economy.LineIncome(lineId, worker)
	end
	return total
end

-- Giros por vez (= pedestais acesos na roleta) para um nível do upgrade "Rolls".
function Economy.RollCells(level: number?): number
	return math.min(1 + (level or 0), Economy.MaxSimultaneousRolls)
end

-- Arredonda para 2 algarismos significativos (preços redondos: 170, 2100, 26000...).
local function roundPrice(x: number): number
	if x < 100 then
		return math.floor(x + 0.5)
	end
	local step = 10 ^ (math.floor(math.log10(x)) - 1)
	return math.floor(x / step + 0.5) * step
end

local itemValues: { number } = {}
for tier = 1, Rarity.Count do
	itemValues[tier] = roundPrice(Economy.ItemPrice.Base * Economy.ItemPrice.Growth ^ (tier - 1))
end
Economy.ItemValues = itemValues

-- Preço de uma peça ou arma do tier (mesmo valor para qualquer tipo de peça ou arma).
function Economy.ItemValue(tier: number): number
	return itemValues[math.clamp(tier, 1, Rarity.Count)]
end

-- Quanto o jogador recebe ao vender (hoje = o preço cheio).
function Economy.SellValue(tier: number): number
	return Economy.ItemValue(tier)
end

function Economy.UpgradeCost(name: string, level: number): number?
	local def = (Economy.Upgrades :: any)[name]
	if not def or level >= def.Max then
		return nil
	end
	return math.floor(def.Base * def.Growth ^ level)
end

return Economy
