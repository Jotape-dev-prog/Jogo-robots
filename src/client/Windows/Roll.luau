--!strict
-- Janela da roleta (botão "Roleta" do menu), no mesmo estilo dos painéis da base:
--   • à esquerda, as chances por raridade (já com sorte) — a mesma fórmula do servidor
--     (Rarity.Odds), exigência para caixas pagas;
--   • no meio, os botões de girar e as opções (Auto-Fundir, Auto-Vender, animação);
--   • à direita, os itens do último giro em cartões na cor da raridade.
-- O giro também aparece nos pedestais da base (RollStation), para quem estiver por perto.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Rarity = require(Shared.Config.Rarity)
local Economy = require(Shared.Config.Economy)
local Items = require(Shared.Config.Items)

local Ui = require(script.Parent.Parent.Ui)
local Cards = require(script.Parent.Parent.Cards)
local State = require(script.Parent.Parent.State)
local Sound = require(script.Parent.Parent.SoundController)
local FxController = require(script.Parent.Parent.FxController)

local T = Ui.Theme

local Roll = {}

local resultsArea: ScrollingFrame
local oddsPanel: Frame
local controls: Frame
local spinning = false
local skipAnimation = false
local lastSignature = ""

local function luck(data: any): number
	return 1 + (data.Upgrades.Luck or 0) * Economy.Upgrades.Luck.PerLevel
end

-- Cor de fundo de um cartão de raridade (degradê do tom claro para o escuro).
local function tierColors(tier: number): { Color3 }
	local c = Rarity.Get(tier).Color
	return { c:Lerp(Color3.new(1, 1, 1), 0.25), c:Lerp(Color3.new(0, 0, 0), 0.35) }
end

local function showResults(results: { any }, fused: number)
	Ui.Clear(resultsArea)
	table.sort(results, function(a, b)
		return a.Tier > b.Tier
	end)
	for i, r in results do
		local tier = Rarity.Get(r.Tier)
		local tile = Cards.Shell(resultsArea, tierColors(r.Tier), UDim2.fromOffset(120, 96))
		tile.LayoutOrder = i
		local name = Items.DisplayName(r.Key):gsub(" " .. tier.Name, "")
		Cards.Text(tile, tier.Name, UDim2.fromScale(0.9, 0.26), UDim2.fromScale(0.05, 0.08))
		Cards.Text(tile, name, UDim2.fromScale(0.9, 0.3), UDim2.fromScale(0.05, 0.36))
		Cards.Text(
			tile,
			if r.Sold
				then `vendido +{Cards.Money(Economy.SellValue(r.Tier))}`
				else Cards.Money(Economy.SellValue(r.Tier)),
			UDim2.fromScale(0.9, 0.2),
			UDim2.fromScale(0.05, 0.72),
			{ TextColor3 = if r.Sold then Color3.fromRGB(255, 200, 120) else Color3.fromRGB(170, 255, 130) }
		)
		-- entra com um "pop"
		local scale = Instance.new("UIScale")
		scale.Scale = 0.4
		scale.Parent = tile
		TweenService:Create(
			scale,
			TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out, 0, false, (i - 1) * 0.05),
			{ Scale = 1 }
		):Play()
	end
	if fused > 0 then
		Ui.Toast(`Auto-Fundir: {fused} fusões`, T.Good)
	end
	-- Raridade alta: explosão da cor do tier em volta do personagem.
	local best = results[1]
	if best and best.Tier >= 4 then
		FxController.BurstAtPlayer(Rarity.Get(best.Tier).Color, 0.6 + best.Tier * 0.12)
	end
end

