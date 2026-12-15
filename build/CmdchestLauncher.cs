// Cmdchest.exe - native launcher.
// Extracts the embedded PowerShell app (script, icons, locale packs) once per version
// into %LOCALAPPDATA%\Cmdchest\app, then starts it in an elevated STA PowerShell process.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Principal;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("Cmdchest")]
[assembly: AssemblyDescription("One-click Windows repair, cleanup, security and tuning toolbox")]
[assembly: AssemblyCompany("Cmdchest")]
[assembly: AssemblyProduct("Cmdchest")]
[assembly: AssemblyCopyright("Copyright (c) 2026 Cmdchest contributors")]
[assembly: AssemblyVersion("3.0.0.0")]
[assembly: AssemblyFileVersion("3.0.0.0")]

static class Program
{
    const string Version = "3.0.0";

    [STAThread]
    static int Main(string[] args)
    {
        try
        {
            string appDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Cmdchest", "app");
            string stamp = Path.Combine(appDir, "version.txt");
            string script = Path.Combine(appDir, "Cmdchest.ps1");

            if (!File.Exists(script) || !File.Exists(stamp) || File.ReadAllText(stamp).Trim() != Version || HasArg(args, "-DumpStrings"))
                Extract(appDir, stamp);

            // First run of a new version: ask Windows for administrator rights.
            bool isAdmin = new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator);
            bool noElevate = HasArg(args, "-NoElevate") || HasArg(args, "-DumpStrings");

            string extra = BuildArgs(args);
            if (isAdmin)
            {
                return Run(script, extra, false);
            }
            if (noElevate)
            {
                return Run(script, extra + " -NoElevate", false);
            }
            try
            {
                return Run(script, extra, true);
            }
            catch
            {
                // UAC declined: Cmdchest still opens, in read-only mode.
                return Run(script, extra + " -NoElevate", false);
            }
        }
        catch (Exception ex)
        {
            MessageBox.Show("Cmdchest could not start:\n\n" + ex.Message, "Cmdchest", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    static bool HasArg(string[] args, string name)
    {
        foreach (string a in args) if (string.Equals(a, name, StringComparison.OrdinalIgnoreCase)) return true;
        return false;
    }

    static string BuildArgs(string[] args)
    {
        // Keep unknown arguments, drop the ones the launcher handles itself.
        var list = new System.Collections.Generic.List<string>();
        foreach (string a in args)
            if (!string.Equals(a, "-NoElevate", StringComparison.OrdinalIgnoreCase) && !string.Equals(a, "-DumpStrings", StringComparison.OrdinalIgnoreCase))
                list.Add("\"" + a.Replace("\"", "") + "\"");
        return list.Count == 0 ? "" : " " + string.Join(" ", list.ToArray());
    }

    static int Run(string script, string extra, bool elevate)
    {
        var psi = new ProcessStartInfo();
        psi.FileName = "powershell.exe";
        psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"" + script + "\"" + extra;
        psi.UseShellExecute = elevate;
        if (elevate) psi.Verb = "runas";
        using (var p = Process.Start(psi))
        {
            if (p == null) return 1;
            p.WaitForExit();
            return p.ExitCode;
        }
    }

    static void Extract(string appDir, string stamp)
    {
        Directory.CreateDirectory(appDir);
        string locDir = Path.Combine(appDir, "locales");
        Directory.CreateDirectory(locDir);

        var asm = Assembly.GetExecutingAssembly();
        string[] files = asm.GetManifestResourceNames();
        foreach (string res in files)
        {
            // Resource names look like "Cmdchest.Payload.<name>" (dots inside the name become underscores only for folders).
            if (!res.StartsWith("Cmdchest.Payload.")) continue;
            string name = res.Substring("Cmdchest.Payload.".Length);
            string target;
            if (name.StartsWith("locales__"))
                target = Path.Combine(locDir, name.Substring("locales__".Length));
            else
                target = Path.Combine(appDir, name);
            using (Stream s = asm.GetManifestResourceStream(res))
            using (FileStream f = File.Create(target))
                s.CopyTo(f);
        }
        File.WriteAllText(stamp, Version);
    }
}
