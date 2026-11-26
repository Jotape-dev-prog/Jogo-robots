--!strict
-- Área da roleta (montada pelo servidor em BaseDecor):
--   • O giro é grátis (dá para girar de novo 0,5 s depois que os itens aparecem) e põe um item em cada pedestal aceso, com a etiqueta: nome na
--     cor da raridade, raridade, chance ("1 em 2.5K") e o preço de compra. O dono compra o que
--     quiser (E no pedestal, ou pela janela da Roleta); os itens ficam lá até o próximo giro.
--     Pedestais além dos "Giros por Vez" ficam apagados com um cadeado.
--   • A cada giro (atributo RollId), os pedestais acesos embaralham itens e cores por um instante e
--     depois revelam o resultado com um "pop" e brilho na cor da raridade. Todos veem; só o dono
--     ouve o som.
--   • Na própria base: a tela da máquina mostra "GIRAR / GRÁTIS", a barra em cima mostra quando dá para girar,
--     e o preço fica vermelho quando o dinheiro não dá.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Economy = require(Shared.Config.Economy)
local Items = require(Shared.Config.Items)
local Rarity = require(Shared.Config.Rarity)

local Cards = require(script.Parent.Cards)
local State = require(script.Parent.State)
local Ui = require(script.Parent.Ui)
local Sound = require(script.Parent.SoundController)
local FxController = require(script.Parent.FxController)

local player = Players.LocalPlayer

local MAX_DISTANCE = 150
local SPIN_SECONDS = Economy.RollSpinSeconds
local SHUFFLE_EVERY = 0.075
local POP_SECONDS = 0.35
local ITEM_SIZE = 2.8 -- maior medida do item em cima do pedestal
local ITEM_HEIGHT = 1.95 -- centro do item acima do topo do pedestal
local GLOW = Color3.fromRGB(80, 200, 255)
local GLOW_OFF = Color3.fromRGB(64, 68, 78)

local BANDS = { "Scrap", "Industrial", "Future" }
-- adjetivo da faixa: { singular, plural }
local BAND_NAMES =
	{ { "de Sucata", "de Sucata" }, { "Industrial", "Industriais" }, { "Futurista", "Futuristas" } }
local PART_MESH = { Head = "Head", Torso = "Torso", Arms = "ArmR", Legs = "LegR" }
local WEAPON_NAMES = { Sword = "Espada", Hammer = "Martelo", Rifle = "Rifle" }

type Slot = {
	Index: number,
	Pedestal: BasePart,
	Glows: { BasePart },
	Light: PointLight?,
	Item: string,
	Model: BasePart?,
	Orient: CFrame,
	BaseSize: Vector3,
	PopAt: number,
	Label: BillboardGui?,
	Price: TextLabel?,
	Lock: BillboardGui?,
	Locked: boolean?,
	Bought: boolean,
	Prompt: ProximityPrompt?,
	CanBuy: boolean, -- tem item à venda (o prompt só acende se o pedestal for o mais perto)
}

type Area = {
	Folder: Instance,
	Base: Instance,
	Slots: { Slot },
	RollId: number,
	SpinUntil: number,
	NextShuffle: number,
	Machine: BasePart?,
	Prompt: ProximityPrompt?,
}

local RollStation = {}

local areas: { [Instance]: Area } = {}
local folder: Folder
local busy = false
local readyAt = 0 -- quando o próximo giro libera (0,5 s depois que os itens aparecem)
local waitingReveal = false -- girou e os itens ainda não apareceram
local changed = Instance.new("BindableEvent")
-- Disparado quando os itens dos pedestais da própria base mudam (a janela da Roleta escuta).
RollStation.Changed = changed.Event

-- Elementos da máquina da própria base
local own: Area? = nil
local screenGui: SurfaceGui? = nil
local screenTitle: TextLabel? = nil
local screenCost: TextLabel? = nil
local barGui: SurfaceGui? = nil
local barFill: Frame? = nil
local barText: TextLabel? = nil

--------------------------------------------------------------------------------
-- Itens
--------------------------------------------------------------------------------

local function bandOf(tier: number): number
	return math.clamp(math.ceil(tier / 3), 1, 3)
end

