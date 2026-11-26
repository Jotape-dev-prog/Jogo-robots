--!strict
-- Área da roleta e painéis de upgrade da base, no estilo "painel de fábrica":
--   • Roleta: 5 pedestais escuros com quadradinhos em relevo e luz azul (cada um com o prompt de
--     comprar o item), a máquina "GIRAR" (grátis) na frente do pedestal do meio e um painel com os
--     upgrades da roleta (Sorte e Giros por vez).
--   • Na cerca da direita: painel grande de upgrades (2×2) e um painel menor com o Rebirth.
-- O servidor só monta as peças e marca nomes/atributos. Cartões, itens nos pedestais e etiquetas
-- são desenhados no cliente (BaseBoards e RollStation), que sabe os números do próprio jogador.
-- Os quadradinhos são as superfícies clássicas do Roblox (Inlet nos painéis, Studs nos pedestais),
-- que só aparecem com o material Plastic.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local BaseDecor = {}

BaseDecor.PedestalCount = 5

local PANEL = Color3.fromRGB(150, 156, 168) -- moldura cinza dos painéis
local PANEL_SCREEN = Color3.fromRGB(190, 195, 204) -- fundo claro atrás dos cartões
local DARK = Color3.fromRGB(58, 60, 68)
local DARKER = Color3.fromRGB(36, 38, 44)
local GLOW = Color3.fromRGB(80, 200, 255)
local FACES = { "Front", "Back", "Top", "Bottom", "Left", "Right" }

local function part(props: { [string]: any }, parent: Instance): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(p :: any)[key] = value
	end
	p.Parent = parent
	return p
end

-- Quadradinhos clássicos em todas as faces (Inlet = afundados, Studs = em relevo).
local function studded(p: BasePart, surface: Enum.SurfaceType): BasePart
	p.Material = Enum.Material.Plastic
	for _, face in FACES do
		(p :: any)[face .. "Surface"] = surface
	end
	return p
end

-- Texto fixo numa face (placas e telas). O cliente pode esconder e desenhar por cima.
local function surfaceText(
	target: BasePart,
	text: string,
	color: Color3,
	background: Color3?,
	pixelsPerStud: number?
): SurfaceGui
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Placeholder"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pixelsPerStud or 50
	gui.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = background or Color3.new()
	label.BackgroundTransparency = if background then 0 else 1
	label.Font = Enum.Font.FredokaOne
	label.Text = text
	label.TextColor3 = color
	label.TextScaled = true
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = Color3.fromRGB(25, 25, 35)
	stroke.Parent = label
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0.12, 0)
	pad.PaddingBottom = UDim.new(0.12, 0)
	pad.PaddingLeft = UDim.new(0.05, 0)
	pad.PaddingRight = UDim.new(0.05, 0)
	pad.Parent = label
	label.Parent = gui
	gui.Parent = target
	return gui
end

