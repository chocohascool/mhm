local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CoreGui = game:GetService("CoreGui")
local Workspace = game:GetService("Workspace")
local Stats = game:GetService("Stats")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local TweenService = game:GetService("TweenService")
local VirtualInputManager = game:GetService("VirtualInputManager")
Workspace.FallenPartsDestroyHeight = -math.huge
if CoreGui:FindFirstChild("NDefense_Fatality") then CoreGui.NDefense_Fatality:Destroy() end

local currentY, currentZ, currentP = -10.7, 6, 60
local lp = Players.LocalPlayer
local attachConn = nil
local sequencePos = Vector3.new(-3424424, -9999, -55553)
local voidTargetPos = Vector3.new(-599999999, -5714, -5891954)
local preVoidPos = nil
local sequenceActive = false 
local lastPos = nil 
local isBinding, isBindingVoid = false, false
local espFolder = Instance.new("Folder", CoreGui); espFolder.Name = "ND_ESP_Folder"

-- Tracking variables for high-speed prediction
local lastTargetPos = Vector3.zero
local lastTick = tick()

local settings = {espAll = false, selectedPlayers = {}, showName = true, showHP = true, showStand = true, voidSync = false, dashKey = "Z", voidKey = "G", tpWalkSpeed = 0}

local function saveConfig() pcall(function() writefile("NDefense_Config.json", HttpService:JSONEncode(settings)) end) end
local function loadConfig() if isfile("NDefense_Config.json") then pcall(function() local decoded = HttpService:JSONDecode(readfile("NDefense_Config.json")); for k, v in pairs(decoded) do settings[k] = v end end) end end
loadConfig()
local function getPing() return Stats.Network.ServerStatsItem["Data Ping"]:GetValue() end
local function getStandData(player) local stats = player:FindFirstChild("Stats"); return (stats and stats:FindFirstChild("Stand")) and stats.Stand.Value or "None" end
local function clearESP(playerName) if playerName then local target = espFolder:FindFirstChild("BB_"..playerName); if target then target:Destroy() end else espFolder:ClearAllChildren() end end
local function escapeDash() local char = lp.Character; local root = char and char:FindFirstChild("HumanoidRootPart"); if root then root.CFrame = root.CFrame * CFrame.new(0, 0, -20) end end
local function getClosest() local dist, plyr = math.huge, nil; if not lp.Character or not lp.Character:FindFirstChild("HumanoidRootPart") then return nil end; for _, v in pairs(Players:GetPlayers()) do if v ~= lp and v.Character and v.Character:FindFirstChild("HumanoidRootPart") then local d = (lp.Character.HumanoidRootPart.Position - v.Character.HumanoidRootPart.Position).Magnitude; if d < dist then dist = d; plyr = v end end end return plyr end

local screenGui = Instance.new("ScreenGui", CoreGui); screenGui.Name = "NDefense_Fatality"; screenGui.DisplayOrder = 10
local mainFrame = Instance.new("Frame", screenGui); mainFrame.Size = UDim2.new(0, 675, 0, 432); mainFrame.Position = UDim2.new(0.5, -337, 0.5, -216); mainFrame.BackgroundColor3 = Color3.fromRGB(15, 15, 15); mainFrame.BorderSizePixel = 0
Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 12)

local dragging, dragInput, dragStart, startPos
mainFrame.InputBegan:Connect(function(input) if input.UserInputType == Enum.UserInputType.MouseButton1 then dragging = true; dragStart = input.Position; startPos = mainFrame.Position; input.Changed:Connect(function() if input.UserInputState == Enum.UserInputState.End then dragging = false end end) end end)
mainFrame.InputChanged:Connect(function(input) if input.UserInputType == Enum.UserInputType.MouseMovement then dragInput = input end end)
UserInputService.InputChanged:Connect(function(input) if input == dragInput and dragging then local delta = input.Position - dragStart; mainFrame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y) end end)

function stopAt() 
    if attachConn then attachConn:Disconnect(); attachConn = nil end
    sequenceActive = false
    targetLabel.Text = "Status: Idle\nTarget: None"
    if lp.Character and lp.Character:FindFirstChild("HumanoidRootPart") then 
        if lastPos then lp.Character.HumanoidRootPart.CFrame = lastPos; lastPos = nil end
        Workspace.CurrentCamera.CameraSubject = lp.Character:FindFirstChild("Humanoid") 
    end 
