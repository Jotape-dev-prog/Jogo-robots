--!strict
-- Janela da roleta (botão "Roleta" do menu), no mesmo estilo dos painéis da base:
--   • à esquerda, as chances por raridade (já com sorte) e o preço de compra de cada tier — a mesma
--     fórmula do servidor (Rarity.Odds), exigência para caixas pagas;
--   • no meio, o botão de girar (grátis, com recarga) e as opções (Auto-Fundir, animação);
--   • à direita, os itens à venda nos pedestais da base, com o botão de comprar.
-- Girar e comprar aqui é o mesmo que na máquina e nos pedestais da base (RollStation).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local Rarity = require(Shared.Config.Rarity)
local Economy = require(Shared.Config.Economy)
local Items = require(Shared.Config.Items)

local Ui = require(script.Parent.Parent.Ui)
local Cards = require(script.Parent.Parent.Cards)
local State = require(script.Parent.Parent.State)
local RollStation = require(script.Parent.Parent.RollStation)

local T = Ui.Theme

local Roll = {}

local resultsArea: ScrollingFrame
local oddsPanel: Frame
local controls: Frame
local lastSignature = ""
local rollButtonLabel: TextLabel? = nil

local function luck(data: any): number
	return 1 + (data.Upgrades.Luck or 0) * Economy.Upgrades.Luck.PerLevel
end

-- Cor de fundo de um cartão de raridade (degradê do tom claro para o escuro).
local function tierColors(tier: number): { Color3 }
	local c = Rarity.Get(tier).Color
	return { c:Lerp(Color3.new(1, 1, 1), 0.25), c:Lerp(Color3.new(0, 0, 0), 0.35) }
end