-- Painel de parede: moldura cinza com quadradinhos, tela clara afundada (onde o cliente desenha os
-- cartões), duas luminárias brancas em cima e dois pés até o chão.
-- `at` = centro da face da frente; LookVector = para onde o painel olha. Devolve a tela.
local function board(
	parent: Instance,
	name: string,
	kind: string,
	title: string,
	at: CFrame,
	width: number,
	height: number,
	floorY: number,
	lamps: { number }? -- posição das luminárias (fração da largura, 0 = meio)
): BasePart
	local depth = 0.8
	local border = 0.7
	studded(
		part({
			Name = name .. "Back",
			Size = Vector3.new(width, height, depth - 0.3),
			CFrame = at * CFrame.new(0, 0, 0.3 + (depth - 0.3) / 2),
			Color = PANEL,
		}, parent),
		Enum.SurfaceType.Inlet
	)
	-- Moldura (4 barras) na frente da tela, que fica afundada 0.2
	for _, bar in
		{
			{ Vector3.new(width, border, depth), Vector3.new(0, (height - border) / 2, 0) },
			{ Vector3.new(width, border, depth), Vector3.new(0, -(height - border) / 2, 0) },
			{ Vector3.new(border, height - 2 * border, depth), Vector3.new((width - border) / 2, 0, 0) },
			{ Vector3.new(border, height - 2 * border, depth), Vector3.new(-(width - border) / 2, 0, 0) },
		}
	do
		studded(
			part({
				Name = name .. "Rim",
				Size = bar[1],
				CFrame = at * CFrame.new(bar[2] + Vector3.new(0, 0, depth / 2 - 0.05)),
				Color = PANEL,
			}, parent),
			Enum.SurfaceType.Inlet
		)
	end
	local screen = studded(
		part({
			Name = name,
			Size = Vector3.new(width - 2 * border, height - 2 * border, 0.1),
			CFrame = at * CFrame.new(0, 0, 0.2),
			Color = PANEL_SCREEN,
		}, parent),
		Enum.SurfaceType.Inlet
	)
	screen:SetAttribute("Board", kind)
	surfaceText(screen, title, Color3.new(1, 1, 1), nil, 40)

	-- Luminárias: caixa escura + face branca acesa iluminando o painel de cima para baixo
	for _, fraction in lamps or { -0.27, 0.27 } do
		local lampAt = at * CFrame.new(fraction * width, height / 2 + 0.3, -0.25)
		part({
			Name = "LampHousing",
			Size = Vector3.new(2.1, 0.6, 1.1),
			CFrame = lampAt,
			Color = DARKER,
		}, parent)
		local lamp = part({
			Name = "Lamp",
			Size = Vector3.new(1.8, 0.3, 0.9),
			CFrame = lampAt * CFrame.new(0, -0.05, -0.12) * CFrame.Angles(math.rad(-25), 0, 0),
			Material = Enum.Material.Neon,
			Color = Color3.fromRGB(250, 250, 255),
			CanCollide = false,
		}, parent)
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Bottom
		light.Angle = 100
		light.Range = height + 2
		light.Brightness = 1.6
		light.Color = Color3.fromRGB(255, 252, 240)
		light.Shadows = false
		light.Parent = lamp
	end

	-- Pés até o chão (painéis mais altos que o chão)
	local bottom = (at * CFrame.new(0, -height / 2, 0)).Position.Y
	local legHeight = bottom - floorY
	if legHeight > 0.05 then
		for _, side in { -1, 1 } do
			part({
				Name = "BoardLeg",
				Size = Vector3.new(0.7, legHeight, 0.7),
				CFrame = at * CFrame.new(side * (width / 2 - 1), -height / 2 - legHeight / 2, 0.45),
				Color = DARK,
			}, parent)
		end
	end
	return screen
end

-- Placa de título presa no canto de cima do painel (como uma etiqueta de máquina).
local function headerSign(parent: Instance, text: string, at: CFrame, width: number)
	local sign = part({
		Name = "BoardSign",
		Size = Vector3.new(width, 1.1, 0.3),
		CFrame = at,
		Color = DARKER,
	}, parent)
	surfaceText(sign, text, Color3.new(1, 1, 1), DARKER, 50)
end

--------------------------------------------------------------------------------
-- Roleta
--------------------------------------------------------------------------------

