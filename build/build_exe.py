"""Build Cmdchest.exe with the .NET Framework C# compiler (csc.exe).
Embeds the PowerShell script, icons and locale packs as resources."""
import glob, os, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CSC = Path(r"C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe")
if not CSC.exists():
    CSC = Path(r"C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe")

out = ROOT / "Cmdchest.exe"
args = [
    str(CSC), "/nologo", "/target:winexe", "/optimize+", "/platform:anycpu",
    "/win32icon:" + str(ROOT / "assets" / "cmdchest.ico"),
    "/win32manifest:" + str(ROOT / "build" / "app.manifest"),
    "/out:" + str(out),
    "/r:System.Windows.Forms.dll",
    str(ROOT / "build" / "CmdchestLauncher.cs"),
    "/resource:" + str(ROOT / "Cmdchest.ps1") + ",Cmdchest.Payload.Cmdchest.ps1",
    "/resource:" + str(ROOT / "assets" / "cmdchest.ico") + ",Cmdchest.Payload.cmdchest.ico",
    "/resource:" + str(ROOT / "assets" / "cmdchest-transparent.png") + ",Cmdchest.Payload.cmdchest-transparent.png",
]
for f in sorted((ROOT / "locales").glob("*.json")):
    args.append("/resource:%s,Cmdchest.Payload.locales__%s" % (f, f.name))

r = subprocess.run(args, capture_output=True, text=True)
print(r.stdout.strip())
print(r.stderr.strip())
if r.returncode != 0:
    sys.exit(r.returncode)
print("Built:", out, out.stat().st_size, "bytes")
