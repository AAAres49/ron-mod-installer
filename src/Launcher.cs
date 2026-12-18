using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

class RoNModInstallerLauncher
{
    [STAThread]
    static void Main()
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string ps1 = Path.Combine(dir, "src", "RoNModInstaller.ps1");
        if (!File.Exists(ps1))
        {
            MessageBox.Show("找不到 src\\RoNModInstaller.ps1，请把完整文件夹解压后再运行。", "Ready Or Not Mod Installer");
            return;
        }
        var psi = new ProcessStartInfo
        {
            FileName = "powershell.exe",
            Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"" + ps1 + "\"",
            WorkingDirectory = dir,
            UseShellExecute = false,
            CreateNoWindow = true
        };
        try { Process.Start(psi); }
        catch (Exception ex)
        {
            MessageBox.Show("启动失败：" + ex.Message, "Ready Or Not Mod Installer");
        }
    }
}
