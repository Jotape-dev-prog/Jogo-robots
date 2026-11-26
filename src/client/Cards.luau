--!strict
-- Cartões de upgrade no estilo "painel de fábrica": fundo em degradê com brilho em cima e borda
-- escura grossa, ícone 3D à esquerda, título branco contornado, valor atual > próximo (o próximo
-- em verde) e o botão verde com o preço. Os mesmos cartões aparecem nos painéis da base
-- (SurfaceGui) e na janela de Upgrades. Tudo em escala relativa: serve para qualquer tamanho.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Economy = require(ReplicatedStorage.Shared.Config.Economy)
local Grid = require(ReplicatedStorage.Shared.Config.Grid)

local Cards = {}

Cards.Font = Enum.Font.FredokaOne
Cards.Outline = Color3.fromRGB(26, 24, 36)
Cards.NextColor = "#8CFF4F"

-- { cor de cima, cor de baixo }
Cards.Palette = {
	Cyan = { Color3.fromRGB(110, 238, 255), Color3.fromRGB(28, 140, 236) },
	Green = { Color3.fromRGB(185, 245, 80), Color3.fromRGB(58, 178, 40) },
	Purple = { Color3.fromRGB(222, 128, 255), Color3.fromRGB(128, 48, 222) },
	Red = { Color3.fromRGB(255, 104, 104), Color3.fromRGB(204, 26, 48) },
	Gold = { Color3.fromRGB(255, 220, 90), Color3.fromRGB(230, 140, 20) },
}

local BUTTON = { Color3.fromRGB(150, 240, 90), Color3.fromRGB(70, 185, 45) }
local BUTTON_OFF = { Color3.fromRGB(150, 168, 140), Color3.fromRGB(96, 112, 90) }
local BUTTON_MAX = { Color3.fromRGB(235, 235, 240), Color3.fromRGB(165, 165, 178) }

export type UpgradeDef = {
	Name: string, -- chave em Economy.Upgrades
	Title: string,
	Icon: string, -- malha em ReplicatedStorage.UiIcons
	Emoji: string, -- se a malha não existir
	Colors: { Color3 },
	Value: (level: number) -> string,
	MaxText: ((level: number) -> string)?,
}

local function x(value: number): string
	return string.format("x%.1f", value)
end

