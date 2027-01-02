-- Run in an isolated Lua 5.4 VM. No game files or save data required.
local stats={Life=41,Hunger=13,Thirst=50,MaximumLife=100,MaximumHunger=120,MaximumThirst=80,IsLocal=true}
local serial=100
local function object(t)
    serial=serial+1
    local address=serial
    t.IsValid=function() return true end
    t.GetAddress=function() return address end
    t.ForceNetUpdate=function()end
    t.IsActorBeingDestroyed=function()return false end
    t.GetClass=function(self) return self end
    t.GetFName=function(self) return self end
    t.ToString=function(self) return self.name end
    return t
end
object(stats)
for _,k in ipairs({"Life","Hunger","Thirst"}) do
    stats["SetNo"..k]=function(self,on) self["No"..k]=on end
    stats["OnRep_"..k]=function(self) self["sent"..k]=true end
end
local mine=object{PlayerId=1,GetPlayerName=function()return 'Host' end}
local state=object{PlayerArray={mine},GameStateComponentSaveInfo=object{Chat={}},GetGameTimeSinceCreation=function()return 10 end}
local world=object{GameState=state,AuthorityGameMode=object{}}
local wallet=object{Money=500}
local pc=object{name="PlayerControllerBase_C",PlayerState=mine,IsLocalPlayerController=function()return true end, PlayerControlled=object{BP_PlayerStats=stats,
    K2_GetActorLocation=function() return {X=10,Y=20,Z=30} end},
    BP_GarageComp=object{IsInit=true,SaveGame=wallet},
    GetWorld=function()return world end,GetControlRotation=function() return {Yaw=90} end,
    AddMoney=function(_,n) wallet.Money=wallet.Money+n end,
    BP_DebugMenuComponent=object{DebugRefillGas=function(self)self.filled=true end}}
-- Model the destructive behavior observed in the shipped blueprints.
local tire=object{Wear=41,MaxDistanceKMEfficiency=46,IsDestroy=false,IsA=function(_,name)return name:match("CarItemTireActor_C$")end}
local rim=object{IsA=function(_,name)return name:match("CarItemRimTire_C$")end,TireRepair=function()tire.Wear=0;tire.IsDestroy=true end}
local battery=object{Capacity=0,CapacityMax=50,IsA=function(_,name)return name:match("CarItemBattery_C$")end,
    Refill=function(self) self.Capacity=0 end,UpdateCapacityLeft=function(self)self.left=self.Capacity*2 end,
    ["Update Efficiency"]=function(self) self.efficiency=self.Capacity/self.CapacityMax end}
local wheelClass=object{name="Wheel15_C"}
local function mounting(item)
    return object{name="CarWheelyV2_C",AttachedCarEquipableActor=item,CarEquipableActorClass=wheelClass}
