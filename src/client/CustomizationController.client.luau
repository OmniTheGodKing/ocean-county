--!strict
-- Mod Shop panel (opens from the prompt at Greenville Auto Repair): pick one of your cars,
-- then paint, wheels or a custom plate. The server checks everything and takes the money;
-- this just asks and shows what it said.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UI = require(script.Parent:WaitForChild("UI"))
local Customization = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Customization"))

local remotes = ReplicatedStorage:WaitForChild("Remotes")
local customize = remotes:WaitForChild("Customize") :: RemoteFunction
local openMenu = remotes:WaitForChild("OpenMenu") :: RemoteEvent

local player = Players.LocalPlayer
local gui = UI.screen("ModShop", 20)
local panel, list = UI.panel(gui, "Mod Shop", 440)

local busy = false
local selectedId: string? = nil
local message = "" -- last server reply (shown in red if it was a refusal)
local messageOk = true
local plateDraft = ""

local render: () -> ()

local function call(...: any): any
	if busy then
		return nil
	end
	busy = true
	local args = { ... }
	local ok, result = pcall(function()
		return customize:InvokeServer(table.unpack(args))
	end)
	busy = false
	return if ok then result else nil
end

local function buy(action: string, vehicleId: string, value: string)
	local result = call(action, vehicleId, value)
	if typeof(result) == "table" and typeof(result.message) == "string" then
		message = result.message
		messageOk = result.ok == true
	else
		message = "Couldn't reach the shop. Try again."
		messageOk = false
	end
	if action == "plate" and messageOk then
		plateDraft = ""
	end
	render()
end

-- A container that sorts in line with UI.label / UI.button (they share a global counter)
local function row(): Frame
	local ref = UI.label(list, "", 1)
	local order = ref.LayoutOrder
	ref:Destroy()
	local frame = Instance.new("Frame")
	frame.LayoutOrder = order
	frame.Size = UDim2.new(1, 0, 0, 0)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.BackgroundTransparency = 1
	frame.Parent = list
	return frame
end

local function grid(columns: number): Frame
	local frame = row()
	local layout = Instance.new("UIGridLayout")
	layout.CellPadding = UDim2.fromOffset(6, 6)
	layout.CellSize = UDim2.new(1 / columns, -6 * (columns - 1) / columns, 0, 52)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = frame
	return frame
end

local function swatch(parent: Instance, order: number, title: string, price: number, color: Color3, current: boolean, textColor: Color3, onClick: () -> ())
	local b = Instance.new("TextButton")
	b.LayoutOrder = order
	b.BackgroundColor3 = color
	b.Font = Enum.Font.GothamMedium
	b.TextSize = 13
	b.TextWrapped = true
	b.TextColor3 = textColor
	b.Text = if current then `{title}\n(on car)` else `{title}\n{UI.money(price)}`
	b.Parent = parent
	UI.corner(b, 6)
	if current then
		local stroke = Instance.new("UIStroke")
		stroke.Color = UI.ACCENT
		stroke.Thickness = 3
		stroke.Parent = b
	end
	b.Activated:Connect(onClick)
end

local function readable(color: Color3): Color3
	local luma = color.R * 0.299 + color.G * 0.587 + color.B * 0.114
	return if luma > 0.55 then Color3.fromRGB(20, 20, 24) else Color3.new(1, 1, 1)
end

function render()
	local info = call("get")
	UI.clear(list)
	if typeof(info) ~= "table" or typeof(info.vehicles) ~= "table" then
		UI.label(list, "Couldn't load the shop. Try again in a moment.", 15, UI.TEXT)
		return
	end
	UI.label(list, `Cash: {UI.money(info.cash)}`, 15, UI.TEXT)
	if info.nearShop ~= true then
		UI.label(list, "You're too far from the Mod Shop. Walk back to it to buy anything.", 14, UI.BAD)
	end

	local vehicles = info.vehicles :: { any }
	if #vehicles == 0 then
		UI.label(list, "You don't have a vehicle we can work on.", 14)
		return
	end
	local current: any = nil
	for _, v in vehicles do
		if v.id == selectedId then
			current = v
		end
	end
	if not current then
		current = vehicles[1]
		selectedId = current.id
	end
	local vehicleId = current.id :: string

	UI.label(list, "Your vehicles", 14)
	local picker = grid(2)
	for i, v in vehicles do
		local selected = v.id == vehicleId
		local b = Instance.new("TextButton")
		b.LayoutOrder = i
		b.BackgroundColor3 = if selected then UI.ACCENT else UI.DARK
		b.Font = Enum.Font.GothamMedium
		b.TextSize = 13
		b.TextWrapped = true
		b.TextColor3 = UI.TEXT
		b.Text = if v.plate ~= "" then `{v.name}\n{v.plate}` else v.name
		b.Parent = picker
		UI.corner(b, 6)
		b.Activated:Connect(function()
			selectedId = v.id
			message = ""
			render()
		end)
	end

	UI.label(list, `Paint  ·  {UI.money(Customization.PRICES.paint)}`, 15, UI.TEXT)
	local paints = grid(3)
	for i, paint in Customization.PAINTS do
		-- Factory has no fixed color (it depends on the car), so it gets a neutral swatch
		local color = paint.color or Color3.fromRGB(70, 76, 90)
		swatch(paints, i, paint.name, Customization.PRICES.paint, color, current.paint == paint.id, readable(color), function()
			buy("paint", vehicleId, paint.id)
		end)
	end

	UI.label(list, `Wheels  ·  {UI.money(Customization.PRICES.wheels)}`, 15, UI.TEXT)
	local wheels = grid(4)
	for i, style in Customization.WHEELS do
		local color = style.color
		swatch(wheels, i, style.name, Customization.PRICES.wheels, color, current.wheels == style.id, readable(color), function()
			buy("wheels", vehicleId, style.id)
		end)
	end

	UI.label(list, `Custom plate  ·  {UI.money(Customization.PRICES.plate)}`, 15, UI.TEXT)
	UI.label(list, `Up to {Customization.MAX_PLATE} letters, numbers or spaces. Plates are checked by Roblox's text filter.`, 13)
	local box = UI.textbox(list, "NEW PLATE")
	box.Text = plateDraft
	box.MaxVisibleGraphemes = Customization.MAX_PLATE
	box:GetPropertyChangedSignal("Text"):Connect(function()
		local cleaned = string.upper(box.Text)
		if cleaned ~= box.Text then
			box.Text = cleaned
			return
		end
		plateDraft = box.Text
	end)
	UI.button(list, "Buy plate", function()
		buy("plate", vehicleId, plateDraft)
	end, UI.GOOD)

	if message ~= "" then
		UI.label(list, message, 14, if messageOk then UI.GOOD else UI.BAD)
	end
end

openMenu.OnClientEvent:Connect(function(name: unknown)
	if name == "ModShop" then
		message = ""
		render()
		panel.Visible = true
	end
end)

-- Walk away and it closes, so you can't sit in the menu out of range
task.spawn(function()
	while true do
		task.wait(1)
		if panel.Visible and not player.Character then
			panel.Visible = false
		end
	end
end)
