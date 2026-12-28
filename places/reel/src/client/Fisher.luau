--!strict
-- Reel a Monster: the player's side of a cast. Tap (click, screen tap, or F) with the rod
-- out: the first tap casts where you aim, the next tap hooks a bite, then each tap stops the
-- needle in the green zone. The server checks everything; this only draws and sends taps.

local ContextActionService = game:GetService("ContextActionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Catching = require(ReplicatedStorage.Shared.Util.Catching)
local Config = require(ReplicatedStorage.Shared.Reel.Config)
local Fishing = require(ReplicatedStorage.Shared.Reel.Fishing)
local Format = require(ReplicatedStorage.Shared.Util.Format)
local Hud = require(script.Parent.Hud)

local Fisher = {}

local player = Players.LocalPlayer
local phase = "Idle"
local struggle: { start: number, speed: number, centre: number, width: number }? = nil

local function rodOut(): Tool?
	local character = player.Character
	local tool = character and character:FindFirstChild("Rod")
	return if tool and tool:IsA("Tool") then tool else nil
end

-- Where the player is aiming on the water: the camera ray through the mouse/tap, met with
-- the water surface.
local function aimPoint(screen: Vector2?): Vector3?
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil
	end
	local at = screen or game:GetService("UserInputService"):GetMouseLocation()
	local ray = camera:ViewportPointToRay(at.X, at.Y)
	if math.abs(ray.Direction.Y) < 1e-3 then
		return nil
	end
	local t = (Config.Pond.surfaceY - ray.Origin.Y) / ray.Direction.Y
	if t <= 0 then
		-- Aiming at the sky: cast straight ahead instead.
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		return root and root.Position + root.CFrame.LookVector * 1000
	end
	return ray.Origin + ray.Direction * t
end

function Fisher.start(remotes: Folder)
	local gui = Hud.gui()
	local cast = remotes:WaitForChild("Cast") :: RemoteEvent
	local act = remotes:WaitForChild("Act") :: RemoteEvent
	local stateEvent = remotes:WaitForChild("State") :: RemoteEvent

	-- Status line above the hotbar.
	local status = Hud.label(gui, "", 30, Hud.Colors.text, true)
	status.AnchorPoint = Vector2.new(0.5, 1)
	status.Position = UDim2.new(0.5, 0, 1, -150)
	status.Size = UDim2.new(0.8, 0, 0, 40)
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = Hud.Colors.dark
	stroke.Parent = status

	-- The struggle bar: a track, the green zone and the needle.
	local bar = Instance.new("Frame")
	bar.AnchorPoint = Vector2.new(0.5, 1)
	bar.Position = UDim2.new(0.5, 0, 1, -100)
	bar.Size = UDim2.new(0.6, 0, 0, 34)
	bar.BackgroundColor3 = Hud.Colors.panel
	bar.Visible = false
	bar.Parent = gui
	Hud.corner(bar, 6)
	local barLimit = Instance.new("UISizeConstraint")
	barLimit.MaxSize = Vector2.new(520, 34)
	barLimit.Parent = bar
	local zone = Instance.new("Frame")
	zone.AnchorPoint = Vector2.new(0.5, 0)
	zone.Size = UDim2.fromScale(0.2, 1)
	zone.BackgroundColor3 = Hud.Colors.green
	zone.BorderSizePixel = 0
	zone.Parent = bar
	local needle = Instance.new("Frame")
	needle.AnchorPoint = Vector2.new(0.5, 0.5)
	needle.Position = UDim2.fromScale(0, 0.5)
	needle.Size = UDim2.new(0, 6, 1, 14)
	needle.BackgroundColor3 = Hud.Colors.text
	needle.BorderSizePixel = 0
	needle.Parent = bar
	local pips = Hud.label(bar, "", 18, Hud.Colors.text, true)
	pips.AnchorPoint = Vector2.new(0.5, 1)
	pips.Position = UDim2.new(0.5, 0, 0, -4)
	pips.Size = UDim2.new(1, 0, 0, 22)

	-- The big "!" when something bites.
	local bang = Hud.label(gui, "!", 120, Hud.Colors.orange, true)
	bang.Font = Enum.Font.LuckiestGuy
	bang.AnchorPoint = Vector2.new(0.5, 0.5)
	bang.Position = UDim2.fromScale(0.5, 0.38)
	bang.Size = UDim2.fromOffset(160, 160)
	bang.Visible = false

	local function say(text: string, color: Color3?)
		status.Text = text
		status.TextColor3 = color or Hud.Colors.text
	end
	say("Tap the water to cast")

	RunService.RenderStepped:Connect(function()
		if struggle then
			local x = Catching.needle(os.clock() - struggle.start, struggle.speed)
			needle.Position = UDim2.fromScale(x, 0.5)
		end
		if phase == "Idle" then
			say(if rodOut() then "Tap the water to cast" else "Pick up your rod (1)")
		end
	end)

	local function tap(screen: Vector2?)
		if not rodOut() then
			return
		end
		if phase == "Idle" then
			local point = aimPoint(screen)
			if point then
				phase = "Casting"
				cast:FireServer(point)
				task.delay(1, function()
					if phase == "Casting" then
						phase = "Idle" -- server said no (a toast explains why)
					end
				end)
			end
		elseif phase == "Struggle" and struggle then
			act:FireServer(os.clock() - struggle.start)
			struggle = nil -- one tap per struggle; the server answers Hit or Slip
		elseif phase == "Waiting" or phase == "Bite" then
			act:FireServer(0)
		end
	end

	-- Click / screen tap while the rod is out (Tool.Activated covers both), plus F.
	local function hookTool(character: Model)
		character.ChildAdded:Connect(function(child)
			if child.Name == "Rod" and child:IsA("Tool") then
				child.Activated:Connect(function()
					tap(nil)
				end)
			end
		end)
	end
	if player.Character then
		hookTool(player.Character)
	end
	player.CharacterAdded:Connect(hookTool)
	ContextActionService:BindAction("ReelTap", function(_, inputState)
		if inputState == Enum.UserInputState.Begin then
			tap(nil)
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.F)

	stateEvent.OnClientEvent:Connect(function(s: { [string]: any })
		bang.Visible = false
		if s.phase == "Idle" then
			phase = "Idle"
			struggle = nil
			bar.Visible = false
			if s.reason then
				Hud.toast(s.reason)
			end
		elseif s.phase == "Waiting" then
			phase = "Waiting"
			say(if s.ring then `{s.ring}... wait for a bite` else "Wait for a bite...")
		elseif s.phase == "Bite" then
			phase = "Bite"
			bang.Visible = true
			bang.Size = UDim2.fromOffset(60, 60)
			TweenService:Create(bang, TweenInfo.new(0.25, Enum.EasingStyle.Back), {
				Size = UDim2.fromOffset(160, 160),
			}):Play()
			say("TAP!", Hud.Colors.orange)
		elseif s.phase == "Struggle" then
			phase = "Struggle"
			struggle = { start = os.clock(), speed = s.speed, centre = s.centre, width = s.width }
			zone.Position = UDim2.fromScale(s.centre, 0)
			zone.Size = UDim2.fromScale(s.width, 1)
			zone.BackgroundColor3 = Hud.RarityColors[s.rarity] or Hud.Colors.green
			bar.Visible = true
			local marks = string.rep("● ", s.index - 1) .. string.rep("○ ", s.count - s.index + 1)
			pips.Text = marks
			say(`{s.rarity}! Stop it in the zone`, Hud.RarityColors[s.rarity])
		elseif s.phase == "Hit" then
			phase = "Reeling"
			say("Reel!", Hud.Colors.green)
		elseif s.phase == "Slip" then
			phase = "Reeling"
			say(`Slipped! {s.missesAllowed - s.misses} left`, Hud.Colors.red)
		elseif s.phase == "Landed" then
			phase = "Idle"
			struggle = nil
			bar.Visible = false
			local variant = if s.variant then `{s.variant} ` else ""
			Hud.toast(
				`{variant}{s.size} {s.name}  {Format.money(s.value)}`,
				Hud.RarityColors[s.rarity] or Hud.Colors.green
			)
		end
	end)

	-- Moon Tide tint: the whole pond goes orange-purple while the tide is up.
	local tint = Instance.new("ColorCorrectionEffect")
	tint.Name = "MoonTide"
	tint.Parent = Lighting
	local wasOn: boolean? = nil
	task.spawn(function()
		while true do
			local on = Fishing.tide(Workspace:GetServerTimeNow())
			if on ~= wasOn then
				wasOn = on
				TweenService:Create(tint, TweenInfo.new(2), {
					TintColor = if on then Color3.fromRGB(255, 200, 170) else Color3.new(1, 1, 1),
					Saturation = if on then 0.25 else 0,
				}):Play()
				if on then
					Hud.toast("MOON TIDE! Rare bites for everyone", Hud.Colors.orange)
				end
			end
			task.wait(0.5)
		end
	end)
end

return Fisher