-- Itens à venda nos pedestais: cartão na cor da raridade com o preço e o botão de comprar.
local function drawOffers()
	Ui.Clear(resultsArea)
	if RollStation.IsSpinning() then
		Cards.Text(resultsArea, "GIRANDO...", UDim2.fromOffset(230, 50), UDim2.new(), {
			TextColor3 = Rarity.Get(math.random(4, 9)).Color,
		})
		return
	end
	local offers = RollStation.Offers()
	if #offers == 0 then
		Cards.Text(resultsArea, "Gire a roleta para ver os itens", UDim2.fromOffset(230, 40), UDim2.new(), {
			StrokeThickness = 1.5,
		})
		return
	end
	local data = State.Data
	for order, offer in offers do
		local item = Items.Parse(offer.Key)
		if item then
			local tier = Rarity.Get(item.Tier)
			local price = Economy.BuyPrice(item.Tier)
			local tile = Cards.Shell(resultsArea, tierColors(item.Tier), UDim2.fromOffset(122, 122))
			tile.LayoutOrder = order
			local name = Items.DisplayName(offer.Key):gsub(" " .. tier.Name, "")
			Cards.Text(tile, tier.Name, UDim2.fromScale(0.9, 0.18), UDim2.fromScale(0.05, 0.05))
			Cards.Text(tile, name, UDim2.fromScale(0.9, 0.22), UDim2.fromScale(0.05, 0.25))
			local state = if offer.Bought then "max" elseif data and data.Cash >= price then "buy" else "off"
			Cards.PriceButton(
				tile,
				if offer.Bought then "Comprado" else Cards.Money(price),
				state,
				UDim2.fromScale(0.86, 0.32),
				UDim2.fromScale(0.93, 0.92),
				function()
					if not offer.Bought then
						task.spawn(RollStation.Buy, offer.Index)
					end
				end
			)
			-- entra com um "pop"
			local scale = Instance.new("UIScale")
			scale.Scale = 0.4
			scale.Parent = tile
			TweenService:Create(
				scale,
				TweenInfo.new(
					0.3,
					Enum.EasingStyle.Back,
					Enum.EasingDirection.Out,
					0,
					false,
					(order - 1) * 0.05
				),
				{ Scale = 1 }
			):Play()
		end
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
		-- preço de compra do tier
		Cards.Text(
			row,
			Cards.Money(Economy.BuyPrice(i)),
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
		"80% peças • 20% armas • $ = preço",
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
	local roll = Cards.PriceButton(
		card,
		"Girar (grátis)",
		"buy",
		UDim2.fromScale(0.9, 0.16),
		UDim2.fromScale(0.95, 0.42),
		function()
			task.spawn(RollStation.Roll)
		end
	)
	rollButtonLabel = roll:FindFirstChildOfClass("TextLabel")
	Cards.Text(
		card,
		`{cells} {if cells == 1 then "item" else "itens"} por giro`,
		UDim2.fromScale(0.9, 0.07),
		UDim2.fromScale(0.05, 0.44),
		{
			StrokeThickness = 1.5,
		}
	)
	local s = data.Settings
	toggle(card, if s.AutoFuse then "Auto-Fundir: ON" else "Auto-Fundir: OFF", s.AutoFuse, 0.68, function()
		State.Call("SetAutoSettings", not s.AutoFuse, s.AutoSellBelowTier)
	end)
	Cards.Text(
		card,
		"Na base: E na máquina gira, E no pedestal compra",
		UDim2.fromScale(0.9, 0.16),
		UDim2.fromScale(0.05, 0.81),
		{
			StrokeThickness = 1.5,
			TextColor3 = Color3.fromRGB(255, 225, 220),
		}
	)
end

-- Só redesenha quando algo que aparece muda (o dinheiro muda a cada abate).
local function signature(data: any): string
	return table.concat({
		tostring(data.Upgrades.Luck or 0),
		tostring(Economy.RollCells(data.Upgrades.Rolls)),
		tostring(data.Settings.AutoFuse),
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

-- Preços que o dinheiro paga mudam com o dinheiro: redesenha os itens só quando isso muda.
local lastAffordable = ""
local function refreshOffers(force: boolean?)
	local data = State.Data
	local parts = {}
	for _, offer in RollStation.Offers() do
		local item = Items.Parse(offer.Key)
		table.insert(
			parts,
			`{offer.Key}:{offer.Bought}:{item ~= nil and data ~= nil and data.Cash >= Economy.BuyPrice(
				item.Tier
			)}`
		)
	end
	local sig = `{RollStation.IsSpinning()}|` .. table.concat(parts, ",")
	if force or sig ~= lastAffordable then
		lastAffordable = sig
		drawOffers()
	end
end

function Roll.Create(): Ui.Window
	local window = Ui.Window("Roll", "🎰 Roleta", Vector2.new(810, 470))
	local body = window.Body

	oddsPanel = Ui.Frame(body, UDim2.new(0, 280, 1, 0), T.Background, 1)

	controls = Ui.Frame(body, UDim2.new(0, 200, 1, 0), T.Background, 1)
	controls.Position = UDim2.fromOffset(292, 0)

	resultsArea = Ui.Grid(body, UDim2.new(1, -510, 1, 0), UDim2.fromOffset(122, 122), 10)
	resultsArea.Position = UDim2.fromOffset(506, 0)
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 6)
	pad.PaddingLeft = UDim.new(0, 6)
	pad.Parent = resultsArea

	window.OnOpen(function()
		refresh(true)
		refreshOffers(true)
	end)
	State.OnChange(function()
		if window.IsOpen() then
			refresh()
			refreshOffers()
		end
	end)
	RollStation.Changed:Connect(function()
		if window.IsOpen() then
			refreshOffers()
		end
	end)
	-- Texto do botão de girar mostra a recarga
	task.spawn(function()
		while true do
			task.wait(0.1)
			local label = rollButtonLabel
			if window.IsOpen() and label and label.Parent then
				local left = RollStation.CooldownLeft()
				label.Text = if left > 0 then string.format("Girar (%.1fs)", left) else "Girar (grátis)"
			end
		end
	end)
	return window
end

return Roll
