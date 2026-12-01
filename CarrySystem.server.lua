
-- DON'T DROP IT!
-- Carry System - Multiplayer Prototype
-- Place this Script inside ServerScriptService.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local CARRY_FOLDER_NAME = "CarryObjects"
local PICKUP_DISTANCE = 10
local DROP_DISTANCE = 10

local CARRY_OFFSET = CFrame.new(0, 0, -3)
local DROP_OFFSET = CFrame.new(0, -1.5, -4)

local carryFolder = Workspace:FindFirstChild(CARRY_FOLDER_NAME)

if not carryFolder then
    carryFolder = Instance.new("Folder")
    carryFolder.Name = CARRY_FOLDER_NAME
    carryFolder.Parent = Workspace
end

local carryingByPlayer = {}
local carrierByModel = {}
local savedPartProperties = {}
local characterWelds = {}
local modelPrompts = {}

local function getPrimaryPart(model)
    if model.PrimaryPart then
        return model.PrimaryPart
    end

    local firstPart = model:FindFirstChildWhichIsA("BasePart", true)

    if firstPart then
        model.PrimaryPart = firstPart
    end

    return firstPart
end

local function getModelParts(model)
    local parts = {}

    for _, descendant in ipairs(model:GetDescendants()) do
        if descendant:IsA("BasePart") then
            table.insert(parts, descendant)
        end
    end

    return parts
end

local function weldModelParts(model, primaryPart)
    for _, part in ipairs(getModelParts(model)) do
        if part ~= primaryPart then
            local weld = Instance.new("WeldConstraint")
            weld.Name = "CarryInternalWeld"
            weld.Part0 = primaryPart
            weld.Part1 = part
            weld.Parent = primaryPart
        end
    end
end

local function saveAndDisablePhysics(model)
    local saved = {}

    for _, part in ipairs(getModelParts(model)) do
        table.insert(saved, {
            Part = part,
            Anchored = part.Anchored,
            CanCollide = part.CanCollide,
            Massless = part.Massless
        })

        part.Anchored = false
        part.CanCollide = false
        part.Massless = true
    end

    savedPartProperties[model] = saved
end

local function restorePhysics(model)
    local saved = savedPartProperties[model]

    if not saved then
        return
    end

    for _, properties in ipairs(saved) do
        local part = properties.Part

        if part and part.Parent then
            part.CanCollide = properties.CanCollide
            part.Massless = properties.Massless
            part.Anchored = properties.Anchored
        end
    end

    savedPartProperties[model] = nil
end

local function getCharacterRoot(player)
    local character = player.Character

    if not character then
        return nil
    end

    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")

    if not humanoid or humanoid.Health <= 0 or not root then
        return nil
    end

    return root
end

local function dropObject(player)
    local model = carryingByPlayer[player]

    if not model then
        return
    end

    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local primaryPart = getPrimaryPart(model)

    local weld = characterWelds[model]

    if weld then
        weld:Destroy()
        characterWelds[model] = nil
    end

    if model.Parent and root then
        model:PivotTo(root.CFrame * DROP_OFFSET)
    end

    restorePhysics(model)

    if primaryPart and primaryPart.Parent and not primaryPart.Anchored then
        if root then
            primaryPart.AssemblyLinearVelocity = root.AssemblyLinearVelocity
        end

        pcall(function()
            primaryPart:SetNetworkOwner(nil)
        end)
    end

    local pickupPrompt = modelPrompts[model]

    if pickupPrompt and pickupPrompt.Parent then
        pickupPrompt.Enabled = true
        pickupPrompt.ActionText = "Pick Up"
    end

    if root then
        local dropPrompt = root:FindFirstChild("CarryDropPrompt")

        if dropPrompt then
            dropPrompt:Destroy()
        end
    end

    model:SetAttribute("IsBeingCarried", false)
    model:SetAttribute("CarrierUserId", nil)

    carrierByModel[model] = nil
    carryingByPlayer[player] = nil
