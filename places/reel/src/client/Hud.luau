--!strict
-- Reel a Monster HUD (prototype), flat and minimal like Hunt a Monster's menus (Giles
-- 2026-11-05): small corners, solid colours, little text. Money top left, the Moon Tide
-- clock top centre, Jars and Rods buttons bottom right, and the two windows they open.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Reel.Config)
local Fishing = require(ReplicatedStorage.Shared.Reel.Fishing)
local Format = require(ReplicatedStorage.Shared.Util.Format)

local Hud = {}

Hud.Colors = {
	panel = Color3.fromRGB(28, 24, 48),
	panel2 = Color3.fromRGB(44, 38, 70),
	text = Color3.fromRGB(244, 240, 230),
	green = Color3.fromRGB(125, 255, 156),
	orange = Color3.fromRGB(255, 154, 61),
	red = Color3.fromRGB(255, 90, 90),
	dark = Color3.fromRGB(23, 18, 42),
}

local RarityColors: { [string]: Color3 } = {
	Common = Color3.fromRGB(200, 200, 200),
	Uncommon = Color3.fromRGB(80, 210, 90),
	Rare = Color3.fromRGB(60, 140, 255),
	Epic = Color3.fromRGB(180, 90, 255),
	Legendary = Color3.fromRGB(255, 150, 30),
	Mythic = Color3.fromRGB(255, 55, 55),
	Divine = Color3.fromRGB(255, 245, 170),
}
Hud.RarityColors = RarityColors

local player = Players.LocalPlayer
local gui: ScreenGui
local view: { [string]: any } =
	{ money = 0, rod = "TwigRod", rods = { "TwigRod" }, jars = {}, slots = Config.JarSlots }
local refreshers: { () -> () } = {}

function Hud.corner(parent: Instance, px: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, px)
	c.Parent = parent
end

