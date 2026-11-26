--!strict
-- Upgrades base (valor por abate, sorte, vagas de robô, giros por vez) e o Rebirth, com os mesmos
-- cartões dos painéis da base (Cards), e a confirmação do Rebirth mostrando exatamente o que se
-- perde, o que fica e o que se ganha.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage.Shared.Config.Economy)
local Rarity = require(ReplicatedStorage.Shared.Config.Rarity)

local Ui = require(script.Parent.Parent.Ui)
local Cards = require(script.Parent.Parent.Cards)
local State = require(script.Parent.Parent.State)
local Sound = require(script.Parent.Parent.SoundController)
local FxController = require(script.Parent.Parent.FxController)

local T = Ui.Theme

local Upgrades = {}

local ORDER = { "KillValue", "Luck", "Grid", "Rolls" }
local list: Frame
local confirm: Frame

local function doRebirth()
	confirm.Visible = false
	local r = State.Call("Rebirth")
	if not r or not r.Ok then
		return
	end
	Sound.Play("Build")
	FxController.BurstAtPlayer(Color3.fromRGB(255, 200, 80), 2)
	local best = 1
	for _, result in r.Results or {} do
		best = math.max(best, result.Tier)
	end
	local tier = Rarity.Get(best)
	Ui.Toast(
		`♻ Rebirth {r.Rebirths}! {#(r.Results or {})} giros grátis — melhor: <font color="{Ui.Hex(
			tier.Color
		)}">{tier.Name}</font>`,
		T.Good
	)
end

local function showConfirm()
	local data = State.Data
	if not data then
		return
	end
	Ui.Clear(confirm)
	local nextMult = Economy.CashMultiplier(data.Rebirths + 1)
	local rolls = Economy.RebirthBonusRolls(data.Rebirths)
	local lines = {
		`<b><font color="#ff8a5a">♻ Confirmar Rebirth {data.Rebirths + 1}?</font></b>`,
		`<font color="#ff6050"><b>Você perde:</b></font> todo o dinheiro, hordas e checkpoints (volta à horda 1), upgrades (inclusive colunas do grid) e a fábrica.`,
		`<font color="#9fb0c0"><b>Você mantém:</b></font> inventário, robôs das 2 primeiras colunas (os outros voltam ao inventário), arma do avatar.`,
		`<font color="#7fd08f"><b>Você ganha:</b></font> dinheiro x{string.format("%.1f", nextMult)} para sempre e {rolls} giros grátis com sorte x{Economy.Rebirth.BonusLuck}.`,
	}
	for i, text in lines do
		local label = Ui.Label(confirm, text, UDim2.new(1, 0, 0, if i == 1 then 30 else 44), {
			TextWrapped = true,
			TextScaled = false,
			TextSize = if i == 1 then 20 else 15,
		})
		label.LayoutOrder = i
	end
	local row = Ui.Frame(confirm, UDim2.new(1, 0, 0, 46), T.Background, 1)
	row.LayoutOrder = 10
	local layout = Ui.ListLayout(row, true, 10)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	Ui.Button(row, "Fazer Rebirth", T.Accent, doRebirth, UDim2.fromOffset(200, 44)).LayoutOrder = 1
	Ui.Button(row, "Cancelar", T.PanelLight, function()
		confirm.Visible = false
	end, UDim2.fromOffset(160, 44)).LayoutOrder =
		2
	confirm.Visible = true
end