local function doRoll(count: number)
	if spinning then
		return
	end
	spinning = true
	Sound.Play("RollSpin")
	if not skipAnimation then
		-- Suspense curto: pisca cores de tiers aleatórios antes de revelar.
		Ui.Clear(resultsArea)
		local flash = Cards.Text(resultsArea, "GIRANDO...", UDim2.fromOffset(250, 60), UDim2.new())
		for _ = 1, 6 do
			flash.TextColor3 = Rarity.Get(math.random(1, 7)).Color
			task.wait(0.08)
		end
	end
	local result = State.Call("Roll", count)
	spinning = false
	if result and result.Ok then
		local best = 1
		for _, r in result.Results do
			best = math.max(best, r.Tier)
		end
		Sound.PlayReveal(best)
		showResults(result.Results, result.Fused)
	else
		Ui.Clear(resultsArea)
	end
end

local function drawOdds(data: any)
	Ui.Clear(oddsPanel)
	local card = Cards.Shell(oddsPanel, Cards.Palette.Purple, UDim2.fromScale(1, 1))
	Cards.Text(card, "Chances", UDim2.fromScale(0.9, 0.08), UDim2.fromScale(0.05, 0.025))
	Cards.Text(
		card,
		`sorte x{string.format("%.1f", luck(data))}`,
		UDim2.fromScale(0.9, 0.055),
		UDim2.fromScale(0.05, 0.105),
		{ TextColor3 = Color3.fromRGB(170, 255, 130) }
	)
	local odds = Rarity.Odds(luck(data))
	local rowHeight = 0.074
	for i, odd in odds do
		local tier = Rarity.Get(i)
		local top = 0.175 + (i - 1) * rowHeight
		local row = Instance.new("Frame")
		row.BackgroundColor3 = Color3.fromRGB(30, 22, 50)
		row.BackgroundTransparency = 0.55
		row.Size = UDim2.fromScale(0.9, rowHeight - 0.01)
		row.Position = UDim2.fromScale(0.05, top)
		local rowCorner = Instance.new("UICorner")
		rowCorner.CornerRadius = UDim.new(0.3, 0)
		rowCorner.Parent = row
		row.Parent = card
		Cards.Text(row, tier.Name, UDim2.fromScale(0.42, 0.8), UDim2.fromScale(0.03, 0.1), {
			TextColor3 = tier.Color,
			TextXAlignment = Enum.TextXAlignment.Left,
			StrokeThickness = 2,
		})
		local text = if odd >= 0.1 then string.format("%.2f%%", odd) else string.format("%.4f%%", odd)
		Cards.Text(row, text, UDim2.fromScale(0.3, 0.62), UDim2.fromScale(0.43, 0.19), {
			TextXAlignment = Enum.TextXAlignment.Right,
			StrokeThickness = 1.5,
		})
		-- preço do tier (valor de venda)
		Cards.Text(
			row,
			Cards.Money(Economy.ItemValue(i)),
			UDim2.fromScale(0.23, 0.7),
			UDim2.fromScale(0.75, 0.15),
			{
				TextColor3 = Color3.fromRGB(150, 255, 110),
				TextXAlignment = Enum.TextXAlignment.Right,
				StrokeThickness = 1.5,
			}
		)
	end
	Cards.Text(
		card,
		"80% peças • 20% armas • $ = valor",
		UDim2.fromScale(0.9, 0.05),
		UDim2.fromScale(0.05, 0.84 + 0.03),
		{
			TextColor3 = Color3.fromRGB(230, 215, 255),
			StrokeThickness = 1.5,
		}
	)
end

-- Botão de opção (liga/desliga) no estilo dos cartões.
local function toggle(parent: Instance, text: string, on: boolean, top: number, onClick: () -> ())
	local button = Cards.PriceButton(
		parent,
		text,
		if on then "buy" else "max",
		UDim2.fromScale(0.9, 0.11),
		UDim2.fromScale(0.95, top + 0.11),
		onClick
	)
	return button
end

