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
local controllers={pc}
function FindAllOf()return controllers end
function FName(s)return s end
function LoopInGameThreadWithDelay(_,fn)tick=fn end
package.preload.UEHelpers=function()return {GetPlayerController=function()return pc end}end
io.open=function(file,mode)
    return {read=function()return request end,write=function(_,s)reply=s:gsub("\n$","");return true end,close=function()return true end}
end
dofile("Roadside/Scripts/main.lua")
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
pc.LastCarDrive=car
run("bring","changed",0,0,1)
run("bring","brought");assert(math.abs(car.pos.X-10)<0.001 and car.pos.Y==720 and car.pos.Z==110)
run("fuel","enter")
pc.Vehicle=car
run("bring","exit")
run("fuel","fuel");assert(pc.BP_DebugMenuComponent.filled)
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
stats.IsDead=true
run("all","dead")
stats.IsDead=false
pc.Vehicle=nil
car.Seats={object{AttachedCarEquipableActor=object{PlayerOnSeat=pc.PlayerControlled}}}
run("bring","busy")
car.Seats={}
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
assert(reply:match("|host|1|0|0|0|100:1:3$"))
run("poll","ready",0,0,0,1)
run("life","restored",0,0,0,1)
assert(remoteStats.Life==100)
run("money","wallet",50,0,0,1)
run("poll","ready")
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
client("money","paid",77)
assert(guestWallet.Money==87 and wallet.Money==600 and #chat==0)
run("share","shared")
client("poll","ready")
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
run("stop","stopped")
client("food","locked")
run("share","shared")
state.PlayerArray[3]=object{}
run("all","crowd")
state.PlayerArray[3]=nil
run("poll","ready")
assert(reply:match("|host|1|0|0|0|100:1:3$"))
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
