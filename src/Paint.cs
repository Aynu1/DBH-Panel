using System;
using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

partial class Roadside {
    bool paintVisible,editingPaint,validColor;
    int paintScope,paintRgb;
    string colorCar,bodyHex,rimHex;
    readonly Slider[] channels=new Slider[3];
    readonly TextBlock[] channelValues=new TextBlock[3];
    readonly string[] scopeButtons={"PaintBody","PaintRims","PaintBoth"};

    static bool ParsePaint(string input,out int rgb){
        rgb=0;
        if(String.IsNullOrEmpty(input))return false;
        string hex=input.StartsWith("#")?input.Substring(1):input;
        return hex.Length==6 && int.TryParse(hex,NumberStyles.AllowHexSpecifier,CultureInfo.InvariantCulture,out rgb);
    }
    void InitPaint(){
        B("PaintOpen").Click+=(s,e)=>TogglePaint();
        B("PaintBack").Click+=(s,e)=>TogglePaint();
        foreach(string name in scopeButtons)
            B(name).Click+=(s,e)=>{paintScope=Array.IndexOf(scopeButtons,((Button)s).Name);RenderPaint();};
        B("SampleColor").Click+=(s,e)=>{
            int rgb;
            if(ParsePaint(paintScope==1?rimHex:bodyHex,out rgb))ChooseColor(rgb,true);
        };
        var swatches=Get<Panel>("Swatches");
        foreach(string hex in new[]{"FFFFFF","CDD6E0","8594A4","495563","252B35","000000","FFE4BF","A77048",
            "B21233","FF374D","FF7600","FFC72C","BBF23E","26CF77","00876A","2BDED5",
            "16BFFF","2672F9","1737B5","202463","8245E6","BF76FF","FF58AB","A42575"}){
            var swatch=new Button{Background=ColorOf("#"+hex),Height=32,Margin=new Thickness(3),
                ToolTip="#"+hex,Tag=Convert.ToInt32(hex,16)};
            swatch.Click+=(s,e)=>ChooseColor((int)((Button)s).Tag,true);
            swatches.Children.Add(swatch);
        }
        var rows=Get<Panel>("RgbRows");
        for(int i=0;i<3;i++){
            var row=new Grid{Height=29};
            row.Children.Add(new TextBlock{Text="RGB"[i].ToString(),VerticalAlignment=VerticalAlignment.Center,
                Foreground=ColorOf(new[]{"#FF8581","#95E587","#74C8FF"}[i]),FontWeight=FontWeights.SemiBold});
            var slider=new Slider{Minimum=0,Maximum=255,TickFrequency=1,IsSnapToTickEnabled=true,
                IsMoveToPointEnabled=true,Margin=new Thickness(26,0,45,0),VerticalAlignment=VerticalAlignment.Center};
            channels[i]=slider;
            channelValues[i]=new TextBlock{HorizontalAlignment=HorizontalAlignment.Right,VerticalAlignment=VerticalAlignment.Center};
            row.Children.Add(slider);row.Children.Add(channelValues[i]);rows.Children.Add(row);
            slider.ValueChanged+=(s,e)=>{
                if(!editingPaint)ChooseColor(((int)channels[0].Value<<16)|((int)channels[1].Value<<8)|(int)channels[2].Value,true);
            };
        }
        var input=Get<TextBox>("HexCode");
        input.GotKeyboardFocus+=(s,e)=>input.SelectAll();
        input.TextChanged+=(s,e)=>{
            if(editingPaint)return;
            int rgb;
            if(ParsePaint(input.Text,out rgb))ChooseColor(rgb,false);
            else {validColor=false;RenderPaint();Enabled();}
        };
        ChooseColor(0x2672F9,true);
    }
    void ChooseColor(int rgb,bool writeHex){
        editingPaint=true;
        paintRgb=rgb;validColor=true;
        if(writeHex)Get<TextBox>("HexCode").Text="#"+rgb.ToString("X6");
        for(int i=0;i<3;i++){
            int value=(rgb>>(16-8*i))&255;
            channels[i].Value=value;
            channelValues[i].Text=value.ToString();
        }
        editingPaint=false;
        RenderPaint();
        Enabled();
    }
    void RenderPaint(){
        int body,rim;
        bool haveBody=ParsePaint(bodyHex,out body),haveRim=ParsePaint(rimHex,out rim);
        bool sample=paintScope==1?haveRim:haveBody;
        B("SampleColor").IsEnabled=sample;
        B("SampleColor").Content=sample?"Взять цвет  #"+(paintScope==1?rimHex:bodyHex):"Исходный цвет не виден";
        for(int i=0;i<scopeButtons.Length;i++){
            B(scopeButtons[i]).Foreground=i==paintScope?Green:Brushes.White;
            B(scopeButtons[i]).Background=ColorOf(i==paintScope?"#304333":"#2C3542");
        }
        string hex="#"+paintRgb.ToString("X6");
        Brush selected=ColorOf(hex);
        Get<Border>("PaintChip").Background=selected;
        Get<System.Windows.Shapes.Path>("PreviewBody").Fill=paintScope==1?ColorOf(haveBody?"#"+bodyHex:"#97A4BC"):selected;
        Get<System.Windows.Shapes.Path>("PreviewRims").Fill=paintScope==0?ColorOf(haveRim?"#"+rimHex:"#8491A2"):selected;
        T("PaintCodeHint").Text=validColor?"HEX  ·  выбранный цвет":"Введите 6 знаков HEX";
        T("PaintCodeHint").Foreground=validColor?Dim:Amber;
        foreach(Button b in Get<Panel>("Swatches").Children){
            b.Content=validColor && (int)b.Tag==paintRgb?"✓":"";
            b.Foreground=channels[1].Value*0.59+channels[0].Value*0.30+channels[2].Value*0.11>140?Brushes.Black:Brushes.White;
        }
    }
    void TogglePaint(){
        paintVisible=!paintVisible;
        Get<StackPanel>("MainPage").Visibility=paintVisible?Visibility.Collapsed:Visibility.Visible;
        Get<StackPanel>("PaintPage").Visibility=paintVisible?Visibility.Visible:Visibility.Collapsed;
        if(paintVisible)RenderPaint();
        nextPoll=0;
    }
    void UpdatePaint(string model,string[] details){
        T("PaintCar").Text=model;
        string key=token+"/"+carId;
        bool changed=key!=colorCar;
        if(changed){bodyHex=rimHex=null;colorCar=key;}
        if(details.Length==9 && (bodyHex!=details[7] || rimHex!=details[8])){
            bodyHex=details[7];rimHex=details[8];changed=true;
        }
        if(changed && paintVisible)RenderPaint();
    }
}