Cards.Upgrades = {
	KillValue = {
		Name = "KillValue",
		Title = "Valor por Abate",
		Icon = "KillValue",
		Emoji = "💀",
		Colors = Cards.Palette.Cyan,
		Value = function(level: number): string
			return x(1 + level * Economy.Upgrades.KillValue.PerLevel)
		end,
	},
	Luck = {
		Name = "Luck",
		Title = "Sorte",
		Icon = "Luck",
		Emoji = "🍀",
		Colors = Cards.Palette.Green,
		Value = function(level: number): string
			return x(1 + level * Economy.Upgrades.Luck.PerLevel)
		end,
	},
	Grid = {
		Name = "Grid",
		Title = "Vagas de Robô",
		Icon = "Grid",
		Emoji = "🤖",
		Colors = Cards.Palette.Purple,
		Value = function(level: number): string
			return tostring(Grid.Columns(level) * #Grid.Rows)
		end,
	},
	Rolls = {
		Name = "Rolls",
		Title = "Giros por Vez",
		Icon = "Rolls",
		Emoji = "🎲",
		Colors = Cards.Palette.Red,
		Value = function(level: number): string
			return tostring(Economy.RollCells(level))
		end,
		MaxText = function(level: number): string
			return `MÁX ({Economy.RollCells(level)})`
		end,
	},
} :: { [string]: UpgradeDef }

function Cards.Money(n: number): string
	local suffixes = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx" }
	local i = 1
	while math.abs(n) >= 1000 and i < #suffixes do
		n /= 1000
		i += 1
	end
	if i == 1 then
		return `${math.floor(n)}`
	end
	local text = if n >= 100 then string.format("%.0f", n) else string.format("%.2f", n):gsub("%.?0+$", "")
	return `${text}{suffixes[i]}`
end

--------------------------------------------------------------------------------
-- Peças básicas
--------------------------------------------------------------------------------

local function corner(parent: Instance, scale: number?, px: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(scale or 0, px or 0)
	c.Parent = parent
end

local function gradient(parent: Instance, colors: { Color3 }, rotation: number?)
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(colors[1], colors[2])
	g.Rotation = rotation or 90
	g.Parent = parent
end

-- Texto branco com contorno escuro (o estilo de todos os títulos e números dos cartões).
function Cards.Text(
	parent: Instance,
	text: string,
	size: UDim2,
	position: UDim2,
	props: { [string]: any }?
): TextLabel
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = size
	label.Position = position
	label.Font = Cards.Font
	label.Text = text
	label.RichText = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextScaled = true
	label.TextWrapped = true
	local thickness = 2.5
	for key, value in props or {} do
		if key == "StrokeThickness" then
			thickness = value -- espessura do contorno (vai no UIStroke, não no texto)
		else
			(label :: any)[key] = value
		end
	end
	local stroke = Instance.new("UIStroke")
	stroke.Color = Cards.Outline
	stroke.Thickness = thickness
	stroke.Enabled = thickness > 0
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Parent = label
	label.Parent = parent
	return label
end

-- Ajustes de pose de cada ícone para a câmera (o trevo foi gerado deitado, o dado mostra 3 faces).
local ICON_POSE: { [string]: CFrame } = {
	Luck = CFrame.Angles(math.rad(90), 0, 0) * CFrame.Angles(0, 0, math.rad(15)),
	Rolls = CFrame.Angles(math.rad(25), math.rad(35), 0),
	KillValue = CFrame.Angles(math.rad(10), math.rad(-25), 0),
	Grid = CFrame.Angles(math.rad(5), math.rad(-20), 0),
	Rebirth = CFrame.Angles(0, math.rad(-15), 0),
	Arrow = CFrame.Angles(0, math.rad(-20), 0),
}
local ICON_COLOR: { [string]: Color3 } = {
	Arrow = Color3.fromRGB(110, 235, 70), -- a malha veio esbranquiçada: pinta de verde
}

-- Ícone 3D (ViewportFrame com a malha de ReplicatedStorage.UiIcons). Sem a malha, usa o emoji.
function Cards.Icon(parent: Instance, name: string, emoji: string, size: UDim2, position: UDim2): GuiObject
	local folder = ReplicatedStorage:FindFirstChild("UiIcons")
	local template = if folder then folder:FindFirstChild(name) else nil
	if not template or not template:IsA("BasePart") then
		return Cards.Text(parent, emoji, size, position, { StrokeThickness = 0 })
	end
	local view = Instance.new("ViewportFrame")
	view.BackgroundTransparency = 1
	view.Size = size
	view.Position = position
	view.Ambient = Color3.fromRGB(170, 170, 175)
	view.LightColor = Color3.new(1, 1, 1)
	view.LightDirection = Vector3.new(-0.6, -1, -0.8)
	local mesh = template:Clone()
	mesh.CFrame = ICON_POSE[name] or CFrame.identity
	local tint = ICON_COLOR[name]
	if tint and mesh:IsA("MeshPart") then
		mesh.TextureID = ""
		mesh.Color = tint
		mesh.Material = Enum.Material.SmoothPlastic
	end
	mesh.Parent = view
	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	-- enquadra pela maior medida da malha já girada
	local radius = mesh.Size.Magnitude / 2 -- esfera que envolve a malha em qualquer pose
	local distance = radius / math.tan(math.rad(camera.FieldOfView / 2)) * 1.02
	camera.CFrame = CFrame.lookAt(Vector3.new(0, 0, distance), Vector3.zero)
	camera.Parent = view
	view.CurrentCamera = camera
	view.Parent = parent
	return view
end

-- Botão verde com o preço. state: "buy" (pode comprar), "off" (sem dinheiro), "max".
function Cards.PriceButton(
	parent: Instance,
	text: string,
	state: string,
	size: UDim2,
	position: UDim2,
	onClick: () -> ()
): TextButton
	local button = Instance.new("TextButton")
	button.AutoButtonColor = false
	button.Text = ""
	button.Size = size
	button.Position = position
	button.AnchorPoint = Vector2.new(1, 1)
	button.BackgroundColor3 = Color3.new(1, 1, 1)
	gradient(button, if state == "buy" then BUTTON elseif state == "max" then BUTTON_MAX else BUTTON_OFF)
	corner(button, 0.22)
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = Cards.Outline
	stroke.Thickness = 2.5
	stroke.Parent = button
	-- brilho na metade de cima
	local shine = Instance.new("Frame")
	shine.BackgroundColor3 = Color3.new(1, 1, 1)
	shine.BackgroundTransparency = 0.72
	shine.BorderSizePixel = 0
	shine.Size = UDim2.new(1, -6, 0.42, 0)
	shine.Position = UDim2.new(0, 3, 0, 3)
	corner(shine, 0.3)
	shine.Parent = button
	Cards.Text(button, text, UDim2.fromScale(0.9, 0.72), UDim2.fromScale(0.05, 0.14), {
		TextColor3 = if state == "max" then Color3.fromRGB(70, 70, 82) else Color3.new(1, 1, 1),
		StrokeThickness = if state == "max" then 0 else 2,
	})
	button.Activated:Connect(function()
		local base = button.Size
		local pop = TweenService:Create(
			button,
			TweenInfo.new(0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, true),
			{ Size = UDim2.new(base.X.Scale * 0.9, base.X.Offset, base.Y.Scale * 0.9, base.Y.Offset) }
		)
		pop:Play()
		onClick()
	end)
	button.Parent = parent
	return button
end

-- Moldura do cartão (degradê + brilho + bordas). Devolve o Frame onde vão os elementos.
function Cards.Shell(parent: Instance, colors: { Color3 }, size: UDim2, position: UDim2?): Frame
	local card = Instance.new("Frame")
	card.BackgroundColor3 = Color3.new(1, 1, 1)
	card.Size = size
	card.Position = position or UDim2.new()
	gradient(card, colors, 90)
	corner(card, 0, 16)
	local outline = Instance.new("UIStroke")
	outline.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	outline.Color = Cards.Outline
	outline.Thickness = 4
	outline.Parent = card
	-- brilho suave em cima e contorno claro por dentro
	local gloss = Instance.new("Frame")
	gloss.BackgroundColor3 = Color3.new(1, 1, 1)
	gloss.BorderSizePixel = 0
	gloss.Size = UDim2.fromScale(1, 1)
	corner(gloss, 0, 16)
	local fade = Instance.new("UIGradient")
	fade.Rotation = 90
	fade.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.62),
		NumberSequenceKeypoint.new(0.45, 0.95),
		NumberSequenceKeypoint.new(1, 1),
	})
	fade.Parent = gloss
	gloss.Parent = card
	local inner = Instance.new("Frame")
	inner.BackgroundTransparency = 1
	inner.Size = UDim2.new(1, -8, 1, -8)
	inner.Position = UDim2.fromOffset(4, 4)
	corner(inner, 0, 12)
	local innerStroke = Instance.new("UIStroke")
	innerStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	innerStroke.Color = Color3.new(1, 1, 1)
	innerStroke.Transparency = 0.55
	innerStroke.Thickness = 2
	innerStroke.Parent = inner
	inner.Parent = card
	card.Parent = parent
	return card