function Hud.label(parent: Instance, text: string, size: number, color: Color3?, bold: boolean?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextSize = size
	l.TextColor3 = color or Hud.Colors.text
	l.Font = if bold then Enum.Font.GothamBlack else Enum.Font.GothamMedium
	l.Parent = parent
	return l
end

function Hud.button(parent: Instance, text: string, color: Color3, size: UDim2): TextButton
	local b = Instance.new("TextButton")
	b.Size = size
	b.BackgroundColor3 = color
	b.AutoButtonColor = true
	b.Text = text
	b.TextSize = 20
	b.Font = Enum.Font.GothamBlack
	b.TextColor3 = if color == Hud.Colors.green or color == Hud.Colors.orange
		then Hud.Colors.dark
		else Hud.Colors.text
	b.Parent = parent
	Hud.corner(b, 6)
	return b
end

function Hud.gui(): ScreenGui
	return gui
end

local toastFrame: Frame
local toastToken = 0
function Hud.toast(text: string, color: Color3?)
	toastToken += 1
	local mine = toastToken
	local label = toastFrame:FindFirstChildOfClass("TextLabel") :: TextLabel
	label.Text = text
	toastFrame.BackgroundColor3 = color or Hud.Colors.panel
	label.TextColor3 = if color then Hud.Colors.dark else Hud.Colors.text
	toastFrame.Visible = true
	task.delay(3.5, function()
		if toastToken == mine then
			toastFrame.Visible = false
		end
	end)
end

-- A centred window with a title, a close button and a scrolling list.
local windows: { Frame } = {}
local function window(title: string): (Frame, ScrollingFrame)
	local frame = Instance.new("Frame")
	frame.Name = title
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.new(0.9, 0, 0.7, 0)
	frame.BackgroundColor3 = Hud.Colors.panel
	frame.Visible = false
	frame.Parent = gui
	Hud.corner(frame, 8)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(460, 520)
	limit.Parent = frame
	local head = Hud.label(frame, title, 26, Hud.Colors.green, true)
	head.Font = Enum.Font.LuckiestGuy
	head.Size = UDim2.new(1, -60, 0, 44)
	head.Position = UDim2.fromOffset(16, 6)
	head.TextXAlignment = Enum.TextXAlignment.Left
	local close = Hud.button(frame, "X", Hud.Colors.panel2, UDim2.fromOffset(40, 40))
	close.Position = UDim2.new(1, -48, 0, 8)
	close.Activated:Connect(function()
		frame.Visible = false
	end)
	local list = Instance.new("ScrollingFrame")
	list.Size = UDim2.new(1, -24, 1, -64)
	list.Position = UDim2.fromOffset(12, 56)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list
	table.insert(windows, frame)
	return frame, list
end

local function open(frame: Frame)
	for _, other in windows do
		other.Visible = other == frame and not other.Visible
	end
end

local function clear(list: ScrollingFrame)
	for _, child in list:GetChildren() do
		if not child:IsA("UIListLayout") then
			child:Destroy()
		end
	end
end

local function row(list: ScrollingFrame, order: number): Frame
	local r = Instance.new("Frame")
	r.Size = UDim2.new(1, -8, 0, 58)
	r.BackgroundColor3 = Hud.Colors.panel2
	r.LayoutOrder = order
	r.Parent = list
	Hud.corner(r, 6)
	return r
end

function Hud.start(remotes: Folder)
	gui = Instance.new("ScreenGui")
	gui.Name = "ReelHud"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.Parent = player:WaitForChild("PlayerGui")

	-- money
	local money = Hud.label(gui, "$0", 26, Hud.Colors.green, true)
	money.BackgroundTransparency = 0
	money.BackgroundColor3 = Hud.Colors.panel
	money.Size = UDim2.fromOffset(150, 44)
	money.Position = UDim2.fromOffset(12, 12)
	Hud.corner(money, 6)

	-- Moon Tide clock
	local tide = Hud.label(gui, "", 20, Hud.Colors.text, true)
	tide.Name = "Tide"
	tide.BackgroundTransparency = 0
	tide.BackgroundColor3 = Hud.Colors.panel
	tide.AnchorPoint = Vector2.new(0.5, 0)
	tide.Position = UDim2.new(0.5, 0, 0, 12)
	tide.Size = UDim2.fromOffset(230, 40)
	Hud.corner(tide, 6)
	task.spawn(function()
		while true do
			local on, left = Fishing.tide(workspace:GetServerTimeNow())
			if on then
				tide.Text = `MOON TIDE {Fishing.clock(left)}`
				tide.BackgroundColor3 = Hud.Colors.orange
				tide.TextColor3 = Hud.Colors.dark
			else
				tide.Text = `Moon Tide in {Fishing.clock(left)}`
				tide.BackgroundColor3 = Hud.Colors.panel
				tide.TextColor3 = Hud.Colors.text
			end
			task.wait(0.25)
		end
	end)

	toastFrame = Instance.new("Frame")
	toastFrame.AnchorPoint = Vector2.new(0.5, 0)
	toastFrame.Position = UDim2.new(0.5, 0, 0, 60)
	toastFrame.Size = UDim2.fromOffset(420, 40)
	toastFrame.BackgroundColor3 = Hud.Colors.panel
	toastFrame.Visible = false
	toastFrame.Parent = gui
	Hud.corner(toastFrame, 6)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(math.huge, 40)
	limit.Parent = toastFrame
	local toastLabel = Hud.label(toastFrame, "", 18, Hud.Colors.text, true)
	toastLabel.Size = UDim2.new(1, -16, 1, 0)
	toastLabel.Position = UDim2.fromOffset(8, 0)
	toastLabel.TextScaled = true

	-- windows
	local jarsFrame, jarsList = window("Jars")
	local rodsFrame, rodsList = window("Rods")

	local sell = remotes:WaitForChild("Sell") :: RemoteEvent
	local buy = remotes:WaitForChild("BuyRod") :: RemoteEvent

	local function drawJars()
		clear(jarsList)
		local total = 0
		for _, jar in view.jars do
			total += jar.value
		end
		local all = row(jarsList, 0)
		all.BackgroundTransparency = 1
		local sellAll =
			Hud.button(all, `Sell all  {Format.money(total)}`, Hud.Colors.green, UDim2.new(1, 0, 1, -8))
		sellAll.Activated:Connect(function()
			sell:FireServer("all")
		end)
		for index, jar in view.jars do
			local r = row(jarsList, #view.jars - index + 1) -- newest first
			local stripe = Instance.new("Frame")
			stripe.Size = UDim2.new(0, 6, 1, 0)
			stripe.BackgroundColor3 = RarityColors[jar.rarity] or Hud.Colors.text
			stripe.BorderSizePixel = 0
			stripe.Parent = r
			local variant = if jar.variant then `{jar.variant} ` else ""
			local name = Hud.label(r, `{variant}{Format.name(jar.monsterId)}`, 20, Hud.Colors.text, true)
			name.Size = UDim2.new(1, -130, 0, 28)
			name.Position = UDim2.fromOffset(16, 4)
			name.TextXAlignment = Enum.TextXAlignment.Left
			name.TextTruncate = Enum.TextTruncate.AtEnd
			local sub = Hud.label(r, `{jar.size} {jar.rarity}`, 16, RarityColors[jar.rarity], false)
			sub.Size = UDim2.new(1, -130, 0, 22)
			sub.Position = UDim2.fromOffset(16, 31)
			sub.TextXAlignment = Enum.TextXAlignment.Left
			local b = Hud.button(r, Format.money(jar.value), Hud.Colors.orange, UDim2.fromOffset(106, 42))
			b.Position = UDim2.new(1, -114, 0, 8)
			b.Activated:Connect(function()
				sell:FireServer(jar.uid)
			end)
		end
	end

	local function drawRods()
		clear(rodsList)
		for index, rod in Config.Rods do
			local r = row(rodsList, index)
			r.Size = UDim2.new(1, -8, 0, 64)
			local name = Hud.label(r, rod.name, 22, Hud.Colors.text, true)
			name.Size = UDim2.new(1, -140, 0, 30)
			name.Position = UDim2.fromOffset(12, 4)
			name.TextXAlignment = Enum.TextXAlignment.Left
			local stats = Hud.label(r, `Reach {rod.reach}  ·  Luck x{rod.luck}`, 16, Hud.Colors.green, false)
			stats.Size = UDim2.new(1, -140, 0, 24)
			stats.Position = UDim2.fromOffset(12, 34)
			stats.TextXAlignment = Enum.TextXAlignment.Left
			local owned = table.find(view.rods, rod.id) ~= nil
			local text = if view.rod == rod.id
				then "Holding"
				elseif owned then "Use"
				else Format.money(rod.price)
			local color = if view.rod == rod.id
				then Hud.Colors.panel
				else if owned then Hud.Colors.green else Hud.Colors.orange
			local b = Hud.button(r, text, color, UDim2.fromOffset(112, 46))
			b.Position = UDim2.new(1, -120, 0, 9)
			b.Active = view.rod ~= rod.id
			b.Activated:Connect(function()
				if view.rod ~= rod.id then
					buy:FireServer(rod.id)
				end
			end)
		end
	end

	-- bottom right buttons
	local jarsButton = Hud.button(gui, "Jars", Hud.Colors.panel, UDim2.fromOffset(110, 48))
	jarsButton.AnchorPoint = Vector2.new(1, 1)
	jarsButton.Position = UDim2.new(1, -12, 1, -70)
	jarsButton.Activated:Connect(function()
		drawJars()
		open(jarsFrame)
	end)
	local rodsButton = Hud.button(gui, "Rods", Hud.Colors.panel, UDim2.fromOffset(110, 48))
	rodsButton.AnchorPoint = Vector2.new(1, 1)
	rodsButton.Position = UDim2.new(1, -12, 1, -126)
	rodsButton.Activated:Connect(function()
		drawRods()
		open(rodsFrame)
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt)
		if prompt.Name == "RodShop" then
			drawRods()
			open(rodsFrame)
		end
	end)

	table.insert(refreshers, function()
		money.Text = Format.money(view.money)
		jarsButton.Text = `Jars {#view.jars}/{view.slots}`
		jarsButton.BackgroundColor3 = if #view.jars >= view.slots then Hud.Colors.red else Hud.Colors.panel
		if jarsFrame.Visible then
			drawJars()
		end
		if rodsFrame.Visible then
			drawRods()
		end
	end)

	local viewEvent = remotes:WaitForChild("View") :: RemoteEvent
	viewEvent.OnClientEvent:Connect(function(newView)
		view = newView
		for _, refresh in refreshers do
			refresh()
		end
	end)
	local toastEvent = remotes:WaitForChild("Toast") :: RemoteEvent
	toastEvent.OnClientEvent:Connect(function(text)
		Hud.toast(text)
	end);
	(remotes:WaitForChild("AskView") :: RemoteEvent):FireServer()
end

return Hud