end

local function createDropPrompt(player, root, model)
    local oldPrompt = root:FindFirstChild("CarryDropPrompt")

    if oldPrompt then
        oldPrompt:Destroy()
    end

    local prompt = Instance.new("ProximityPrompt")
    prompt.Name = "CarryDropPrompt"
    prompt.ActionText = "Drop"
    prompt.ObjectText = model.Name
    prompt.KeyboardKeyCode = Enum.KeyCode.E
    prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
    prompt.HoldDuration = 0
    prompt.MaxActivationDistance = DROP_DISTANCE
    prompt.RequiresLineOfSight = false
    prompt.Parent = root

    prompt.Triggered:Connect(function(triggeringPlayer)
        if triggeringPlayer == player then
            dropObject(player)
        end
    end)
end

local function pickUpObject(player, model, pickupPrompt)
    if carryingByPlayer[player] then
        return
    end

    if carrierByModel[model] then
        return
    end

    local root = getCharacterRoot(player)
    local primaryPart = getPrimaryPart(model)

    if not root or not primaryPart then
        return
    end

    local parts = getModelParts(model)

    if #parts == 0 then
        return
    end

    saveAndDisablePhysics(model)

    model:PivotTo(root.CFrame * CARRY_OFFSET)

    local weld = Instance.new("WeldConstraint")
    weld.Name = "CharacterCarryWeld"
    weld.Part0 = root
    weld.Part1 = primaryPart
    weld.Parent = primaryPart

    characterWelds[model] = weld

    carryingByPlayer[player] = model
    carrierByModel[model] = player

    model:SetAttribute("IsBeingCarried", true)
    model:SetAttribute("CarrierUserId", player.UserId)

    pickupPrompt.Enabled = false

    createDropPrompt(player, root, model)
end

local function prepareModel(instance)
    if not instance:IsA("Model") then
        return
    end

    if instance:GetAttribute("CarrySystemReady") then
        return
    end

    local primaryPart = getPrimaryPart(instance)

    if not primaryPart then
        warn("[CarrySystem] Model has no BasePart:", instance:GetFullName())
        return
    end

    local parts = getModelParts(instance)

    if #parts == 0 then
        return
    end

    weldModelParts(instance, primaryPart)

    local prompt = primaryPart:FindFirstChild("CarryPrompt")

    if not prompt or not prompt:IsA("ProximityPrompt") then
        prompt = Instance.new("ProximityPrompt")
        prompt.Name = "CarryPrompt"
        prompt.Parent = primaryPart
    end

    prompt.ActionText = "Pick Up"
    prompt.ObjectText = instance.Name
    prompt.KeyboardKeyCode = Enum.KeyCode.E
    prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
    prompt.HoldDuration = 0.15
    prompt.MaxActivationDistance = PICKUP_DISTANCE
    prompt.RequiresLineOfSight = false
    prompt.Enabled = true

    modelPrompts[instance] = prompt

    prompt.Triggered:Connect(function(player)
        if carrierByModel[instance] then
            return
        end

        if carryingByPlayer[player] then
            return
        end

        pickUpObject(player, instance, prompt)
    end)

    instance:SetAttribute("IsBeingCarried", false)
    instance:SetAttribute("CarrySystemReady", true)
end

local function setupPlayer(player)
    player.CharacterRemoving:Connect(function()
        dropObject(player)
    end)
end

Players.PlayerAdded:Connect(setupPlayer)

Players.PlayerRemoving:Connect(function(player)
    dropObject(player)
end)

for _, player in ipairs(Players:GetPlayers()) do
    setupPlayer(player)
end

for _, object in ipairs(carryFolder:GetChildren()) do
    prepareModel(object)
end

carryFolder.ChildAdded:Connect(prepareModel)

print("[CarrySystem] Multiplayer carry system loaded!")