end

-- Cartão completo de um upgrade. `data` = PlayerData; onBuy é chamado ao clicar no preço.
function Cards.Upgrade(
	parent: Instance,
	def: UpgradeDef,
	data: any,
	size: UDim2,
	position: UDim2?,
	onBuy: () -> ()
): Frame
	local level = data.Upgrades[def.Name] or 0
	local cost = Economy.UpgradeCost(def.Name, level)
	local card = Cards.Shell(parent, def.Colors, size, position)
	-- ícone à esquerda (quadrado, pela altura do cartão) com a setinha verde de "melhorar"
	Cards.Icon(card, def.Icon, def.Emoji, UDim2.fromScale(0.36, 0.84), UDim2.fromScale(0.02, 0.08))
	Cards.Icon(card, "Arrow", "⬆", UDim2.fromScale(0.13, 0.34), UDim2.fromScale(0.25, 0.56))
	Cards.Text(card, def.Title, UDim2.fromScale(0.6, 0.27), UDim2.fromScale(0.38, 0.07))
	local valueText = if cost
		then `{def.Value(level)} <font color="{Cards.NextColor}">&gt; {def.Value(level + 1)}</font>`
		else def.Value(level)
	Cards.Text(card, valueText, UDim2.fromScale(0.44, 0.22), UDim2.fromScale(0.38, 0.4), {
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	local state = if not cost then "max" elseif data.Cash >= cost then "buy" else "off"
	local label = if cost then Cards.Money(cost) elseif def.MaxText then def.MaxText(level) else "MÁX"
	Cards.PriceButton(
		card,
		label,
		state,
		UDim2.fromScale(if cost then 0.3 else 0.36, 0.3),
		UDim2.fromScale(0.96, 0.9),
		onBuy
	)
	return card
end

return Cards
