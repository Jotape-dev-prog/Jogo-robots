--!strict
-- 5 bases ao redor do centro. Cada jogador recebe uma base livre.
-- Se o mapa não tiver Workspace.Bases.BaseN, gera uma base provisória (placeholder) com:
--   Spawn (área larga na frente: o "ponto A" de onde os zumbis saem), Core (o que eles invadem),
--   GridOrigin (centro do grid hexagonal; +Z aponta para os zumbis) e o grid de hexágonos.
-- Não há trilha: zumbis e robôs andam livremente dentro dos limites da base.
-- Quando o mapa definitivo for modelado, basta manter esses nomes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Grid = require(ReplicatedStorage.Shared.Config.Grid)
local Economy = require(ReplicatedStorage.Shared.Config.Economy)
local DataService = require(script.Parent.DataService)
local BaseDecor = require(script.Parent.Parent.BaseDecor)

local BASE_COUNT = 5
local BASE_RADIUS = 380 -- distância do centro do mapa
local GROUND_Y = 0

export type Base = {
	Index: number,
	Frame: CFrame, -- origem no núcleo, LookVector apontando para o centro do mapa
	Model: Model,
	Spawn: Vector3, -- centro do ponto A
	SpawnHalfWidth: number,
	Core: Vector3,
	GridOrigin: CFrame,
	Cells: { [string]: Model }, -- "A1".."D7"
	Bounds: { MinX: number, MaxX: number, MinZ: number, MaxZ: number }, -- no espaço local de Frame
	Zombies: Folder,
	Robots: Folder,
}

local SPAWN_HALF_WIDTH = 22
local GRID_Z = -15 -- centro do grid no espaço da base (núcleo em -60, ponto A em +65)

local BaseService = {}

local bases: { Base } = {}
local owners: { [number]: Player } = {}
local playerBase: { [Player]: Base } = {}

-- Modelos 3D opcionais (ServerStorage.Assets.Prop_*): substituem a forma de blocos quando existem.
local assetsFolder = game:GetService("ServerStorage"):FindFirstChild("Assets")

local function dressWithMesh(
	parent: Instance,
	assetName: string,
	groundCFrame: CFrame,
	hide: { BasePart }
): boolean
	local template = if assetsFolder then assetsFolder:FindFirstChild(assetName) else nil
	if not template or not template:IsA("MeshPart") then
		return false
	end
	local mesh = template:Clone()
	mesh.Name = assetName
	mesh.Anchored = true
	mesh.CanCollide = true
	mesh.CFrame = groundCFrame * CFrame.new(0, mesh.Size.Y / 2, 0)
	mesh.Parent = parent
	for _, p in hide do
		p.Transparency = 1
		p.CanCollide = false
	end
	return true
end

local function part(props: { [string]: any }, parent: Instance): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(p :: any)[key] = value
	end
	p.Parent = parent
	return p
end

