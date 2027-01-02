using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Shapes;

partial class Roadside {
    // All geometry is in metres in Unreal's horizontal XY plane.
    class CarPoint {
        public string Key,Name;
        public Point Pos;
        public bool Live;
        public long Seen;
        public int Misses;
    }
    class Projection {
        public Point Foot;
        public int Edge,Group;
        public double Along,Gap=double.PositiveInfinity;
    }
    class Guidance {
        public List<Point> Path=new List<Point>();
        public double Length,Angle;
        public bool Road,Arrived;
        public string Hint;
    }
    readonly Dictionary<string,CarPoint> known=new Dictionary<string,CarPoint>();
    readonly SortedDictionary<long,List<Point>> splines=new SortedDictionary<long,List<Point>>();
    readonly Dictionary<string,Button> rows=new Dictionary<string,Button>();
    readonly List<List<Point>> tracks=new List<List<Point>>();
    string navWorld="",navNote="";
    bool mapVisible,haveFix;
    double heading;
    long lastFix;
    Point here;
    CarPoint destination;
    Window guide;
    TextBlock guideTitle,guideHint,guideArrow;
    static readonly Brush Sky=ColorOf("#76CBFF"), Ink=ColorOf("#11151B");
    static readonly CultureInfo Inv=CultureInfo.InvariantCulture;
    static double Num(string s) {
        double n;
        if(!double.TryParse(s,NumberStyles.Float,Inv,out n) || double.IsNaN(n) || Math.Abs(n)>1e12)throw new FormatException();
        return n;
    }
    static Point Coords(string[] parts,int i){return new Point(Num(parts[i])/100,Num(parts[i+1])/100);}
    static string Metres(double n){return n<1000?Math.Round(n)+" м":(n/1000).ToString("0.0",CultureInfo.GetCultureInfo("ru-RU"))+" км";}
    static string Model(string name){
        if(name.EndsWith("_C"))name=name.Substring(0,name.Length-2);
        if(name.StartsWith("BP_"))name=name.Substring(3);
        if(name.EndsWith("CarNew"))name=name.Substring(0,name.Length-6);
        else if(name.EndsWith("Car") && name.Length>3)name=name.Substring(0,name.Length-3);
        return name.Replace("_"," ");
    }
    void InitNavigation(){
        B("MapToggle").Click+=(s,e)=>ToggleMap();
        B("StopRoute").Click+=(s,e)=>Choose(null);
        ui.Closed+=(s,e)=>{if(guide!=null)guide.Close();};
        ClearNavigation("wait");
    }
    void ToggleMap(){
        if(paintVisible)TogglePaint();
        if(spawnVisible)ToggleSpawn();
        mapVisible=!mapVisible;
        Get<StackPanel>("MapPage").Visibility=mapVisible?Visibility.Visible:Visibility.Collapsed;
        Get<StackPanel>("ControlsPage").Visibility=mapVisible?Visibility.Collapsed:Visibility.Visible;
        B("MapToggle").Content=mapVisible?"К панели":"Поиск авто";
        nextPoll=0;
        RenderNavigation();
    }
    void Choose(CarPoint car){
        destination=car;
        nextPoll=0;
        RenderNavigation();
        ShowGuidance();
    }
    void ClearNavigation(string reason){
        string msg=reason=="upgrade"?"Перезапустите игру для загрузки мода 2.7.":
            reason=="crowd"?"Поиск доступен в одиночной игре и вдвоём.":
            reason=="missing"?"Не удалось прочитать положение игрока.":"Загрузите поездку для поиска машин.";
        if(!haveFix && msg==navNote)return;
        haveFix=false;navWorld="";navNote=msg;destination=null;
        known.Clear();splines.Clear();tracks.Clear();rows.Clear();
        Get<StackPanel>("Destinations").Children.Clear();
        if(guide!=null)guide.Hide();
        if(mapVisible)RenderNavigation();
    }
    // Cubic Hermite interpolation with the same endpoint tangents as the road mesh.
    static List<Point> Sample(Point a,Point b,Vector u,Vector v){
        int steps=Math.Max(4,(int)Math.Min(64,Math.Ceiling((b-a).Length/12)));
        var result=new List<Point>();
        for(int i=0;i<=steps;i++){
            double t=(double)i/steps,s=1-t;
            result.Add(a+(b-a)*(t*t*(3-2*t))+u*(t*s*s)-v*(t*t*s));
        }
        return result;
    }
    void ReadNavigation(string packet){
        try{
            string[] parts=packet.Split(';'),h=parts[0].Split(',');
            if(h.Length!=5 || h[0]!="N"){ClearNavigation("missing");return;}
            string world=token.Split('-')[0]+"-"+h[1];
            if(navWorld!=world){ClearNavigation("wait");navWorld=world;}
            here=Coords(h,2); heading=Num(h[4])*Math.PI/180;
            long now=clock.ElapsedMilliseconds;
            foreach(var car in known.Values)car.Live=false;
            foreach(string record in parts.Skip(1)){
                string[] f=record.Split(',');
                if(f[0]=="R" && f.Length==11){
                    long index=(long)Num(f[1])*32+(long)Num(f[2]);
                    Point a=Coords(f,3),b=Coords(f,5);
                    if((a-b).Length>2000 || (a-b).Length<0.2)continue;
                    splines[index]=Sample(a,b,(Vector)Coords(f,7),(Vector)Coords(f,9));
                }else if((f[0]=="V" || f[0]=="X") && f.Length==6){
                    Point p=Coords(f,4);
                    string key=f[2]+"/"+(f[3]=="0"?"@"+f[1]:f[3]);
                    CarPoint car;
                    known.TryGetValue(key,out car);
                    if(f[0]=="X"){
                        if(car!=null)Forget(car);
                        continue;
                    }
                    if(car==null){
                        car=new CarPoint{Key=key,Name=Model(f[2])};
                        known.Add(key,car);
                    }
                    car.Live=true;car.Seen=now;car.Pos=p;car.Misses=0;
                }
            }
            foreach(var car in known.Values.ToArray()){
                if(!car.Live && ((car.Pos-here).Length<160 && ++car.Misses>=3 ||
                    (car!=destination && now-car.Seen>1800000)))Forget(car);
            }
            while(splines.Count>160){
                var far=splines.OrderByDescending(s=>(s.Value[0]-here).Length).First();
                splines.Remove(far.Key);
            }
            tracks.Clear();
            List<Point> line=null;
            foreach(var seg in splines.Values){
                if(line==null || (line.Last()-seg[0]).Length>3){
                    line=new List<Point>(seg);tracks.Add(line);
                }else line.AddRange(seg.Skip(1));
            }
            lastFix=now;haveFix=true;
            navNote="Свободных машин пока нет. Двигайтесь дальше по трассе, чтобы игра загрузила новые участки.";
            if(mapVisible || destination!=null)RenderNavigation();
        }catch(FormatException){ClearNavigation("missing");}
    }
    void Forget(CarPoint car){
        if(destination==car)destination=null;
        known.Remove(car.Key);
    }
    Projection Project(Point p){
        var best=new Projection();
        for(int g=0;g<tracks.Count;g++){
            var road=tracks[g];double dist=0;
            for(int i=1;i<road.Count;i++){
                Point a=road[i-1];Vector d=road[i]-a;
                if(d.LengthSquared<0.001)continue;
                double t=Math.Max(0,Math.Min(1,Vector.Multiply(p-a,d)/d.LengthSquared));
                Point foot=a+d*t;
                double gap=(p-foot).Length;
                if(gap<best.Gap){
                    best.Foot=foot;best.Gap=gap;best.Edge=i;best.Along=dist+d.Length*t;best.Group=g;
                }
                dist+=d.Length;
            }
        }
        return best;
    }
    double Bearing(Vector direction){
        double angle=Math.Atan2(direction.Y,direction.X)-heading;
        return Math.Atan2(Math.Sin(angle),Math.Cos(angle))*180/Math.PI;
    }
    Guidance RouteTo(Point target){
        var r=new Guidance();
        r.Path.Add(here);
        var a=Project(here);var b=Project(target);
        double direct=(target-here).Length;
        double highway=Math.Abs(a.Along-b.Along);
        r.Road=direct>45 && a.Group==b.Group && a.Gap<350 && b.Gap<350 &&
            highway>25 && (a.Gap+b.Gap+highway)<Math.Max(2.8*direct,direct+90);
        if(r.Road){
            var road=tracks[a.Group];
            r.Path.Add(a.Foot);
            if(a.Along<b.Along){for(int i=a.Edge;i<b.Edge;i++)r.Path.Add(road[i]);}
            else {for(int i=a.Edge-1;i>=b.Edge;i--)r.Path.Add(road[i]);}
            r.Path.Add(b.Foot);
        }
        r.Path.Add(target);
        Point look=target;
        for(int i=1;i<r.Path.Count;i++)r.Length+=(r.Path[i]-r.Path[i-1]).Length;
        if(r.Road){
            // Aim a short way along the road, not at a distant bend.
            look=b.Foot;
            for(int i=1;i<r.Path.Count-1;i++){
                if((r.Path[i]-here).Length>=34){look=r.Path[i];break;}
            }
        }
        r.Angle=Bearing(look-here);
        r.Arrived=direct<=12;
        string side=r.Angle<0?"лево":"право";
        string turn=Math.Abs(r.Angle)>145?"Развернитесь":Math.Abs(r.Angle)>32?"На"+side:"Прямо";
        if(r.Arrived)r.Hint="Цель рядом";
        else if(!r.Road)r.Hint=turn+" · по прямой";
        else if(a.Gap>22)r.Hint="К дороге · "+Metres(a.Gap);
        else if(b.Gap>12 && highway<140){
            var tangent=tracks[b.Group][b.Edge]-tracks[b.Group][b.Edge-1];
            if(b.Along<a.Along)tangent=-tangent;
            string exit=Vector.CrossProduct(tangent,target-b.Foot)>0?"направо":"налево";
            r.Hint=Math.Abs(r.Angle)>145?turn:"Съезд "+exit+" через "+Metres(highway);
        }else r.Hint=turn+" · по трассе";
        return r;
    }
    void RenderNavigation(){
        var cars=known.Values.OrderByDescending(c=>c.Live).ThenBy(c=>(c.Pos-here).Length).ToList();
        Guidance r=destination!=null?RouteTo(destination.Pos):null;
        if(r!=null){
            string title=destination.Name+"  ·  "+Metres(r.Length);
            string hint=r.Hint+(destination.Live?"":" · по памяти");
            if(guide==null)MakeGuide();
            guideTitle.Text=title;guideHint.Text=hint;
            guideArrow.Text=r.Arrived?"✓":"↑";
            guideArrow.RenderTransform=new RotateTransform(r.Arrived?0:r.Angle);
            T("RouteTitle").Text=title;
            T("Instruction").Text=hint;
        }else{
            T("RouteTitle").Text=haveFix?"Выберите машину":"Ожидание координат";
            T("Instruction").Text=haveFix?"В списке указано расстояние по прямой.":"Поиск обновляется автоматически.";
        }
        if(!mapVisible || ui.WindowState==WindowState.Minimized)return;
        B("StopRoute").IsEnabled=r!=null;
        T("FoundCount").Text=haveFix?"На карте "+cars.Count(c=>c.Live)+"   ·   В памяти "+cars.Count(c=>!c.Live):"";
        T("NoCars").Text=cars.Count==0?navNote:"";
        T("NoCars").IsHitTestVisible=false;
        var list=Get<StackPanel>("Destinations");
        foreach(var key in rows.Keys.Where(k=>!known.ContainsKey(k)).ToList()){
            list.Children.Remove(rows[key]);rows.Remove(key);
        }
        for(int i=0;i<cars.Count;i++){
            var c=cars[i];Button btn;
            if(!rows.TryGetValue(c.Key,out btn)){
                btn=new Button{Height=49,Margin=new Thickness(0,0,0,5),HorizontalContentAlignment=HorizontalAlignment.Stretch};
                btn.Click+=(s,e)=>{if(known.ContainsKey(c.Key))Choose(c);};
                rows.Add(c.Key,btn);
            }
            if(list.Children.IndexOf(btn)!=i){
                if(list.Children.Contains(btn))list.Children.Remove(btn);
                list.Children.Insert(i,btn);
            }
            btn.Background=c==destination?ColorOf("#334933"):ColorOf("#242F3C");
            var row=new Grid{Width=350};
            row.Children.Add(new TextBlock{Text=(c.Live?"●  ":"○  ")+c.Name,Foreground=c==destination?Green:Brushes.White,
                Width=163,HorizontalAlignment=HorizontalAlignment.Left,TextTrimming=TextTrimming.CharacterEllipsis});
            row.Children.Add(new TextBlock{Text=Metres((c.Pos-here).Length),Foreground=Dim,HorizontalAlignment=HorizontalAlignment.Left,Margin=new Thickness(172,0,0,0)});
            row.Children.Add(new TextBlock{Text=c==destination?"В пути":c.Live?"Маршрут  ›":"По памяти  ›",Foreground=c.Live?Green:Amber,HorizontalAlignment=HorizontalAlignment.Right});
            btn.Content=row;
        }
        DrawRoads(cars,r);
    }
    void DrawRoads(List<CarPoint> cars,Guidance route){
        var canvas=Get<Canvas>("RoadCanvas");
        canvas.Children.Clear();
        for(int x=5;x<411;x+=40)Stroke(canvas,new[]{new Point(x,0),new Point(x,230)},ColorOf("#212D39"),1,false);
        for(int y=15;y<230;y+=40)Stroke(canvas,new[]{new Point(0,y),new Point(410,y)},ColorOf("#212D39"),1,false);
        T("MapScale").Text="";
        if(!haveFix)return;
        // The top of the map is the direction of travel (view direction on foot).
        double sn=Math.Sin(heading),cs=Math.Cos(heading);
        Func<Point,Point> rotate=p=>new Point(-(p.X-here.X)*sn+(p.Y-here.Y)*cs,-(p.X-here.X)*cs-(p.Y-here.Y)*sn);
        var bounds=(route==null?cars.Take(10).Select(c=>c.Pos).Concat(new[]{here}):route.Path.AsEnumerable()).Select(rotate).ToArray();
        double w=bounds.Max(p=>p.X)-bounds.Min(p=>p.X), h=bounds.Max(p=>p.Y)-bounds.Min(p=>p.Y);
        double scale=Math.Min(1.7,Math.Min(343/Math.Max(1,w),165/Math.Max(1,h)));
        double x0=205-(bounds.Min(p=>p.X)+w/2)*scale,y0=115-(bounds.Min(p=>p.Y)+h/2)*scale;
        Func<Point,Point> plot=p=>{Point q=rotate(p);return new Point(x0+q.X*scale,y0+q.Y*scale);};
        T("MapScale").Text="Клетка ≈ "+Metres(40/scale);
        foreach(var road in tracks){
            var points=road.Select(plot).ToArray();
            Stroke(canvas,points,ColorOf("#0E151E"),10,false);
            Stroke(canvas,points,ColorOf("#58697D"),6,false);
            Stroke(canvas,points,ColorOf("#95A7BD"),1,true);
        }
        if(route!=null){
            var path=route.Path.Select(plot).ToArray();
            if(route.Road){
                Stroke(canvas,path.Skip(1).Take(path.Length-2),Green,4,false);
                Stroke(canvas,path.Take(2),Green,3,true);
                Stroke(canvas,path.Skip(path.Length-2),Green,3,true);
            }else Stroke(canvas,path,Green,3,true);
        }
        foreach(var car in cars.OrderBy(c=>c==destination)){
            Point p=plot(car.Pos); double radius=car==destination?8:6;
            var dot=new Ellipse{Width=2*radius,Height=2*radius,Fill=car.Live?Green:Ink,Stroke=car.Live?Ink:Amber,
                StrokeThickness=2,Cursor=System.Windows.Input.Cursors.Hand,ToolTip=car.Name+" · "+Metres((car.Pos-here).Length)};
            dot.MouseLeftButtonUp+=(s,e)=>Choose(car);
            Canvas.SetLeft(dot,p.X-radius);Canvas.SetTop(dot,p.Y-radius);canvas.Children.Add(dot);
            if(car==destination || (route==null && cars.Count<=6)){
                var label=new TextBlock{Text=" "+car.Name+" ",Foreground=car.Live?Green:Amber,FontSize=12,
                    FontWeight=FontWeights.SemiBold,Background=Ink,MaxWidth=135,TextTrimming=TextTrimming.CharacterEllipsis,IsHitTestVisible=false};
                label.Measure(new Size(135,25));
                Canvas.SetLeft(label,Math.Max(3,Math.Min(p.X-label.DesiredSize.Width/2,406-label.DesiredSize.Width)));
                Canvas.SetTop(label,p.Y>39?p.Y-29:p.Y+10);canvas.Children.Add(label);
            }
        }
        var arrow=new Polygon{Fill=Sky,Stroke=Ink,StrokeThickness=2,IsHitTestVisible=false,
            Points=new PointCollection{new Point(x0,y0-12),new Point(x0+10,y0+10),new Point(x0,y0+6),new Point(x0-10,y0+10)}};
        canvas.Children.Add(arrow);
    }
    static void Stroke(Canvas canvas,IEnumerable<Point> data,Brush color,double thickness,bool dashed){
        var line=new Polyline{Points=new PointCollection(data),Stroke=color,StrokeThickness=thickness,StrokeLineJoin=PenLineJoin.Round,IsHitTestVisible=false};
        if(dashed)line.StrokeDashArray=new DoubleCollection{3,3};
        canvas.Children.Add(line);
    }
    [DllImport("user32.dll")]static extern int GetWindowLong(IntPtr h,int index);
    [DllImport("user32.dll")]static extern int SetWindowLong(IntPtr h,int index,int value);
    [StructLayout(LayoutKind.Sequential)]struct Bounds{public int Left,Top,Right,Bottom;}
    [DllImport("user32.dll")]static extern bool GetWindowRect(IntPtr h,out Bounds rect);
    void MakeGuide(){
        guideTitle=new TextBlock{FontSize=16,Foreground=Brushes.White,FontWeight=FontWeights.SemiBold,TextTrimming=TextTrimming.CharacterEllipsis};
        guideHint=new TextBlock{FontSize=13,Foreground=Dim,Margin=new Thickness(0,3,0,0),TextWrapping=TextWrapping.Wrap};
        guideArrow=new TextBlock{Foreground=Green,FontSize=31,Width=44,Height=44,TextAlignment=TextAlignment.Center,RenderTransformOrigin=new Point(.5,.5),
            HorizontalAlignment=HorizontalAlignment.Left,VerticalAlignment=VerticalAlignment.Center,FontWeight=FontWeights.Bold};
        var text=new StackPanel{Margin=new Thickness(55,0,0,0),VerticalAlignment=VerticalAlignment.Center};
        text.Children.Add(guideTitle);text.Children.Add(guideHint);
        var grid=new Grid();grid.Children.Add(guideArrow);grid.Children.Add(text);
        guide=new Window{Width=307,Height=86,WindowStyle=WindowStyle.None,ResizeMode=ResizeMode.NoResize,ShowActivated=false,
            AllowsTransparency=true,ShowInTaskbar=false,Topmost=true,Background=Brushes.Transparent,IsHitTestVisible=false,
            Content=new Border{Child=grid,Background=ColorOf("#ED111922"),BorderBrush=ColorOf("#415261"),BorderThickness=new Thickness(1),
                CornerRadius=new CornerRadius(14),Padding=new Thickness(8,3,12,3)}};
        guide.SourceInitialized+=(s,e)=>{
            var handle=new WindowInteropHelper(guide).Handle;
            SetWindowLong(handle,-20,GetWindowLong(handle,-20)|0x08000000|0x20|0x80);
        };
    }
    void ShowGuidance(){
        if(guide==null)return;
        int pid;GetWindowThreadProcessId(GetForegroundWindow(),out pid);
        if(destination==null || !connected || !haveFix || clock.ElapsedMilliseconds-lastFix>3000 ||
           ui.WindowState!=WindowState.Minimized || pid!=gamePid || gamePid==0){
            if(guide.IsVisible)guide.Hide();
            return;
        }
        if(!guide.IsVisible){
            Bounds box;
            if(!GetWindowRect(gameWindow,out box) || box.Right-box.Left<340)return;
            var src=PresentationSource.FromVisual(ui);
            var corner=new Point(box.Right,box.Top);
            if(src!=null)corner=src.CompositionTarget.TransformFromDevice.Transform(corner);
            guide.Left=corner.X-guide.Width-30;guide.Top=corner.Y+60;guide.Show();
        }
    }
}
