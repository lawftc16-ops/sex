--@name T-Pose Screamer
--@author Claude
--@server

-- Settings
local RANDOM_TARGET = false  -- false = haunt yourself, true = haunt a random player
local MODEL = "models/humans/group01/male_07.mdl"
local APPROACH_SPEED = 180
local FLEE_SPEED = 550
local FLEE_TIME = 4          -- seconds of running before it vanishes
local RESPAWN_DELAY = 8
local LOOK_ANGLE = 25        -- how close to the crosshair counts as "looking"

-- Performance
local UPDATE_RATE = 15       -- movement updates per second (lower = less CPU, choppier)
local LOOK_RATE = 5          -- "is he looking at me" checks per second
local CPU_LIMIT = 0.5        -- skip updates above this share of the chip's CPU quota

local SCREAMS = {
    "vo/npc/male01/help01.wav",
    "vo/npc/male01/no02.wav",
    "vo/npc/male01/startle01.wav",
    "vo/npc/male01/startle02.wav",
    "vo/npc/male01/pain07.wav"
}

local rag, target, state, pos, yaw, fleeDir, ignore
local bones = {}
local lastTime = timer.curtime()
local spawnTime, fleeStart, nextScream, nextLook = 0, 0, 0, 0
local nextSpawn = timer.curtime() + 1
local lookCos = math.cos(math.rad(LOOK_ANGLE))

local function flat(v)
    local f = Vector(v.x, v.y, 0)
    if f:getLength() < 0.01 then return Vector(1, 0, 0) end
    return f:getNormalized()
end

-- Built once per update and shared by every trace in it
local function refreshIgnore()
    ignore = find.allPlayers()
    if rag and rag:isValid() then table.insert(ignore, rag) end
end

local function snapToFloor(p)
    local tr = trace.line(p + Vector(0, 0, 50), p - Vector(0, 0, 500), ignore)
    if tr.Hit then return tr.HitPos end
    return p
end

local function pickTarget()
    if not RANDOM_TARGET then return owner() end
    local list = find.allPlayers(function(p) return p:isAlive() end)
    if #list == 0 then return owner() end
    return list[math.random(#list)]
end

-- Bones are frozen, so they only need placing, not holding still
local function pose(bob)
    local rootAng = Angle(0, yaw, 0)
    local rootPos = pos + Vector(0, 0, bob or 0)
    for _, b in ipairs(bones) do
        local p, a = localToWorld(b.pos, b.ang, rootPos, rootAng)
        b.phys:setPos(p)
        b.phys:setAngles(a)
        b.phys:wake() -- makes the game show the new position
    end
end

local function spawn()
    target = pickTarget()
    if not target:isValid() or not target:isAlive() then return end

    rag = prop.createRagdoll(MODEL, true) -- true = frozen
    rag:setNocollideAll(true)
    refreshIgnore()

    -- Record the default pose
    bones = {}
    local origin = rag:getPos()
    for i = 0, rag:getPhysicsObjectCount() - 1 do
        local phys = rag:getPhysicsObjectNum(i)
        local p, a = worldToLocal(phys:getPos(), phys:getAngles(), origin, Angle())
        phys:enableMotion(false)
        table.insert(bones, {phys = phys, pos = p, ang = a})
    end

    -- Start behind and off to one side
    local forward = flat(target:getAimVector())
    local side = Vector(-forward.y, forward.x, 0)
    if math.random(2) == 1 then side = -side end

    pos = snapToFloor(target:getPos() - forward * 150 + side * 200)
    yaw = 0
    state = "approach"
    spawnTime = timer.curtime()
    nextLook = spawnTime + 0.3
    pose()
end

local function isSeen()
    local eye = target:getShootPos()
    local center = pos + Vector(0, 0, 45)
    local dir = (center - eye):getNormalized()
    if target:getAimVector():dot(dir) < lookCos then return false end
    return not trace.line(eye, center, ignore).Hit
end

local function despawn()
    if rag and rag:isValid() then rag:remove() end
    rag = nil
    bones = {}
    nextSpawn = timer.curtime() + RESPAWN_DELAY
end

local function update()
    -- Back off before the chip hits its CPU quota
    if quotaAverage() > quotaMax() * CPU_LIMIT then return end

    local now = timer.curtime()
    local dt = math.min(now - lastTime, 0.2) -- no big jumps after a lag spike
    lastTime = now

    if not rag then
        if now >= nextSpawn then
            nextSpawn = now + RESPAWN_DELAY
            spawn()
        end
        return
    end

    if not rag:isValid() or not target:isValid() then
        despawn()
        return
    end

    refreshIgnore()

    if state == "approach" then
        local goal = target:getPos() + flat(target:getAimVector()) * 120
        local diff = goal - pos
        diff = Vector(diff.x, diff.y, 0)
        local dist = diff:getLength()
        local moved = false

        if dist > 5 then
            pos = snapToFloor(pos + diff:getNormalized() * math.min(APPROACH_SPEED * dt, dist))
            moved = true
        end

        local toPlayer = target:getPos() - pos
        local newYaw = math.deg(math.atan2(toPlayer.y, toPlayer.x))
        if moved or math.abs(newYaw - yaw) > 0.5 then
            yaw = newYaw
            pose()
        end

        if now >= nextLook then
            nextLook = now + 1 / LOOK_RATE
            if isSeen() then
                state = "flee"
                fleeStart = now
                nextScream = now
                fleeDir = flat(pos - target:getPos())
            end
        end
    else
        -- Turn if there's a wall ahead
        local chest = pos + Vector(0, 0, 40)
        if trace.line(chest, chest + fleeDir * 60, ignore).Hit then
            local turn = math.random(2) == 1 and 1 or -1
            fleeDir = Vector(-fleeDir.y * turn, fleeDir.x * turn, 0)
        else
            pos = snapToFloor(pos + fleeDir * FLEE_SPEED * dt)
        end

        yaw = math.deg(math.atan2(fleeDir.y, fleeDir.x))
        pose(math.abs(math.sin(now * 18)) * 12)

        if now >= nextScream then
            rag:emitSound(SCREAMS[math.random(#SCREAMS)], 90, math.random(110, 135))
            nextScream = now + 0.7
        end

        if now - fleeStart > FLEE_TIME then despawn() end
    end
end

timer.create("tposer", 1 / UPDATE_RATE, 0, update)