local function itemName(key: string): string
	local item = Items.Parse(key)
	if not item then
		return "?"
	end
	local adjectives = BAND_NAMES[bandOf(item.Tier)]
	if item.Kind == "Weapon" then
		return `{WEAPON_NAMES[item.Type] or item.Type} {adjectives[1]}`
	end
	local plural = item.Type == "Arms" or item.Type == "Legs"
	return `{(Items.PartNames :: any)[item.Type]} {if plural then adjectives[2] else adjectives[1]}`
end

local function chanceText(key: string): string
	local chance = Items.RollChance(key)
	if chance <= 0 then
		return ""
	end
	local n = 1 / chance
	local text = if n < 1000 then tostring(math.floor(n + 0.5)) else Ui.FormatNumber(n):gsub("%.0(%a)", "%1")
	return `[1 em {text}]`
end

local function template(key: string): BasePart?
	local models = ReplicatedStorage:FindFirstChild("ItemModels")
	local item = Items.Parse(key)
	if not models or not item then
		return nil
	end
	local band = BANDS[bandOf(item.Tier)]
	local name = if item.Kind == "Weapon"
		then `Weapon_{item.Type}_{band}`
		else `Robot_{band}_{(PART_MESH :: any)[item.Type]}`
	local found = models:FindFirstChild(name)
	return if found and found:IsA("BasePart") then found else nil
end