-- Gera a geometria provisória de uma base, virada para o centro do mapa.
-- Espaço local: núcleo em Z = -60 (lado do centro), ponto A em Z = +65 (lado de fora).
local function buildPlaceholder(index: number, parent: Instance): Model
	local angle = math.rad((index - 1) * (360 / BASE_COUNT))
	local position = Vector3.new(math.cos(angle) * BASE_RADIUS, GROUND_Y, math.sin(angle) * BASE_RADIUS)
	local frame = CFrame.lookAt(position, Vector3.new(0, GROUND_Y, 0)) -- LookVector aponta para o centro

	local model = Instance.new("Model")
	model.Name = `Base{index}`

	part({
		Name = "Floor",
		Size = Vector3.new(60, 1, 150),
		CFrame = frame * CFrame.new(0, 0.5, -5),
		Material = Enum.Material.Concrete,
		Color = Color3.fromRGB(110, 105, 95),
	}, model)
	part({
		Name = "Spawn",
		Size = Vector3.new(SPAWN_HALF_WIDTH * 2, 0.4, 6),
		CFrame = frame * CFrame.new(0, 1.2, 65), -- lado de fora
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(150, 45, 35),
		Transparency = 0.55, -- discreto: só marca de onde os zumbis saem
		CanCollide = false,
	}, model)
	local coreBlock = part({
		Name = "Core",
		Size = Vector3.new(12, 8, 6),
		CFrame = frame * CFrame.new(0, 5, -60), -- lado do centro
		Material = Enum.Material.Metal,
		Color = Color3.fromRGB(70, 140, 220),
	}, model)
	-- Detalhes do núcleo (gerador): anel brilhante e chaminés
	local coreRing = part({
		Name = "CoreRing",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1, 9, 9),
		CFrame = frame * CFrame.new(0, 9.5, -60) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(90, 200, 255),
		CanCollide = false,
	}, model)
	local coreExtras: { BasePart } = { coreBlock, coreRing }
	for _, x in { -4, 4 } do
		table.insert(
			coreExtras,
			part({
				Name = "Chimney",
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(6, 1.4, 1.4),
				CFrame = frame * CFrame.new(x, 12, -61.5) * CFrame.Angles(0, 0, math.rad(90)),
				Material = Enum.Material.CorrodedMetal,
				Color = Color3.fromRGB(110, 75, 50),
			}, model)
		)
	end
	-- Gerador 3D no lugar do núcleo de blocos (a peça "Core" continua, invisível, como referência).
	dressWithMesh(
		model,
		"Prop_Core",
		frame * CFrame.new(0, 1, -60) * CFrame.Angles(0, math.rad(180), 0),
		coreExtras
	)

	-- Cercas de madeira e metal nas laterais (Cyber-Rustic)
	for _, x in { -29.5, 29.5 } do
		for z = -75, 65, 14 do
			part({
				Name = "Fence",
				Size = Vector3.new(0.6, 3, 12),
				CFrame = frame * CFrame.new(x, 2.5, z),
				Material = Enum.Material.WoodPlanks,
				Color = Color3.fromRGB(105, 75, 50),
			}, model)
			part({
				Name = "FencePost",
				Size = Vector3.new(1, 4, 1),
				CFrame = frame * CFrame.new(x, 3, z + 6.5),
				Material = Enum.Material.CorrodedMetal,
				Color = Color3.fromRGB(90, 85, 80),
			}, model)
		end
	end

	-- Bancada da forja: o painel abre a tela correspondente no cliente.
	local function station(name: string, offset: Vector3, color: Color3, label: string, window: string)
		local body = part({
			Name = name,
			Size = Vector3.new(5, 6, 3),
			CFrame = frame * CFrame.new(offset + Vector3.new(0, 3.5, 0)) * CFrame.Angles(0, math.rad(180), 0),
			Material = Enum.Material.Metal,
			Color = Color3.fromRGB(70, 65, 60),
		}, model)
		part({
			Name = name .. "Screen",
			Size = Vector3.new(3.6, 2.4, 0.2),
			CFrame = body.CFrame * CFrame.new(0, 1.2, -1.55),
			Material = Enum.Material.Neon,
			Color = color,
			CanCollide = false,
		}, model)
		local screen = model:FindFirstChild(name .. "Screen") :: BasePart?
		local hide: { BasePart } = { body }
		if screen then
			table.insert(hide, screen)
		end
		local ground = frame * CFrame.new(offset) * CFrame.Angles(0, math.rad(180), 0) -- chão da base (y = 1)
		dressWithMesh(model, `Prop_{name}`, ground, hide)
		local prompt = Instance.new("ProximityPrompt")
		prompt.ObjectText = label
		prompt.ActionText = "Abrir"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt:SetAttribute("OpensWindow", window)
		prompt.Parent = body
	end
	-- Roleta (pedestais + máquina + painel) à esquerda; painéis de upgrade na cerca da direita.
	BaseDecor.RollArea(model, frame)
	BaseDecor.UpgradeBoards(model, frame)
	station(
		"ForgeBench",
		Vector3.new(18, 1, -33), -- mais para a frente: atrás dela ficam os painéis de upgrade
		Color3.fromRGB(170, 90, 255),
		"Forja e Inventário",
		"Inventory"
	)

	-- Estande de Montagem: é aqui que o jogador monta os robôs (abre a tela de montagem).
	do
		local at = frame * CFrame.new(0, 1, -36)
		local blocks: { BasePart } = {}
		local function add(props: { [string]: any })
			table.insert(blocks, part(props, model))
		end
		add({
			Name = "StandPlatform",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.6, 9, 9),
			CFrame = at * CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Material = Enum.Material.DiamondPlate,
			Color = Color3.fromRGB(80, 78, 76),
		})
		add({
			Name = "StandRing",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.2, 6, 6),
			CFrame = at * CFrame.new(0, 0.62, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Material = Enum.Material.Neon,
			Color = Color3.fromRGB(90, 230, 130),
			CanCollide = false,
		})
		for _, side in { -1, 1 } do
			add({
				Name = "StandPillar",
				Size = Vector3.new(0.8, 9, 0.8),
				CFrame = at * CFrame.new(side * 4, 4.5, 0),
				Material = Enum.Material.CorrodedMetal,
				Color = Color3.fromRGB(110, 80, 58),
			})
			add({
				Name = "StandArm",
				Size = Vector3.new(0.5, 0.5, 3),
				CFrame = at
					* CFrame.new(side * 2.6, 7.2, 0)
					* CFrame.Angles(0, math.rad(90), math.rad(side * 35)),
				Material = Enum.Material.Metal,
				Color = Color3.fromRGB(200, 160, 40),
			})
		end
		add({
			Name = "StandBeam",
			Size = Vector3.new(9, 0.8, 0.8),
			CFrame = at * CFrame.new(0, 9, 0),
			Material = Enum.Material.CorrodedMetal,
			Color = Color3.fromRGB(110, 80, 58),
		})
		dressWithMesh(model, "Prop_AssemblyStand", at * CFrame.Angles(0, math.rad(180), 0), blocks)
		-- Console com o painel (fica mesmo quando o modelo 3D substitui os blocos)
		local console = part({
			Name = "AssemblyStand",
			Size = Vector3.new(2.4, 3, 1.2),
			CFrame = at * CFrame.new(5.6, 1.5, 2),
			Material = Enum.Material.Metal,
			Color = Color3.fromRGB(60, 58, 56),
		}, model)
		part({
			Name = "AssemblyScreen",
			Size = Vector3.new(2, 1.2, 0.1),
			CFrame = console.CFrame * CFrame.new(0, 0.9, 0.62) * CFrame.Angles(math.rad(-20), 0, 0),
			Material = Enum.Material.Neon,
			Color = Color3.fromRGB(90, 230, 130),
			CanCollide = false,
		}, model)
		local sign = Instance.new("BillboardGui")
		sign.Size = UDim2.fromOffset(190, 30)
		sign.StudsOffset = Vector3.new(0, 3.2, 0)
		sign.MaxDistance = 60
		local text = Instance.new("TextLabel")
		text.Size = UDim2.fromScale(1, 1)
		text.BackgroundTransparency = 1
		text.Font = Enum.Font.GothamBlack
		text.TextScaled = true
		text.TextColor3 = Color3.fromRGB(140, 255, 170)
		text.TextStrokeTransparency = 0.4
		text.Text = "🔧 Estande de Montagem"
		text.Parent = sign
		sign.Parent = console
		local prompt = Instance.new("ProximityPrompt")
		prompt.ObjectText = "Estande de Montagem"
		prompt.ActionText = "Montar robôs"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 14
		prompt.RequiresLineOfSight = false
		prompt:SetAttribute("OpensWindow", "Robots")
		prompt.Parent = console
	end

	-- Grid hexagonal: cada hexágono é um Model com 3 placas giradas (forma de colmeia).
	local origin = part({
		Name = "GridOrigin",
		Size = Vector3.new(1, 1, 1),
		CFrame = frame * CFrame.new(0, 1.05, GRID_Z),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
	}, model)
	local gridFolder = Instance.new("Folder")
	gridFolder.Name = "Grid"
	gridFolder.Parent = model
	local side = Grid.HexRadius
	for _, cell in Grid.AllCells() do
		local hex = Instance.new("Model")
		hex.Name = cell
		hex:SetAttribute("Cell", cell)
		local center = origin.CFrame * CFrame.new(Grid.LocalOffset(cell))
		for i = 0, 2 do
			part({
				Name = "Plate",
				Size = Vector3.new(side, 0.3, side * math.sqrt(3)),
				CFrame = center * CFrame.Angles(0, math.rad(30 + i * 60), 0),
				Material = Enum.Material.DiamondPlate,
				Color = Color3.fromRGB(70, 75, 85),
				CanCollide = false,
			}, hex)
		end
		local label = Instance.new("BillboardGui")
		label.Name = "Label"
		label.Size = UDim2.fromOffset(40, 20)
		label.StudsOffset = Vector3.new(0, 0.6, 0)
		label.AlwaysOnTop = false
		label.MaxDistance = 60
		local text = Instance.new("TextLabel")
		text.Size = UDim2.fromScale(1, 1)
		text.BackgroundTransparency = 1
		text.Text = cell
		text.TextColor3 = Color3.fromRGB(200, 200, 210)
		text.TextTransparency = 0.3
		text.Font = Enum.Font.GothamBold
		text.TextScaled = true
		text.Parent = label
		label.Parent = hex:FindFirstChild("Plate")
		hex.Parent = gridFolder
	end

	model.Parent = parent
	return model