-- Monta a área da roleta da base. `frame` = espaço da base (núcleo na origem, +Z para os zumbis).
function BaseDecor.RollArea(parent: Instance, frame: CFrame): Folder
	local area = Instance.new("Folder")
	area.Name = "RollArea"
	area:SetAttribute("Cells", 1)
	area:SetAttribute("RollId", 0)
	area.Parent = parent

	local centerX, rowZ = -15, -51
	local facing = CFrame.Angles(0, math.pi, 0) -- frente virada para +Z da base (para o grid)
	local floorTop = 1.3

	-- Piso claro com borda escura
	part({
		Name = "RollFloor",
		Size = Vector3.new(25, 0.3, 11),
		CFrame = frame * CFrame.new(centerX, 1.15, -49),
		Color = Color3.fromRGB(160, 163, 172),
		Material = Enum.Material.SmoothPlastic,
	}, area)
	part({
		Name = "RollFloorRim",
		Size = Vector3.new(25.8, 0.26, 11.8),
		CFrame = frame * CFrame.new(centerX, 1.12, -49),
		Color = DARK,
	}, area)

	for i = 1, BaseDecor.PedestalCount do
		local x = centerX + (i - 3) * 4.6
		local at = frame * CFrame.new(x, floorTop, rowZ) * facing -- chão do pedestal, frente para +Z
		local pedestal = studded(
			part({
				Name = `Pedestal{i}`,
				Size = Vector3.new(4, 1.4, 4),
				CFrame = at * CFrame.new(0, 0.7, 0),
				Color = DARK,
			}, area),
			Enum.SurfaceType.Studs
		)
		pedestal:SetAttribute("Index", i)
		pedestal:SetAttribute("Item", "")
		pedestal:SetAttribute("Bought", false)
		-- Comprar o item do pedestal (o cliente só liga no próprio pedestal com item à venda)
		local buy = Instance.new("ProximityPrompt")
		buy.Name = "BuyPrompt"
		buy.ActionText = "Comprar"
		buy.ObjectText = ""
		buy.HoldDuration = 0
		buy.MaxActivationDistance = 9 -- o cliente acende só o prompt mais perto (máquina ou pedestal)
		buy.RequiresLineOfSight = false
		buy.Enabled = false
		buy:SetAttribute("Action", "Buy")
		buy:SetAttribute("Index", i)
		buy.Parent = pedestal
		-- Tampa escura afundada com contorno azul aceso
		part({
			Name = "PedestalTop",
			Size = Vector3.new(3, 0.1, 3),
			CFrame = at * CFrame.new(0, 1.43, 0),
			Color = DARKER,
		}, pedestal)
		for _, edge in
			{
				{ Vector3.new(3.2, 0.1, 0.14), Vector3.new(0, 0, 1.55) },
				{ Vector3.new(3.2, 0.1, 0.14), Vector3.new(0, 0, -1.55) },
				{ Vector3.new(0.14, 0.1, 3.2), Vector3.new(1.55, 0, 0) },
				{ Vector3.new(0.14, 0.1, 3.2), Vector3.new(-1.55, 0, 0) },
			}
		do
			part({
				Name = "Glow",
				Size = edge[1],
				CFrame = at * CFrame.new(edge[2] + Vector3.new(0, 1.46, 0)),
				Material = Enum.Material.Neon,
				Color = GLOW,
				CanCollide = false,
			}, pedestal)
		end
		-- Barra de luz na frente
		local bar = part({
			Name = "Glow",
			Size = Vector3.new(1.9, 0.32, 0.12),
			CFrame = at * CFrame.new(0, 0.38, -2.03),
			Material = Enum.Material.Neon,
			Color = GLOW,
			CanCollide = false,
		}, pedestal)
		local light = Instance.new("PointLight")
		light.Color = GLOW
		light.Range = 7
		light.Brightness = 1.2
		light.Shadows = false
		light.Parent = bar
	end

	-- Máquina "GIRAR" na frente do pedestal do meio
	local machineAt = frame * CFrame.new(centerX, floorTop, rowZ + 4.7) * facing
	local body = studded(
		part({
			Name = "RollMachine",
			Size = Vector3.new(3.8, 3, 2),
			CFrame = machineAt * CFrame.new(0, 1.5, 0),
			Color = DARK,
		}, area),
		Enum.SurfaceType.Studs
	)
	part({
		Name = "RollMachineCap",
		Size = Vector3.new(4.1, 0.3, 2.3),
		CFrame = machineAt * CFrame.new(0, 3.15, 0),
		Color = DARKER,
	}, area)
	local screen = part({
		Name = "RollScreen",
		Size = Vector3.new(3.1, 1.35, 0.1),
		CFrame = machineAt * CFrame.new(0.15, 1.5, -1.03),
		Color = Color3.fromRGB(14, 14, 18),
		CanCollide = false,
	}, area)
	surfaceText(screen, "GIRAR", Color3.new(1, 1, 1), Color3.fromRGB(14, 14, 18), 60)
	-- Faixa da barra verde (acima da tela): o cliente mostra quando dá para girar de novo
	part({
		Name = "RollBarScreen",
		Size = Vector3.new(3.1, 0.5, 0.1),
		CFrame = machineAt * CFrame.new(0.15, 2.6, -1.03),
		Color = Color3.fromRGB(14, 14, 18),
		CanCollide = false,
	}, area)
	-- Botão verde e alavanca com bola vermelha
	part({
		Name = "RollButton",
		Size = Vector3.new(0.5, 0.5, 0.18),
		CFrame = machineAt * CFrame.new(-1.45, 0.5, -1.06),
		Material = Enum.Material.Neon,
		Color = Color3.fromRGB(90, 230, 80),
		CanCollide = false,
	}, area)
	part({
		Name = "RollLeverStick",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.3, 0.2, 0.2),
		CFrame = machineAt * CFrame.new(1.45, 3.9, 0.3) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(150, 150, 158),
		Material = Enum.Material.Metal,
		CanCollide = false,
	}, area)
	part({
		Name = "RollLeverBall",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(0.75, 0.75, 0.75),
		CFrame = machineAt * CFrame.new(1.45, 4.65, 0.3),
		Color = Color3.fromRGB(230, 40, 50),
		Material = Enum.Material.Plastic,
		CanCollide = false,
	}, area)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = "Roleta"
	prompt.ActionText = "Girar (grátis)"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 9 -- o cliente acende só o prompt mais perto (máquina ou pedestal)
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("Action", "Roll")
	prompt.Parent = body

	-- Painel dos upgrades da roleta (à esquerda, virado em diagonal para quem chega pelo grid)
	local boardHeight, boardWidth = 5.4, 7.2
	local boardAt = frame
		* CFrame.new(-26.6, floorTop + 1 + boardHeight / 2, -44.4)
		* CFrame.Angles(0, math.rad(-140), 0)
	-- (+X do painel fica à ESQUERDA de quem olha de frente)
	board(area, "RollBoard", "Roll", "ROLETA", boardAt, boardWidth, boardHeight, 1, { -0.12, -0.38 })
	-- placa no canto de cima à esquerda (as luminárias ficam à direita dela)
	headerSign(
		area,
		"🎰 ROLETA",
		boardAt * CFrame.new(boardWidth / 2 - 1.5, boardHeight / 2 + 0.75, 0.15),
		3.6
	)

	return area