end

function startAt(targetOverride) 
    if attachConn then attachConn:Disconnect() end
    if lp.Character and lp.Character:FindFirstChild("HumanoidRootPart") then lastPos = lp.Character.HumanoidRootPart.CFrame end
    
    attachConn = RunService.RenderStepped:Connect(function() 
        local char = lp.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        if not root then return end
        for _, part in pairs(char:GetDescendants()) do if part:IsA("BasePart") then part.CanCollide = false end end
        
        if sequenceActive then 
            root.Velocity = Vector3.zero
            root.CFrame = CFrame.new(sequencePos)
            targetLabel.Text = "Status: VOID LOCKED"
            return 
        end
        
        local t = targetOverride
        if not t then 
            local input = userInp.Text:lower()
            if input ~= "" then 
                for _, p in pairs(Players:GetPlayers()) do 
                    if p ~= lp and (p.Name:lower():sub(1, #input) == input or p.DisplayName:lower():sub(1, #input) == input) then t = p; break end 
                end 
            end 
        end
        
        if t and t.Character and lp.Character then 
            local tr, th = t.Character:FindFirstChild("HumanoidRootPart"), t.Character:FindFirstChild("Humanoid")
            local mr = lp.Character:FindFirstChild("HumanoidRootPart")
            if tr and mr and th then 
                targetLabel.Text = string.format("Status: ATTACHED\nTarget: %s\nHP: %d\nStand: %s", t.DisplayName, th.Health, getStandData(t))
                mr.Velocity = Vector3.zero
                
                -- IMPROVED PREDICTION LOGIC
                local currentTime = tick()
                local deltaTime = currentTime - lastTick
                local moveVel = (tr.Position - lastTargetPos) / deltaTime
                lastTargetPos = tr.Position
                lastTick = currentTime

                -- If target stops or moves too slow, fallback to default Velocity
                if moveVel.Magnitude < 1 then moveVel = tr.Velocity end
                
                -- Dynamic Lead: Adjusts based on how fast they are moving relative to your ping
                local pingScale = math.clamp(getPing()/1000, 0.01, 1)
                local predictionOffset = moveVel * (pingScale * 1.2) -- 1.2 is the lead multiplier
                
                mr.CFrame = CFrame.lookAt(tr.Position + predictionOffset, tr.Position + tr.CFrame.LookVector * 10) * CFrame.new(0, currentY, currentZ) * CFrame.Angles(math.rad(currentP), 0, 0)
                Workspace.CurrentCamera.CameraSubject = th 
            else
                targetLabel.Text = "Status: Waiting for Target..."
            end 
        end 
    end) 
end

UserInputService.InputBegan:Connect(function(input, g) 
    if isBinding or isBindingVoid then if input.UserInputType == Enum.UserInputType.Keyboard then if isBinding then settings.dashKey = input.KeyCode.Name; isBinding = false else settings.voidKey = input.KeyCode.Name; isBindingVoid = false end; saveConfig(); return end end
    if g then return end
    if input.KeyCode == Enum.KeyCode.End then mainFrame.Visible = not mainFrame.Visible 
    elseif input.KeyCode.Name == settings.dashKey then escapeDash() 
    elseif input.KeyCode.Name == settings.voidKey then 
        local target = getClosest(); if target then 
            task.spawn(function()
                startAt(target)
                task.wait(0.1)
                VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.V, false, game)
                task.wait(0.1)
                VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.V, false, game)
                task.wait(1.8) 
                stopAt()
            end)
        end
    end
end)