end

local function loadBase(index: number, container: Instance): Base
	local model = container:FindFirstChild(`Base{index}`) :: Model?
	if not model then
		model = buildPlaceholder(index, container)
	end
	assert(model, "base")

	local gridFolder = model:FindFirstChild("Grid") :: Folder
	local cells: { [string]: Model } = {}
	for _, cell in Grid.AllCells() do
		cells[cell] = gridFolder:FindFirstChild(cell) :: Model
	end
	local originPart = model:FindFirstChild("GridOrigin") :: BasePart

	local zombies = Instance.new("Folder")
	zombies.Name = "Zombies"
	zombies.Parent = model
	local robots = Instance.new("Folder")
	robots.Name = "Robots"
	robots.Parent = model

	local spawnPart = model:FindFirstChild("Spawn") :: BasePart
	local corePart = model:FindFirstChild("Core") :: BasePart
	local core = Vector3.new(corePart.Position.X, spawnPart.Position.Y, corePart.Position.Z)
	local towardCenter = (core - spawnPart.Position).Unit
	return {
		Index = index,
		Frame = CFrame.lookAt(core, core + towardCenter),
		Model = model,
		Spawn = spawnPart.Position,
		SpawnHalfWidth = spawnPart.Size.X / 2 - 2,
		Core = core,
		GridOrigin = originPart.CFrame,
		Cells = cells,
		-- Limites do chão no espaço do núcleo (Z+ = em direção ao ponto A)
		Bounds = { MinX = -27, MaxX = 27, MinZ = -18, MaxZ = 128 },
		Zombies = zombies,
		Robots = robots,
	}
