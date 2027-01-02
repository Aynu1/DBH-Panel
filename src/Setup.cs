using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows;

partial class Roadside {
    static readonly string[] payload={"Install.ps1","main.lua","UE4SS_v4.0.0.zip"};
    static string installRecord {get{return Path.Combine(panelHome,"game.txt");}}
    string gameBin;

    static string InstalledBin(){
        try { return File.ReadAllText(installRecord).Trim(); }
        catch(IOException){return null;}
        catch(UnauthorizedAccessException){return null;}
    }
    static string CheckInstallation(string bin){
        if(String.IsNullOrEmpty(bin))return "unknown";
        string ue=Path.Combine(bin,"ue4ss");
        if(!File.Exists(Path.Combine(ue,@"Mods\Roadside\Scripts\main.lua")))return "missingmod";
        if(!File.Exists(Path.Combine(bin,"dwmapi.dll")) || !File.Exists(Path.Combine(ue,"UE4SS.dll"))
            || !File.Exists(Path.Combine(ue,@"Mods\shared\UEHelpers\UEHelpers.lua")))return "loader";
        return "installed";
    }
    string NoReply(){
        string check=CheckInstallation(gameBin ?? InstalledBin());
        return check=="installed" || check=="unknown" ? "noanswer" : check;
    }
    void SetupButton(bool show){
        if(show && mapVisible)ToggleMap();
        if(show && spawnVisible)ToggleSpawn();
        if(show && paintVisible)TogglePaint();
        B("SpawnToggle").Visibility=show?Visibility.Collapsed:Visibility.Visible;
        B("Install").Visibility=show?Visibility.Visible:Visibility.Collapsed;
        B("MapToggle").Visibility=show?Visibility.Collapsed:Visibility.Visible;
    }
    // Only the resources compiled into this executable go into the staging directory.
    static void ExtractSetup(string dir){
        var app=Assembly.GetExecutingAssembly();
        Directory.CreateDirectory(dir);
        foreach(string name in payload)
            using(var src=app.GetManifestResourceStream(name))
            using(var dst=new FileStream(Path.Combine(dir,name),FileMode.CreateNew,FileAccess.Write)){
                if(src==null)throw new InvalidDataException(name);
                src.CopyTo(dst);
            }
        File.Copy(app.Location,Path.Combine(dir,"Roadside.exe"));
    }
    static bool OfferSetup(){
        const string title="Установка Roadside 2.7";
        if(Process.GetProcessesByName(Game).Length!=0){
            MessageBox.Show("Сохраните поездку и закройте игру. Затем запустите установку ещё раз.",title);
            return false;
        }
        if(MessageBox.Show("Установить Roadside и загрузчик UE4SS для Drive Beyond Horizons на этом компьютере?\n\n"+
            "Установщик сделает резервную копию сохранений, добавит мод в папку игры и создаст ярлык на рабочем столе. "+
            "По умолчанию панель запускается вместе с игрой. Это можно отключить в окне Roadside.",
            title,MessageBoxButton.YesNo,MessageBoxImage.Question)!=MessageBoxResult.Yes)return false;
        string dir=Path.Combine(Path.GetTempPath(),"Roadside-"+Guid.NewGuid().ToString("N"));
        try{
            ExtractSetup(dir);
            var ps=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe"),
                "-NoProfile -STA -ExecutionPolicy Bypass -File \""+Path.Combine(dir,"Install.ps1")+"\" -InteractiveInstall"){
                    UseShellExecute=true,WorkingDirectory=dir,WindowStyle=ProcessWindowStyle.Normal};
            using(var p=Process.Start(ps)){
                p.WaitForExit();
                if(p.ExitCode!=0 || CheckInstallation(InstalledBin())!="installed"){
                    MessageBox.Show("Установка не завершена. Проверьте папку игры и сообщение установщика.",title);
                    return false;
                }
            }
            MessageBox.Show(File.Exists(Path.Combine(panelHome,"autostart.off"))?
                "Готово. Автозапуск выключен. Откройте Roadside с рабочего стола.":
                "Готово. Запустите игру через Steam. Для открытия панели нажмите F8.",title);
            return true;
        }catch(Exception ex){
            MessageBox.Show("Не удалось выполнить установку.\n"+ex.Message,title);
            return false;
        }finally{
            try{
                foreach(string name in payload)File.Delete(Path.Combine(dir,name));
                File.Delete(Path.Combine(dir,"Roadside.exe"));
                Directory.Delete(dir,false);
            }catch(IOException){}catch(UnauthorizedAccessException){}
        }
    }
}
