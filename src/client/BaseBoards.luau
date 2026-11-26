--!strict
-- Painéis de upgrade da base (montados pelo servidor em BaseDecor): o cliente desenha por cima,
-- só na própria base, os cartões com os números do jogador e os botões de compra.
--   • UpgradeBoard (cerca da direita): 2×2 — Valor por Abate, Sorte, Vagas de Robô, Giros por Vez
--   • RebirthBoard (ao lado): cartão verde do Rebirth (abre a confirmação na janela de Upgrades)
--   • RollBoard (na roleta): Sorte e Giros por Vez
-- As bases dos outros jogadores mostram só o título fixo que vem do servidor.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage.Shared.Config.Economy)

local Cards = require(script.Parent.Cards)
local State = require(script.Parent.State)
local Sound = require(script.Parent.SoundController)

local player = Players.LocalPlayer
local PIXELS_PER_STUD = 60

local BaseBoards = {}

type Board = { Screen: BasePart, Gui: SurfaceGui, Content: Frame }

local boards: { [string]: Board } = {}
local currentBase: Instance? = nil
local lastSignature = ""
local openRebirth: () -> () = function() end

local function buy(name: string)
	local result = State.Call("BuyUpgrade", name)
	if result and result.Ok then
		Sound.Play("Build")
	end
end

local function makeBoard(screen: BasePart, padding: number): Board
	local placeholder = screen:FindFirstChild("Placeholder")
	if placeholder and placeholder:IsA("SurfaceGui") then
		placeholder.Enabled = false
	end
	local gui = Instance.new("SurfaceGui")
	gui.Name = `Board_{screen.Name}`
	gui.Adornee = screen
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = PIXELS_PER_STUD
	gui.LightInfluence = 0.15
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	local content = Instance.new("Frame")
	content.BackgroundTransparency = 1
	content.Size = UDim2.fromScale(1, 1)
	local pad = Instance.new("UIPadding")
	for _, side in { "Top", "Bottom", "Left", "Right" } do
		(pad :: any)["Padding" .. side] = UDim.new(0, padding)
	end
	pad.Parent = content
	content.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")
	return { Screen = screen, Gui = gui, Content = content }
end

local function clear(board: Board)
	for _, child in board.Content:GetChildren() do
		if not child:IsA("UIPadding") then
			child:Destroy()
		end
	end
end

-- Cartões empilhados/lado a lado ocupando a tela, com espaço entre eles.
local function place(
	board: Board,
	columns: number,
	rows: number,
	gap: number,
	build: (UDim2, UDim2, number) -> ()
)
	local index = 0
	for row = 0, rows - 1 do
		for column = 0, columns - 1 do
			index += 1
			local size =
				UDim2.new(1 / columns, -gap * (columns - 1) / columns, 1 / rows, -gap * (rows - 1) / rows)
			local position = UDim2.new(column / columns, gap * column / columns, row / rows, gap * row / rows)
			build(size, position, index)
		end
	end
end

local MAIN_ORDER = { "KillValue", "Luck", "Grid", "Rolls" }
local ROLL_ORDER = { "Luck", "Rolls" }

local function drawUpgrades(board: Board, order: { string }, columns: number, rows: number, data: any)
	clear(board)
	place(board, columns, rows, 14, function(size, position, index)
		local name = order[index]
		if name then
			Cards.Upgrade(board.Content, Cards.Upgrades[name], data, size, position, function()
				buy(name)
			end)
		end
	end)
end