end

local function teleportToBase(player: Player, character: Model)
	local base = playerBase[player]
	if not base then
		return
	end
	local root = character:WaitForChild("HumanoidRootPart", 5) :: BasePart?
	if root then
		local toSpawn = (base.Spawn - base.Core).Unit
		root.CFrame = CFrame.lookAt(base.Core + toSpawn * 12 + Vector3.new(0, 4, 0), base.Spawn)
	end
end

local function rollArea(player: Player): Instance?
	local base = playerBase[player]
	return if base then base.Model:FindFirstChild("RollArea") else nil
end

-- Pedestais acesos na roleta = giros por vez do jogador.
function BaseService.SetRollCells(player: Player, cells: number)
	local area = rollArea(player)
	if area then
		area:SetAttribute("Cells", cells)
	end
end

-- Põe os itens de um giro nos pedestais (todos os jogadores veem; o cliente anima a revelação).
function BaseService.ShowRoll(player: Player, offers: { any })
	local area = rollArea(player)
	if not area then
		return
	end
	for i = 1, BaseDecor.PedestalCount do
		local pedestal = area:FindFirstChild(`Pedestal{i}`)
		local offer = offers[i]
		if pedestal then
			pedestal:SetAttribute("Item", if offer then offer.Key else "")
			pedestal:SetAttribute("Bought", false)
		end
	end
	area:SetAttribute("RollId", (area:GetAttribute("RollId") or 0) + 1)
end

-- Marca o item de um pedestal como comprado.
function BaseService.MarkBought(player: Player, index: number)
	local area = rollArea(player)
	local pedestal = if area then area:FindFirstChild(`Pedestal{index}`) else nil
	if pedestal then
		pedestal:SetAttribute("Bought", true)
	end
end

local function clearRollArea(base: Base)
	local area = base.Model:FindFirstChild("RollArea")
	if not area then
		return
	end
	for _, pedestal in area:GetChildren() do
		if pedestal:GetAttribute("Index") then
			pedestal:SetAttribute("Item", "")
			pedestal:SetAttribute("Bought", false)
		end
	end
	area:SetAttribute("Cells", 1)
end

local function assign(player: Player)
	for i, base in bases do
		if owners[i] == nil then
			owners[i] = player
			playerBase[player] = base
			base.Model:SetAttribute("OwnerUserId", player.UserId)
			local data = DataService.Get(player)
			BaseService.SetRollCells(player, Economy.RollCells(if data then data.Upgrades.Rolls else 0))
			if player.Character then
				task.spawn(teleportToBase, player, player.Character)
			end
			return
		end
	end
	player:Kick("Servidor cheio (máximo de 5 bases).")
end

local function release(player: Player)
	local base = playerBase[player]
	if base then
		owners[base.Index] = nil
		base.Model:SetAttribute("OwnerUserId", nil)
		clearRollArea(base)
		playerBase[player] = nil
	end
end

function BaseService.Start()
	BaseDecor.PublishItemModels()
	local container = workspace:FindFirstChild("Bases")
	if not container then
		container = Instance.new("Folder")
		container.Name = "Bases"
		container.Parent = workspace
	end
	for i = 1, BASE_COUNT do
		bases[i] = loadBase(i, container :: Instance)
	end

	Players.PlayerAdded:Connect(function(player)
		player.CharacterAdded:Connect(function(character)
			teleportToBase(player, character)
		end)
	end)
	for _, player in Players:GetPlayers() do
		player.CharacterAdded:Connect(function(character)
			teleportToBase(player, character)
		end)
	end

	DataService.OnLoaded(assign)
	Players.PlayerRemoving:Connect(release)
end

-- Leva o personagem de volta para a frente do núcleo da própria base.
function BaseService.TeleportHome(player: Player)
	if player.Character then
		task.spawn(teleportToBase, player, player.Character)
	end
end

function BaseService.All(): { Base }
	return bases
end

function BaseService.Get(player: Player): Base?
	return playerBase[player]
end

return BaseService