local function rebirthCard(data: any)
	local wave, cost = Economy.RebirthRequirement(data.Rebirths)
	local waveOk = data.Horde.Highest >= wave
	local ready = waveOk and data.Cash >= cost
	local card = Cards.Shell(list, Cards.Palette.Green, UDim2.new(1, 0, 0, 112))
	Cards.Icon(card, "Rebirth", "♻", UDim2.fromScale(0.16, 0.86), UDim2.fromScale(0.015, 0.07))
	Cards.Text(
		card,
		`Rebirth  <font color="#E8FFD0">(feitos: {data.Rebirths})</font>`,
		UDim2.fromScale(0.5, 0.3),
		UDim2.fromScale(0.19, 0.08),
		{
			TextXAlignment = Enum.TextXAlignment.Left,
		}
	)
	Cards.Text(
		card,
		`Dinheiro x{string.format("%.1f", Economy.CashMultiplier(data.Rebirths))} <font color="{Cards.NextColor}">&gt; x{string.format(
			"%.1f",
			Economy.CashMultiplier(data.Rebirths + 1)
		)}</font>`,
		UDim2.fromScale(0.5, 0.26),
		UDim2.fromScale(0.19, 0.4),
		{ TextXAlignment = Enum.TextXAlignment.Left }
	)
	Cards.Text(
		card,
		if waveOk
			then `Horda {wave} <font color="{Cards.NextColor}">✔</font>`
			else `Horda {wave} <font color="#FF6A5A">✖</font> (recorde {data.Horde.Highest})`,
		UDim2.fromScale(0.5, 0.2),
		UDim2.fromScale(0.19, 0.7),
		{ TextXAlignment = Enum.TextXAlignment.Left }
	)
	Cards.PriceButton(
		card,
		`Rebirth {Cards.Money(cost)}`,
		if ready then "buy" else "off",
		UDim2.fromScale(0.3, 0.5),
		UDim2.fromScale(0.975, 0.75),
		showConfirm
	)
end

local lastSignature = ""

-- Só o que aparece na tela: níveis, o que dá para comprar e o estado do Rebirth.
-- (O dinheiro muda a cada abate; reconstruir os botões toda hora fazia o clique se perder.)
local function signature(data: any): string
	local parts = { tostring(data.Rebirths) }
	local wave, cost = Economy.RebirthRequirement(data.Rebirths)
	table.insert(parts, tostring(data.Horde.Highest >= wave))
	table.insert(parts, tostring(data.Cash >= cost))
	for _, name in ORDER do
		local level = data.Upgrades[name] or 0
		local upgradeCost = Economy.UpgradeCost(name, level)
		table.insert(parts, `{level}:{upgradeCost ~= nil and data.Cash >= (upgradeCost or 0)}`)
	end
	return table.concat(parts, "|")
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
	Ui.Clear(list)
	rebirthCard(data)
	-- 2×2 cartões de upgrade embaixo do Rebirth
	local gap = 12
	for i, name in ORDER do
		local column, row = (i - 1) % 2, (i - 1) // 2
		Cards.Upgrade(
			list,
			Cards.Upgrades[name],
			data,
			UDim2.new(0.5, -gap / 2, 0, 128),
			UDim2.new(column * 0.5, column * gap / 2, 0, 112 + gap + row * (128 + gap)),
			function()
				local r = State.Call("BuyUpgrade", name)
				if r and r.Ok then
					Sound.Play("Build")
				end
			end
		)
	end
end

local windowRef: Ui.Window? = nil

-- Painel do Rebirth na base: abre a janela já com a confirmação.
function Upgrades.OpenRebirth()
	if windowRef then
		windowRef.Open()
		showConfirm()
	end
end

function Upgrades.Create(): Ui.Window
	local window = Ui.Window("Upgrades", "⬆ Upgrades e Rebirth", Vector2.new(640, 470))
	windowRef = window
	list = Ui.Frame(window.Body, UDim2.fromScale(1, 1), T.Background, 1)
	confirm = Ui.Frame(window.Body, UDim2.new(1, 0, 0, 270), T.Background, 0.02)
	confirm.AnchorPoint = Vector2.new(0.5, 0.5)
	confirm.Position = UDim2.fromScale(0.5, 0.5)
	confirm.ZIndex = 10
	confirm.Visible = false
	Ui.Corner(confirm, 12)
	Ui.Stroke(confirm, T.Accent, 3)
	Ui.Padding(confirm, 14)
	Ui.ListLayout(confirm, false, 6)
	window.OnOpen(function()
		confirm.Visible = false
		refresh(true)
	end)
	State.OnChange(function()
		if window.IsOpen() then
			refresh()
		end
	end)
	return window
end

return Upgrades