local logo = Instance.new("TextLabel", mainFrame); logo.Size = UDim2.new(0, 130, 0, 45); logo.Position = UDim2.new(0, 20, 0, 0); logo.Text = "N DEFENSE"; logo.TextColor3 = Color3.fromRGB(255, 60, 180); logo.Font = "GothamBold"; logo.TextSize = 18; logo.TextXAlignment = "Left"; logo.BackgroundTransparency = 1; spawn(function() while task.wait() do local val = (math.sin(tick() * 3) + 1) / 2; logo.TextColor3 = Color3.fromRGB(255, 60, 180):Lerp(Color3.fromRGB(255, 255, 255), val * 0.4) end end)
local topBar = Instance.new("Frame", mainFrame); topBar.Size = UDim2.new(0, 350, 0, 45); topBar.Position = UDim2.new(0, 135, 0, 0); topBar.BackgroundTransparency = 1; local navLayout = Instance.new("UIListLayout", topBar); navLayout.FillDirection = Enum.FillDirection.Horizontal; navLayout.VerticalAlignment = Enum.VerticalAlignment.Center; navLayout.Padding = UDim.new(0, 15)
local content = Instance.new("Frame", mainFrame); content.Size = UDim2.new(1, -30, 1, -65); content.Position = UDim2.new(0, 15, 0, 55); content.BackgroundTransparency = 1
local modules = {}
local function createModule(name) local f = Instance.new("Frame", content); f.Size = UDim2.new(1, 0, 1, 0); f.BackgroundTransparency = 1; f.Visible = false; modules[name] = f; local btn = Instance.new("TextButton", topBar); btn.BackgroundTransparency = 1; btn.Text = "• " .. name:upper(); btn.TextColor3 = Color3.fromRGB(120, 120, 120); btn.Font = "GothamBold"; btn.TextSize = 11; btn.AutomaticSize = Enum.AutomaticSize.XY; btn.MouseButton1Click:Connect(function() for _, mod in pairs(modules) do mod.Visible = false end; for _, b in pairs(topBar:GetChildren()) do if b:IsA("TextButton") then b.TextColor3 = Color3.fromRGB(120, 120, 120) end end; f.Visible = true; btn.TextColor3 = Color3.new(1, 1, 1) end); return f, btn end
local function createSection(name, pos, size, parent) local f = Instance.new("Frame", parent); f.Size = size; f.Position = pos; f.BackgroundColor3 = Color3.fromRGB(22, 22, 22); f.BorderSizePixel = 0; Instance.new("UICorner", f).CornerRadius = UDim.new(0, 5); local t = Instance.new("TextLabel", f); t.Size = UDim2.new(1, 0, 0, 30); t.Position = UDim2.new(0, 12, 0, 3); t.Text = name:upper(); t.TextColor3 = Color3.fromRGB(255, 60, 180); t.Font = "GothamBold"; t.TextSize = 10; t.TextXAlignment = "Left"; t.BackgroundTransparency = 1; return f end
local attachMod, attachTab = createModule("Attach"); local visualMod = createModule("Visual"); local miscMod = createModule("Misc"); modules["Attach"].Visible = true; attachTab.TextColor3 = Color3.new(1,1,1)
targetSec = createSection("Target Status", UDim2.new(0,0,0,0), UDim2.new(0.48, 0, 0.45, 0), attachMod); local configSec = createSection("Positioning", UDim2.new(0,0,0.5,0), UDim2.new(0.48, 0, 0.5, 0), attachMod); local execSec = createSection("Execution", UDim2.new(0.52,0,0,0), UDim2.new(0.48, 0, 1, 0), attachMod)
targetLabel = Instance.new("TextLabel", targetSec); targetLabel.Size = UDim2.new(1, -25, 1, -35); targetLabel.Position = UDim2.new(0, 12, 0, 32); targetLabel.BackgroundTransparency = 1; targetLabel.TextColor3 = Color3.fromRGB(180, 180, 180); targetLabel.Font = "GothamMedium"; targetLabel.TextSize = 11; targetLabel.TextXAlignment = "Left"; targetLabel.TextYAlignment = "Top"; targetLabel.Text = "Status: Idle\nTarget: None"
local dropHolder = Instance.new("Frame", configSec); dropHolder.Size = UDim2.new(0.85, 0, 0, 32); dropHolder.Position = UDim2.new(0.075, 0, 0.4, 0); dropHolder.BackgroundColor3 = Color3.fromRGB(35, 35, 35); Instance.new("UICorner", dropHolder); local dropBtn = Instance.new("TextButton", dropHolder); dropBtn.Size = UDim2.new(1, 0, 1, 0); dropBtn.BackgroundTransparency = 1; dropBtn.Text = "Position: Below"; dropBtn.TextColor3 = Color3.new(1,1,1); dropBtn.Font = "GothamBold"; dropBtn.TextSize = 10; dropBtn.ZIndex = 5; local optList = Instance.new("Frame", dropHolder); optList.Size = UDim2.new(1, 0, 0, 64); optList.Position = UDim2.new(0, 0, 1, 4); optList.BackgroundColor3 = Color3.fromRGB(28, 28, 28); optList.Visible = false; optList.ZIndex = 100; Instance.new("UICorner", optList); Instance.new("UIListLayout", optList)
local function addOpt(name, y, p) local o = Instance.new("TextButton", optList); o.Size = UDim2.new(1, 0, 0, 32); o.BackgroundTransparency = 1; o.Text = name; o.TextColor3 = Color3.fromRGB(200, 200, 200); o.Font = "GothamBold"; o.TextSize = 10; o.ZIndex = 101; o.MouseButton1Click:Connect(function() currentY, currentP = y, p; dropBtn.Text = "Position: " .. name; optList.Visible = false end) end
addOpt("Above", 9.2, -40); addOpt("Below", -10.7, 60); dropBtn.MouseButton1Click:Connect(function() optList.Visible = not optList.Visible end)
userInp = Instance.new("TextBox", execSec); userInp.Size = UDim2.new(0.85, 0, 0, 35); userInp.Position = UDim2.new(0.075, 0, 0.08, 0); userInp.BackgroundColor3 = Color3.fromRGB(35, 35, 35); userInp.TextColor3 = Color3.new(1, 1, 1); userInp.PlaceholderText = "Username..."; userInp.Font = "GothamBold"; userInp.TextSize = 11; Instance.new("UICorner", userInp); local ghost = Instance.new("TextLabel", userInp); ghost.Size = UDim2.new(1, -10, 1, 0); ghost.Position = UDim2.new(0, 10, 0, 0); ghost.BackgroundTransparency = 1; ghost.TextColor3 = Color3.fromRGB(80, 80, 80); ghost.Font = "GothamBold"; ghost.TextSize = 11; ghost.TextXAlignment = "Left"; ghost.Text = ""
local prediction = ""; userInp:GetPropertyChangedSignal("Text"):Connect(function() local input = userInp.Text:lower(); prediction = ""; if input ~= "" then for _, p in pairs(Players:GetPlayers()) do if p.Name:lower():sub(1, #input) == input then prediction = p.Name; break elseif p.DisplayName:lower():sub(1, #input) == input then prediction = p.DisplayName; break end end end; ghost.Text = (prediction ~= "" and input ~= prediction:lower()) and prediction or "" end)
userInp.FocusLost:Connect(function(enterPressed) if enterPressed then if prediction ~= "" then userInp.Text = prediction; ghost.Text = "" end; startAt() end end)
local vBtn = Instance.new("TextButton", execSec); vBtn.Size = UDim2.new(0.85, 0, 0, 30); vBtn.Position = UDim2.new(0.075, 0, 0.25, 0); vBtn.BackgroundColor3 = Color3.fromRGB(35, 35, 35); vBtn.Text = "SEQUENCE (V): OFF"; vBtn.TextColor3 = Color3.new(1,1,1); vBtn.Font = "GothamBold"; vBtn.TextSize = 10; Instance.new("UICorner", vBtn); vBtn.MouseButton1Click:Connect(function() settings.voidSync = not settings.voidSync; vBtn.Text = "SEQUENCE (V): " .. (settings.voidSync and "ON" or "OFF"); vBtn.TextColor3 = settings.voidSync and Color3.fromRGB(255, 60, 180) or Color3.new(1,1,1) end)
local btnHolder = Instance.new("Frame", execSec); btnHolder.Size = UDim2.new(0.85, 0, 0, 40); btnHolder.Position = UDim2.new(0.075, 0, 0.45, 0); btnHolder.BackgroundTransparency = 1; local btnLayout = Instance.new("UIListLayout", btnHolder); btnLayout.FillDirection = Enum.FillDirection.Horizontal; btnLayout.Padding = UDim.new(0, 10); btnLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
local sBtn = Instance.new("TextButton", btnHolder); sBtn.Size = UDim2.new(0.48, 0, 1, 0); sBtn.BackgroundColor3 = Color3.fromRGB(35, 35, 35); sBtn.Text = "START"; sBtn.TextColor3 = Color3.new(1,1,1); sBtn.Font = "GothamBold"; sBtn.TextSize = 11; Instance.new("UICorner", sBtn); sBtn.MouseButton1Click:Connect(function() startAt() end); local stBtn = Instance.new("TextButton", btnHolder); stBtn.Size = UDim2.new(0.48, 0, 1, 0); stBtn.BackgroundColor3 = Color3.fromRGB(35, 35, 35); stBtn.Text = "STOP"; stBtn.TextColor3 = Color3.new(1,1,1); stBtn.Font = "GothamBold"; stBtn.TextSize = 11; Instance.new("UICorner", stBtn); stBtn.MouseButton1Click:Connect(stopAt)
UserInputService.InputBegan:Connect(function(input, g) if not g and input.KeyCode == Enum.KeyCode.V and settings.voidSync then if attachConn and getStandData(lp) == "Crazy Diamond" and not sequenceActive then task.spawn(function() task.wait(0.6); sequenceActive = true; task.wait(1.0); sequenceActive = false end) end end end)
local function createVisToggle(txt, key, parent) local b = Instance.new("TextButton", parent); b.Size = UDim2.new(0.9, 0, 0, 30); b.BackgroundColor3 = Color3.fromRGB(35, 35, 35); b.Text = txt .. ": " .. (settings[key] and "ON" or "OFF"); b.TextColor3 = settings[key] and Color3.fromRGB(255, 60, 180) or Color3.new(1,1,1); b.Font = "GothamBold"; b.TextSize = 10; Instance.new("UICorner", b); b.MouseButton1Click:Connect(function() settings[key] = not settings[key]; b.Text = txt .. ": " .. (settings[key] and "ON" or "OFF"); b.TextColor3 = settings[key] and Color3.fromRGB(255, 60, 180) or Color3.new(1,1,1) end); return b end
local visL = createSection("ESP Styles", UDim2.new(0,0,0,0), UDim2.new(0.48, 0, 1, 0), visualMod); local visR = createSection("ESP Selector", UDim2.new(0.52,0,0,0), UDim2.new(0.48, 0, 1, 0), visualMod); local lScroll = Instance.new("ScrollingFrame", visL); lScroll.Size = UDim2.new(1, -10, 1, -40); lScroll.Position = UDim2.new(0, 5, 0, 35); lScroll.BackgroundTransparency = 1; lScroll.ScrollBarThickness = 0; local lList = Instance.new("UIListLayout", lScroll); lList.Padding = UDim.new(0, 8); lList.HorizontalAlignment = "Center"; createVisToggle("Names", "showName", lScroll); createVisToggle("Health", "showHP", lScroll); createVisToggle("Stand", "showStand", lScroll)
local rScroll = Instance.new("ScrollingFrame", visR); rScroll.Size = UDim2.new(1, -10, 1, -40); rScroll.Position = UDim2.new(0, 5, 0, 35); rScroll.BackgroundTransparency = 1; rScroll.ScrollBarThickness = 2; local rList = Instance.new("UIListLayout", rScroll); rList.Padding = UDim.new(0, 5); rList.HorizontalAlignment = "Center"
local function updateSList() for _, c in pairs(rScroll:GetChildren()) do if c:IsA("TextButton") then c:Destroy() end end; local all = Instance.new("TextButton", rScroll); all.Size = UDim2.new(0.9, 0, 0, 28); all.BackgroundColor3 = settings.espAll and Color3.fromRGB(255, 60, 180) or Color3.fromRGB(40,40,40); all.Text = "[ ALL PLAYERS ]"; all.TextColor3 = Color3.new(1,1,1); all.Font = "GothamBold"; all.TextSize = 9; Instance.new("UICorner", all); all.MouseButton1Click:Connect(function() settings.espAll = not settings.espAll; if settings.espAll then settings.selectedPlayers = {} else clearESP() end; updateSList() end); for _, p in pairs(Players:GetPlayers()) do if p ~= lp then local b = Instance.new("TextButton", rScroll); b.Size = UDim2.new(0.9, 0, 0, 25); b.BackgroundColor3 = settings.selectedPlayers[p.UserId] and Color3.fromRGB(60,60,60) or Color3.fromRGB(35,35,35); b.Text = " "..p.DisplayName; b.TextColor3 = settings.selectedPlayers[p.UserId] and Color3.fromRGB(255, 60, 180) or Color3.new(1,1,1); b.Font = "GothamBold"; b.TextSize = 9; b.TextXAlignment = "Left"; Instance.new("UICorner", b); b.MouseButton1Click:Connect(function() settings.selectedPlayers[p.UserId] = not settings.selectedPlayers[p.UserId]; if settings.selectedPlayers[p.UserId] then settings.espAll = false else clearESP(p.Name) end; updateSList() end) end end; rScroll.CanvasSize = UDim2.new(0,0,0, rList.AbsoluteContentSize.Y) end
local misL = createSection("Movement", UDim2.new(0,0,0,0), UDim2.new(0.48, 0, 1, 0), miscMod); local misR = createSection("Shortcuts", UDim2.new(0.52,0,0,0), UDim2.new(0.48, 0, 1, 0), miscMod)
local tScroll = Instance.new("ScrollingFrame", misL); tScroll.Size = UDim2.new(1, -10, 1, -40); tScroll.Position = UDim2.new(0, 5, 0, 35); tScroll.BackgroundTransparency = 1; tScroll.ScrollBarThickness = 0; local tList = Instance.new("UIListLayout", tScroll); tList.Padding = UDim.new(0, 8); tList.HorizontalAlignment = "Center"

-- TPWalk Slider logic
local tpSliderFrame = Instance.new("Frame", tScroll); tpSliderFrame.Size = UDim2.new(0.9, 0, 0, 40); tpSliderFrame.BackgroundTransparency = 1
local tpTitle = Instance.new("TextLabel", tpSliderFrame); tpTitle.Size = UDim2.new(1, 0, 0, 15); tpTitle.Text = "TPWALK: " .. settings.tpWalkSpeed; tpTitle.TextColor3 = Color3.new(1,1,1); tpTitle.Font = "GothamBold"; tpTitle.TextSize = 9; tpTitle.BackgroundTransparency = 1
local sliderBack = Instance.new("Frame", tpSliderFrame); sliderBack.Size = UDim2.new(1, 0, 0, 6); sliderBack.Position = UDim2.new(0, 0, 0.7, 0); sliderBack.BackgroundColor3 = Color3.fromRGB(40,40,40); Instance.new("UICorner", sliderBack)
local sliderFill = Instance.new("Frame", sliderBack); sliderFill.Size = UDim2.new(settings.tpWalkSpeed/50, 0, 1, 0); sliderFill.BackgroundColor3 = Color3.fromRGB(255, 60, 180); Instance.new("UICorner", sliderFill)
local sliderBtn = Instance.new("TextButton", sliderBack); sliderBtn.Size = UDim2.new(1, 0, 1, 0); sliderBtn.BackgroundTransparency = 1; sliderBtn.Text = ""
local sliding = false
sliderBtn.MouseButton1Down:Connect(function() sliding = true end)
UserInputService.InputEnded:Connect(function(input) if input.UserInputType == Enum.UserInputType.MouseButton1 then sliding = false end end)
RunService.RenderStepped:Connect(function() 
    if sliding then 
        local mousePos = UserInputService:GetMouseLocation().X
        local framePos = sliderBack.AbsolutePosition.X
        local frameSize = sliderBack.AbsoluteSize.X
        local percent = math.clamp((mousePos - framePos) / frameSize, 0, 1)
        settings.tpWalkSpeed = math.floor(percent * 50)
        sliderFill.Size = UDim2.new(percent, 0, 1, 0)
        tpTitle.Text = "TPWALK: " .. settings.tpWalkSpeed
    end
    -- TPWalk movement application
    if settings.tpWalkSpeed > 0 and lp.Character and lp.Character:FindFirstChild("HumanoidRootPart") and lp.Character:FindFirstChild("Humanoid") then
        local hum = lp.Character.Humanoid
        if hum.MoveDirection.Magnitude > 0 then
            lp.Character.HumanoidRootPart.CFrame = lp.Character.HumanoidRootPart.CFrame + (hum.MoveDirection * (settings.tpWalkSpeed / 10))
        end
    end
end)

local function createMiscBtn(txt, parent, callback) local b = Instance.new("TextButton", parent); b.Size = UDim2.new(0.9, 0, 0, 32); b.BackgroundColor3 = Color3.fromRGB(35, 35, 35); b.Text = txt; b.TextColor3 = Color3.new(1,1,1); b.Font = "GothamBold"; b.TextSize = 10; Instance.new("UICorner", b); b.MouseButton1Click:Connect(callback); return b end
createMiscBtn("VOID TELEPORT", tScroll, function() local root = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart"); if root then preVoidPos = root.CFrame; root.CFrame = CFrame.new(voidTargetPos) end end); createMiscBtn("RETURN FROM VOID", tScroll, function() local root = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart"); if root and preVoidPos then root.CFrame = preVoidPos end end); createMiscBtn("MANUAL DASH", tScroll, escapeDash); local saveButton = createMiscBtn("SAVE CONFIG", tScroll, function() saveConfig() end); saveButton.MouseButton1Click:Connect(function() saveButton.Text = "SAVED!"; task.wait(0.5); saveButton.Text = "SAVE CONFIG" end)
local sScroll = Instance.new("ScrollingFrame", misR); sScroll.Size = UDim2.new(1, -10, 1, -40); sScroll.Position = UDim2.new(0, 5, 0, 35); sScroll.BackgroundTransparency = 1; sScroll.ScrollBarThickness = 0; local sList = Instance.new("UIListLayout", sScroll); sList.Padding = UDim.new(0, 8); sList.HorizontalAlignment = "Center"
local dashBind = createMiscBtn("DASH: " .. settings.dashKey, sScroll, function() isBinding = true end); local voidBind = createMiscBtn("VOID: " .. settings.voidKey, sScroll, function() isBindingVoid = true end)
RunService.Heartbeat:Connect(function() if isBinding then dashBind.Text = "..." else dashBind.Text = "DASH: " .. settings.dashKey end; if isBindingVoid then voidBind.Text = "..." else voidBind.Text = "VOID: " .. settings.voidKey end end)
Players.PlayerAdded:Connect(function() updateSList() end); Players.PlayerRemoving:Connect(function(p) clearESP(p.Name); updateSList() end); updateSList()
RunService.RenderStepped:Connect(function() 
    for _, p in pairs(Players:GetPlayers()) do if p == lp then continue end; local isEnabled = settings.espAll or settings.selectedPlayers[p.UserId]; local char = p.Character; if char and isEnabled then local root = char:FindFirstChild("HumanoidRootPart"); local hum = char:FindFirstChild("Humanoid"); if not root or not hum then continue end; local bb = espFolder:FindFirstChild("BB_"..p.Name) or Instance.new("BillboardGui", espFolder); bb.Name = "BB_"..p.Name; bb.Adornee = root; bb.AlwaysOnTop = true; bb.Size = UDim2.new(0, 300, 0, 150); bb.ExtentsOffset = Vector3.new(0, 4.5, 0); local tag = bb:FindFirstChild("Tag") or Instance.new("TextLabel", bb); tag.Name = "Tag"; tag.Size = UDim2.new(1, 0, 1, 0); tag.BackgroundTransparency = 1; tag.Font = "GothamBold"; tag.TextSize = 18; tag.Visible = true; tag.TextColor3 = (hum.Health < 40) and Color3.new(1, 0, 0) or Color3.new(1, 1, 1); local str = ""; if settings.showName then str = str .. p.DisplayName .. "\n" end; if settings.showHP then str = str .. "[HP: " .. math.floor(hum.Health) .. "]\n" end; if settings.showStand then str = str .. "[" .. getStandData(p) .. "]" end; tag.Text = str else clearESP(p.Name) end end
    if lp.Character and lp.Character:FindFirstChild("HumanoidRootPart") then for _, v in pairs(lp.Character:GetDescendants()) do if v:IsA("BasePart") and attachConn then v.CanCollide = false end end end
end)
