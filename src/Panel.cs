using System;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Diagnostics;
using System.Threading;
using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Threading;
using System.Windows.Media.Imaging;
using System.Reflection;

partial class Roadside {
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out int pid);
    const string Game="DriveBeyondHorizons-Win64-Shipping";
    static readonly string panelHome=Path.Combine(Environment.GetEnvironmentVariable("LOCALAPPDATA") ??
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"RoadsideDBH");
    readonly string standardFolder=Path.Combine(panelHome,"ipc");
    bool autoStarted;
    string folder;
    int legacyPid;
    bool legacy,friend,hasPeer,shared,waiting,canSupply,canUndo,canOverhaul;
    string role="solo";
    readonly Window ui;
    readonly Stopwatch clock=Stopwatch.StartNew();
    readonly DispatcherTimer timer=new DispatcherTimer();
    readonly Button[] actions;
    readonly string[] statNames={"Здоровье","Сытость","Вода"};
    readonly TextBlock[] values=new TextBlock[3];
    readonly Border[] bars=new Border[3];
    readonly CultureInfo ru=CultureInfo.GetCultureInfo("ru-RU");
    string token="0", carId="0", pending, command, queue, state="";
    long sent, nextPoll, nextGame;
    int amount,gamePid;
    IntPtr gameWindow;
    bool f8,connected,inside,car,protectedMode,wallet;
    T Get<T>(string name) where T:FrameworkElement {return (T)ui.FindName(name);}
    Button B(string name){return Get<Button>(name);}
    TextBlock T(string name){return Get<TextBlock>(name);}
    static Brush ColorOf(string hex){return (Brush)new BrushConverter().ConvertFromString(hex);}
    static readonly Brush Green=ColorOf("#C1F574"), Dim=ColorOf("#A9B6C7"), Amber=ColorOf("#FFC875");

    Roadside(){
        folder=standardFolder;
        using(var stream=Assembly.GetExecutingAssembly().GetManifestResourceStream("Panel.xaml"))
            ui=(Window)XamlReader.Load(stream);
        var auto=Get<CheckBox>("AutoStart");
        string off=Path.Combine(panelHome,"autostart.off");
        auto.IsChecked=!File.Exists(off);
        auto.Click+=(s,e)=>{
            try{
                if(auto.IsChecked==true)File.Delete(off);
                else File.WriteAllText(off,"");
                Feedback(auto.IsChecked==true?"При следующем запуске игры Roadside откроется свёрнутым.":
                    "Автозапуск выключен. Для запуска используйте ярлык Roadside.",Dim);
            }catch(Exception ex){
                if(!(ex is IOException || ex is UnauthorizedAccessException))throw;
                auto.IsChecked=!File.Exists(off);
                Feedback("Не удалось сохранить настройку автозапуска.",Amber);
            }
        };
        double scale=Math.Min(1,Math.Min((SystemParameters.WorkArea.Height-20)/ui.Height,(SystemParameters.WorkArea.Width-20)/ui.Width));
        ui.Height*=scale; ui.Width*=scale;
        Get<Grid>("Header").MouseLeftButtonDown+=(s,e)=>{if(e.ButtonState==System.Windows.Input.MouseButtonState.Pressed)ui.DragMove();};
        B("HidePanel").Click+=(s,e)=>Minimize();
        B("Quit").Click+=(s,e)=>ui.Close();
        B("Install").Click+=(s,e)=>{
            timer.Stop();
            ui.Hide();
            if(OfferSetup())ui.Close();
            else {ui.Show();timer.Start();}
        };
        ui.PreviewKeyDown+=(s,e)=>{if(e.Key==System.Windows.Input.Key.Escape) Minimize();};
        var stats=Get<Panel>("Stats");
        for(int i=0;i<3;i++){
            var stack=new StackPanel{Width=99};
            stack.Children.Add(new TextBlock{Text=statNames[i],Foreground=Dim,FontSize=12});
            values[i]=new TextBlock{Text="—",FontSize=20,Margin=new Thickness(0,0,0,6)};
            stack.Children.Add(values[i]);
            bars[i]=new Border{Width=0,Height=4,HorizontalAlignment=HorizontalAlignment.Left,CornerRadius=new CornerRadius(2),
                Background=ColorOf(new[]{"#FF8581","#F3C767","#74C8FF"}[i])};
            stack.Children.Add(new Border{Background=ColorOf("#485362"),Child=bars[i],CornerRadius=new CornerRadius(2)});
            stats.Children.Add(new Button{Tag=new[]{"life","food","water"}[i],Height=78,Content=stack,Margin=new Thickness(4,0,4,0)});
        }
        actions=stats.Children.Cast<Button>().Concat(new[]{B("All"),B("Protect"),B("Plus"),B("Fast"),B("Bring"),B("Repair"),B("Spares"),B("Fuel"),B("Share"),
            B("Boxes"),B("Cargo"),B("UndoBoxes"),B("Overhaul"),B("Finish"),B("Fluids"),B("Spawn"),
            B("PaintApply"),B("PaintUndo")}).ToArray();
        B("Self").Click+=(s,e)=>SelectTarget(false);
        B("Friend").Click+=(s,e)=>SelectTarget(true);
        foreach(var b in actions)b.Click+=Click;
        InitNavigation();
        InitSpawn();
        InitPaint();
        Offline("wait");
        timer.Interval=TimeSpan.FromMilliseconds(50);
        timer.Tick+=(s,e)=>Tick();
    }
    // Index is the game's CarEnum value. Entry 22 is a configuration only.
    static readonly string[] vehicleNames={
        null,"Dada · Lada","Musgoat","Poyopa","Прицеп · TrailerBase","Kart","TriClops","Bonphiac · Pontiac",
        "IFA","C18","UAZ","GTR · Horizon GT","Golf","Toilet","Tractor","German Compact",
        "French Utility","Muscle Car","Japanese Sporty","Peak · New Poyopa","Speedle","Escada",null,"Kaiju G54",
        "Bingo","Super Cube","Прицеп · Remorque 2000","Barrel Car","Hoist Car","Rotor GT7","Type 95","Roder · Roader"
    };
    bool spawnVisible;
    int modelId;
    void InitSpawn(){
        var grid=Get<Panel>("ModelButtons");
        foreach(int id in Enumerable.Range(1,vehicleNames.Length-1).Where(i=>vehicleNames[i]!=null)
            .OrderBy(i=>vehicleNames[i],StringComparer.OrdinalIgnoreCase)){
            var button=new Button{Content=vehicleNames[id],Tag=id,Height=30,Margin=new Thickness(3,2,3,2),FontSize=13};
            button.Click+=(s,e)=>SelectModel((int)((Button)s).Tag);
            grid.Children.Add(button);
        }
        T("SpawnCount").Text=grid.Children.Count+" моделей";
        B("SpawnToggle").Click+=(s,e)=>ToggleSpawn();
        SelectModel(11);
    }
    void SelectModel(int id){
        modelId=id;
        foreach(Button button in Get<Panel>("ModelButtons").Children){
            bool selected=(int)button.Tag==id;
            button.Foreground=selected?Green:Brushes.White;
            button.Background=ColorOf(selected?"#304333":"#232C38");
            button.Content=(selected?"✓  ":"")+vehicleNames[(int)button.Tag];
        }
        B("Spawn").Content="Создать  ·  "+vehicleNames[id];
    }
    void ToggleSpawn(){
        if(paintVisible)TogglePaint();
        if(mapVisible)ToggleMap();
        spawnVisible=!spawnVisible;
        Get<StackPanel>("MainPage").Visibility=spawnVisible?Visibility.Collapsed:Visibility.Visible;
        Get<StackPanel>("SpawnPage").Visibility=spawnVisible?Visibility.Visible:Visibility.Collapsed;
        B("SpawnToggle").Content=spawnVisible?"К панели":"Спавн авто";
        nextPoll=0;
    }
    void Minimize(){
        ui.WindowState=WindowState.Minimized;
        if(gameWindow!=IntPtr.Zero)SetForegroundWindow(gameWindow);
    }
    void Keys(){
        bool down=GetAsyncKeyState(0x77)<0;
        if(down&&!f8){
            int pid; GetWindowThreadProcessId(GetForegroundWindow(),out pid);
            if(ui.IsActive || (gamePid!=0 && pid==gamePid && ui.WindowState!=WindowState.Minimized)) Minimize();
            else if(gamePid!=0 && pid==gamePid){
                nextPoll=0;
                ui.WindowState=WindowState.Normal;
                ui.Activate(); SetForegroundWindow(new WindowInteropHelper(ui).Handle);
            }
        }
        f8=down;
    }
    void Feedback(string text,Brush brush){
        T("Feedback").Text=text; T("Feedback").Foreground=brush;
    }
    void SelectTarget(bool other){
        if(friend==other || queue!=null || (command!=null && command!="poll"))return;
        pending=command=null;
        Offline("select");
        friend=other;nextPoll=0;
        Enabled();
    }
    void Enabled(){
        bool free=connected && queue==null && (command==null || command=="poll") && !waiting;
        B("Self").IsEnabled=free && friend;
        B("Friend").IsEnabled=free && !friend && hasPeer;
        B("Self").Foreground=friend?Brushes.White:Green;
        B("Friend").Foreground=friend?Green:Brushes.White;
        B("Share").Foreground=shared?Green:Brushes.White;
        B("Share").Content=shared?"Команды в чате  ·  вкл":"Команды в чате  ·  выкл";
        B("Bring").Content=friend?"Вызвать к напарнику":"Вызвать ко мне";
        B("Boxes").Content=friend?"К напарнику":"Ко мне";
        bool paint=token.EndsWith("-26",StringComparison.Ordinal) && !legacy;
        bool spawn=paint || (token.EndsWith("-25",StringComparison.Ordinal) && !legacy);
        T("PaintHint").Text=!connected?"Загрузите поездку.":!paint?"Для покраски перезапустите игру с модом Roadside 2.7.":
            !car?"Сначала сядьте за руль нужной машины.":role=="guest"&&!shared?"Хост должен включить «Команды в чате».":
            "На рисунке показан пример. Покраска не меняет износ и полировку.";
        bool parcels=spawn || (token.EndsWith("-23",StringComparison.Ordinal) && !legacy);
        T("SpawnHint").Text=!connected?"Загрузите поездку для создания транспорта.":
            !spawn?"Перезапустите игру с модом Roadside 2.7.":
            role=="guest"&&!shared?"Хост должен включить «Команды в чате».":
            inside?(friend?"Пусть напарник выйдет из машины.":"Для спавна выйдите из машины."):
            friend?"Транспорт появится перед напарником. Нужна ровная площадка.":"Встаньте на открытом месте и смотрите на горизонт.";
        T("ParcelHint").Text=connected&&!parcels?"Перезапустите игру для версии 2.7":
            role=="guest"?"Попросите хоста перенести заказ":inside?"Остановите машину для выгрузки":"Закрытые заказы  ·  8–100 м";
        T("WalletTitle").Text=friend?"Кошелёк на ПК напарника":"Кошелёк";
        foreach(var b in actions){
            string act=(string)b.Tag;
            bool can=free && (role!="guest" || shared || act=="money");
            if(act=="share")can&=role=="host" && hasPeer;
            if(act=="bring")can&=car&&!inside;
            if(act=="spawn")can&=spawn&&!inside;
            if(act=="paint")can&=car && paint && validColor;
            if(act=="unpaint")can&=car && paint;
            if(act=="service")can&=car&&!legacy;
            if(act=="overhaul" || act=="fluids" || act=="finish")can&=car && canOverhaul && !legacy;
            if(act=="spares")can&=car&&!inside&&!legacy&&canSupply;
            if(act=="fuel")can&=car&&inside;
            if(act=="boxes")can&=parcels && role!="guest" && !inside;
            if(act=="cargo")can&=parcels && role!="guest" && car;
            if(act=="unboxmove")can&=parcels && role!="guest" && canUndo;
            if(act=="money")can&=wallet && !friend;
            b.IsEnabled=can;
        }
    }
    void Offline(string reason){
        connected=false;
        if(reason!="select")ClearNavigation(reason);
        friend=hasPeer=shared=waiting=false;role="solo";
        token=carId="0";
        queue=null;
        if(state==reason){Enabled();return;}
        state=reason;
        SetupButton(reason=="missingmod" || reason=="loader" || reason=="setup" || reason=="noanswer" || reason=="stopped");
        string label="Ожидание мода";
        string info="Если игра уже запущена, дождитесь загрузки мода.";
        switch(reason){
            case "stopped":label="Игра закрыта";info="Запустите Drive Beyond Horizons через Steam."; break;
            case "setup":label="Установка на этом ПК не найдена";info="Нажмите «Установить», затем запустите игру через Steam.";break;
            case "missingmod":label="В запущенной игре нет Roadside";info="Сохраните поездку, закройте игру и нажмите «Установить» на этом ПК.";break;
            case "loader":label="Загрузчик UE4SS неполон или отключён";info="Закройте игру и проверьте установку UE4SS в папке Win64.";break;
            case "noanswer":label="Нет ответа от мода на этом ПК";info="Дождитесь главного меню. Если ответа нет, перезапустите игру и проверьте ue4ss\\UE4SS.log.";break;
            case "network":label="Старая версия мода";info="Перезапустите игру для кооператива.";break;
            case "select":label="Смена персонажа";info="Обновляю данные…";break;
            case "left":label="Напарник недоступен";info="Возвращаюсь к вашему персонажу.";break;
            case "crowd":label="Больше двух игроков";info="Создайте закрытую сессию на двоих.";break;
            case "menu":label="Мод подключён  ·  ожидание персонажа";info="Загрузите поездку или присоединитесь к игре друга.";break;
            case "failed":label="Ошибка мода";info="Проверьте журнал ue4ss\\UE4SS.log.";break;
            case "expired":label="Смена сеанса";info="Запрос устарел. Дождитесь обновления показателей.";break;
            case "io":label="Ошибка доступа";info="Нет доступа к папке RoadsideDBH в LocalAppData.";break;
        }
        Get<System.Windows.Shapes.Ellipse>("Lamp").Fill=reason=="menu"?Green:Amber;
        T("Connection").Text=label;
        T("Balance").Text=T("Car").Text="—";
        for(int i=0;i<3;i++){values[i].Text="—";bars[i].Width=0;}
        T("CarHint").Text="Сначала сядьте за руль нужной машины.";
        UpdatePaint("—",new string[0]);
        B("Protect").Content="Защита  ·  —";B("Protect").Foreground=Dim;
        Feedback(info,Dim); Enabled();
    }
    void Update(string[] data){
        if(legacy && data.Length==11)data=data.Concat(new[]{"solo","0","0","0","0"}).ToArray();
        if(data.Length<16 || data.Length>18){Offline(data.Length>1?data[1]:"failed");return;}
        bool changed=!connected || token!=data[2] || shared!=(data[13]=="1");
        role=data[11];hasPeer=data[12]=="1";shared=data[13]=="1";waiting=data[14]=="1";friend=data[15]=="1";
        if(changed){
            if(legacy)Feedback("Для ремонта сохранитесь в новый слот и перезапустите игру.",Amber);
            else if(role=="guest")Feedback(shared?"Команды и ответы видны в игровом чате.":"Попросите хоста включить «Команды в чате».",shared?Green:Amber);
            else if(hasPeer)Feedback("Выберите напарника или разрешите ему команды в чате.",Dim);
            else Feedback("F8 сворачивает и возвращает панель.",Dim);
        }
        if(!connected)SetupButton(false);
        connected=true;state="ready";token=data[2];carId=data[10];
        Get<System.Windows.Shapes.Ellipse>("Lamp").Fill=Green;
        T("Connection").Text=role=="guest"?"Кооператив  ·  гость":role=="host"?
            ("Кооператив  ·  хост  /  "+(friend?"напарник":hasPeer?"мой персонаж":"ожидание напарника")):"Подключено  ·  одиночная игра";
        for(int i=0;i<3;i++){
            int x;int.TryParse(data[i+3],out x);
            values[i].Text=x+"%";bars[i].Width=Math.Max(0,Math.Min(100,x))*.99;
        }
        double balance;
        wallet=double.TryParse(data[6],NumberStyles.Float,CultureInfo.InvariantCulture,out balance);
        T("Balance").Text=wallet?balance.ToString("N0",ru):"—";
        car=data[7]!="-";inside=data[8]=="1";protectedMode=data[9]=="1";
        B("Protect").Content=protectedMode?"Защита  ·  вкл":"Защита  ·  выкл";
        B("Protect").Foreground=protectedMode?Green:Brushes.White;
        string model=data[7];
        if(model.EndsWith("_C"))model=model.Substring(0,model.Length-2);
        string name=car?model.Replace("CarNew","").Replace("BP_","").Replace("_"," "):"Не выбрана";
        var details=data.Length>=17?data[16].Split(':'):new string[0];
        UpdatePaint(name,details);
        canSupply=true;
        int fitted,missing;
        canUndo=details.Length>=4 && details[3]=="1";
        canOverhaul=details.Length>=7;
        if(car && details.Length>=3 && int.TryParse(details[1],out fitted) && int.TryParse(details[2],out missing)){
            canSupply=missing>0;
            name+="   ·   АКБ "+(details[0]=="-"?"—":details[0]+"%")+"   ·   Шины "+fitted+"/"+(fitted+missing);
        }
        T("Car").Text=name;
        T("Car").ToolTip=name;
        if(data.Length==18)ReadNavigation(data[17]);
        T("CarHint").Text=!car?(friend?"Пусть напарник сядет за руль нужной машины.":"Сядьте за руль нужной машины хотя бы один раз."):
            !canOverhaul?"Для полного ремонта перезапустите игру с модом 2.7.":
            "Вода  "+Level(details[4])+"      ·      Масло  "+Level(details[5])+"      ·      Топливо  "+Level(details[6]);
        Enabled();
        string[] code=data[1].Split(':');
        switch(code[0]){
            case "ready":return;
            case "shared":Feedback("Напарнику разрешены команды. Ответы видны в чате.",Green);return;
            case "stopped":Feedback("Команды напарника отключены.",Dim);return;
            case "waiting":Feedback("Запрос отправлен через чат. Жду ответа хоста…",Dim);return;
            case "locked":case "timeout":Feedback("Нет ответа. Попросите хоста заново включить команды.",Amber);return;
            case "left":Feedback("Напарник недоступен.",Amber);return;
            case "nochat":Feedback("Игровой чат пока недоступен.",Amber);return;
            case "restored":Feedback("Показатели восстановлены.",Green);return;
            case "paid":Feedback("Начислено "+amount.ToString("N0",ru)+".",Green);return;
            case "on":Feedback("Включена защита здоровья, сытости и воды.",Green);return;
            case "off":Feedback("Защита отключена.",Green);return;
            case "brought":Feedback("Команда перемещения отправлена машине.",Green);return;
            case "painted":case "unpainted":
                if(code.Length==3)Feedback((code[0]=="painted"?"Перекрашено деталей — ":"Восстановлен цвет деталей — ")+code[1]+
                    (code[2]=="0"?".":". Не подтверждено — "+code[2]+"."),code[2]=="0"?Green:Amber);
                return;
            case "nopaintundo":Feedback("Для этой машины нет покраски, которую можно отменить.",Dim);return;
            case "samepaint":Feedback("Выбранный цвет уже нанесён.",Dim);return;
            case "nocolor":Feedback("У выбранных деталей не найдено доступного цвета.",Amber);return;
            case "created":
                int id;
                if(code.Length==2 && int.TryParse(code[1],out id) && id>0 && id<vehicleNames.Length && vehicleNames[id]!=null)
                    Feedback("Транспорт создан — "+vehicleNames[id]+".",Green);
                else Feedback("Проверьте транспорт перед персонажем.",Dim);
                return;
            case "horizon":Feedback("Смотрите на горизонт. Выберите ровную площадку в 10 м впереди.",Amber);return;
            case "blocked":Feedback("Место занято или склон слишком крутой. Выберите другую площадку.",Amber);return;
            case "cooldown":Feedback("Между созданиями транспорта подождите 3 секунды.",Dim);return;
            case "nocamera":Feedback("Камера ещё не готова. Дождитесь загрузки персонажа.",Amber);return;
            case "nospawner":Feedback("Игра ещё не подготовила создание транспорта.",Amber);return;
            case "unconfirmed":Feedback("Создание не подтверждено. Осмотритесь перед повтором.",Amber);return;
            case "parcels":case "returned":
                if(code.Length==3)Feedback((code[0]=="parcels"?"Перенесено коробок — ":"Возвращено коробок — ")+
                    code[1]+" из "+code[2]+".",code[1]==code[2]?Green:Amber);
                return;
            case "noboxes":Feedback("В радиусе от 8 до 100 м нет подходящих закрытых посылок.",Dim);return;
            case "nospace":Feedback("Нет места для коробок. Выберите свободную площадку.",Amber);return;
            case "noundo":Feedback("На месте выгрузки нет закрытых коробок для возврата.",Dim);return;
            case "park":Feedback("Остановите машину перед выгрузкой.",Amber);return;
            case "hostonly":Feedback("Переносом заказов управляет хост.",Amber);return;
            case "boxerror":Feedback("Перенос не подтверждён. Проверьте коробки в игре.",Amber);return;
            case "fuel":Feedback("Заправка завершена.",Green);return;
            case "nofuel":Feedback("Заправка не подтверждена. Проверьте мотор, топливо и подключение шланга.",Amber);return;
            case "overhaul":case "fluids":case "finish":
                if(code.Length!=9){Feedback("Не удалось проверить результат ремонта.",Amber);return;}
                string message=code[0]=="fluids"?"":"Обработано поверхностей — "+code[1]+". ";
                if(code[0]=="overhaul")message+="АКБ — "+code[5]+", шин — "+code[6]+". ";
                if(code[0]!="finish")message+="Вода "+Mark(code[2])+"  Масло "+Mark(code[3])+"  Топливо "+Mark(code[4])+". ";
                if(code[7]!="0")message+="Не хватает шин — "+code[7]+". ";
                if(code[8]!="0")message+="Пропущено или не подтверждено — "+code[8]+".";
                Feedback(message.Trim(),code[8]=="0"?Green:Amber);return;
            case "serviced":
                if(code.Length==5)Feedback("Заряжено АКБ — "+code[1]+", обслужено шин — "+code[2]+". "+
                    (code[3]!="0"?"Не хватает шин — "+code[3]+". Нажмите «Выдать шины».":code[4]!="0"?"Пропущено деталей — "+code[4]+".":""),
                    code[1]=="0"||code[3]!="0"||code[4]!="0"?Amber:Green);return;
            case "complete":Feedback("Пустых креплений для шин не найдено.",Dim);return;
            case "spares":
                if(code.Length==3)Feedback(code[1]=="0"?"Не удалось подобрать шины к дискам.":
                    "Перед персонажем выдано шин — "+code[1]+" из "+code[2]+". Установите их на диски вручную.",code[1]==code[2]?Green:Amber);return;
            case "invalid":Feedback("Обновите мод и перезапустите игру на обоих ПК.",Amber);return;
            case "enter":Feedback("Для заправки сядьте за руль.",Amber);return;
            case "exit":Feedback("Сначала выйдите из машины.",Amber);return;
            case "busy":Feedback("Машина занята или соединена с прицепом.",Amber);return;
            case "dead":Feedback("Дождитесь возрождения персонажа.",Amber);return;
            case "nocar":case "changed":Feedback("Выбор машины изменился. Проверьте её название.",Amber);return;
            default:Feedback("Результат не подтверждён. Проверьте состояние в игре.",Amber);return;
        }
    }
    static string Level(string value){return value=="-"?"—":value+"%";}
    static string Mark(string value){return value=="1"?"✓":"—";}
    void Click(object sender,RoutedEventArgs e){
        if(!connected || queue!=null || (command!=null && command!="poll"))return;
        var b=(Button)sender;
        string act=(string)b.Tag;
        amount=0;
        if(act=="spawn")amount=modelId;
        if(act=="paint"){
            if(!validColor)return;
            amount=(paintScope<<24)|paintRgb;
        }
        if(act=="money"){
            var box=Get<TextBox>("Amount");
            if(b==B("Fast"))amount=100000;
            else if(!int.TryParse(box.Text,NumberStyles.None,CultureInfo.InvariantCulture,out amount)||amount<1||amount>1000000){
                Feedback("Укажите целую сумму от 1 до 1 000 000.",Amber);box.Focus();box.SelectAll();return;
            }
        }
        if(act=="protect"&&protectedMode)act="normal";
        if(act=="share"&&shared)act="stop";
        queue=act;Enabled();Feedback("Выполняю…",Dim);
    }
    string FileAt(string file){return Path.Combine(folder,file);}
    void Send(string act,long now){
        string id=Guid.NewGuid().ToString("N");
        string data=string.Join("|",id,DateTimeOffset.UtcNow.ToUnixTimeSeconds().ToString(),token,act,act=="poll"?"22001":amount.ToString(),carId);
        if(!legacy)data+=friend?"|1":"|0";
        File.WriteAllText(FileAt("temp"),data);
        File.Delete(FileAt("request"));File.Move(FileAt("temp"),FileAt("request"));
        command=act;pending=id;sent=now;queue=null;Enabled();
    }
    void Tick(){
        long now=clock.ElapsedMilliseconds;
        if(now>=nextGame){
            nextGame=now+1800;
            int previousPid=gamePid;
            gamePid=0;gameWindow=IntPtr.Zero;
            foreach(var p in Process.GetProcessesByName(Game)){
                using(p){
                    try{gameWindow=p.MainWindowHandle;gamePid=p.Id;
                        if(gamePid!=previousPid)gameBin=Path.GetDirectoryName(p.MainModule.FileName);
                    }catch(InvalidOperationException){gameBin=null;}
                    catch(System.ComponentModel.Win32Exception){gameBin=null;}
                }
            }
            if(previousPid!=gamePid){pending=command=null;nextPoll=0;Offline("wait");}
            if(autoStarted && gamePid==0){ui.Close();return;}
            if(legacy!=(legacyPid!=0 && gamePid==legacyPid)){
                legacy=!legacy;
                folder=legacy?Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"ipc"):standardFolder;
                pending=command=null;Offline("wait");
            }
        }
        Keys();
        ShowGuidance();
        if(gamePid==0){
            command=pending=null;
            if(state!="stopped" && state!="setup")
                Offline(CheckInstallation(gameBin ?? InstalledBin())=="installed"?"stopped":"setup");
            return;
        }
        try{
            if(pending!=null){
                string reply="";
                if(File.Exists(FileAt("reply"))){
                    try{
                        using(var f=new FileStream(FileAt("reply"),FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete))
                        using(var reader=new StreamReader(f))reply=reader.ReadToEnd();
                    }catch(IOException){}
                }
                if(reply.StartsWith(pending+"|",StringComparison.Ordinal) && reply.EndsWith("\n",StringComparison.Ordinal)){
                    string previous=token,oldCar=carId;
                    if(command=="poll" && reply.Split('|').Length==17)ClearNavigation("upgrade");
                    command=pending=null;
                    Update(reply.TrimEnd().Split('|'));
                    if(queue!=null && (previous!=token || oldCar!=carId)){
                        queue=null;Feedback("Состояние изменилось. Проверьте данные.",Amber);Enabled();
                    }
                    nextPoll=now+(destination!=null?200:ui.WindowState==WindowState.Minimized?2500:mapVisible?450:700);
                }else if(now-sent>4200){
                    bool action=command!="poll";
                    pending=command=null;Offline(NoReply());nextPoll=now+500;
                    if(action)Feedback("Нет ответа. Проверьте результат в игре перед повтором.",Amber);
                }else return;
            }
            if(queue!=null)Send(queue,now);
            else if(now>=nextPoll)Send("poll",now);
        }catch(Exception ex){
            if(!(ex is IOException || ex is UnauthorizedAccessException))throw;
            Offline("io");pending=command=null;nextPoll=now+1500;
        }
    }
    [STAThread] public static void Main(string[] args){
        bool preview=args.Length==2 && args[0]=="--preview";
        bool auto=args.Length==1 && args[0]=="--auto";
        bool first;
        using(var mutex=new Mutex(true,preview?null:@"Local\RoadsideDBH",out first)){
            if(!first){
                if(auto)return;
                if(args.Length==1 && args[0]=="--install")
                    MessageBox.Show("Закройте открытую панель Roadside и повторите установку.");
                foreach(var p in Process.GetProcessesByName(Process.GetCurrentProcess().ProcessName))
                    if(p.MainWindowHandle!=IntPtr.Zero){ShowWindow(p.MainWindowHandle,9);SetForegroundWindow(p.MainWindowHandle);}
                return;
            }
            if(!preview && args.Length==1 && args[0]=="--install"){
                OfferSetup();
                return;
            }
            if(args.Length==0 && Process.GetProcessesByName(Game).Length==0
                && CheckInstallation(InstalledBin())!="installed" && OfferSetup())return;
            var app=new Application();
            var panel=new Roadside();
            if(auto){
                panel.autoStarted=true;
                panel.ui.ShowActivated=false;
                panel.ui.WindowState=WindowState.Minimized;
            }
            if(preview){
                panel.Update("test|overhaul:42:1:1:1:1:4:0:0|1-23|100|74|54|500|LadaCarNew_C|1|0|1|host|1|1|0|0|100:4:0:1:100:100:100".Split('|'));
                var view=panel.ui.Content as FrameworkElement;
                var size=new Size(446,850);
                view.Measure(size);view.Arrange(new Rect(size));view.UpdateLayout();
                var bmp=new RenderTargetBitmap(446,850,96,96,PixelFormats.Pbgra32);
                bmp.Render(view);
                var png=new PngBitmapEncoder();png.Frames.Add(BitmapFrame.Create(bmp));
                using(var fs=File.Create(args[1]))png.Save(fs);
                return;
            }
            if(args.Length==2 && args[0]=="--legacy")int.TryParse(args[1],out panel.legacyPid);
            Directory.CreateDirectory(panel.folder);
            panel.ui.Closed+=(s,e)=>{panel.timer.Stop();try{File.Delete(panel.FileAt("request"));}catch(IOException){}catch(UnauthorizedAccessException){}};
            panel.timer.Start();
            app.Run(panel.ui);
        }
    }
    [DllImport("user32.dll")]static extern bool ShowWindow(IntPtr h,int cmd);
}
