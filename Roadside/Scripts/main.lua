-- Roadside for Drive Beyond Horizons (Steam 27519596, UE4SS 4)
local UE = require("UEHelpers")
local home = assert(os.getenv("LOCALAPPDATA")).."/RoadsideDBH/"
local dir = home.."ipc/"
local lastId, lastError
local session = tostring(os.time())
local function valid(obj) return obj and obj:IsValid() end
local function class(obj) return obj:GetClass():GetFName():ToString() end
local function str(value)
    if type(value)=="string" then return value end
    return value:ToString()
end
local function same(a,b) return valid(a) and valid(b) and a:GetAddress()==b:GetAddress() end
local function localPC()
    -- On a listen server the first PlayerController may be a remote player.
    for _,pc in ipairs(FindAllOf("PlayerControllerBase_C") or {}) do
        if valid(pc) and pc:IsLocalPlayerController() and not pc:IsActorBeingDestroyed() then return pc end
    end
    local pc=UE.GetPlayerController()
    if valid(pc) and class(pc)=="PlayerControllerBase_C" and pc:IsLocalPlayerController() then return pc end
end
local room, channel, cursor, seen, pending, received, guestProtection, tracked
local deliveries,spawnTime,paintHistory
local function reset(key)
    deliveries,spawnTime,paintHistory={},{},{}
    room,channel,cursor,seen,pending,received,guestProtection,tracked=key,nil,0,{},nil,nil,false,{}