local function drawControls(data: any)
	Ui.Clear(controls)
	local cells = Economy.RollCells(data.Upgrades.Rolls)
	local card = Cards.Shell(controls, Cards.Palette.Red, UDim2.fromScale(1, 1))
	Cards.Icon(card, "Rolls", "🎲", UDim2.fromScale(0.5, 0.2), UDim2.fromScale(0.25, 0.02))
	-- Girar 1 e girar todos os pedestais
	local one = Economy.RollCost
	Cards.PriceButton(
		card,
		`Girar x1  {Cards.Money(one)}`,
		if data.Cash >= one then "buy" else "off",
		UDim2.fromScale(0.9, 0.13),
		UDim2.fromScale(0.95, 0.37),
		function()
			task.spawn(doRoll, 1)
		end
	)
	if cells > 1 then
		local all = cells * Economy.RollCost
		Cards.PriceButton(
			card,
			`Girar x{cells}  {Cards.Money(all)}`,
			if data.Cash >= all then "buy" else "off",
			UDim2.fromScale(0.9, 0.13),
			UDim2.fromScale(0.95, 0.52),
			function()
				task.spawn(doRoll, cells)
			end
		)
	end
	local s = data.Settings
	toggle(card, if s.AutoFuse then "Auto-Fundir: ON" else "Auto-Fundir: OFF", s.AutoFuse, 0.55, function()
		State.Call("SetAutoSettings", not s.AutoFuse, s.AutoSellBelowTier)
	end)
	local sellText = if s.AutoSellBelowTier == 0
		then "Auto-Vender: OFF"
		else `Vende < {Rarity.Get(s.AutoSellBelowTier).Name}`
	toggle(card, sellText, s.AutoSellBelowTier > 0, 0.68, function()
		-- 0 (desligado) → 2 (vende Comum) → 3 → 4 → 0
		local nextValue = if s.AutoSellBelowTier >= 4
			then 0
			elseif s.AutoSellBelowTier == 0 then 2
			else s.AutoSellBelowTier + 1
		State.Call("SetAutoSettings", s.AutoFuse, nextValue)
	end)
	toggle(
		card,
		if skipAnimation then "Animação: OFF" else "Animação: ON",
		not skipAnimation,
		0.81,
		function()
			skipAnimation = not skipAnimation
			lastSignature = ""
			drawControls(data)
		end
	)
end

-- Só redesenha quando algo que aparece muda (o dinheiro muda a cada abate).
local function signature(data: any): string
	local cells = Economy.RollCells(data.Upgrades.Rolls)
	return table.concat({
		tostring(data.Upgrades.Luck or 0),
		tostring(cells),
		tostring(data.Cash >= Economy.RollCost),
		tostring(data.Cash >= cells * Economy.RollCost),
		tostring(data.Settings.AutoFuse),
		tostring(data.Settings.AutoSellBelowTier),
		tostring(skipAnimation),
	}, "|")
end

local function refresh(force: boolean?)
	local data = State.Data
	if not data then
		return
	end
	local sig = signature(data)
	if not force and sig == lastSignature then
		return
	end
	lastSignature = sig
	drawOdds(data)
	drawControls(data)
end

function Roll.Create(): Ui.Window
	local window = Ui.Window("Roll", "🎰 Roleta", Vector2.new(790, 460))
	local body = window.Body

	oddsPanel = Ui.Frame(body, UDim2.new(0, 280, 1, 0), T.Background, 1)

	controls = Ui.Frame(body, UDim2.new(0, 200, 1, 0), T.Background, 1)
	controls.Position = UDim2.fromOffset(292, 0)

	resultsArea = Ui.Grid(body, UDim2.new(1, -510, 1, 0), UDim2.fromOffset(120, 96), 10)
	resultsArea.Position = UDim2.fromOffset(506, 0)
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 6)
	pad.PaddingLeft = UDim.new(0, 6)
	pad.Parent = resultsArea

	window.OnOpen(function()
		refresh(true)
	end)
	State.OnChange(function()
		if window.IsOpen() then
			refresh()
		end
	end)
	return window
end

return Roll