local function drawRebirth(board: Board, data: any)
	clear(board)
	local wave, cost = Economy.RebirthRequirement(data.Rebirths)
	local waveOk = data.Horde.Highest >= wave
	local card = Cards.Shell(board.Content, Cards.Palette.Green, UDim2.fromScale(1, 1))
	Cards.Text(card, "Rebirth", UDim2.fromScale(0.86, 0.12), UDim2.fromScale(0.07, 0.035))
	Cards.Icon(card, "Rebirth", "♻", UDim2.fromScale(0.62, 0.34), UDim2.fromScale(0.19, 0.16))
	Cards.Text(card, "Dinheiro", UDim2.fromScale(0.8, 0.07), UDim2.fromScale(0.1, 0.51))
	Cards.Text(
		card,
		`x{string.format("%.1f", Economy.CashMultiplier(data.Rebirths))} <font color="{Cards.NextColor}">&gt; x{string.format(
			"%.1f",
			Economy.CashMultiplier(data.Rebirths + 1)
		)}</font>`,
		UDim2.fromScale(0.84, 0.1),
		UDim2.fromScale(0.08, 0.585)
	)
	Cards.Text(
		card,
		if waveOk
			then `Horda {wave} <font color="{Cards.NextColor}">✔</font>`
			else `Horda {wave} <font color="#FF6A5A">✖</font>  ({data.Horde.Highest})`,
		UDim2.fromScale(0.84, 0.075),
		UDim2.fromScale(0.08, 0.705)
	)
	local ready = waveOk and data.Cash >= cost
	Cards.PriceButton(
		card,
		Cards.Money(cost),
		if ready then "buy" else "off",
		UDim2.fromScale(0.84, 0.13),
		UDim2.fromScale(0.92, 0.955),
		function()
			openRebirth()
		end
	)
end

-- Só o que muda o desenho (o dinheiro muda a cada abate; redesenhar à toa atrapalha o clique).
local function signature(data: any): string
	local parts = { tostring(data.Rebirths), tostring(data.Horde.Highest) }
	local _, rebirthCost = Economy.RebirthRequirement(data.Rebirths)
	table.insert(parts, tostring(data.Cash >= rebirthCost))
	for _, name in MAIN_ORDER do
		local level = data.Upgrades[name] or 0
		local cost = Economy.UpgradeCost(name, level)
		table.insert(parts, `{level}:{cost ~= nil and data.Cash >= (cost or 0)}`)
	end
	return table.concat(parts, "|")
end

local function redraw(force: boolean?)
	local data = State.Data
	if not data then
		return
	end
	local sig = signature(data)
	if not force and sig == lastSignature then
		return
	end
	lastSignature = sig
	if boards.UpgradeBoard then
		drawUpgrades(boards.UpgradeBoard, MAIN_ORDER, 2, 2, data)
	end
	if boards.RollBoard then
		drawUpgrades(boards.RollBoard, ROLL_ORDER, 1, 2, data)
	end
	if boards.RebirthBoard then
		drawRebirth(boards.RebirthBoard, data)
	end
end

local function findOwnBase(): Instance?
	local container = workspace:FindFirstChild("Bases")
	for _, base in (if container then container:GetChildren() else {}) do
		if base:GetAttribute("OwnerUserId") == player.UserId then
			return base
		end
	end
	return nil
end

local BOARD_NAMES = { "UpgradeBoard", "RebirthBoard", "RollBoard" }

local function attach(base: Instance): boolean
	-- as peças da base chegam aos poucos pela rede: espera as três telas existirem
	for _, name in BOARD_NAMES do
		local screen = base:FindFirstChild(name, true)
		if not screen or not screen:IsA("BasePart") then
			return false
		end
	end
	for _, board in boards do
		board.Gui:Destroy()
		local placeholder = board.Screen:FindFirstChild("Placeholder")
		if placeholder and placeholder:IsA("SurfaceGui") then
			placeholder.Enabled = true
		end
	end
	table.clear(boards)
	for _, name in BOARD_NAMES do
		local screen = base:FindFirstChild(name, true)
		if screen and screen:IsA("BasePart") then
			boards[name] = makeBoard(screen, if name == "RebirthBoard" then 10 else 12)
		end
	end
	currentBase = base
	redraw(true)
	return true
end

-- `onRebirth` abre a confirmação do Rebirth (janela de Upgrades).
function BaseBoards.Start(onRebirth: () -> ())
	openRebirth = onRebirth
	State.OnChange(function()
		redraw()
	end)
	task.spawn(function()
		while true do
			local base = findOwnBase()
			if base and base ~= currentBase then
				attach(base)
			end
			task.wait(1)
		end
	end)
end

return BaseBoards