local function randomKey(): string
	local tier = math.random(1, 7)
	if math.random() < Items.WeaponRollChance then
		return Items.WeaponKey(Items.WeaponTypes[math.random(1, #Items.WeaponTypes)], tier)
	end
	return Items.PartKey(Items.PartSlots[math.random(1, #Items.PartSlots)], tier)
end

local function setGlow(slot: Slot, color: Color3)
	for _, glow in slot.Glows do
		glow.Color = color
	end
	if slot.Light then
		slot.Light.Color = color
		slot.Light.Enabled = color ~= GLOW_OFF
	end
end

-- Troca o item flutuando em cima do pedestal ("" = nenhum). pop: nasce pequeno e cresce.
local function showModel(slot: Slot, key: string, pop: boolean)
	if slot.Model then
		slot.Model:Destroy()
		slot.Model = nil
	end
	if key == "" then
		return
	end
	local source = template(key)
	if not source then
		return
	end
	local copy = source:Clone()
	copy.Anchored = true
	copy.CanCollide = false
	copy.CanQuery = false
	copy.CanTouch = false
	copy.CastShadow = false
	local item = Items.Parse(key)
	-- armas: de pé com a ponta para cima (Rot deixa a ponta em -Z; +90° em X leva -Z para cima)
	local rot = copy:GetAttribute("Rot")
	local weapon = item ~= nil and item.Kind == "Weapon"
	-- armas ficam inclinadas e maiores (são finas: do tamanho das peças sumiriam de longe)
	slot.Orient = if weapon and typeof(rot) == "CFrame"
		then CFrame.Angles(0, 0, math.rad(-35)) * CFrame.Angles(math.rad(90), 0, 0) * rot
		else CFrame.identity
	local size = copy.Size
	local fit = if weapon then ITEM_SIZE * 1.3 else ITEM_SIZE
	copy.Size = size * (fit / math.max(size.X, size.Y, size.Z))
	slot.BaseSize = copy.Size
	slot.PopAt = if pop then os.clock() else -10
	copy.Parent = folder
	slot.Model = copy
end

local function textRow(parent: Instance, text: string, top: number, height: number, color: Color3): TextLabel
	return Cards.Text(parent, text, UDim2.fromScale(1, height), UDim2.fromScale(0, top), {
		TextColor3 = color,
		StrokeThickness = 2,
	})
end

local function clearLabel(slot: Slot)
	if slot.Label then
		slot.Label:Destroy()
		slot.Label = nil
	end
end

local GREEN = Color3.fromRGB(110, 240, 80)
local RED = Color3.fromRGB(255, 90, 80)

local function isOwnBase(base: Instance): boolean
	return base:GetAttribute("OwnerUserId") == player.UserId
end

-- Preço: verde se dá para comprar, vermelho se falta dinheiro (só na própria base), e
-- "COMPRADO" depois da compra.
local function paintPrice(slot: Slot, own: boolean)
	local label = slot.Price
	local item = Items.Parse(slot.Item)
	if not label or not item then
		return
	end
	if slot.Bought then
		label.Text = "COMPRADO" -- (símbolos como ✔ apagam o texto nesta etiqueta)
		label.TextColor3 = GREEN
		return
	end
	local price = Economy.BuyPrice(item.Tier)
	label.Text = Cards.Money(price)
	local data = State.Data
	label.TextColor3 = if own and data and data.Cash < price then RED else GREEN
end

local function showLabel(slot: Slot, key: string, own: boolean)
	clearLabel(slot)
	local item = Items.Parse(key)
	if not item then
		return
	end
	local tier = Rarity.Get(item.Tier)
	local gui = Instance.new("BillboardGui")
	gui.Name = "RollLabel"
	gui.Adornee = slot.Pedestal
	-- em studs: diminui com a distância, como as placas do mundo; da largura do pedestal para não
	-- encostar na etiqueta do vizinho
	gui.Size = UDim2.fromScale(4.3, 2.3)
	gui.StudsOffset = Vector3.new(0, 0.7 + ITEM_HEIGHT + ITEM_SIZE / 2 + 1.2, 0)
	gui.LightInfluence = 0
	gui.MaxDistance = 75
	textRow(gui, itemName(key), 0, 0.34, tier.Color)
	textRow(gui, tier.Name, 0.34, 0.22, tier.Color)
	textRow(gui, chanceText(key), 0.56, 0.2, Color3.new(1, 1, 1))
	slot.Price = textRow(gui, "", 0.76, 0.24, GREEN)
	gui.Parent = slot.Pedestal -- só existe neste cliente
	slot.Label = gui
	paintPrice(slot, own)
end

-- Item comprado fica meio transparente no pedestal.
local function paintModel(slot: Slot)
	if slot.Model then
		slot.Model.Transparency = if slot.Bought then 0.6 else 0
	end
end

local function setLocked(slot: Slot, locked: boolean)
	if slot.Locked == locked then
		return
	end
	slot.Locked = locked
	setGlow(slot, if locked then GLOW_OFF else GLOW)
	if slot.Lock then
		slot.Lock:Destroy()
		slot.Lock = nil
	end
	if locked then
		local gui = Instance.new("BillboardGui")
		gui.Name = "RollLock"
		gui.Adornee = slot.Pedestal
		gui.Size = UDim2.fromScale(4, 1.7)
		gui.StudsOffset = Vector3.new(0, 2.2, 0)
		gui.LightInfluence = 0
		gui.MaxDistance = 60
		textRow(gui, "🔒", 0, 0.6, Color3.new(1, 1, 1))
		textRow(gui, "Giros por Vez", 0.6, 0.4, Color3.fromRGB(200, 205, 215))
		gui.Parent = slot.Pedestal
		slot.Lock = gui
	end
end

-- Prompt de compra: só na própria base, com item à venda e fora do giro.
local function updatePrompt(slot: Slot, own: boolean, spinning: boolean)
	local prompt = slot.Prompt
	if not prompt then
		return
	end
	local item = Items.Parse(slot.Item)
	slot.CanBuy = own and item ~= nil and not slot.Bought and not spinning and not slot.Locked
	if not slot.CanBuy then
		prompt.Enabled = false
	end
	if item then
		prompt.ObjectText = itemName(slot.Item)
		prompt.ActionText = `Comprar {Cards.Money(Economy.BuyPrice(item.Tier))}`
	end
end

-- Mostra o que o servidor marcou nos pedestais (sem animação).
local function sync(area: Area)
	local cells = area.Folder:GetAttribute("Cells")
	local open = if typeof(cells) == "number" then cells else 1
	local own = isOwnBase(area.Base)
	for _, slot in area.Slots do
		setLocked(slot, slot.Index > open)
		local key = slot.Pedestal:GetAttribute("Item")
		local itemKey = if typeof(key) == "string" then key else ""
		local bought = slot.Pedestal:GetAttribute("Bought") == true
		if itemKey ~= slot.Item then
			slot.Item = itemKey
			slot.Bought = bought
			showModel(slot, itemKey, false)
			if itemKey == "" then
				clearLabel(slot)
			else
				showLabel(slot, itemKey, own)
			end
		elseif bought ~= slot.Bought then
			slot.Bought = bought
			paintPrice(slot, own)
		end
		paintModel(slot)
		updatePrompt(slot, own, area.SpinUntil > 0)
	end
	if own then
		changed:Fire()
	end
end

--------------------------------------------------------------------------------
-- Giro
--------------------------------------------------------------------------------

local function isOwn(area: Area): boolean
	return isOwnBase(area.Base)
end

local function startSpin(area: Area)
	area.SpinUntil = os.clock() + SPIN_SECONDS
	area.NextShuffle = 0
	local own = isOwn(area)
	for _, slot in area.Slots do
		clearLabel(slot)
		updatePrompt(slot, own, true)
	end
	if own then
		Sound.Play("RollSpin")
		changed:Fire()
	end
end

local function shuffle(area: Area)
	for _, slot in area.Slots do
		if not slot.Locked then
			local key = randomKey()
			showModel(slot, key, false)
			local item = Items.Parse(key)
			setGlow(slot, if item then Rarity.Get(item.Tier).Color else GLOW)
		end
	end
end

local function reveal(area: Area)
	area.SpinUntil = 0
	if area == own then
		waitingReveal = false
		readyAt = os.clock() + Economy.RollAgainAfter
	end
	local best = 0
	for _, slot in area.Slots do
		if not slot.Locked then
			setGlow(slot, GLOW)
		end
		local key = slot.Pedestal:GetAttribute("Item")
		local itemKey = if typeof(key) == "string" then key else ""
		slot.Item = itemKey
		slot.Bought = slot.Pedestal:GetAttribute("Bought") == true
		showModel(slot, itemKey, true)
		if itemKey ~= "" then
			showLabel(slot, itemKey, isOwn(area))
			local item = Items.Parse(itemKey)
			if item then
				best = math.max(best, item.Tier)
				local top = slot.Pedestal.Position + Vector3.new(0, 0.7 + ITEM_HEIGHT, 0)
				FxController.Burst(top, Rarity.Get(item.Tier).Color, if item.Tier >= 4 then 0.35 else 0.18)
			end
		else
			clearLabel(slot)
		end
	end
	sync(area)
	if best > 0 and isOwn(area) then
		Sound.PlayReveal(best)
	end
end

--------------------------------------------------------------------------------
-- Máquina da própria base
--------------------------------------------------------------------------------

local function refreshMachine()
	local data = State.Data
	if not data then
		return
	end
	if screenCost then
		screenCost.Text = `GRÁTIS  •  x{Economy.RollCells(data.Upgrades.Rolls)}`
	end
	if own then
		for _, slot in own.Slots do
			paintPrice(slot, true)
		end
	end
end

-- Barra "pronto para girar" (chamada a cada frame na própria base).
local lastBarText = ""
local function updateBar(now: number)
	if not barFill or not barText then
		return
	end
	local left = math.max(0, readyAt - now)
	local spinning = waitingReveal or (own ~= nil and own.SpinUntil > 0)
	barFill.Size = UDim2.fromScale(if spinning then 0 else 1 - left / Economy.RollAgainAfter, 1)
	local text = if spinning then "GIRANDO..." elseif left <= 0 then "PRONTO! Aperte E" else "..."
	if text ~= lastBarText then
		lastBarText = text
		barText.Text = text
	end
end

local function destroyMachineGui()
	if screenGui then
		screenGui:Destroy()
		screenGui = nil
	end
	if barGui then
		barGui:Destroy()
		barGui = nil
	end
	screenTitle, screenCost, barFill, barText = nil, nil, nil, nil
end

local function buildMachineGui(area: Area)
	destroyMachineGui()
	local screen = area.Folder:FindFirstChild("RollScreen")
	if not screen or not screen:IsA("BasePart") or not area.Machine then
		return
	end
	local placeholder = screen:FindFirstChild("Placeholder")
	if placeholder and placeholder:IsA("SurfaceGui") then
		placeholder.Enabled = false
	end
	local gui = Instance.new("SurfaceGui")
	gui.Name = "RollMachineScreen"
	gui.Adornee = screen
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 80
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false
	local back = Instance.new("Frame")
	back.Size = UDim2.fromScale(1, 1)
	back.BackgroundColor3 = Color3.fromRGB(14, 14, 18)
	back.BorderSizePixel = 0
	back.Parent = gui
	screenTitle = Cards.Text(back, "GIRAR", UDim2.fromScale(0.9, 0.6), UDim2.fromScale(0.05, 0.06), {
		StrokeThickness = 3,
	})
	screenCost = Cards.Text(back, "", UDim2.fromScale(0.9, 0.28), UDim2.fromScale(0.05, 0.66), {
		TextColor3 = Color3.fromRGB(120, 245, 90),
	})
	gui.Parent = player:WaitForChild("PlayerGui")
	screenGui = gui

	-- Barra verde na faixa acima da tela: pronto para girar de novo
	local barScreen = area.Folder:FindFirstChild("RollBarScreen")
	if not barScreen or not barScreen:IsA("BasePart") then
		return
	end
	local bar = Instance.new("SurfaceGui")
	bar.Name = "RollBar"
	bar.Adornee = barScreen
	bar.Face = Enum.NormalId.Front
	bar.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	bar.PixelsPerStud = 100
	bar.LightInfluence = 0
	bar.ResetOnSpawn = false
	local track = Instance.new("Frame")
	track.Size = UDim2.new(1, -8, 1, -8)
	track.Position = UDim2.fromOffset(4, 4)
	track.BackgroundColor3 = Color3.fromRGB(22, 22, 30)
	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0.3, 0)
	trackCorner.Parent = track
	local trackStroke = Instance.new("UIStroke")
	trackStroke.Color = Cards.Outline
	trackStroke.Thickness = 2
	trackStroke.Parent = track
	track.Parent = bar
	local fill = Instance.new("Frame")
	fill.BackgroundColor3 = Color3.new(1, 1, 1)
	fill.Size = UDim2.fromScale(0, 1)
	local fillGradient = Instance.new("UIGradient")
	fillGradient.Rotation = 90
	fillGradient.Color = ColorSequence.new(Color3.fromRGB(150, 245, 90), Color3.fromRGB(60, 180, 40))
	fillGradient.Parent = fill
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0.3, 0)
	fillCorner.Parent = fill
	fill.Parent = track
	barText = Cards.Text(track, "", UDim2.fromScale(0.94, 0.8), UDim2.fromScale(0.03, 0.1), {
		StrokeThickness = 2,
		ZIndex = 2,
	})
	bar.Parent = player:WaitForChild("PlayerGui")
	barGui = bar
	barFill = fill
	refreshMachine()
end

--------------------------------------------------------------------------------
-- Registro das áreas
--------------------------------------------------------------------------------

local function updateOwnership(area: Area)
	local mine = isOwn(area)
	if area.Prompt then
		area.Prompt.Enabled = mine -- só gira a roleta da própria base
	end
	if mine and own ~= area then
		own = area
		buildMachineGui(area)
	elseif not mine and own == area then
		own = nil
		destroyMachineGui()
		local screen = area.Folder:FindFirstChild("RollScreen")
		local placeholder = if screen then screen:FindFirstChild("Placeholder") else nil
		if placeholder and placeholder:IsA("SurfaceGui") then
			placeholder.Enabled = true
		end
	end
end

local function register(base: Instance, rollFolder: Instance)
	if areas[rollFolder] then
		return
	end
	local slots: { Slot } = {}
	for _, child in rollFolder:GetChildren() do
		local index = child:GetAttribute("Index")
		if child:IsA("BasePart") and typeof(index) == "number" then
			local glows: { BasePart } = {}
			local light: PointLight? = nil
			for _, piece in child:GetChildren() do
				if piece:IsA("BasePart") and piece.Name == "Glow" then
					table.insert(glows, piece)
					local found = piece:FindFirstChildOfClass("PointLight")
					light = found or light
				end
			end
			table.insert(slots, {
				Index = index,
				Pedestal = child,
				Glows = glows,
				Light = light,
				Item = "",
				Model = nil,
				Orient = CFrame.identity,
				BaseSize = Vector3.one,
				PopAt = -10,
				Label = nil,
				Price = nil,
				Lock = nil,
				Locked = nil,
				Bought = false,
				Prompt = child:FindFirstChild("BuyPrompt") :: ProximityPrompt?,
				CanBuy = false,
			})
		end
	end
	table.sort(slots, function(a, b)
		return a.Index < b.Index
	end)
	local machine = rollFolder:FindFirstChild("RollMachine")
	-- As peças chegam aos poucos pela rede: só registra com tudo presente (o scan tenta de novo).
	local complete = #slots == 5
		and machine ~= nil
		and machine:FindFirstChildOfClass("ProximityPrompt") ~= nil
		and rollFolder:FindFirstChild("RollScreen") ~= nil
		and rollFolder:FindFirstChild("RollBarScreen") ~= nil
	for _, slot in slots do
		complete = complete and #slot.Glows == 5 and slot.Prompt ~= nil
	end
	if not complete then
		return
	end
	local rollId = rollFolder:GetAttribute("RollId")
	local area: Area = {
		Folder = rollFolder,
		Base = base,
		Slots = slots,
		RollId = if typeof(rollId) == "number" then rollId else 0,
		SpinUntil = 0,
		NextShuffle = 0,
		Machine = if machine and machine:IsA("BasePart") then machine else nil,
		Prompt = if machine then machine:FindFirstChildOfClass("ProximityPrompt") else nil,
	}
	areas[rollFolder] = area
	sync(area)
	updateOwnership(area)
	rollFolder:GetAttributeChangedSignal("RollId"):Connect(function()
		local id = rollFolder:GetAttribute("RollId")
		if typeof(id) == "number" and id ~= area.RollId then
			area.RollId = id
			startSpin(area)
		end
	end)
	rollFolder:GetAttributeChangedSignal("Cells"):Connect(function()
		if area.SpinUntil == 0 then
			sync(area)
		end
	end)
	for _, slot in slots do
		for _, attribute in { "Item", "Bought" } do
			slot.Pedestal:GetAttributeChangedSignal(attribute):Connect(function()
				if area.SpinUntil == 0 then
					sync(area)
				end
			end)
		end
	end
	base:GetAttributeChangedSignal("OwnerUserId"):Connect(function()
		updateOwnership(area)
		sync(area)
	end)
end

local function scan()
	local container = Workspace:FindFirstChild("Bases")
	for _, base in (if container then container:GetChildren() else {}) do
		local rollFolder = base:FindFirstChild("RollArea")
		if rollFolder then
			register(base, rollFolder)
		end
	end
end

--------------------------------------------------------------------------------
-- API
--------------------------------------------------------------------------------

-- Máquina e pedestais usam o E: só o mais perto do jogador (medido pela frente de cada um) fica
-- com o prompt aceso. Sem isso, perto da máquina o E girava em vez de comprar o pedestal do meio.
local PROMPT_RANGE = 7
local function choosePrompt(area: Area)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not root or not root:IsA("BasePart") then
		return
	end
	local at = root.Position
	local function distance(part: BasePart, halfDepth: number): number
		local front = (part.CFrame * CFrame.new(0, 0, -halfDepth)).Position
		local d = front - at
		return math.sqrt(d.X * d.X + d.Z * d.Z)
	end
	local best: ProximityPrompt? = nil
	local bestDistance = PROMPT_RANGE
	if area.Machine and area.Prompt then
		local d = distance(area.Machine, area.Machine.Size.Z / 2)
		if d < bestDistance then
			best, bestDistance = area.Prompt, d
		end
	end
	for _, slot in area.Slots do
		if slot.CanBuy and slot.Prompt then
			local d = distance(slot.Pedestal, slot.Pedestal.Size.Z / 2)
			if d < bestDistance then
				best, bestDistance = slot.Prompt, d
			end
		end
	end
	if area.Prompt then
		area.Prompt.Enabled = best == area.Prompt or best == nil
	end
	for _, slot in area.Slots do
		if slot.Prompt then
			local on = slot.CanBuy and slot.Prompt == best
			if slot.Prompt.Enabled ~= on then
				slot.Prompt.Enabled = on
			end
		end
	end
end

-- Gira a roleta (grátis). Chamado pelo E na máquina ou pela janela da Roleta.
function RollStation.Roll()
	local now = os.clock()
	if busy or waitingReveal or now < readyAt or (own ~= nil and own.SpinUntil > 0) then
		return
	end
	busy = true
	waitingReveal = true
	local result = State.Call("Roll")
	busy = false
	if not (result and result.Ok) then
		waitingReveal = false -- não girou: libera de novo
	end
	-- se a revelação não chegar (rede), não trava a máquina
	task.delay(SPIN_SECONDS + 2, function()
		waitingReveal = false
	end)
end

-- Compra o item do pedestal `index` da própria base.
function RollStation.Buy(index: number)
	local area = own
	local slot = if area then area.Slots[index] else nil
	if not slot or slot.Item == "" or slot.Bought then
		return
	end
	local result = State.Call("BuyRollItem", index)
	if result and result.Ok then
		Sound.Play("Cash")
		local item = Items.Parse(slot.Item)
		local top = slot.Pedestal.Position + Vector3.new(0, 0.7 + ITEM_HEIGHT, 0)
		FxController.Burst(top, if item then Rarity.Get(item.Tier).Color else GREEN, 0.25)
		Ui.Toast(`Comprou {itemName(slot.Item)}!`, Ui.Theme.Good)
		if (result.Fused or 0) > 0 then
			Ui.Toast(`Auto-Fundir: {result.Fused} fusões`, Ui.Theme.Good)
		end
	end
end

export type Offer = { Index: number, Key: string, Bought: boolean }

-- Itens à venda nos pedestais da própria base.
function RollStation.Offers(): { Offer }
	local list: { Offer } = {}
	if own then
		for _, slot in own.Slots do
			if slot.Item ~= "" and not slot.Locked then
				table.insert(list, { Index = slot.Index, Key = slot.Item, Bought = slot.Bought })
			end
		end
	end
	return list
end

function RollStation.IsSpinning(): boolean
	return own ~= nil and own.SpinUntil > 0
end

function RollStation.CanRoll(): boolean
	return not busy and not waitingReveal and os.clock() >= readyAt and not (own ~= nil and own.SpinUntil > 0)
end

function RollStation.Start()
	folder = Instance.new("Folder")
	folder.Name = "RollDisplays"
	folder.Parent = Workspace

	scan()
	task.spawn(function()
		while true do
			task.wait(2)
			scan()
		end
	end)
	State.OnChange(refreshMachine)

	local parts: { BasePart } = {}
	local frames: { CFrame } = {}
	RunService.RenderStepped:Connect(function()
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		local eye = camera.CFrame.Position
		local now = os.clock()
		table.clear(parts)
		table.clear(frames)
		for _, area in areas do
			if area.SpinUntil > 0 then
				if now >= area.SpinUntil then
					reveal(area)
				elseif now >= area.NextShuffle then
					area.NextShuffle = now + SHUFFLE_EVERY
					shuffle(area)
				end
				if area == own and screenTitle then
					screenTitle.TextColor3 = Rarity.Get(math.random(1, 7)).Color
					screenTitle.Text = "GIRANDO"
				end
			elseif area == own and screenTitle and screenTitle.Text ~= "GIRAR" then
				screenTitle.Text = "GIRAR"
				screenTitle.TextColor3 = Color3.new(1, 1, 1)
			end
			if area == own then
				updateBar(now)
				choosePrompt(area)
			end
			for _, slot in area.Slots do
				local model = slot.Model
				if model and (slot.Pedestal.Position - eye).Magnitude < MAX_DISTANCE then
					local pop = (now - slot.PopAt) / POP_SECONDS
					if pop < 1 then
						-- cresce passando um pouco do tamanho e volta (back-out)
						local c = 1.7
						local k = pop - 1
						model.Size = slot.BaseSize * math.max(0.05, 1 + (c + 1) * k ^ 3 + c * k ^ 2)
					elseif model.Size ~= slot.BaseSize then
						model.Size = slot.BaseSize
					end
					local bob = math.sin(now * 2 + slot.Index) * 0.15
					local top = slot.Pedestal.Position + Vector3.new(0, 0.7 + ITEM_HEIGHT + bob, 0)
					table.insert(parts, model)
					table.insert(
						frames,
						CFrame.new(top) * CFrame.Angles(0, now * 1.2 + slot.Index * 0.7, 0) * slot.Orient
					)
				end
			end
		end
		if #parts > 0 then
			Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
		end
	end)
end

return RollStation