end
local occupied=mounting(tire)
local issued={}
world.SpawnActor=function(_,cls,loc,rot)
    assert(cls==wheelClass and rot.Roll==90 and loc.Y>250)
    issued[#issued+1]=loc
    return object{IsA=tire.IsA}
end
pc.PlayerControlled.GetWorld=function()return world end
local car=object{name="LadaCarNew_C",Seats={},GetWorld=function()return world end,
    IsA=function(_,name)return name:match("AVS_Template_Vehicle_C$")end,
    CarEquipableComponents={object{AttachedCarEquipableActor=rim},occupied,object{AttachedCarEquipableActor=battery},
        mounting(),mounting(),mounting(),object{name="CarDoorV2_C"},occupied},
    TeleportVehicle=function(self,loc,rot,keep)self.pos=loc; assert(rot.Yaw==90 and keep==false)end}
local tick,request,reply
local controllers,boxes={pc},{}
function FindAllOf(name)
    if name=="BP_eBayColis_C" then return boxes end
    return controllers
end
function FName(s)return s end
function LoopInGameThreadWithDelay(_,fn)tick=fn end
local ground={LineTraceSingle=function(self,player,a,b,channel,complex,ignore,debug,hit)
    if a.X~=b.X or a.Y~=b.Y then return self.wall end
    assert(a.Z>b.Z and channel==0 and not complex)
    hit.ImpactPoint={Z=-60}
    hit.ImpactNormal={Z=self.steep and 0.1 or 1}
    return not self.void
end}
ground.BoxTraceSingle=function(self,player,start,stop,size)
    assert(start.Z>=stop.Z and size.X>=300 and size.Y>=150)
    self.target=start
    return self.occupied
end
package.preload.UEHelpers=function()return {GetPlayerController=function()return pc end,GetKismetSystemLibrary=function()return ground end}end
-- Never start the installed application from the test suite.
local launches,disabled,installed=0,false,true
os.execute=function(cmd)
    assert(cmd==[[start "" /min /d "%LOCALAPPDATA%\RoadsideDBH" "%LOCALAPPDATA%\RoadsideDBH\Roadside.exe" --auto]])
    launches=launches+1
    return true
end
io.open=function(file,mode)
    if file:match("autostart%.off$") and not disabled then return nil end
    if file:match("Roadside%.exe$") and not installed then return nil end
    return {read=function()return request end,write=function(_,s)reply=s:gsub("\n$","");return true end,close=function()return true end}
end
dofile("Roadside/Scripts/main.lua")
assert(launches==1)
for _=1,2 do tick() end
assert(launches==1)
for _,skip in ipairs({"disabled","missing"}) do
    disabled,installed=skip=="disabled",skip~="missing"
    local env=setmetatable({LoopInGameThreadWithDelay=function()end},{__index=_G})
    assert(loadfile("Roadside/Scripts/main.lua","t",env))()
    assert(launches==1)
end
disabled,installed=false,true
print("One-shot autostart, disabled and missing executable checks passed")
local id,token=0,"0"
local function run(action,expected,amount,age,carid,target)
    id=id+1
    request=table.concat({string.format("%08x",id),os.time()-(age or 0),token,action,amount or 0,carid or car:GetAddress(),target or 0},"|")
    reply=nil
    tick()
    assert(reply and reply:match("^"..string.format("%08x",id).."|"..expected),tostring(reply).." expected "..expected)
    token=reply:match("^%x+|[^|]+|([%d%-]+)") or token
end
run("poll","ready")
run("money","paid",100); tick();assert(wallet.Money==600)
run("money","invalid",1000001)
run("money","expired",800,8)
world.NetDriver=object{}
run("poll","ready")
assert(reply:match("|host|"))
world.NetDriver=nil
assert(wallet.Money==600)
run("life","restored");assert(stats.Life==100 and stats.Hunger==13)
run("all","restored");assert(stats.Hunger==120 and stats.Thirst==80 and stats.sentLife and stats.sentHunger and stats.sentThirst)
run("protect","on");assert(stats.NoHunger and stats.NoThirst and stats.NoLife)
run("normal","off");assert(not stats.NoHunger and not stats.NoThirst and not stats.NoLife)
run("bring","nocar",0,0,0)
local carNames={"LadaCarNew","MusgoatCar","PoyopaCar","Vehicle_Trailer","CaddieCar","TriClopsCar","PontiacCar","IFACar",
    "C18New","UAZCar","HorizonGTCar","GolfCar","ToiletCar","TractorV2","GermanCompact","FrenchUtility","MuscleCar",
    "JapaneseSporty","NewPoyopa","SpeedleCar","Escada",false,"KaijuG54","Bingo","SuperCube","RemorqueKlaxon","BarrelCar",
    "HoistCar","RotorGT7","LowWheelsType95","Roader"}
local function prepareSpawner(controller,aim)
    local player=controller.PlayerControlled
    player.Camera=object{K2_GetComponentLocation=function()return {X=10,Y=20,Z=105} end}
    player.ForwardCameraVector=aim
    controller.GetWorld=pc.GetWorld
    local d=controller.BP_DebugMenuComponent or object{}
    controller.BP_DebugMenuComponent=d
    d["Player Controller Base"]=controller
    d.count=0
    function d:Spawn(model,rust,polish,metal,color,tuning)
        assert(not rust and polish and not metal and color.A==1 and not tuning)
        self.count=self.count+1
        if self.fail then return end
        local site=ground.target
        self.SpawnedCar=object{name=carNames[model].."_C",IsA=car.IsA,GetWorld=car.GetWorld,
            K2_GetActorLocation=function()return {X=site.X,Y=site.Y,Z=105} end}
    end
    return d
end
local menu=prepareSpawner(pc,{X=1,Y=0,Z=0})
local aim={X=0,Y=1,Z=0}
pc.PlayerCameraManager=object{GetActorForwardVector=function()return aim end}
local clock=os.time
local now=clock()
os.time=function()return now end
run("spawn","invalid",0)
run("spawn","invalid",22)
run("spawn","invalid",32)
pc.Vehicle=car;run("spawn","exit",11);pc.Vehicle=nil
aim={X=0,Y=0,Z=-1};run("spawn","horizon",11);aim={X=0,Y=1,Z=0}
ground.steep=true;run("spawn","blocked",11);ground.steep=false
ground.void=true;run("spawn","horizon",11);ground.void=false
ground.wall=true;run("spawn","blocked",11);ground.wall=false
ground.occupied=true;run("spawn","blocked",11);ground.occupied=false
assert(menu.count==0)
for id,model in ipairs(carNames) do
    if model then
        now=now+4
        run("spawn","created:"..id,id)
        assert(menu.SpawnedCar.name==model.."_C" and ground.target.X==10 and ground.target.Y==1020)
        tick()
    end
end
run("spawn","cooldown",11)
assert(menu.count==30 and not pc.LastCarDrive)
now=now+4
state.Vehicles={menu.SpawnedCar}
run("spawn","blocked",11)
state.Vehicles=nil
menu.fail=true;run("spawn","unconfirmed",11);menu.fail=false
assert(menu.count==31)
os.time=clock
print("All 30 vehicle types, sight line, slope, blocked site, duplicate and unconfirmed spawn checks passed")
pc.LastCarDrive=car
run("bring","changed",0,0,1)
run("bring","brought");assert(math.abs(car.pos.X-10)<0.001 and car.pos.Y==720 and car.pos.Z==110)
run("fuel","enter")
pc.Vehicle=car
run("bring","exit")
run("fuel","nofuel");assert(not pc.BP_DebugMenuComponent.filled)
run("repair","invalid");assert(tire.Wear==41 and battery.Capacity==0)
run("service","serviced:1:1:3:0")
assert(tire.Wear==46 and not tire.IsDestroy and battery.Capacity==50 and battery.left==100 and battery.efficiency==1)
run("service","serviced:1:1:3:0")
assert(occupied.AttachedCarEquipableActor==tire and tire.Wear==46 and battery.Capacity==50)
run("spares","exit");assert(#issued==0)
pc.Vehicle=nil
run("spares","spares:3:3");assert(#issued==3 and issued[1].X~=issued[2].X)
assert(occupied.AttachedCarEquipableActor==tire and tire.Wear==46 and battery.Capacity==50)
occupied.AttachedCarEquipableActor=nil
run("spares","spares:4:4");assert(#issued==7)
occupied.AttachedCarEquipableActor=tire
tire.MaxDistanceKMEfficiency=0;battery.CapacityMax=0
run("service","serviced:0:0:3:2")
assert(tire.Wear==46 and battery.Capacity==50)
tire.MaxDistanceKMEfficiency=46;battery.CapacityMax=50
local key="Key_2_9A8C438B4224A6B1657E3997CF43EB5B"
local scalar="ScalarParameter_8_52C9880A475C4002B11BC8A2E153EE81"
local flag="IsScalarParameter_11_EA81612E4CFE7ABB1E2351A611997EA1"
local fluid="FluidType_2_3FEF52254C42CACD89BCB090838F9BEB"
local amount="Value_5_22AE2EBC4B5FE6FECBBC58B9FD6C03CC"
local function paint()
    return object{ListDynParam={{[key]="Color",[flag]=false,color="red"},{[key]="Rust and wear",[scalar]=0.84,[flag]=true},
        {[key]="Polish",[scalar]=0,[flag]=true},{[key]="BurnAmount",[scalar]=0.5,[flag]=true}},
        UpdateDynParam=function(self,value,add)
            assert(not add and value[flag] and value[key]~="Color")
            for i,old in ipairs(self.ListDynParam) do
                if old[key]==value[key] then self.ListDynParam[i]=value end
            end
        end,ResetRustTimer=function(self) self.reset=true end}
end
local function reservoir(slot,id,litres,capacity,allowed)
    local tank=object{MaxQuantity=capacity,ActualQuantity=litres,FluidAccepted=allowed,ForceValidFluidType=id,
        FluidList=litres==0 and {} or {{[fluid]=id,[amount]=litres}},calls=0,
        UpdateFluidMap=function(self,add,update,plus,other,force,sound,player,silent)
            assert(plus and update and force and not other and not sound and silent)
            assert(add[fluid]==id and add[amount]>0 and math.abs(self.ActualQuantity+add[amount]-capacity)<0.001)
            self.calls=self.calls+1
            self.ActualQuantity=self.ActualQuantity+add[amount]
            self.FluidList={{[fluid]=id,[amount]=self.ActualQuantity}}
        end}
    local item=object{ItemTankComponent=tank,IsA=function()return false end,Refill=function()error("destructive refill")end}
    table.insert(car.CarEquipableComponents,object{name=slot,AttachedCarEquipableActor=item})
    return tank,item
end
local coolant=reservoir("CarRadiatorV2_C",2,2.324,6,{2,3,4})
local oil,motor=reservoir("CarMotorV2_C",1,0,4.3,{1})
local gas=reservoir("CarTankGasV2_C",0,18,45,{4,0})
motor.GasType={4,0}
motor.Heat,motor.HeatPerfect=154,90
motor.ColdingMotor=function(self,delta)self.Heat=self.Heat-delta end
car.MaterialDynComponent=paint()
rim.MaterialDynComponent=paint()
pc.Vehicle=car
tire.Wear=14;battery.Capacity=30
run("poll","ready")
assert(reply:match("|60:1:3:0:39:0:40$"))
run("overhaul","changed",0,0,1)
assert(coolant.calls==0)
run("finish","finish:2:0:0:0:0:0:0:0")
assert(coolant.calls==0 and tire.Wear==14 and battery.Capacity==30)
for _,item in ipairs({car,rim}) do
    local list=item.MaterialDynComponent.ListDynParam
    assert(list[1].color=="red" and list[2][scalar]==0 and list[3][scalar]==1 and list[4][scalar]==0 and item.MaterialDynComponent.reset)
end
run("overhaul","overhaul:2:1:1:1:1:1:3:3")
assert(reply:match("|100:1:3:0:100:100:100$"))
assert(tire.Wear==46 and battery.Capacity==50 and not tire.IsDestroy and motor.Heat==90)
assert(occupied.AttachedCarEquipableActor==tire and #issued==7)
run("fluids","fluids:0:1:1:1:0:0:0:0")
run("fuel","fuel");assert(not pc.BP_DebugMenuComponent.filled)
assert(coolant.calls==1 and gas.calls==1 and oil.calls==1)
gas.FluidList[2]={[fluid]=4,[amount]=0.2}
coolant.IsConnectedTo=object{}
oil.FluidList[1][fluid]=2
run("fluids","fluids:0:0:0:0:0:0:0:3")
assert(coolant.calls==1 and gas.calls==1 and oil.calls==1)
gas.FluidList[2]=nil;coolant.IsConnectedTo=nil;oil.FluidList[1][fluid]=1
motor.GasType={4}
run("fluids","fluids:0:1:1:0:0:0:0:1")
motor.GasType={4,0}
pc.Vehicle=nil
print("Full service, seated operation, fluids, finish, repeated calls and protection of attachments passed")
local vec="VectorParameter_12_33A11DA14457E338EF9919B9B47CA282"
local function paintable(obj,part,r,g,b)
    obj.CarPart=part
    local mat=paint()
    obj.MaterialDynComponent=mat
    mat.ListDynParam[1]={[key]="Color",[flag]=false,[scalar]=0.5,[vec]={R=r,G=g,B=b,A=0.8}}
    mat.ListDynParam[5]={[key]="Color2",[flag]=false,[vec]={R=0.8,G=0.3,B=0.1,A=1}}
    local original=mat.UpdateDynParam
    function mat:UpdateDynParam(data,add)
        if data[key]~="Color" then return original(self,data,add) end
        assert(not add and data[flag]==false and data[scalar]==0.5 and data[vec].A==0.8)
        self.ListDynParam[1]=data
    end
    return mat.ListDynParam
end
local body=paintable(car,nil,1,0,0)
local disk=paintable(rim,14,0,0,1)
local door=object{name="Door_C",IsA=function()return false end}
local doorColors=paintable(door,1,0.3,0.25,0)
local lamp=object{name="Lamp_C",IsA=function()return false end}
local lampColors=paintable(lamp,24,1,1,1)
local mounts=car.CarEquipableComponents
mounts[#mounts+1]=object{AttachedCarEquipableActor=lamp}
mounts[#mounts+1]=object{AttachedCarEquipableActor=door}
run("poll","ready",22001)
assert(reply:find(":FF0000:0000FF|",1,true))
run("paint","changed",0x112233,0,1)
run("paint","invalid",0x3000000)
run("paint","painted:2:0",0x0080ff)
assert(math.abs(body[1][vec].G-0.21586)<0.0001 and doorColors[1][vec].B==1)
assert(disk[1][vec].G==0 and lampColors[1][vec].G==1 and body[5][vec].R==0.8 and body[2][scalar]==0.84)
run("paint","samepaint",0x0080ff)
run("unpaint","unpainted:2:0")
assert(doorColors[1][vec].R==0.3 and body[1][vec].R==1)
run("unpaint","nopaintundo")
run("paint","painted:1:0",0x1000000)
assert(body[1][vec].R==1 and disk[1][vec].B==0 and disk[1][vec].A==0.8)
run("paint","painted:3:0",0x2ffffff)
body[1][vec].G=0.125
mounts[#mounts].AttachedCarEquipableActor=nil
run("unpaint","unpainted:1:0")
assert(body[1][vec].G==0.125 and doorColors[1][vec].R==1 and disk[1][vec].R==0)
table.remove(mounts);table.remove(mounts)
run("paint","painted:1:0",0)
assert(body[1][vec].R==0 and body[1][vec].G==0 and body[1][vec].B==0)
assert(occupied.AttachedCarEquipableActor==tire and tire.Wear==46 and battery.Capacity==50)
print("Paint scopes, original colors, black, sRGB, undo, material and component isolation passed")
stats.IsDead=true
run("all","dead")
stats.IsDead=false
pc.Vehicle=nil
car.Seats={object{AttachedCarEquipableActor=object{PlayerOnSeat=pc.PlayerControlled}}}
run("bring","busy")
car.Seats={}
local function packageBox(x)
    local mesh=object{pos={X=x,Y=0,Z=-60},K2_GetComponentLocation=function(self)return self.pos end,
        K2_SetWorldLocation=function(self,p,sweep,hit,teleport)
            assert(not sweep and teleport)
            if not self.stuck then self.pos=p end
        end,
        IsSimulatingPhysics=function()return true end,
        SetPhysicsLinearVelocity=function(self,v)self.velocity=v.X end,
        SetPhysicsAngularVelocityInDegrees=function(self,v)self.spin=v.Z end,
        WakeAllRigidBodies=function(self)self.awake=true end}
    local b=object{name="BP_eBayColis_C",ID=serial,RootMeshComponent=mesh,FromShop=true,CarClassToSpawn=wheelClass,
        StateItem={IsHandleInHand_7_C45BD2CA48BA72125BF615B4BF940155=false},pos=mesh.pos,GetWorld=car.GetWorld,
        GetOwner=function()end,GetAttachParentActor=function()end,FlushNetDormancy=function()end,
        K2_GetActorLocation=function(self)return self.pos end,
        K2_SetActorLocation=function(self,p,sweep,hit,teleport)assert(not sweep and teleport);self.pos=p end}
    boxes[#boxes+1]=b
    return b
end
car.K2_GetActorLocation=function()return {X=10,Y=20,Z=-50}end
car.K2_GetActorRotation=function()return {Yaw=0}end
car.GetVelocity=function(self)return {X=self.speed or 0,Y=0,Z=0}end
pc.LastCarDrive=nil
run("cargo","nocar",0,0,0)
run("boxes","noboxes")
for i=1,18 do packageBox(2500+i*10) end
boxes[2].IsFromSave=true;boxes[2].FromShop=false
boxes[2].CarClassToSpawn=nil;boxes[2].Key="Battery"
local other=packageBox(4800)
local close=packageBox(120)
packageBox(2410).IsFinish=true
packageBox(2410).IsActive=true
packageBox(2410).isAttached=true
packageBox(2410).VehicleAttached=car
packageBox(2410).LastInventoryComponent=object{}
packageBox(2410).LastPlayerState=object{}
packageBox(2410).FromShop=false
packageBox(2410).name="LootBoxInventoryItem_C"
packageBox(2410).StateItem.IsHandleInHand_7_C45BD2CA48BA72125BF615B4BF940155=true
pc.ItemBaseInHand=packageBox(2410)
packageBox(2410).GetWorld=function()return object{}end
ground.void=true; run("boxes","nospace");ground.void=false
ground.steep=true; run("boxes","nospace");ground.steep=false
run("boxes","parcels:18:18")
assert(reply:match("|%-:%-:%-:1:%-:%-:%-$") and close.pos.X==120 and other.pos.X==4800)
for i=1,18 do
    local b=boxes[i]
    local m=b.RootMeshComponent
    assert(b.pos.Y>150 and m.pos==b.pos and m.awake and m.velocity==0 and m.spin==0)
    for j=1,i-1 do
        local p=boxes[j].pos
        assert((p.X-b.pos.X)^2+(p.Y-b.pos.Y)^2>100^2)
    end
end
for i=21,#boxes do assert(boxes[i].pos.X==2410) end
boxes[1].IsActive=true
boxes[2].RootMeshComponent.pos={X=-400,Y=-400,Z=0}
boxes[3].ID=0
run("unboxmove","returned:15:15")
for i=4,18 do assert(boxes[i].pos.X==2500+i*10) end
run("unboxmove","noundo")
boxes={}
pc.LastCarDrive=car
pc.Vehicle=car
run("boxes","exit")
run("cargo","changed",0,0,1)
car.speed=150; run("cargo","park");car.speed=0
local stuck=packageBox(2000)
stuck.RootMeshComponent.stuck=true
run("cargo","boxerror");assert(stuck.pos.X==2000)
boxes={}
for i=1,27 do packageBox(2000+i) end
run("cargo","parcels:24:27")
assert(boxes[1].pos.Y==340 and boxes[25].pos.X==2025)
run("cargo","parcels:3:3")
run("boxes","exit")
pc.Vehicle=nil
run("boxes","noboxes")
run("unboxmove","returned:3:3")
boxes={}
print("Parcel filters, detached physics, ground checks, rollback, undo and batch limits passed")
local remoteStats=object{Life=15,Hunger=35,Thirst=50,MaximumLife=100,MaximumHunger=120,MaximumThirst=80}
for _,k in ipairs({"Life","Hunger","Thirst"}) do
    remoteStats["SetNo"..k]=stats["SetNo"..k]
    remoteStats["OnRep_"..k]=stats["OnRep_"..k]
end
local them=object{PlayerId=2,GetPlayerName=function()return 'Guest' end}
local peer=object{name="PlayerControllerBase_C",PlayerState=them,PlayerControlled=object{BP_PlayerStats=remoteStats},
    IsLocalPlayerController=function()return false end,LastCarDrive=car}
them.GetOwner=function()return peer end
mine.GetOwner=function()return pc end
controllers={peer,pc}
state.PlayerArray={them,mine}
local chat=state.GameStateComponentSaveInfo.Chat
pc.ServerSendChatMessage=function(self,data)chat[#chat+1]=data end
world.NetDriver=object{}
run("life","expired")
run("poll","ready")
assert(reply:match("|host|1|0|0|0|100:1:3:0:100:100:100$"))
run("poll","ready",0,0,0,1)
run("life","restored",0,0,0,1)
assert(remoteStats.Life==100)
run("money","wallet",50,0,0,1)
peer.PlayerControlled.K2_GetActorLocation=pc.PlayerControlled.K2_GetActorLocation
peer.GetControlRotation=pc.GetControlRotation
local otherMenu=prepareSpawner(peer,{X=-1,Y=0,Z=0})
run("spawn","created:23",23,0,0,1)
assert(ground.target.X==-990 and otherMenu.count==1 and pc.LastCarDrive==car)
run("spawn","expired",9,0,0,0)
local friendOrder=packageBox(2500)
friendOrder.LastPlayerState=them
run("boxes","parcels:1:1",0,0,0,1)
assert(friendOrder.pos.Y>20 and (friendOrder.pos.X-10)^2+(friendOrder.pos.Y-20)^2>=300^2)
run("poll","ready")
run("unboxmove","noundo")
boxes={}
assert(wallet.Money==600)
-- The guest runs a second, isolated copy of the mod with its own local controller.
local gworld=object{GameState=state,NetDriver=object{}}
local guestWallet=object{Money=10}
local guest=object{name="PlayerControllerBase_C",PlayerState=them,PlayerControlled=object{BP_PlayerStats=object{
    IsLocal=true,Life=100,MaximumLife=100,Hunger=35,MaximumHunger=120,Thirst=50,MaximumThirst=80}},
    IsLocalPlayerController=function()return true end,GetWorld=function()return gworld end,
    ServerSendChatMessage=pc.ServerSendChatMessage,BP_GarageComp=object{IsInit=true,SaveGame=guestWallet},
    AddMoney=function(_,n) guestWallet.Money=guestWallet.Money+n end}
local guestTick
local env=setmetatable({
    FindAllOf=function()return {guest} end,
    LoopInGameThreadWithDelay=function(ms,fn)guestTick=fn end
},{__index=_G})
assert(loadfile("Roadside/Scripts/main.lua","t",env))()
local guestToken="0"
local function client(action,expect,amount)
    local ht,tk,rq,rp=tick,token,request,reply
    tick,token=guestTick,guestToken
    run(action,expect,amount,0,0)
    guestToken=token
    assert(reply:find("|guest|"))
    tick,token,request,reply=ht,tk,rq,rp
end
client("poll","ready")
client("food","locked")
client("spawn","locked",11)
client("money","paid",77)
assert(guestWallet.Money==87 and wallet.Money==600 and #chat==0)
run("share","shared")
client("poll","ready")
client("boxes","hostonly")
client("food","waiting")
assert(remoteStats.Hunger==35)
-- Even while minimized the host must consume and acknowledge each request once.
for _=1,4 do tick() end
assert(remoteStats.Hunger==120 and #chat==3)
client("poll","restored")
remoteStats.Hunger=67
chat[4]=chat[2]
run("poll","ready")
assert(remoteStats.Hunger==67 and #chat==4)
client("protect","waiting")
run("poll","ready")
client("poll","on")
assert(remoteStats.NoLife and not stats.NoLife)
client("normal","waiting")
run("poll","ready")
client("poll","off")
assert(not remoteStats.NoLife)
client("all","waiting")
run("poll","ready")
client("poll","restored")
assert(remoteStats.Thirst==80)
client("service","waiting")
run("poll","ready")
client("poll","serviced:1:1:3:0")
assert(tire.Wear==46 and battery.Capacity==50)
peer.Vehicle=car
client("overhaul","waiting")
run("poll","ready")
client("poll","overhaul:2:1:1:1:1:1:3:3")
peer.Vehicle=nil
client("paint","invalid",0x3000000)
client("paint","waiting",0x2ff0000)
run("poll","ready")
client("poll","painted:2:0")
assert(body[1][vec].R==1 and disk[1][vec].R==1)
client("unpaint","waiting")
run("poll","ready")
client("poll","unpainted:2:0")
assert(body[1][vec].R==0 and disk[1][vec].R==0)
now=clock()+5
os.time=function()return now end
client("spawn","invalid",22)
client("spawn","waiting",29)
local requestRow=chat[#chat]
run("poll","ready")
client("poll","created:29")
assert(otherMenu.count==2 and otherMenu.SpawnedCar.name=="RotorGT7_C")
now=now+5
chat[#chat+1]=requestRow
run("poll","ready")
assert(otherMenu.count==2)
os.time=clock
run("stop","stopped")
client("food","locked")
run("share","shared")
state.PlayerArray[3]=object{}
run("all","crowd")
state.PlayerArray[3]=nil
run("poll","ready")
assert(reply:match("|host|1|0|0|0|100:1:3:0:100:100:100$"))
state.PlayerArray={mine}
run("poll","left",0,0,0,1)
print("Roadside solo, host, guest, chat and disconnect tests passed")
local function parked(name,seed)
    return object{name=name,Seed=seed,Seats={},IsA=car.IsA,GetWorld=car.GetWorld,
        K2_GetActorLocation=function()return {X=seed*1000,Y=35,Z=25}end}
end
local own=parked("LadaCarNew_C",0)
local golf=parked("GolfCar_C",1)
local uaz=parked("UAZCar_C",2)
local taken=parked("Other_C",3)
taken.Seats={object{AttachedCarEquipableActor=object{PlayerOnSeat=peer.PlayerControlled}}}
local driver=parked("Occupied_C",4)
driver.Driver=peer.PlayerControlled
pc.LastCarDrive=own
pc.Vehicle=own
own.K2_GetActorRotation=function()return {Yaw=45}end
state.Vehicles={own,golf,uaz,taken,driver,parked("Trailer_C",6),parked("StartCar_C",0)}
local road=object{GetWorld=car.GetWorld,RoadManager=object{RepSplineComponents={
    {SplineIndex=7,RepSplinePoints={{Location={X=12,Y=0},Tangent={X=150,Y=25}},
        {Location={X=145,Y=90},Tangent={X=122,Y=32}}}}}}}
function FindFirstOf(name)if name=="PRRoadState" then return road end end
run("poll","ready",22001)
assert(reply:match("|N,%d+,0,35,45%.0;") and reply:match(";R,7,1,12,0,145,90,150,25,122,32"))
assert(reply:match(";V,%d+,UAZCar_C,2,2000,35") and reply:match(";V,%d+,GolfCar_C,1,1000,35"))
assert(reply:match(";X,%d+,LadaCarNew_C") and reply:match(";X,%d+,Other_C") and reply:match(";X,%d+,Occupied_C"))
assert(not reply:find("Trailer_C"))
assert(reply:match(";X,%d+,StartCar_C"))
pc.Vehicle=nil
road.RoadManager.RepSplineComponents={}
run("poll","ready",22001)
assert(reply:match("|N,%d+,10,20,90%.0;") and reply:match(";X,%d+,LadaCarNew_C"))
assert(not reply:match(";R,"))
print("Vehicle filtering, road coordinates and on-foot navigation passed")
