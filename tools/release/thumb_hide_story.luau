local p = game:GetService("Players").LocalPlayer
local function up(d, n) local g = d for i = 1, n do g = g.Parent end return g end
local done = {}
local tableF, root
for _, d in p.PlayerGui:GetDescendants() do
	if d:IsA("TextLabel") or d:IsA("TextButton") then
		d.TextTransparency = 1
		d.TextStrokeTransparency = 1
		for _, s in d:GetChildren() do if s:IsA("UIStroke") and s.ApplyStrokeMode == Enum.ApplyStrokeMode.Contextual then s.Transparency = 1 end end
	end
	if d:IsA("TextLabel") and d.Text == "Why we fight" then up(d, 4).Visible = false table.insert(done, "motive") end
	if d:IsA("TextLabel") and d.Parent and d.Parent.Name == "Mark" then d.Visible = false end
	if d:IsA("Frame") and (d.Name == "Key" or d.Name == "Compass") then d.Visible = false end
	if d:IsA("Frame") and d.Name == "Table" then tableF = d end
end
if tableF then
	for _, c in tableF:GetChildren() do if c:IsA("TextLabel") then c.Visible = false end end
	root = tableF.Parent.Parent
	for _, c in root:GetChildren() do
		if c:IsA("GuiObject") and c.Visible and c.AbsolutePosition.Y < 0 and c.AbsoluteSize.Y < 80 then c.Visible = false table.insert(done, "top") end
		-- the dialogue strip: wide, low
		if c:IsA("GuiObject") and c.Visible and c.AbsolutePosition.Y > 700 and c.AbsoluteSize.X > 1000 then c.Visible = false table.insert(done, "strip") end
	end
end
return table.concat(done, ", ")