end
reset()
local function lobby()
    local pc=localPC()
    if not valid(pc) then reset() return nil,"menu" end
    local world=pc:GetWorld()
    if not valid(world) or not valid(world.GameState) or not valid(pc.PlayerState) then reset() return nil,"menu" end
    local gs=world.GameState
    local players=gs.PlayerArray
    if #players>2 then reset() return nil,"crowd" end
    local me,other=pc.PlayerState,nil
    local found=false
    for i=1,#players do
        local ps=players[i]
        if same(ps,me) then found=true elseif valid(ps) then other=ps end
    end
    if not found or (#players==2 and not other) then reset() return nil,"menu" end
    local role=valid(world.AuthorityGameMode) and ((other or valid(world.NetDriver)) and "host" or "solo") or "guest"
    local key=table.concat({world:GetAddress(),me:GetAddress(),other and other:GetAddress() or 0,role},"-")
    if room~=key then reset(key) end
    local peer=other and role=="host" and other:GetOwner() or nil
    if not valid(peer) or class(peer)~="PlayerControllerBase_C" or same(peer,pc)
        or not same(peer.PlayerState,other) then peer=nil end
    return {pc=pc,me=me,other=other,peer=peer,role=role,gs=gs,world=world}
end
local function vehicle(obj)
    return valid(obj) and obj:IsA("/Game/AVS_Template/Template/AVS_Template_Vehicle.AVS_Template_Vehicle_C")
        and not obj:IsActorBeingDestroyed()
end
local function remember(pc)
    if valid(pc) and vehicle(pc.Vehicle) and (same(pc.Vehicle.Driver,pc.PlayerControlled)
        or same(pc.Vehicle.Controller,pc)) then tracked[pc:GetAddress()]=pc.Vehicle end
end
local function context(l,friend)
    local pc=l.pc
    if friend then
        if not l.peer then return nil,"left" end
        pc=l.peer
    end
    local player = pc.PlayerControlled
    if not valid(player) or not valid(player.BP_PlayerStats) then return nil,"menu" end
    local stats = player.BP_PlayerStats
    if not friend and stats.IsLocal ~= true then return nil,"menu" end
    local garage = not friend and pc.BP_GarageComp
    local wallet = valid(garage) and garage.IsInit and garage.SaveGame
    local inside = valid(pc.Vehicle) and true or false
    remember(pc)
    local car = inside and pc.Vehicle or pc.LastCarDrive
    if not vehicle(car) then car=tracked[pc:GetAddress()] end
    if not vehicle(car) or not same(car:GetWorld(),l.world) then car=nil end
    return {pc=pc, player=player, stats=stats, wallet=valid(wallet) and wallet or nil,
        car=car, inside=inside, token=table.concat({session,l.world:GetAddress(),player:GetAddress(),
            l.other and l.other:GetAddress() or 0,friend and 1 or 0,26},"-")}
end

local function restore(s,key)
    local maximum = s["Maximum"..key]
    if s[key] < maximum then
        s[key] = maximum
        s["OnRep_"..key](s)
    end
end

-- On build 27519596, both Wear and Capacity are REMAINING resources.
-- Never invoke debug resets, replace materials or touch attachment links.
local tireClass="/Game/BP/CarsV2/System/Actors/Master/CarItemTireActor.CarItemTireActor_C"
local batteryClass="/Game/BP/CarsV2/System/Actors/Master/CarItemBattery.CarItemBattery_C"
local function number(x)
    return type(x)=="number" and x==x and x>=0 and x<math.huge
end
local function topUp(item,field,maxField)
    local before,limit=item[field],item[maxField]
    if not number(before) or not number(limit) or limit<=0 or limit<before then return false end
    if before<limit then
        item[field]=limit
        if item[field]~=limit then return false end
        item:ForceNetUpdate()
    end
    return true
end
local tankSlots={CarRadiatorV2_C="water",CarMotorV2_C="oil",CarTankGasV2_C="fuel"}
local function inventory(car)
    local result={tires={},empty={},batteries={},parts={}}
    local slots=car.CarEquipableComponents
    local visited,seenItems={},{}
    for i=1,#slots do
        local slot=slots[i]
        if valid(slot) and not visited[slot:GetAddress()] then
            visited[slot:GetAddress()]=true
            local item=slot.AttachedCarEquipableActor
            if valid(item) then
                local kind=tankSlots[class(slot)]
                if kind then result[kind]=item end
                if not seenItems[item:GetAddress()] and not item:IsActorBeingDestroyed() then
                    seenItems[item:GetAddress()]=true
                    result.parts[#result.parts+1]=item
                    if item:IsA(tireClass) then
                        result.tires[#result.tires+1]=item
                    elseif item:IsA(batteryClass) then
                        result.batteries[#result.batteries+1]=item
                    end
                end
            elseif class(slot)=="CarWheelyV2_C" then
                result.empty[#result.empty+1]=slot
            end
        end
    end
    return result
end
local function level(item)
    local tank=valid(item) and item.ItemTankComponent
    if not valid(tank) then return "-" end
    local amount,max=tank.ActualQuantity,tank.MaxQuantity
    if not number(amount) or not number(max) or max<=0 then return "-" end
    return tostring(math.min(100,math.floor(100*amount/max+0.5)))
end
local function condition(car)
    if not car then return "-" end
    local parts=inventory(car)
    local b=parts.batteries[1]
    local charge="-"
    if b and number(b.Capacity) and number(b.CapacityMax) and b.CapacityMax>0 then
        charge=tostring(math.floor(100*b.Capacity/b.CapacityMax+0.5))
    end
    return table.concat({charge,#parts.tires,#parts.empty},":"),
        table.concat({level(parts.water),level(parts.oil),level(parts.fuel)},":")
end
local function serviceParts(list)
    local tires,charged,skipped=0,0,0
    for _,battery in ipairs(list.batteries) do
        if not battery["Is Burned"] and topUp(battery,"Capacity","CapacityMax") then
            charged=charged+1
            local updated=pcall(function()
                battery:UpdateCapacityLeft()
                battery["Update Efficiency"](battery)
            end)
            if not updated then skipped=skipped+1 end
        else skipped=skipped+1 end
    end
    for _,tire in ipairs(list.tires) do
        if not tire["Is Burned"] and tire.IsDestroy==false and number(tire.Wear) and tire.Wear>0
            and topUp(tire,"Wear","MaxDistanceKMEfficiency") then
            tires=tires+1
        else skipped=skipped+1 end
    end
    return charged,tires,#list.empty,skipped
end

-- Use the same typed, additive transfer as the game's tank connector.
-- Refill() on CarItemMotor clears the fluid map in this build.
local fluidType="FluidType_2_3FEF52254C42CACD89BCB090838F9BEB"
local quantity="Value_5_22AE2EBC4B5FE6FECBBC58B9FD6C03CC"
local function accepts(types,id)
    for i=1,#types do if types[i]==id then return true end end
    return false
end
local function readFluid(tank)
    local list=tank.FluidList
    if #list==0 then return nil,0 end
    if #list~=1 then return nil,nil end
    return list[1][fluidType],list[1][quantity]
end
local function fill(c,parts,kind)
    local item=parts[kind]
    if not valid(item) or item:IsActorBeingDestroyed() or item["Is Burned"] then return false end
    local tank=item.ItemTankComponent
    if not valid(tank) or valid(tank.IsConnectedTo) or tank.ActivateProcessConnectedTo then return false end
    local id,amount=readFluid(tank)
    local max=tank.MaxQuantity
    if not number(max) or max<=0 or not number(amount) or amount>max+0.001
        or not number(tank.ActualQuantity) or math.abs(amount-tank.ActualQuantity)>0.001 then return false end
    local wanted=kind=="water" and 2 or 1
    if kind=="fuel" then
        wanted=id or tank.ForceValidFluidType
        if (wanted~=0 and wanted~=4) or not valid(parts.oil)
            or not accepts(parts.oil.GasType,wanted) then return false end
    end
    if (id~=nil and id~=wanted) or not accepts(tank.FluidAccepted,wanted) then return false end
    if max-amount>0.001 then
        local add={[fluidType]=wanted,[quantity]=max-amount}
        tank:UpdateFluidMap(add,true,true,tank.IsConnectedTo,true,false,c.player,true)
        item:ForceNetUpdate()
    end
    local after,litres=readFluid(tank)
    return after==wanted and number(litres) and math.abs(litres-max)<=0.001
end

local matKey="Key_2_9A8C438B4224A6B1657E3997CF43EB5B"
local scalar="ScalarParameter_8_52C9880A475C4002B11BC8A2E153EE81"
local isScalar="IsScalarParameter_11_EA81612E4CFE7ABB1E2351A611997EA1"
local vector="VectorParameter_12_33A11DA14457E338EF9919B9B47CA282"
-- CarPartEnum in build 27519596. Many unrelated items (lights, pedals, etc.)
-- also expose "Color", so identify exterior panels by their actual part type.
local exterior={}
for _,part in ipairs({1,2,3,4,5,6,23,32,33,34,35,36,46,47,48,54,57,69,70,71,72,73,74,75,78,84}) do
    exterior[part]=true
end
local function paintZone(part)
    if part==14 or part==15 then return 1 end -- rims and rim trim
    if exterior[part] then return 0 end
end
local function validPaint(n)
    return number(n) and n%1==0 and n<3*0x1000000
end
local function linear(byte)
    local x=byte/255
    return x<=0.04045 and x/12.92 or ((x+0.055)/1.055)^2.4
end
local function srgb(x)
    local s=x<=0.0031308 and 12.92*x or 1.055*x^(1/2.4)-0.055
    return math.floor(math.min(1,math.max(0,s))*255+0.5)
end
local function readPaint(item)
    local component=item.MaterialDynComponent
    if not valid(component) then return end
    local list=component.ListDynParam
    for i=1,#list do
        local p=list[i]
        if p[isScalar]==false and str(p[matKey])=="Color" then
            local c=p[vector]
            if c and number(c.R) and number(c.G) and number(c.B) and number(c.A) then
                return {R=c.R,G=c.G,B=c.B,A=c.A},p[scalar]
            end
        end
    end
end
local function hexPaint(item)
    if valid(item) then
        local c=readPaint(item)
        if c then return string.format("%02X%02X%02X",srgb(c.R),srgb(c.G),srgb(c.B)) end
    end
    return "-"
end
local function samePaint(a,b)
    return a and b and math.abs(a.R-b.R)<0.0001 and math.abs(a.G-b.G)<0.0001
        and math.abs(a.B-b.B)<0.0001 and math.abs(a.A-b.A)<0.0001
end
local function repaint(c,n,undo)
    if not undo and not validPaint(n) then return "invalid" end
    local owner,car=c.pc:GetAddress(),c.car
    local old=paintHistory[owner]
    if undo and (not old or old.car~=car:GetAddress() or old.model~=class(car)) then return "nopaintundo" end
    local scope=undo and old.scope or math.floor(n/0x1000000)
    local saved={car=car:GetAddress(),model=class(car),scope=scope,colors={}}
    local changed,failed,matched=0,0,0
    local function applyColor(item,zone)
        if zone==nil or (scope~=2 and scope~=zone) or item:IsActorBeingDestroyed() then return end
        local addr=item:GetAddress()
        local record=undo and old.colors[addr]
        if undo and (not record or record.model~=class(item)) then return end
        local before,extra=readPaint(item)
        if not before then return end
        if undo and not samePaint(before,record.after) then return end
        matched=matched+1
        local dest=undo and record.before or {R=linear((n>>16)&255),G=linear((n>>8)&255),B=linear(n&255),A=before.A}
        if samePaint(before,dest) then return end
        item.MaterialDynComponent:UpdateDynParam({[matKey]=FName("Color"),[vector]=dest,
            [scalar]=extra or 0,[isScalar]=false},false)
        local applied=readPaint(item)
        if not samePaint(applied,dest) then failed=failed+1;return end
        changed=changed+1
        if undo then old.colors[addr]=nil
        else saved.colors[addr]={model=class(item),before=before,after=applied} end
        item:ForceNetUpdate()
    end
    local function attempt(item,zone)
        local ok,err=pcall(applyColor,item,zone)
        if not ok then
            if failed==0 then print("[Roadside] Paint: "..tostring(err).."\n") end
            failed=failed+1
        end
    end
    local parts=inventory(car).parts
    attempt(car,0)
    for _,item in ipairs(parts) do
        if not item["Is Burned"] then attempt(item,paintZone(item.CarPart)) end
    end
    if changed>0 and not undo then paintHistory[owner]=saved end
    if undo and not next(old.colors) then paintHistory[owner]=nil end
    if changed==0 and failed==0 then
        if undo then return "nopaintundo" end
        return matched>0 and "samepaint" or "nocolor"
    end
    return table.concat({undo and "unpainted" or "painted",changed,failed},":")
end
local function paintPreview(car)
    local slots=car.CarEquipableComponents
    local rim
    for i=1,#slots do
        local item=valid(slots[i]) and slots[i].AttachedCarEquipableActor
        if valid(item) and item.CarPart==14 then rim=item;break end
    end
    return hexPaint(car)..":"..hexPaint(rim)
end
local finishValues={["Rust and wear"]=0,Polish=1,BurnAmount=0}
local function finishState(component)
    local values={}
    local list=component.ListDynParam
    for i=1,#list do
        local p=list[i]
        if p[isScalar] then
            local key=str(p[matKey])
            if finishValues[key] and number(p[scalar]) then values[key]=p[scalar] end
        end
    end
    return values
end
local function restoreFinish(item)
    if item:IsActorBeingDestroyed() then return false end
    local component=item.MaterialDynComponent
    if not valid(component) then return nil end
    -- Snapshot names and values because UpdateDynParam rebuilds ListDynParam.
    local before=finishState(component)
    if not next(before) then return nil end
    for name,value in pairs(before) do
        if value~=finishValues[name] then
            component:UpdateDynParam({[matKey]=FName(name),[isScalar]=true,[scalar]=finishValues[name],
                [vector]={R=0,G=0,B=0,A=0}},false)
        end
    end
    local after=finishState(component)
    for name in pairs(before) do if after[name]~=finishValues[name] then return false end end
    if before["Rust and wear"] then component:ResetRustTimer() end
    item:ForceNetUpdate()
    return true
end
local function overhaul(c,action)
    local list=inventory(c.car)
    local failures,finished=0,0
    local function attempt(fn,...)
        local ok,result=pcall(fn,...)
        if not ok or result==false then
            if not ok and failures==0 then print("[Roadside] Service: "..tostring(result).."\n") end
            failures=failures+1
            return false
        end
        return result
    end
    local water,oil,fuel=0,0,0
    if action~="finish" then
        water=attempt(fill,c,list,"water") and 1 or 0
        oil=attempt(fill,c,list,"oil") and 1 or 0
        fuel=attempt(fill,c,list,"fuel") and 1 or 0
    end
    local charged,tires,empty=0,0,0
    if action=="overhaul" then
        local skipped
        charged,tires,empty,skipped=serviceParts(list)
        failures=failures+skipped+empty+(charged==0 and 1 or 0)
        local motor=list.oil
        if water==1 and valid(motor) and number(motor.Heat) and number(motor.HeatPerfect)
            and motor.HeatPerfect>0 and motor.Heat>motor.HeatPerfect then
            attempt(function()
                motor:ColdingMotor(motor.Heat-motor.HeatPerfect)
                return motor.Heat<=motor.HeatPerfect+0.01
            end)
        end
    end
    if action~="fluids" then
        if attempt(restoreFinish,c.car) then finished=finished+1 end
        for _,item in ipairs(list.parts) do
            if item["Is Burned"] then failures=failures+1
            elseif attempt(restoreFinish,item) then finished=finished+1 end
        end
        if finished==0 then failures=failures+1 end
    end
    return table.concat({action,finished,water,oil,fuel,charged,tires,empty,failures},":")
end

-- Supply loose tires only. The game handles fitment when the player mounts them.
local function spares(c)
    if c.inside then return "exit" end
    local list=inventory(c.car)
    if #list.empty==0 then return "complete" end
    local world=c.player:GetWorld()
    local pos=c.player:K2_GetActorLocation()
    local yaw=c.pc:GetControlRotation().Yaw
    local dx,dy=math.cos(math.rad(yaw)),math.sin(math.rad(yaw))
    local count=0
    local total=math.min(4,#list.empty)
    for i=1,total do
        local slot=list.empty[i]
        local cls=slot.CarEquipableActorClass
        if not valid(cls) then cls=slot.InitialCarEquipableActorClass end
        local key=valid(cls) and cls:GetFName():ToString() or ""
        if key:match("^Wheel%d+_?%d*_C$") or key:match("^TuningTire%d+_C$") then
            local side=(i-(total+1)/2)*105
            local loc={X=pos.X+250*dx-side*dy,Y=pos.Y+250*dy+side*dx,Z=pos.Z+10}
            local item=world:SpawnActor(cls,loc,{Pitch=0,Yaw=yaw,Roll=90})
            if valid(item) and item:IsA(tireClass) then count=count+1 end
        end
    end
    return "spares:"..count..":"..#list.empty
end

local function bring(c)
    if c.inside then return "exit" end
    local car = c.car
    if valid(car.Driver) or valid(car.NetworkTowHitch) or valid(car.NetworkTrailerHitch) then return "busy" end
    for i=1,#car.Seats do
        local slot=car.Seats[i]
        local seat=valid(slot) and slot.AttachedCarEquipableActor
        if valid(seat) and valid(seat.PlayerOnSeat) then return "busy" end
    end
    local loc = c.player:K2_GetActorLocation()
    local yaw = c.pc:GetControlRotation().Yaw
    local angle = math.rad(yaw)
    local dest = {X=loc.X+700*math.cos(angle),Y=loc.Y+700*math.sin(angle),Z=loc.Z+80}
    car:TeleportVehicle(dest,{Pitch=0,Yaw=yaw,Roll=0},false)
    return "brought"
end

-- Parcels have a separate, physics-driven mesh. Only keep plain coordinates
-- and identity checks for undo, never references to actors from a previous tick.
local function point(p) return {X=p.X,Y=p.Y,Z=p.Z} end
local function planar(a,b) return (a.X-b.X)^2+(a.Y-b.Y)^2 end
local function near(a,b,r) return planar(a,b)+(a.Z-b.Z)^2<=r*r end
local function loose(box,c)
    local last=box["As Player Controller Base"]
    -- FromShop is transient. Restored orders can retain only their item key.
    return (box.FromShop or (box.IsFromSave and (valid(box.CarClassToSpawn)
            or (box.Key and str(box.Key)~="None" and str(box.Key)~=""))))
        and not (box.Wraped or box.IsActive or box.IsFinish or box.bHidden or box["Is Burned"])
        and not (box.isAttached or box.WaitInVehicle or box.FromInventory or valid(box.VehicleAttached)
            or valid(box.LastInventoryComponent) or valid(box:GetAttachParentActor()) or valid(box:GetOwner()))
        and box.StateItem.IsHandleInHand_7_C45BD2CA48BA72125BF615B4BF940155==false
        and not same(c.pc.ItemBaseInHand,box) and not same(c.player.ItemEquiped,box)
        and (not valid(last) or same(last,c.pc))
        and (not valid(box.LastPlayerState) or same(box.LastPlayerState,c.pc.PlayerState))
end
local function relocate(entry,dest)
    local box,mesh=entry.box,entry.mesh
    local root=point(box:K2_GetActorLocation())
    local function place(a,b)
        box:K2_SetActorLocation(a,false,{},true)
        mesh:K2_SetWorldLocation(b,false,{},true)
        return near(mesh:K2_GetComponentLocation(),b,10) and near(box:K2_GetActorLocation(),a,10)
    end
    local ok,moved=pcall(place,dest,dest)
    if not ok or not moved then
        pcall(place,root,entry.pos)
        return false
    end
    pcall(function()
        local none=FName("None")
        if mesh:IsSimulatingPhysics(none) then
            local zero={X=0,Y=0,Z=0}
            mesh:SetPhysicsLinearVelocity(zero,false,none)
            mesh:SetPhysicsAngularVelocityInDegrees(zero,false,none)
            mesh:WakeAllRigidBodies()
        end
    end)
    pcall(function() box:FlushNetDormancy() end)
    pcall(function() box:ForceNetUpdate() end)
    return true
end
-- Trace down from above each slot. Reject steep slopes, drop-offs and high obstacles.
local function landing(player,p)
    local top={X=p.X,Y=p.Y,Z=p.Z+80}
    local bottom={X=p.X,Y=p.Y,Z=p.Z-200}
    local hit,color={},{R=0,G=0,B=0,A=0}
    if not UE.GetKismetSystemLibrary():LineTraceSingle(player,top,bottom,0,false,{},0,hit,true,color,color,0) then
        return false
    end
    if hit.bStartPenetrating or hit.ImpactNormal.Z<0.82 or hit.ImpactPoint.Z>p.Z-10 then return false end
    p.Z=hit.ImpactPoint.Z+50
    return true
end
local function parcels(l,c,action)
    if l.role=="guest" then return "hostonly" end
    if c.stats.IsDead or c.stats.IsDying then return "dead" end
    local key=c.player:GetAddress()
    local undo=action=="unboxmove" and deliveries[key]
    if action=="unboxmove" and not undo then return "noundo" end
    local cargo=action=="cargo"
    if cargo and not c.car then return "nocar" end
    if c.inside and not cargo and not undo then return "exit" end
    local target=cargo and c.car or c.player
    local origin=point(target:K2_GetActorLocation())
    if cargo then
        local v=c.car:GetVelocity()
        if v.X^2+v.Y^2+v.Z^2>30^2 then return "park" end
    end
    local candidates,blocked={},{}
    local function obstacle(pos,r)
        blocked[#blocked+1]={pos=point(pos),radius=r}
    end
    local function inspect(box)
        if not valid(box) or class(box)~="BP_eBayColis_C" or box:IsActorBeingDestroyed()
            or not same(box:GetWorld(),l.world) then return end
        local mesh=box.RootMeshComponent
        if not valid(mesh) then return end
        local pos=point(mesh:K2_GetComponentLocation())
        local addr=box:GetAddress()
        local old=undo and undo[addr]
        local d=planar(origin,pos)
        if d<1000^2 then obstacle(pos,100) end
        if undo then
            if not old or old.id~=box.ID or not near(pos,old.drop,160) then return end
        elseif d<800^2 or d>10000^2 or math.abs(origin.Z-pos.Z)>1200 then return end
        if not loose(box,c) then return end
        candidates[#candidates+1]={box=box,mesh=mesh,pos=pos,d=d,addr=addr,id=box.ID,old=old}
    end
    local errors=0
    for _,box in ipairs(FindAllOf("BP_eBayColis_C") or {}) do
        local ok,err=pcall(inspect,box)
        if not ok then
            if errors==0 then print("[Roadside] Parcel inspection: "..tostring(err).."\n") end
            errors=errors+1
        end
    end
    if #candidates==0 then
        if errors>0 then return "boxerror" end
        return undo and "noundo" or "noboxes"
    end
    table.sort(candidates,function(a,b) return a.d<b.d end)
    local slots={}
    if not undo then
        for _,pc in ipairs({l.pc,l.peer}) do
            if valid(pc.PlayerControlled) then obstacle(pc.PlayerControlled:K2_GetActorLocation(),130) end
            if vehicle(pc.LastCarDrive) then obstacle(pc.LastCarDrive:K2_GetActorLocation(),300) end
        end
        local cars=l.gs.Vehicles or {}
        for i=1,#cars do
            if vehicle(cars[i]) then obstacle(cars[i]:K2_GetActorLocation(),300) end
        end
        local yaw=math.rad(cargo and c.car:K2_GetActorRotation().Yaw or c.pc:GetControlRotation().Yaw)
        local x,y=math.cos(yaw),math.sin(yaw)
        for row=0,4 do
            for _,col in ipairs({0,-1,1,-2,2,-3,3}) do
                local f=cargo and col*105 or 170+row*105
                local r=cargo and 320+row*105 or col*105
                local p={X=origin.X+x*f-y*r,Y=origin.Y+y*f+x*r,Z=origin.Z+(cargo and 85 or -20)}
                local free=planar(origin,p)<780^2
                for _,b in ipairs(blocked) do
                    if planar(p,b.pos)<b.radius^2 then free=false;break end
                end
                if free and #slots<math.min(24,#candidates) and landing(c.player,p) then slots[#slots+1]=p end
            end
        end
        if #slots==0 then return "nospace" end
    end
    local moved,total,history=0,0,{}
    for _,entry in ipairs(candidates) do
        if undo or planar(entry.pos,candidates[1].pos)<=700^2 then
            total=total+1
            local dest=undo and entry.old.pos or slots[moved+1]
            if dest and moved<24 then
                local ok,done=pcall(relocate,entry,dest)
                if ok and done then
                    moved=moved+1
                    history[entry.addr]={pos=entry.pos,drop=dest,id=entry.id}
                    if undo then undo[entry.addr]=nil end
                end
            end
        end
    end
    if moved==0 then return "boxerror" end
    if not undo then deliveries[key]=history
    elseif not next(undo) then deliveries[key]=nil end
    return table.concat({undo and "returned" or "parcels",moved,total},":")
end

-- VehicleType on the defaults returned by GetVehiclesInGame, build 27519596.
-- These are not array indices. 22 is an Escada configuration, not a vehicle.
local spawnTypes={
    [1]="LadaCarNew_C",[2]="MusgoatCar_C",[3]="PoyopaCar_C",[4]="Vehicle_Trailer_C",
    [5]="CaddieCar_C",[6]="TriClopsCar_C",[7]="PontiacCar_C",[8]="IFACar_C",
    [9]="C18New_C",[10]="UAZCar_C",[11]="HorizonGTCar_C",[12]="GolfCar_C",
    [13]="ToiletCar_C",[14]="TractorV2_C",[15]="GermanCompact_C",[16]="FrenchUtility_C",
    [17]="MuscleCar_C",[18]="JapaneseSporty_C",[19]="NewPoyopa_C",[20]="SpeedleCar_C",
    [21]="Escada_C",[23]="KaijuG54_C",[24]="Bingo_C",[25]="SuperCube_C",
    [26]="RemorqueKlaxon_C",[27]="BarrelCar_C",[28]="HoistCar_C",[29]="RotorGT7_C",
    [30]="LowWheelsType95_C",[31]="Roader_C"
}
local function spawnSite(c)
    -- Match PlayerBase.GetCameraInfo. Remote players replicate their own aim.
    local camera=c.player.Camera
    if not valid(camera) then return "nocamera" end
    local dir=c.player.ForwardCameraVector
    if c.pc:IsLocalPlayerController() then
        local manager=c.pc.PlayerCameraManager
        if not valid(manager) then return "nocamera" end
        dir=manager:GetActorForwardVector()
    end
    if not dir or math.abs(dir.X^2+dir.Y^2+dir.Z^2-1)>0.05 then return "nocamera" end
    if math.abs(dir.Z)>0.28 then return "horizon" end
    local pos=camera:K2_GetComponentLocation()
    local dest={X=pos.X+1000*dir.X,Y=pos.Y+1000*dir.Y,Z=pos.Z+1000*dir.Z}
    local lib=UE.GetKismetSystemLibrary()
    local hit,color={},{R=0,G=0,B=0,A=0}
    for _,other in ipairs(FindAllOf("PlayerControllerBase_C") or {}) do
        if valid(other) and not same(other,c.pc) and valid(other.PlayerControlled)
            and near(other.PlayerControlled:K2_GetActorLocation(),dest,480) then return "blocked" end
    end
    if lib:LineTraceSingle(c.player,pos,dest,0,false,{},0,{},true,color,color,0) then return "blocked" end
    local bottom={X=dest.X,Y=dest.Y,Z=dest.Z-375}
    if not lib:LineTraceSingle(c.player,dest,bottom,0,false,{},0,hit,true,color,color,0)
        or hit.bStartPenetrating or dest.Z-hit.ImpactPoint.Z<45 then return "horizon" end
    if hit.ImpactNormal.Z<0.98 then return "blocked" end
    local floor=hit.ImpactPoint.Z
    local start={X=dest.X,Y=dest.Y,Z=dest.Z+155}
    local stop={X=dest.X,Y=dest.Y,Z=floor+190}
    if lib:BoxTraceSingle(c.player,start,stop,{X=335,Y=175,Z=110},{Pitch=0,Yaw=0,Roll=0},
        0,false,{},0,{},true,color,color,0) then return "blocked" end
    local cars=c.pc:GetWorld().GameState.Vehicles or {}
    for j=1,#cars do
        if vehicle(cars[j]) and near(cars[j]:K2_GetActorLocation(),dest,680) then return "blocked" end
    end
    return nil,dest
end
local function spawnVehicle(c,n)
    if not spawnTypes[n] then return "invalid" end
    if c.inside then return "exit" end
    local dbg=c.pc.BP_DebugMenuComponent
    if not valid(dbg) or not same(dbg["Player Controller Base"],c.pc) then return "nospawner" end
    local key,now=c.pc:GetAddress(),os.time()
    if spawnTime[key] and now-spawnTime[key]<3 then return "cooldown" end
    local reason,dest=spawnSite(c)
    if reason then return reason end
    local old=valid(dbg.SpawnedCar) and dbg.SpawnedCar:GetAddress() or 0
    spawnTime[key]=now
    -- Use the game's stock assembly path. Never repurpose, detach or move the last car.
    dbg:Spawn(n,false,true,false,{R=0.86,G=0.89,B=0.94,A=1},false)
    local result=dbg.SpawnedCar
    if not vehicle(result) or result:GetAddress()==old or same(result,c.car)
        or class(result)~=spawnTypes[n] or not same(result:GetWorld(),c.pc:GetWorld())
        or not near(result:K2_GetActorLocation(),dest,500) then return "unconfirmed" end
    result:ForceNetUpdate()
    return "created:"..n
end

local function apply(c,action,n)
    local s=c.stats
    if s.IsDead or s.IsDying then return "dead" end
    if action=="spawn" then return spawnVehicle(c,n)
    elseif action=="money" then
        if not c.wallet then return "wallet" end
        if not n or n<1 or n>1000000 or n%1~=0 then return "invalid" end
        local before=c.wallet.Money
        c.pc:AddMoney(n)
        if c.wallet.Money <= before then return "check" end
        return "paid"
    elseif action=="all" or action=="life" or action=="food" or action=="water" then
        if action=="life" or action=="all" then restore(s,"Life") end
        if action=="food" or action=="all" then restore(s,"Hunger") end
        if action=="water" or action=="all" then restore(s,"Thirst") end
        return "restored"
    elseif action=="protect" or action=="normal" then
        local on=action=="protect"
        s:SetNoHunger(on)
        s:SetNoThirst(on)
        s:SetNoLife(on)
        return on and "on" or "off"
    elseif not c.car then return "nocar"
    elseif action=="paint" or action=="unpaint" then return repaint(c,n,action=="unpaint")
    elseif action=="bring" then return bring(c)
    elseif action=="service" then return table.concat({"serviced",serviceParts(inventory(c.car))},":")
    elseif action=="overhaul" or action=="fluids" or action=="finish" then return overhaul(c,action)
    elseif action=="spares" then return spares(c)
    elseif action=="fuel" then
        if not c.inside then return "enter" end
        return fill(c,inventory(c.car),"fuel") and "fuel" or "nofuel"
    end
    return "invalid"
end

-- The host grants chat access to the current second player only. Packets never
-- carry a target object, money amount, file path, address, or executable text.
local allowed={life=true,food=true,water=true,all=true,protect=true,normal=true,
    service=true,bring=true,fuel=true,spares=true,overhaul=true,fluids=true,finish=true,unpaint=true}
local function decodeCommand(cmd)
    if allowed[cmd] then return cmd,0 end
    local id=tonumber(cmd:match("^spawn:([1-9]%d?)$"))
    if id and spawnTypes[id] then return "spawn",id end
    local rgb=cmd:match("^paint:(%d+)$")
    if rgb and #rgb<=8 and validPaint(tonumber(rgb)) then return "paint",tonumber(rgb) end
end
local vehicleAction={service=true,bring=true,fuel=true,spares=true,cargo=true,overhaul=true,fluids=true,finish=true,paint=true,unpaint=true}
local function execute(c,action,n)
    local result=apply(c,action,n)
    if action~="money" then
        c.player:ForceNetUpdate()
        if c.car and vehicleAction[action] then
            c.car:ForceNetUpdate()
        end
    end
    return result
end
local function chat(l)
    local component=l.gs.GameStateComponentSaveInfo
    if valid(component) then return component.Chat end
end
local function playerName(ps) return str(ps:GetPlayerName()) end
local function send(l,key,id,cmd)
    local ps=l.role=="host" and l.other or l.me
    local text=table.concat({"RS",ps.PlayerId,key,id,cmd}," ")
    l.pc:ServerSendChatMessage({
        Time_8_DF6F279248745BE38C2E40835DE88631=l.gs:GetGameTimeSinceCreation(),
        User_6_4A6B517E45F066403FD3C4B4AA7C0FA3=playerName(l.me),
        Mesage_7_79981D7A424DFD8E6876D888E700B202=text,
        IsInfoMessage_10_CD41743F409EA1DC4DD22CAC94591338=false
    })
end
local function receive(l,row)
    local text=str(row.Mesage_7_79981D7A424DFD8E6876D888E700B202)
    if #text>88 then return end
    local who,key,id,cmd=text:match("^RS (%-?%d+) (%x+) (%x+) ([a-z0-9:]+)$")
    if not who or #key~=8 or #id~=8 then return end
    if str(row.User_6_4A6B517E45F066403FD3C4B4AA7C0FA3)~=playerName(l.other) then return end
    if l.role=="guest" and tonumber(who)==l.me.PlayerId then
        if cmd=="open" then
            channel=key
            pending,received=nil,nil
        elseif key==channel and cmd=="close" then
            channel,pending,received=nil,nil,nil
        elseif key==channel and pending and id==pending.id and cmd:sub(1,3)=="ok:" then
            received=cmd:sub(4)
            pending=nil
            if received=="on" then guestProtection=true elseif received=="off" then guestProtection=false end
        end
    elseif l.role=="host" and l.peer and channel and key==channel and tonumber(who)==l.other.PlayerId
        and not seen[id] then
        local action,n=decodeCommand(cmd)
        if not action then return end
        seen[id]=true
        local c=context(l,true)
        local result="left"
        if c then
            if vehicleAction[action] and not c.car then
                result="nocar"
            else
                local ok,out=pcall(execute,c,action,n)
                result=ok and out or "failed"
                if not ok then print("[Roadside] "..tostring(out).."\n") end
            end
        end
        send(l,key,id,"ok:"..result)
    end
end
local function listen(l)
    if not l.other or (l.role=="host" and not channel) then return end
    local rows=chat(l)
    if not rows then return end
    local total=#rows
    if cursor>total then channel,pending=nil,nil;cursor=total;return end
    -- No replay on the host. A joining guest can read an offer from this lobby.
    cursor=math.max(cursor,total-24)
    while cursor<total do
        cursor=cursor+1
        receive(l,rows[cursor])
    end
    if pending and os.time()-pending.time>=9 then pending=nil;received="timeout" end
end
local function command(l,c,action,n,id,friend)
    if action=="share" or action=="stop" then
        if l.role~="host" or not l.peer then return "left" end
        local rows=chat(l)
        if not rows then return "nochat" end
        cursor=#rows
        if action=="share" then
            local key=id:sub(1,8)
            send(l,key,"00000000","open")
            channel,seen=key,{}
            return "shared"
        end
        local old=channel
        channel=nil
        if old then send(l,old,"00000000","close") end
        return "stopped"
    end
    if action=="money" then
        if friend then return "wallet" end
        return execute(c,action,n)
    end
    if action=="boxes" or action=="cargo" or action=="unboxmove" then
        return parcels(l,c,action)
    end
    local wire=action
    if action=="spawn" and spawnTypes[n] or action=="paint" and validPaint(n) then
        wire=action..":"..n
    elseif not allowed[action] then return "invalid" end
    if l.role=="guest" then
        if not channel or not l.other then return "locked" end
        if pending then return "waiting" end
        local short=id:sub(1,8)
        send(l,channel,short,wire)
        pending={id=short,time=os.time()}
        return "waiting"
    end
    return execute(c,action,n)
end
-- Navigation is local, even while the host is looking at the guest's stats.
-- Only copy numbers and names. Never retain actor references across a scan.
local function managerRoads(manager,out)
    if not valid(manager) then return end
    local segments=manager.RepSplineComponents
    for i=1,math.min(#segments,128) do
        local s=segments[i]
        local points=s.RepSplinePoints
        for k=1,math.min(#points-1,16) do
            local a,b=points[k],points[k+1]
            local p,q,u,v=a.Location,b.Location,a.Tangent,b.Tangent
            out[#out+1]=string.format("R,%d,%d,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f",
                s.SplineIndex,k,p.X,p.Y,q.X,q.Y,u.X,u.Y,v.X,v.Y)
        end
    end
end
local function roadData(l,out)
    local first=#out
    local state=FindFirstOf("PRRoadState")
    if valid(state) and same(state:GetWorld(),l.world) then pcall(managerRoads,state.RoadManager,out) end
    if #out>first then return end
    -- Some clients have only the streamed road meshes. Their local endpoints
    -- and tangents use the component's basis, including its world rotation.
    for _,road in ipairs(FindAllOf("PRRoad") or {}) do
        if valid(road) and same(road:GetWorld(),l.world) and road.IsRoadInitialized then
            local pieces=road.SplineMeshComponents
            for k=1,#pieces do
                local mesh=pieces[k]
                if valid(mesh) then
                    local o=mesh:K2_GetComponentLocation()
                    local x,y,z=mesh:GetForwardVector(),mesh:GetRightVector(),mesh:GetUpVector()
                    local scale=mesh:K2_GetComponentScale()
                    local function transform(v)
                        local a,b,c=v.X*scale.X,v.Y*scale.Y,v.Z*scale.Z
                        return a*x.X+b*y.X+c*z.X,a*x.Y+b*y.Y+c*z.Y
                    end
                    local ax,ay=transform(mesh:GetStartPosition())
                    local bx,by=transform(mesh:GetEndPosition())
                    local ux,uy=transform(mesh:GetStartTangent())
                    local vx,vy=transform(mesh:GetEndTangent())
                    out[#out+1]=string.format("R,%d,%d,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f",
                        road.RoadIndex,k,o.X+ax,o.Y+ay,o.X+bx,o.Y+by,ux,uy,vx,vy)
                end
            end
        end
    end
end
local function navCar(l,car,out)
    if not vehicle(car) or not same(car:GetWorld(),l.world) then return end
    local model=class(car)
    if not model:match("^[%w_]+$") or model:lower():find("trailer",1,true) then return end
    local key=tostring(car:GetAddress())
    local function usedBy(pc)
        return valid(pc) and (same(pc.Vehicle,car) or same(pc.LastCarDrive,car)
            or same(tracked[pc:GetAddress()],car))
    end
    -- On the host the starting/garage vehicle has no procedural spawn seed.
    -- Seed is not replicated, so clients must use the occupancy checks instead.
    local busy=(l.role~="guest" and car.Seed==0) or usedBy(l.pc) or usedBy(l.peer) or valid(car.Driver) or valid(car.PlayerState)
        or car.bHidden or valid(car.NetworkTowHitch) or valid(car.NetworkTrailerHitch)
    if not busy then
        local seats=car.Seats
        for i=1,#seats do
            local seat=valid(seats[i]) and seats[i].AttachedCarEquipableActor
            if valid(seat) and valid(seat.PlayerOnSeat) then busy=true;break end
        end
    end
    local pos=car:K2_GetActorLocation()
    out[#out+1]=string.format("%s,%s,%s,%d,%.0f,%.0f",busy and "X" or "V",key,model,car.Seed or 0,pos.X,pos.Y)
end
local function navigation(l)
    local pc=l.pc
    local riding=vehicle(pc.Vehicle)
    local source=riding and pc.Vehicle or pc.PlayerControlled
    if not valid(source) then return "-" end
    local pos=source:K2_GetActorLocation()
    local yaw=riding and source:K2_GetActorRotation().Yaw or pc:GetControlRotation().Yaw
    local out={string.format("N,%s,%.0f,%.0f,%.1f",tostring(l.world:GetAddress()),pos.X,pos.Y,yaw)}
    local cars=l.gs.Vehicles
    if not cars or #cars==0 then cars=FindAllOf("AVS_Template_Vehicle_C") or {} end
    for i=1,math.min(#cars,256) do pcall(navCar,l,cars[i],out) end
    -- Route guidance can still use the bearing when the road isn't streamed in.
    pcall(roadData,l,out)
    return table.concat(out,";")
end
local function handle(time,token,action,n,vehicleId,target,id)
    if math.abs(os.time()-tonumber(time))>3 then return "expired" end
    local l,reason=lobby()
    if not l then return reason end
    listen(l)
    local friend=target=="1"
    local c,err=context(l,friend)
    if not c then return err end
    local carId=c.car and tostring(c.car:GetAddress()) or "0"
    local status="ready"
    if action~="poll" then
        if token~=c.token then return "expired" end
        if vehicleAction[action] and carId~=vehicleId then
            status="changed"
        else
            status=command(l,c,action,tonumber(n),id,friend)
        end
    elseif received then status=received;received=nil end
    local s=c.stats
    local function percent(key)
        return math.floor(100*s[key]/math.max(1,s["Maximum"..key])+0.5)
    end
    local protected=s.NoHunger and s.NoThirst and s.NoLife
    if l.role=="guest" then protected=guestProtection end
    local readOK,summary,levels=pcall(condition,c.car)
    if not readOK or summary=="-" then summary="-:-:-" end
    summary=summary..(deliveries[c.player:GetAddress()] and ":1:" or ":0:")..(levels or "-:-:-")
    if c.car and action=="poll" and n=="22001" then
        local ok,colors=pcall(paintPreview,c.car)
        if ok then summary=summary..":"..colors end
    end
    local response=table.concat({status,c.token,percent("Life"),percent("Hunger"),percent("Thirst"),
        c.wallet and math.floor(c.wallet.Money) or "-",c.car and class(c.car) or "-",
        c.inside and 1 or 0,protected and 1 or 0,carId,l.role,l.peer and 1 or 0,
        channel and 1 or 0,pending and 1 or 0,friend and 1 or 0,summary},"|")
    if action=="poll" and n=="22001" then
        local ok,snapshot=pcall(navigation,l)
        return response.."|"..(ok and snapshot or "-")
    end
    return response
end

local function logError(err)
    if lastError~=tostring(err) then
        lastError=tostring(err)
        print("[Roadside] "..lastError.."\n")
    end
end
local buffered
local function flush()
    if not buffered then return end
    local reply=io.open(dir.."reply","wb")
    if not reply then return end
    local wrote=reply:write(buffered)
    if reply:close() and wrote then buffered=nil end
end
local function pump()
    flush()
    local file=io.open(dir.."request","rb")
    if not file then return end
    local data=file:read(160)
    file:close()
    if not data then return end
    local id,time,token,action,n,vehicle,target=data:match("^(%x+)|(%d+)|([%d%-]+)|(%a+)|(%d+)|(%d+)|([01])$")
    if not id or id==lastId then return end
    lastId=id
    local ok,result=pcall(handle,time,token,action,n,vehicle,target,id)
    if not ok then logError(result) ; result="failed" end
    buffered=id.."|"..result.."\n"
    flush()
end

local ticks=0
local function background()
    local l=lobby()
    if not l or not l.other then return end
    remember(l.pc)
    remember(l.peer)
    listen(l)
end
LoopInGameThreadWithDelay(160,function()
    local ok,err=pcall(pump)
    if not ok then logError(err) end
    ticks=ticks+1
    if ticks>=3 and (channel or pending) then
        ticks=0
        local good,why=pcall(background)
        if not good then logError(why) end
    end
end)
-- Run once during local mod initialization. No command, path or argument
-- comes from a chat message, an IPC request or a game object.
local function startPanel()
    local off=io.open(home.."autostart.off","rb")
    if off then off:close();return end
    local exe=io.open(home.."Roadside.exe","rb")
    if not exe then
        print("[Roadside] Auto-start skipped: installed Roadside.exe missing\n")
        return
    end
    exe:close()
    local ok=os.execute([[start "" /min /d "%LOCALAPPDATA%\RoadsideDBH" "%LOCALAPPDATA%\RoadsideDBH\Roadside.exe" --auto]])
    if not ok then error("Could not launch Roadside.exe") end
end
local started,reason=pcall(startPanel)
if not started then logError(reason) end
print("[Roadside] Co-op 2.7 ready\n")