end

--------------------------------------------------------------------------------
-- Painéis de upgrade
--------------------------------------------------------------------------------

-- Painel grande (upgrades 2×2) e painel do Rebirth na cerca da direita, virados para o meio.
function BaseDecor.UpgradeBoards(parent: Instance, frame: CFrame)
	local folder = Instance.new("Folder")
	folder.Name = "UpgradeBoards"
	folder.Parent = parent
	local facing = CFrame.Angles(0, math.rad(90), 0) -- olha para -X (para dentro da base)
	local height = 7.4
	local centerY = 1 + 1.4 + height / 2
	local mainWidth = 13.6
	local mainAt = frame * CFrame.new(27.6, centerY, -54) * facing
	-- placa à esquerda de quem olha (+X do painel) e luminárias à direita dela
	board(folder, "UpgradeBoard", "Upgrades", "UPGRADES", mainAt, mainWidth, height, 1, { -0.05, -0.33 })
	headerSign(folder, "⬆ UPGRADES", mainAt * CFrame.new(mainWidth / 2 - 2.1, height / 2 + 0.8, 0.15), 4.6)
	local sideAt = frame * CFrame.new(27.6, centerY, -43.2) * facing
	board(folder, "RebirthBoard", "Rebirth", "REBIRTH", sideAt, 6.4, height, 1)
end

--------------------------------------------------------------------------------
-- Modelos dos itens para os pedestais
--------------------------------------------------------------------------------

-- O cliente desenha os itens sorteados em cima dos pedestais; ele não enxerga o ServerStorage,
-- então uma cópia das malhas (uma por peça/arma e faixa) vai para ReplicatedStorage.ItemModels.
function BaseDecor.PublishItemModels()
	local assets = ServerStorage:FindFirstChild("Assets")
	if not assets or ReplicatedStorage:FindFirstChild("ItemModels") then
		return
	end
	local out = Instance.new("Folder")
	out.Name = "ItemModels"
	for _, band in { "Scrap", "Industrial", "Future" } do
		local names = {
			`Robot_{band}_Head`,
			`Robot_{band}_Torso`,
			`Robot_{band}_ArmR`,
			`Robot_{band}_LegR`,
			`Weapon_Sword_{band}`,
			`Weapon_Hammer_{band}`,
			`Weapon_Rifle_{band}`,
		}
		for _, name in names do
			local template = assets:FindFirstChild(name)
			if template and template:IsA("MeshPart") then
				local copy = template:Clone()
				copy.Anchored = true
				copy.CanCollide = false
				copy.CanQuery = false
				copy.CanTouch = false
				copy.Parent = out
			end
		end
	end
	out.Parent = ReplicatedStorage
end

return BaseDecor
