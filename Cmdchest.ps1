<#
  Cmdchest v3 - one-click Windows fixes and tools, in 12 languages.
  Start it with Cmdchest.exe or Launch_Cmdchest.bat (it asks for admin rights by itself).
  Your favorites and custom commands are saved in %APPDATA%\Cmdchest\config.json
#>
param([switch]$NoElevate, [switch]$DumpStrings, [switch]$SelfTest, [string]$UiLang = '')

# ------------------------------------------------------------------
# 1. Make sure we run as Administrator, in an STA thread (needed by WPF)
# ------------------------------------------------------------------
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$base = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "{0}"' -f $PSCommandPath
if (-not $isAdmin -and -not $NoElevate -and -not $DumpStrings -and -not $SelfTest) {
    try { Start-Process powershell.exe -ArgumentList $base -Verb RunAs -ErrorAction Stop; exit }
    catch { }   # UAC was declined: carry on without admin rights
}
if (-not $DumpStrings -and -not $SelfTest -and [Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    $extra = if ($isAdmin) { '' } else { ' -NoElevate' }
    Start-Process powershell.exe -ArgumentList ($base + $extra)
    exit
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
[Environment]::SetEnvironmentVariable('WT_SELF', $PSCommandPath, 'Process')

try {

# ------------------------------------------------------------------
# 2. Helper that runs a process and collects its output on a safe queue
# ------------------------------------------------------------------
if (-not ('ProcRunner' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.Text;
public class ProcRunner {
    public ConcurrentQueue<string> Lines = new ConcurrentQueue<string>();
    public Process P;
    public void Start(string file, string args, Encoding enc) {
        ProcessStartInfo psi = new ProcessStartInfo(file, args);
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.RedirectStandardOutput = true;
        psi.RedirectStandardError = true;
        psi.RedirectStandardInput = true;
        psi.StandardOutputEncoding = enc;
        psi.StandardErrorEncoding = enc;
        P = new Process();
        P.StartInfo = psi;
        P.OutputDataReceived += delegate(object s, DataReceivedEventArgs e) { if (e.Data != null) Push(e.Data); };
        P.ErrorDataReceived  += delegate(object s, DataReceivedEventArgs e) { if (e.Data != null) Push(e.Data); };
        P.Start();
        P.StandardInput.Close();
        P.BeginOutputReadLine();
        P.BeginErrorReadLine();
    }
    void Push(string s) {
        if (s.StartsWith("#< CLIXML")) return;
        string t = s.Trim();
        if (t.Length == 0) { Lines.Enqueue(s); return; }
        if (t.Length == 1 && "-\\|/".IndexOf(t) >= 0) return;                 // spinner
        if (t.Contains("%") && (t.Contains("==") || t.Contains("\u2588") || t.Contains("\u2592")))
            { Lines.Enqueue("\u0001" + t); return; }                           // progress bar -> status line
        Lines.Enqueue(s);
    }
    public void Kill() {
        try {
            ProcessStartInfo k = new ProcessStartInfo("taskkill", "/T /F /PID " + P.Id);
            k.CreateNoWindow = true; k.UseShellExecute = false;
            Process.Start(k);
        } catch { }
    }
}
'@
}

# ------------------------------------------------------------------
# 3. State, settings, categories
# ------------------------------------------------------------------
$script:CfgDir  = Join-Path $env:APPDATA 'Cmdchest'
$script:CfgPath = Join-Path $script:CfgDir 'config.json'
$script:AppRoot = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $PSCommandPath }
$script:LocalesDir = Join-Path $script:AppRoot 'locales'
$script:LangNames = [ordered]@{ en = 'English'; ar = 'العربية'; es = 'Español'; fr = 'Français'; de = 'Deutsch'; zh = '简体中文'; hi = 'हिन्दी'; pt = 'Português'; ru = 'Русский'; ja = '日本語'; id = 'Bahasa Indonesia'; tr = 'Türkçe' }
$script:Pack = $null
function Get-LocaleCodes {
    $codes = New-Object 'Collections.Generic.List[string]'
    foreach ($c in $script:LangNames.Keys) {
        if ($c -eq 'en' -or $c -eq 'ar' -or (Test-Path (Join-Path $script:LocalesDir ($c + '.json')))) { $codes.Add($c) }
    }
    return $codes.ToArray()
}
function Load-LocalePack([string]$code) {
    $script:Pack = $null
    if ($code -eq 'en' -or $code -eq 'ar') { return }
    $f = Join-Path $script:LocalesDir ($code + '.json')
    if (Test-Path $f) {
        try { $script:Pack = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $script:Pack = $null }
    }
}
$script:Favs = @(); $script:Custom = @()
$script:ShowCommunity = $true; $script:RestorePoint = $true
$script:SrcUrl = @{ 'Win11Debloat' = 'https://github.com/Raphire/Win11Debloat'; 'WinUtil' = 'https://github.com/ChrisTitusTech/winutil' }
$script:Lang = 'en'
$script:_ui = [Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName
if ($script:LangNames.Contains($_ui) -and (Test-Path (Join-Path $script:LocalesDir ($_ui + '.json')))) { $script:Lang = $_ui }
elseif ($script:LangNames.Contains($_ui) -and ($_ui -eq 'ar')) { $script:Lang = 'ar' }
$script:OemEnc = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
$script:Runner = $null; $script:RunItem = $null; $script:Stopped = $false; $script:Busy = $false
$script:CurKey = 'quick'; $script:NavItems = @{}

$script:RiskMeta = @{
    safe    = @{ Bar = '#2A9D6B'; Bg = '#E3F5EC'; Fg = '#17744D'; NoteFg = '#3C5A8A'; Mark = 'ℹ' }
    caution = @{ Bar = '#E09A1A'; Bg = '#FCF0D6'; Fg = '#8A5A00'; NoteFg = '#8A5A00'; Mark = '⚠' }
    danger  = @{ Bar = '#D9483F'; Bg = '#FBE4E2'; Fg = '#A62B24'; NoteFg = '#A62B24'; Mark = '⚠' }
}

# k = key, i = icon, t/d = English title and description, ta/da = Arabic
$script:Cats = @(
    @{ k='quick';  i='⚡'; t='Quick fixes';           d='Start here. One-click fixes for the most common Windows problems.'
       ta='إصلاحات سريعة'; da='ابدأ من هنا. حلول بنقرة واحدة لأكثر مشاكل ويندوز شيوعاً.' }
    @{ k='fav';    i='⭐'; t='Favorites';             d='Your pinned tools. Click the star on any tool to pin it here. You can also export them as one .bat menu.'
       ta='المفضلة'; da='أدواتك المثبّتة. اضغط على النجمة في أي أداة لتثبيتها هنا. ويمكنك تصديرها كقائمة واحدة بصيغة .bat.' }
    @{ k='all';    i='📋'; t='All tools';             d='Everything in one list. Use the search box to narrow it down.'
       ta='كل الأدوات'; da='كل شيء في قائمة واحدة. استخدم مربع البحث لتضييق النتائج.' }
    @{ k='repair'; i='🔧'; t='Windows repair';        d='Fix corrupted system files, check the Windows image and inspect boot settings.'
       ta='إصلاح ويندوز'; da='أصلح ملفات النظام التالفة وافحص صورة ويندوز وإعدادات الإقلاع.' }
    @{ k='disk';   i='💽'; t='Disks and storage';     d='Check drives for errors, see free space and find what is eating your storage.'
       ta='الأقراص والتخزين'; da='افحص الأقراص بحثاً عن أخطاء، وشاهد المساحة الحرة، واعرف ما الذي يستهلك مساحتك.' }
    @{ k='net';    i='🌐'; t='Network and internet';  d='Diagnose and repair Wi-Fi, DNS and connection problems.'
       ta='الشبكة والإنترنت'; da='شخّص وأصلح مشاكل الواي فاي وDNS والاتصال.' }
    @{ k='clean';  i='🧹'; t='Cleanup and speed';     d='Free up space and find out what is slowing the PC down.'
       ta='التنظيف والسرعة'; da='حرّر مساحة واكتشف ما يبطئ الجهاز.' }
    @{ k='tweaks'; i='🎛'; t='Windows tweaks'; d='Customize Windows: classic right-click menu, taskbar layout, gaming tweaks and power plans. Community tweaks are marked, and every one has an undo.'
       ta='تعديلات ويندوز'; da='خصّص ويندوز: قائمة النقر الأيمن الكلاسيكية وشكل شريط المهام وتعديلات الألعاب وخطط الطاقة. تعديلات المجتمع معلَّمة، ولكل منها أداة تراجع.' }
    @{ k='upd';    i='🔄'; t='Windows Update';        d='Check, inspect and repair Windows Update.'
       ta='تحديثات ويندوز'; da='افحص تحديثات ويندوز وراجعها وأصلحها.' }
    @{ k='sec';    i='🛡'; t='Security and privacy';  d='Run a security checkup, scan for malware, review firewall and accounts, block programs, and protect your privacy.'
       ta='الأمان والخصوصية'; da='أجرِ فحصاً أمنياً، وافحص البرمجيات الخبيثة، وراجع الجدار الناري والحسابات، واحظر البرامج، وصُن خصوصيتك.' }
    @{ k='debloat'; i='🧼'; t='Debloat and privacy'; d='Remove preinstalled junk and switch off telemetry, ads, Recall and Copilot. Community scripts are marked and can be hidden. Every change has an undo.'
       ta='إزالة الحشو والخصوصية'; da='أزل التطبيقات المثبّتة مسبقاً وأوقف التتبع والإعلانات وRecall وCopilot. أدوات المجتمع معلَّمة ويمكن إخفاؤها. لكل تغيير أداة تراجع.' }
    @{ k='info';   i='📊'; t='System info and health'; d='See what hardware you have, how healthy it is and what went wrong recently.'
       ta='معلومات النظام وصحته'; da='اعرف عتاد جهازك ومدى سلامته وما الذي تعطّل مؤخراً.' }
    @{ k='tools';  i='🧰'; t='Windows tools';         d='Shortcuts to the built-in admin tools, so you do not have to hunt for them.'
       ta='أدوات ويندوز'; da='اختصارات لأدوات الإدارة المدمجة حتى لا تضطر للبحث عنها.' }
    @{ k='settings'; i='⚙'; t='Settings shortcuts'; d='Shortcuts straight to the Windows Settings pages you use most.'
       ta='اختصارات الإعدادات'; da='اختصارات مباشرة إلى صفحات إعدادات ويندوز الأكثر استخداماً.' }
    @{ k='ctrl'; i='🎚'; t='Services and control'; d='Control services and programs, and manage your PATH.'
       ta='الخدمات والتحكم'; da='تحكم في الخدمات والبرامج، وأدر متغير PATH.' }
    @{ k='files';  i='📁'; t='Files and folders';     d='Sort and tidy folders, find duplicates and old files, rename in bulk, zip, and back up (even on a schedule).'
       ta='الملفات والمجلدات'; da='رتّب المجلدات وأزل الفوضى، وابحث عن المكرر والقديم، وأعد التسمية بالجملة، واضغط، وانسخ احتياطياً (حتى بجدولة تلقائية).' }
    @{ k='prod';   i='🚀'; t='Productivity';          d='Open your workspace in one click, jot notes, set timers, and reach everyday tools faster.'
       ta='الإنتاجية'; da='افتح مساحة عملك بنقرة واحدة، ودوّن ملاحظات، واضبط مؤقتات، وصل إلى أدواتك اليومية أسرع.' }
    @{ k='power';  i='🔌'; t='Power and session';     d='Shut down, restart, sleep or lock. Most of these close your apps, so save your work first.'
       ta='الطاقة والجلسة'; da='أغلق الجهاز أو أعد تشغيله أو ضعه في السكون أو اقفله. أغلبها يغلق تطبيقاتك، فاحفظ عملك أولاً.' }
    @{ k='apps';   i='📦'; t='Apps (winget)';         d='Update and install apps with the Windows package manager.'
       ta='التطبيقات (winget)'; da='حدّث التطبيقات وثبّتها بمدير حزم ويندوز.' }
    @{ k='custom'; i='✨'; t='My commands';           d='Commands you added yourself. Use "Add my own command" in the left bar.'
       ta='أوامري'; da='الأوامر التي أضفتها بنفسك. استخدم «أضف أمري الخاص» في الشريط الجانبي.' }
)

function Load-Config {
    if (Test-Path $script:CfgPath) {
        try {
            $c = Get-Content $script:CfgPath -Raw | ConvertFrom-Json
            $script:Favs   = @($c.favs   | Where-Object { $_ })
            $script:Custom = @($c.custom | Where-Object { $_ })
            if ($c.lang -and (Get-LocaleCodes) -contains $c.lang) { $script:Lang = $c.lang }
            Load-LocalePack $script:Lang
            if ($null -ne $c.showCommunity) { $script:ShowCommunity = [bool]$c.showCommunity }
            if ($null -ne $c.restorePoint) { $script:RestorePoint = [bool]$c.restorePoint }
        } catch { }
    }
}
function Save-Config {
    try {
        if (-not (Test-Path $script:CfgDir)) { New-Item $script:CfgDir -ItemType Directory -Force | Out-Null }
        @{ favs = @($script:Favs); custom = @($script:Custom); lang = $script:Lang; showCommunity = $script:ShowCommunity; restorePoint = $script:RestorePoint } | ConvertTo-Json -Depth 5 | Set-Content -Path $script:CfgPath -Encoding UTF8
    } catch { }
}

# ------------------------------------------------------------------
# 4. The catalog of tools
#    T <category> <name> <what it does> <command> <mode> <risk> <time> <note> [-Ask 'key|Question|default'] [-Quick]
#    mode: cmd / ps (live output here)  window (own console window)  launch (opens an app)
#    risk: safe / caution / danger.   <<key>> in a command is replaced by the answer.
# ------------------------------------------------------------------
$script:Catalog = New-Object System.Collections.ArrayList
function T {
    param([Parameter(Position=0)][string]$Cat, [Parameter(Position=1)][string]$Name, [Parameter(Position=2)][string]$Desc,
          [Parameter(Position=3)][string]$Cmd, [Parameter(Position=4)][string]$Mode = 'cmd', [Parameter(Position=5)][string]$Risk = 'safe',
          [Parameter(Position=6)][string]$Time = '', [Parameter(Position=7)][string]$Note = '', [string[]]$Ask, [switch]$Quick, [switch]$Community, [string]$Src = '', [string]$Undo = '')
    [void]$script:Catalog.Add([pscustomobject]@{
        Id = $Cat + '/' + ($Name -replace '[^A-Za-z0-9]', ''); Cat = $Cat; Name = $Name; Desc = $Desc; Cmd = $Cmd; Mode = $Mode
        Risk = $Risk; Time = $Time; Note = $Note; Ask = $Ask; Quick = [bool]$Quick; Custom = $false; Community = [bool]$Community; Src = $Src; Undo = $Undo })
}

# ---- Windows repair ----
T repair 'Full Windows repair' 'Repairs Windows in two steps: first the Windows image, then every protected system file. The best first move when Windows crashes, apps misbehave or features stop working.' 'DISM /Online /Cleanup-Image /RestoreHealth && sfc /scannow' window caution '15-45 min' 'Works best with internet access. Keep the PC plugged in and do not shut it down while it runs.' -Quick
T repair 'Scan and repair system files (SFC)' 'Checks every protected Windows file and replaces damaged ones with a clean copy.' 'sfc /scannow' window caution '5-15 min'
T repair 'Verify system files only (SFC)' 'Checks protected files for damage but changes nothing. Good for a quick health check.' 'sfc /verifyonly' window safe '5-15 min'
T repair 'Quick image check (DISM)' 'Fast check of whether Windows has already flagged its component store as damaged.' 'DISM /Online /Cleanup-Image /CheckHealth' cmd safe 'under 1 min'
T repair 'Deep image scan (DISM)' 'Thoroughly scans the Windows component store for damage without fixing anything.' 'DISM /Online /Cleanup-Image /ScanHealth' cmd safe '5-10 min'
T repair 'Repair Windows image (DISM)' 'Downloads clean copies of damaged components from Windows Update and repairs the image. Run this when SFC cannot fix everything.' 'DISM /Online /Cleanup-Image /RestoreHealth' cmd caution '10-30 min' 'Needs an internet connection.'
T repair 'Analyze component store' 'Shows how large the WinSxS folder really is and whether a cleanup is worthwhile.' 'DISM /Online /Cleanup-Image /AnalyzeComponentStore' cmd safe '1-2 min'
T repair 'Clean up old Windows components' 'Removes outdated versions of Windows components left behind by updates, to free disk space.' 'DISM /Online /Cleanup-Image /StartComponentCleanup' cmd caution '5-20 min'
T repair 'Deep component cleanup (ResetBase)' 'Like the cleanup above, but removes every superseded component for maximum space savings.' 'DISM /Online /Cleanup-Image /StartComponentCleanup /ResetBase' cmd danger '10-30 min' 'After this you can no longer uninstall updates that are already installed. Only use it when you really need the space.'
T repair 'Create a restore point' 'Saves a snapshot of your Windows settings so you can roll back if a change goes wrong. Make one before anything risky.' 'Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue; Checkpoint-Computer -Description "Cmdchest restore point" -RestorePointType MODIFY_SETTINGS; "Restore point created."' ps safe '1 min' 'Windows normally allows one restore point per 24 hours. System Protection must be turned on.' -Quick
T repair 'Fix printer problems' 'Clears the stuck print queue and restarts the Print Spooler. Fixes jobs that never print or that block every other document.' 'Stop-Service Spooler -Force; Remove-Item "$env:SystemRoot\System32\spool\PRINTERS\*" -Force -ErrorAction SilentlyContinue; Start-Service Spooler; "Print queue cleared and Print Spooler restarted."' ps caution '' 'All documents waiting to print are cancelled.' -Quick
T repair 'Fix no sound' 'Restarts the Windows Audio service. Fixes sound that stops working or a speaker icon with a red cross.' 'Restart-Service Audiosrv -Force; "Windows Audio restarted."' ps safe '' 'Playing audio stops for a moment.' -Quick
T repair 'Open System Restore' 'Roll Windows back to an earlier restore point, if you have one from before the problem started.' 'rstrui.exe' launch safe
T repair 'List restore points' 'Shows the restore points and shadow copies that exist on this PC.' 'vssadmin list shadows' cmd safe
T repair 'Recovery environment status' 'Shows whether the Windows Recovery Environment (the blue repair menu) is enabled.' 'reagentc /info' cmd safe
T repair 'Show boot configuration' 'Lists the boot entries Windows uses to start. Useful when troubleshooting startup problems.' 'bcdedit /enum' cmd safe
T repair 'Back up boot configuration' 'Saves a copy of the boot configuration to your Desktop, so you can restore it if boot settings are damaged.' 'bcdedit /export "%USERPROFILE%\Desktop\bcd-backup"' cmd safe '' 'Creates a file called bcd-backup on your Desktop.'

# ---- Disks and storage ----
T disk 'Free space on all drives' 'Shows used and free space for every drive.' 'Get-PSDrive -PSProvider FileSystem | Select-Object Name, @{n="Used GB";e={[math]::Round($_.Used/1GB,1)}}, @{n="Free GB";e={[math]::Round($_.Free/1GB,1)}} | Format-Table -AutoSize | Out-String -Width 220' ps safe
T disk 'Disk health status' 'Asks each physical disk how it feels (Healthy, Warning, Unhealthy). Check this if your PC freezes or files go missing.' 'Get-PhysicalDisk | Select-Object FriendlyName, MediaType, HealthStatus, OperationalStatus, @{n="Size GB";e={[math]::Round($_.Size/1GB)}} | Format-Table -AutoSize | Out-String -Width 220' ps safe
T disk 'Scan drive for errors (read-only)' 'Checks a drive for file-system errors while Windows keeps running. Nothing is changed.' 'chkdsk <<drive>>: /scan' cmd safe '2-15 min' '' -Ask 'drive|Which drive letter? (for example C)|C'
T disk 'Fix drive errors' 'Finds and repairs file-system errors on a drive. If the drive is in use, Windows offers to do it at the next restart.' 'chkdsk <<drive>>: /f' window caution '5-30 min' 'Answer Y when asked to schedule the check for the next restart.' -Ask 'drive|Which drive letter? (for example C)|C'
T disk 'Deep scan for bad sectors' 'Looks for physically damaged areas on the disk and tries to recover readable data.' 'chkdsk <<drive>>: /r' window danger '1-several hours' 'Can run for hours and stress a failing drive. If you suspect the drive is dying, back up your files first.' -Ask 'drive|Which drive letter? (for example C)|C'
T disk 'Optimize drive (TRIM / defrag)' 'Runs the right optimization for your drive type: TRIM for SSDs, defragmentation for hard disks.' 'defrag <<drive>>: /O' cmd caution '1-30 min' '' -Ask 'drive|Which drive letter? (for example C)|C'
T disk 'Find the largest files in a folder' 'Lists the 20 biggest files in a folder, so you can see what is using your space.' 'Get-ChildItem "<<folder>>" -Recurse -File -ErrorAction SilentlyContinue | Sort-Object Length -Descending | Select-Object -First 20 @{n="MB";e={[math]::Round($_.Length/1MB,1)}}, FullName | Format-Table -AutoSize -Wrap | Out-String -Width 250' ps safe '1-5 min' '' -Ask 'folder|Which folder should I search?|C:\Users'
T disk 'Open Disk Cleanup' 'The classic Windows tool for deleting temp files, thumbnails, old updates and more.' 'cleanmgr' launch safe
T disk 'Open Disk Management' 'Create, shrink, format or rename partitions.' 'diskmgmt.msc' launch safe
T disk 'Open Storage settings' 'Windows 10/11 storage overview with Storage Sense for automatic cleaning.' 'ms-settings:storagesense' launch safe

# ---- Network ----
T net 'Fix internet problems' 'Clears the DNS cache and resets the Winsock, TCP/IP and proxy settings. Fixes most "connected but no internet" problems.' 'ipconfig /flushdns & netsh winsock reset & netsh int ip reset & netsh winhttp reset proxy' cmd caution '1 min' 'Restart the PC afterwards. Custom IP addresses or proxy settings you set manually are reset.' -Quick
T net 'Show network configuration' 'Shows your IP address, gateway, DNS servers and MAC address for every adapter.' 'ipconfig /all' cmd safe
T net 'Show my public IP address' 'Asks a web service which public IP address your internet connection uses.' '[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; "Your public IP address: " + (Invoke-RestMethod -Uri https://api.ipify.org -TimeoutSec 10)' ps safe '' 'Contacts api.ipify.org.'
T net 'Clear DNS cache' 'Forgets stored website addresses so Windows looks them up fresh. Helps when a site will not load or points to the wrong place.' 'ipconfig /flushdns' cmd safe
T net 'Release and renew IP address' 'Gives your IP address back to the router and asks for a new one.' 'ipconfig /release & ipconfig /renew' cmd caution '' 'Your connection drops for a few seconds.'
T net 'Reset Winsock and TCP/IP' 'Resets the core Windows network stack to its defaults. Use when the internet fails after malware or VPN software.' 'netsh winsock reset & netsh int ip reset' cmd caution '' 'Restart the PC afterwards. Manually set IP addresses are reset.'
T net 'Reset proxy settings' 'Removes a leftover system proxy that can block internet access.' 'netsh winhttp reset proxy' cmd caution
T net 'Test connection (ping)' 'Sends a few test packets to a server and shows whether it answers and how fast.' 'ping <<host>>' cmd safe '' '' -Ask 'host|Which address or website?|8.8.8.8'
T net 'Trace route' 'Shows every hop between you and a server. Helps find where a connection slows down or stops.' 'tracert -d <<host>>' cmd safe '1-2 min' '' -Ask 'host|Which address or website?|google.com'
T net 'Look up a DNS name' 'Checks which IP address a website name resolves to.' 'nslookup <<host>>' cmd safe '' '' -Ask 'host|Which website?|google.com'
T net 'Active connections' 'Lists open network connections and which program (process ID) owns each one.' 'netstat -ano' cmd safe
T net 'Saved Wi-Fi networks' 'Lists every Wi-Fi network this PC has connected to before.' 'netsh wlan show profiles' cmd safe
T net 'Show a saved Wi-Fi password' 'Reveals the stored password of a Wi-Fi network you have used.' 'netsh wlan show profile name="<<ssid>>" key=clear | findstr /i /c:"SSID name" /c:"Authentication" /c:"Key Content"' cmd safe '' 'The password appears in plain text, so make sure nobody is looking.' -Ask 'ssid|Wi-Fi network name (exactly as listed)|'
T net 'Open network settings' 'Windows network and internet settings.' 'ms-settings:network' launch safe
T net 'Open network adapters' 'The classic list of adapters, where you can disable and re-enable one.' 'ncpa.cpl' launch safe

# ---- Cleanup and speed ----
T clean 'Clear temporary files' 'Deletes temp files from your user profile and Windows. Files that are in use are skipped.' '$before = (Get-PSDrive C).Free; foreach ($d in $env:TEMP, "$env:SystemRoot\Temp") { Get-ChildItem $d -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue }; $after = (Get-PSDrive C).Free; "Done. Freed about {0:N0} MB." -f (($after - $before) / 1MB)' ps caution '1-3 min' 'Close your apps first so fewer files are locked.' -Quick
T clean 'Empty Recycle Bin' 'Permanently deletes everything in the Recycle Bin on all drives.' 'Clear-RecycleBin -Force -ErrorAction SilentlyContinue; "Recycle Bin emptied."' ps caution '' 'Deleted files cannot be recovered afterwards.'
T clean 'Restart Explorer' 'Restarts the taskbar and desktop. Fixes a frozen taskbar, Start menu or desktop without rebooting.' 'Stop-Process -Name explorer -Force; Start-Sleep 3; if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }; "Explorer restarted."' ps safe '' 'The screen flickers for a moment.' -Quick
T clean 'Set up Disk Cleanup profile' 'Opens Disk Cleanup so you can tick what should be cleaned. Your choice is saved as profile 1.' 'cleanmgr /sageset:1' launch safe
T clean 'Run saved Disk Cleanup profile' 'Runs the cleanup you chose in "Set up Disk Cleanup profile", with no questions asked.' 'cleanmgr /sagerun:1' window caution '2-15 min' 'Run the setup tool above first.'
T clean 'Apps using the most memory' 'Lists the 10 programs using the most RAM right now.' 'Get-Process | Sort-Object WorkingSet -Descending | Select-Object -First 10 Name, Id, @{n="RAM MB";e={[math]::Round($_.WorkingSet/1MB)}} | Format-Table -AutoSize | Out-String -Width 220' ps safe
T clean 'Apps using the most CPU' 'Lists the 10 programs that have used the most processor time.' 'Get-Process | Sort-Object CPU -Descending | Select-Object -First 10 Name, Id, @{n="CPU seconds";e={[math]::Round($_.CPU)}} | Format-Table -AutoSize | Out-String -Width 220' ps safe
T clean 'Programs that start with Windows' 'Lists apps that launch at startup. Fewer startup apps means faster boots.' 'Get-CimInstance Win32_StartupCommand | Select-Object Name, Command, Location | Format-Table -AutoSize -Wrap | Out-String -Width 250' ps safe
T clean 'Manage startup apps' 'Windows settings page where you switch startup apps on or off.' 'ms-settings:startupapps' launch safe
T clean 'Turn hibernation off' 'Deletes the hibernation file, freeing several GB. Also turns off Fast Startup.' 'powercfg /h off' cmd caution '' 'You lose hibernate and Fast Startup until you turn it back on.'
T clean 'Turn hibernation on' 'Brings back hibernate and Fast Startup.' 'powercfg /h on' cmd caution
T clean 'Power plan: High performance' 'Switches to the plan that keeps the CPU fast. Uses more power on laptops.' 'powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' cmd caution '' 'Some newer laptops do not offer this plan.'
T clean 'Power plan: Balanced' 'Switches back to the default plan that balances speed and battery.' 'powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e' cmd caution

# ---- Windows Update ----
T upd 'Fix Windows Update' 'Stops the update services, renames the update cache folders so Windows rebuilds them, then restarts the services. Fixes stuck or failing updates.' 'foreach ($s in "wuauserv","bits","cryptsvc") { Stop-Service $s -Force -ErrorAction SilentlyContinue }; $t = Get-Date -Format yyyyMMddHHmmss; Rename-Item "$env:SystemRoot\SoftwareDistribution" "SoftwareDistribution.old$t" -ErrorAction SilentlyContinue; Rename-Item "$env:SystemRoot\System32\catroot2" "catroot2.old$t" -ErrorAction SilentlyContinue; foreach ($s in "cryptsvc","bits","wuauserv") { Start-Service $s }; "Update cache reset. Restart the PC, then check for updates."' ps caution '1 min' 'Update history may look empty afterwards. Restart before you check for updates again.' -Quick
T upd 'Open Windows Update' 'The normal Windows Update page.' 'ms-settings:windowsupdate' launch safe
T upd 'Start an update scan' 'Asks Windows to look for new updates right now.' 'UsoClient StartScan' cmd safe '' 'This command is undocumented and does nothing on some Windows builds.'
T upd 'Installed updates' 'Lists the 15 most recently installed updates.' 'Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 15 HotFixID, Description, InstalledOn | Format-Table -AutoSize | Out-String -Width 220' ps safe
T upd 'Recent update errors' 'Shows the last 20 events from the Windows Update log, which usually reveal why an update failed.' 'wevtutil qe Microsoft-Windows-WindowsUpdateClient/Operational /c:20 /rd:true /f:text' cmd safe
T upd 'Update service status' 'Checks whether the Windows Update service is running.' 'sc query wuauserv' cmd safe

# ---- Security ----
T sec 'Update virus definitions' 'Downloads the latest Microsoft Defender signatures.' 'Update-MpSignature; "Definitions updated."' ps safe '1 min'
T sec 'Quick virus scan' 'Scans the places malware usually hides. Takes a few minutes.' 'Start-MpScan -ScanType QuickScan; "Quick scan finished."' ps safe '5-15 min'
T sec 'Full virus scan' 'Scans every file on every drive with Microsoft Defender.' 'Start-MpScan -ScanType FullScan; "Full scan finished."' ps safe '30 min - hours' 'The PC may feel slower while it scans.'
T sec 'Defender status' 'Shows whether protection is on and when it was last updated and scanned.' 'Get-MpComputerStatus | Select-Object AntivirusEnabled, RealTimeProtectionEnabled, AntivirusSignatureLastUpdated, QuickScanEndTime, FullScanEndTime | Format-List | Out-String -Width 220' ps safe
T sec 'Threats found so far' 'Lists threats Defender detected in the past.' '$t = Get-MpThreatDetection; if ($t) { $t | Select-Object InitialDetectionTime, ThreatID, Resources | Format-List | Out-String -Width 220 } else { "No threats have been detected." }' ps safe
T sec 'Firewall status' 'Shows whether the Windows Firewall is on for each network type.' 'netsh advfirewall show allprofiles state' cmd safe
T sec 'Reset firewall to defaults' 'Deletes every custom firewall rule and restores the factory settings.' 'netsh advfirewall reset' cmd danger '' 'Rules created by apps, games or servers are lost, and they may stop working until you allow them again.'
T sec 'Disk encryption (BitLocker)' 'Shows which drives are encrypted.' 'manage-bde -status' cmd safe
T sec 'Windows activation' 'Shows whether Windows is activated.' 'cscript //nologo %windir%\system32\slmgr.vbs /xpr' cmd safe
T sec 'User accounts' 'Lists the local user accounts on this PC.' 'net user' cmd safe
T sec 'Who is an administrator' 'Lists the accounts with administrator rights. Anything you do not recognise deserves a closer look.' 'net localgroup administrators' cmd safe
T sec 'Programs listening on the network' 'Lists open ports waiting for incoming connections and the program behind each one.' 'Get-NetTCPConnection -State Listen | Sort-Object LocalPort | Select-Object LocalAddress, LocalPort, @{n="Program";e={(Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue).ProcessName}} | Format-Table -AutoSize | Out-String -Width 200' ps safe
T sec 'Open Windows Security' 'The Windows Security app with virus protection, firewall and device security.' 'windowsdefender:' launch safe

# ---- System info and health ----
T info 'PC summary' 'Windows version, processor, memory, graphics card and how long the PC has been running.' '$os = Get-CimInstance Win32_OperatingSystem; "Windows:  $($os.Caption) (build $($os.BuildNumber))"; "Processor: $((Get-CimInstance Win32_Processor).Name)"; "Memory:    {0:N1} GB" -f ($os.TotalVisibleMemorySize / 1MB); "Graphics:  $((Get-CimInstance Win32_VideoController).Name -join ", ")"; "BIOS:      $((Get-CimInstance Win32_BIOS).SMBIOSBIOSVersion)"; "Uptime:    " + ((Get-Date) - $os.LastBootUpTime).ToString("d\.hh\:mm\:ss") + " (days.hours:minutes:seconds)"' ps safe
T info 'Full system report' 'Detailed Windows and hardware report (install date, patches, network cards and more).' 'systeminfo' cmd safe '20 sec'
T info 'Battery health report' 'Creates a battery report on your Desktop and opens it. Compare design capacity with full-charge capacity to see wear.' 'powercfg /batteryreport /output "%USERPROFILE%\Desktop\battery-report.html" && start "" "%USERPROFILE%\Desktop\battery-report.html"' cmd safe '' 'Laptops and tablets only.'
T info 'Energy efficiency report' 'Watches the PC for 60 seconds and writes a report about power problems to your Desktop.' 'powercfg /energy /output "%USERPROFILE%\Desktop\energy-report.html"' cmd safe '1 min' 'Leave the PC idle while it runs.'
T info 'What keeps the PC awake' 'Lists apps and drivers that stop the PC from going to sleep.' 'powercfg /requests' cmd safe
T info 'What woke the PC up' 'Shows what woke the PC from sleep last time.' 'powercfg /lastwake' cmd safe
T info 'Devices with problems' 'Lists hardware that Windows reports as not working properly.' '$d = Get-PnpDevice -PresentOnly | Where-Object { $_.Status -ne "OK" }; if ($d) { $d | Select-Object Status, Class, FriendlyName | Format-Table -AutoSize | Out-String -Width 220 } else { "All devices report OK." }' ps safe
T info 'Installed drivers' 'Lists every driver loaded on this PC.' 'driverquery /fo table' cmd safe
T info 'Recent critical errors' 'Shows the last 20 critical and error events from the System log.' 'wevtutil qe System "/q:*[System[(Level=1 or Level=2)]]" /c:20 /rd:true /f:text' cmd safe
T info 'Installed programs' 'Lists the desktop programs installed on this PC.' 'Get-ItemProperty "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*","HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue | Where-Object DisplayName | Select-Object DisplayName, DisplayVersion, Publisher | Sort-Object DisplayName | Format-Table -AutoSize | Out-String -Width 250' ps safe
T info 'Reliability Monitor' 'A timeline of crashes and failures, great for finding out when a problem started.' 'perfmon /rel' launch safe
T info 'Memory test (RAM)' 'Restarts the PC and tests your memory for errors.' 'mdsched.exe' launch caution '20-40 min' 'Windows asks whether to restart now or later.'
T info 'System Information' 'The classic detailed hardware and software overview.' 'msinfo32' launch safe
T info 'DirectX / graphics diagnostics' 'Shows graphics drivers and DirectX details.' 'dxdiag' launch safe

# ---- Windows tools ----
T tools 'Task Manager' 'See running apps, CPU, memory and disk use, and end stuck programs.' 'taskmgr' launch safe
T tools 'Services' 'Start, stop and configure background services.' 'services.msc' launch safe
T tools 'Device Manager' 'Update, disable or roll back drivers.' 'devmgmt.msc' launch safe
T tools 'Event Viewer' 'The detailed log of everything that happens on the PC.' 'eventvwr.msc' launch safe
T tools 'Task Scheduler' 'See and edit tasks that run automatically.' 'taskschd.msc' launch safe
T tools 'Computer Management' 'Disks, users, services and shared folders in one place.' 'compmgmt.msc' launch safe
T tools 'Installed apps' 'Uninstall or change programs.' 'appwiz.cpl' launch safe
T tools 'Windows features' 'Turn optional Windows features like Hyper-V or .NET on and off.' 'optionalfeatures' launch safe
T tools 'Environment variables' 'Edit PATH and other environment variables.' 'rundll32 sysdm.cpl,EditEnvironmentVariables' launch caution
T tools 'Startup folder' 'Programs placed in this folder start with your Windows sign-in.' 'shell:startup' launch safe
T tools 'Power options' 'Sleep, screen and power button settings.' 'control powercfg.cpl' launch safe
T tools 'System properties' 'Computer name, remote access and performance settings.' 'sysdm.cpl' launch safe
T tools 'Group Policy Editor' 'Advanced Windows policies. Not available on Windows Home.' 'gpedit.msc' launch caution '' 'Wrong policies can lock features or settings.'
T tools 'Registry Editor' 'Windows low-level settings database.' 'regedit' launch danger '' 'Wrong changes can stop Windows from working. Export a key before you change it.'

# ---- Power and session ----
T power 'Cancel scheduled shutdown' 'Stops a shutdown or restart that is counting down.' 'shutdown /a' cmd safe
T power 'Shut down after a delay' 'Shuts the PC down after the number of seconds you choose. Cancel it with the tool above.' 'shutdown /s /t <<seconds>>' cmd caution '' 'Save your work. Apps are closed when the timer ends.' -Ask 'seconds|Shut down in how many seconds? (3600 = 1 hour)|3600'
T power 'Lock the PC' 'Locks the screen right away.' 'rundll32.exe user32.dll,LockWorkStation' launch safe
T power 'Sign out' 'Signs out of Windows and closes your apps.' 'logoff' cmd caution '' 'Unsaved work is lost.'
T power 'Sleep' 'Puts the PC to sleep.' 'rundll32.exe powrprof.dll,SetSuspendState 0,1,0' launch caution
T power 'Restart now' 'Restarts the PC immediately.' 'shutdown /r /t 0' cmd caution '' 'Unsaved work is lost.'
T power 'Shut down now' 'Shuts the PC down immediately.' 'shutdown /s /t 0' cmd caution '' 'Unsaved work is lost.'
T power 'Restart into recovery options' 'Restarts into the blue menu with Safe Mode, Startup Repair and System Restore.' 'shutdown /r /o /f /t 0' cmd caution '' 'Forces apps to close. Unsaved work is lost.'
T power 'Restart into BIOS / UEFI' 'Restarts straight into the firmware settings, on PCs that support it.' 'shutdown /r /fw /t 0' cmd caution '' 'Unsaved work is lost.'

# ---- Apps (winget) ----
T apps 'Check for app updates' 'Lists installed apps that have a newer version available.' 'winget upgrade' ps safe '' 'Needs the Windows Package Manager (winget).'
T apps 'Update all apps' 'Updates every app that winget knows about, silently, without asking.' 'winget upgrade --all --silent --accept-package-agreements --accept-source-agreements --include-unknown' ps caution '5-30 min' 'Apps that are open may be closed or skipped.'
T apps 'List installed apps' 'Shows every app winget can see on this PC.' 'winget list' ps safe
T apps 'Search for an app' 'Searches the winget catalog by name.' 'winget search "<<name>>"' ps safe '' '' -Ask 'name|What app are you looking for?|'
T apps 'Install an app' 'Installs an app from the winget catalog by its ID (find the ID with the search tool above).' 'winget install --id <<id>> -e --accept-package-agreements --accept-source-agreements' ps caution '1-10 min' '' -Ask 'id|App ID (for example 7zip.7zip)|'

# ---- Files and backup ----
T files 'Back up Documents' 'Copies your Documents folder to another place, such as an external drive. Existing files are not deleted.' 'robocopy "%USERPROFILE%\Documents" "<<dest>>" /E /Z /R:2 /W:2 /NP' cmd caution '' 'A result code under 8 means the backup worked.' -Ask 'dest|Back up to which folder?|D:\Backup\Documents'
T files 'Mirror a folder' 'Makes the destination an exact copy of the source and DELETES anything in the destination that is not in the source.' 'robocopy "<<src>>" "<<dest>>" /MIR /FFT /R:3 /W:5 /MT:8 /NP' cmd danger '' 'Wrong folders here can erase data. Double check the destination.' -Ask 'src|Source folder|', 'dest|Destination folder|'
T files 'Sort Downloads into folders' 'Moves files in your Downloads folder into Images, Documents, Videos, Music, Archives and Installers.' '$d = "$env:USERPROFILE\Downloads"; $map = @{ Images = "jpg","jpeg","png","gif","bmp","webp","svg"; Documents = "pdf","doc","docx","xls","xlsx","ppt","pptx","txt","csv"; Videos = "mp4","mkv","avi","mov"; Music = "mp3","wav","flac"; Archives = "zip","rar","7z","iso"; Installers = "exe","msi" }; $n = 0; Get-ChildItem $d -File | ForEach-Object { $e = $_.Extension.TrimStart(".").ToLower(); foreach ($k in $map.Keys) { if ($map[$k] -contains $e) { $t = Join-Path $d $k; New-Item $t -ItemType Directory -Force | Out-Null; Move-Item $_.FullName $t -ErrorAction SilentlyContinue; $n++; break } } }; "Moved $n files."' ps caution '' 'Files move, nothing is deleted. Files with other extensions stay where they are.'
T files 'Check a file hash (SHA-256)' 'Calculates a file fingerprint, to confirm a download is genuine.' 'certutil -hashfile "<<file>>" SHA256' cmd safe '' '' -Ask 'file|Full path of the file|'
T files 'Open the Downloads folder' 'Opens your Downloads folder.' 'shell:Downloads' launch safe


# ================== NEW IN v2 ==================
$docs = "$env:USERPROFILE\Documents"; $dl = "$env:USERPROFILE\Downloads"

# ---- Disks: one more ----
$c_subSize = @'
$f = "<<folder>>"
Get-ChildItem -LiteralPath $f -Directory -ErrorAction SilentlyContinue | ForEach-Object { $s = (Get-ChildItem -LiteralPath $_.FullName -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum; [pscustomobject]@{ Folder = $_.Name; 'Size GB' = [math]::Round($s / 1GB, 2) } } | Sort-Object 'Size GB' -Descending | Format-Table -AutoSize | Out-String -Width 200
'@
T disk 'Size of each subfolder' 'Shows how much space every subfolder takes, biggest first. The fastest way to find what is filling a drive.' $c_subSize ps safe '1-10 min' '' -Ask "folder|Which folder should I measure?|C:\Users"

# ---- Files and folders: sorting ----
$c_sortType = @'
$f = "<<folder>>"
if (-not (Test-Path -LiteralPath $f)) { "Folder not found: $f"; exit 1 }
$map = [ordered]@{ Images='jpg','jpeg','png','gif','bmp','webp','svg','heic'; Documents='pdf','doc','docx','xls','xlsx','ppt','pptx','txt','csv','odt','rtf'; Videos='mp4','mkv','avi','mov','wmv'; Music='mp3','wav','flac','m4a','aac'; Archives='zip','rar','7z','tar','gz','iso'; Installers='exe','msi'; Code='py','js','html','css','json','ps1','bat','cmd' }
$n = 0
Get-ChildItem -LiteralPath $f -File | ForEach-Object {
  $e = $_.Extension.TrimStart('.').ToLower()
  foreach ($k in $map.Keys) { if ($map[$k] -contains $e) {
    $t = Join-Path $f $k; New-Item $t -ItemType Directory -Force | Out-Null
    try { Move-Item -LiteralPath $_.FullName -Destination $t -ErrorAction Stop; "Moved: $($_.Name) -> $k"; $n++ } catch { "Skipped (same name exists): $($_.Name)" }
    break } }
}
"Done. Moved $n files."
'@
T files 'Sort a folder by file type' 'Moves the files of any folder into Images, Documents, Videos, Music, Archives, Installers and Code subfolders. Files of other types stay where they are.' $c_sortType ps caution '' 'Only files directly inside the folder are moved. Nothing is deleted.' -Ask "folder|Which folder should I sort?|$dl" -Quick

$c_sortDate = @'
$f = "<<folder>>"
if (-not (Test-Path -LiteralPath $f)) { "Folder not found: $f"; exit 1 }
$n = 0
Get-ChildItem -LiteralPath $f -File | ForEach-Object {
  $t = Join-Path $f $_.LastWriteTime.ToString('yyyy-MM'); New-Item $t -ItemType Directory -Force | Out-Null
  try { Move-Item -LiteralPath $_.FullName -Destination $t -ErrorAction Stop; $n++ } catch { "Skipped: $($_.Name)" }
}
"Done. Moved $n files into year-month folders such as 2026-10."
'@
T files 'Sort files into folders by month' 'Groups the files of a folder into subfolders named by the month they were last changed, like 2026-10. Great for photos and screenshots.' $c_sortDate ps caution '' 'Only files directly inside the folder are moved. Nothing is deleted.' -Ask "folder|Which folder should I sort?|$dl"

$c_archive = @'
$f = "<<folder>>"; $days = [int]<<days>>
if (-not (Test-Path -LiteralPath $f)) { "Folder not found: $f"; exit 1 }
$cut = (Get-Date).AddDays(-$days); $n = 0
Get-ChildItem -LiteralPath $f -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cut } | ForEach-Object {
  $t = Join-Path $f ('Archive\' + $_.LastWriteTime.Year); New-Item $t -ItemType Directory -Force | Out-Null
  try { Move-Item -LiteralPath $_.FullName -Destination $t -ErrorAction Stop; $n++ } catch { "Skipped: $($_.Name)" }
}
"Done. Moved $n files older than $days days into $f\Archive"
'@
T files 'Archive old files' 'Moves files you have not touched for a number of days into an Archive subfolder, sorted by year. Keeps a busy folder tidy.' $c_archive ps caution '' 'Nothing is deleted. You can move the files back at any time.' -Ask "folder|Which folder should I tidy?|$dl", 'days|Move files older than how many days?|90'

# ---- Files and folders: finding ----
$c_dupScan = @'
$f = "<<folder>>"
if (-not (Test-Path -LiteralPath $f)) { "Folder not found: $f"; exit 1 }
"Scanning $f - this can take a while for big folders..."
$files = Get-ChildItem -LiteralPath $f -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -gt 0 }
$cand = $files | Group-Object Length | Where-Object Count -gt 1 | ForEach-Object { $_.Group }
$groups = @($cand | Get-FileHash -Algorithm SHA256 -ErrorAction SilentlyContinue | Group-Object Hash | Where-Object Count -gt 1)
if ($groups.Count -eq 0) { "No duplicate files found."; exit 0 }
'@
$c_dupFind = $c_dupScan + "`n" + @'
$wasted = 0
foreach ($g in $groups) { $size = (Get-Item -LiteralPath $g.Group[0].Path).Length; $wasted += $size * ($g.Count - 1); ""; "{0} identical copies, {1:N1} MB each:" -f $g.Count, ($size / 1MB); $g.Group | ForEach-Object { "   " + $_.Path } }
""
"Space wasted by duplicates: {0:N1} MB in {1} groups." -f ($wasted / 1MB), $groups.Count
'@
T files 'Find duplicate files' 'Finds files that are exactly the same, even if their names differ, and shows how much space they waste. Nothing is changed.' $c_dupFind ps safe '1-15 min' '' -Ask "folder|Which folder should I scan?|$docs" -Quick

$c_dupMove = $c_dupScan + "`n" + @'
$dest = Join-Path $f '_Duplicates'; New-Item $dest -ItemType Directory -Force | Out-Null; $moved = 0
foreach ($g in $groups) { $g.Group | Select-Object -Skip 1 | ForEach-Object { $nm = $g.Name.Substring(0, 8) + '_' + (Split-Path $_.Path -Leaf); try { Move-Item -LiteralPath $_.Path -Destination (Join-Path $dest $nm) -ErrorAction Stop; $moved++ } catch { "Skipped: $($_.Path)" } } }
"Kept one copy of each file and moved $moved duplicates to $dest. Check them, then delete that folder if you agree."
'@
T files 'Move duplicate files aside' 'Keeps one copy of every duplicate and moves the extra copies into a _Duplicates subfolder, so you can review them before deleting anything.' $c_dupMove ps caution '1-15 min' 'Nothing is deleted. The extra copies end up in _Duplicates.' -Ask "folder|Which folder should I clean?|$docs"

$c_findName = @'
$r = Get-ChildItem -LiteralPath "<<folder>>" -Recurse -File -Filter ("*" + "<<pattern>>" + "*") -ErrorAction SilentlyContinue | Select-Object -First 100 @{n="MB";e={[math]::Round($_.Length/1MB,2)}}, LastWriteTime, FullName
if ($r) { $r | Format-Table -AutoSize -Wrap | Out-String -Width 250 } else { "Nothing found." }
'@
T files 'Find files by name' 'Searches a folder and everything inside it for file names that contain your text. Shows the first 100 matches.' $c_findName ps safe '' '' -Ask "folder|Where should I look?|C:\Users", 'pattern|Part of the file name|'

$c_findOld = @'
$days = [int]<<days>>; $cut = (Get-Date).AddDays(-$days)
$r = Get-ChildItem -LiteralPath "<<folder>>" -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cut } | Sort-Object LastWriteTime | Select-Object -First 200 @{n="MB";e={[math]::Round($_.Length/1MB,2)}}, LastWriteTime, FullName
if ($r) { $r | Format-Table -AutoSize -Wrap | Out-String -Width 250 } else { "No files older than $days days." }
'@
T files 'Find files not used for a long time' 'Lists files that have not been changed for a number of days, oldest first. Useful before a cleanup.' $c_findOld ps safe '1-5 min' '' -Ask "folder|Which folder should I check?|$dl", 'days|Not changed for how many days?|180'

$c_count = @'
Get-ChildItem -LiteralPath "<<folder>>" -Recurse -File -ErrorAction SilentlyContinue | Group-Object { if ($_.Extension) { $_.Extension.ToLower() } else { '(none)' } } | Select-Object @{n="Type";e={$_.Name}}, Count, @{n="Total MB";e={[math]::Round(($_.Group | Measure-Object Length -Sum).Sum / 1MB, 1)}} | Sort-Object "Total MB" -Descending | Format-Table -AutoSize | Out-String -Width 200
'@
T files 'Count files by type' 'Shows how many files of each type a folder holds and how much space each type uses.' $c_count ps safe '' '' -Ask "folder|Which folder should I count?|$docs"

# ---- Files and folders: renaming and organizing ----
$c_prefix = @'
$f = "<<folder>>"; $p = "<<prefix>>"; $n = 0
Get-ChildItem -LiteralPath $f -File | ForEach-Object { try { Rename-Item -LiteralPath $_.FullName -NewName ($p + $_.Name) -ErrorAction Stop; $n++ } catch { "Skipped: $($_.Name)" } }
"Renamed $n files."
'@
T files 'Add a prefix to file names' 'Puts the same text in front of the name of every file in a folder, for example 2026_ or Invoice_.' $c_prefix ps caution '' 'Only files directly inside the folder are renamed.' -Ask "folder|Which folder?|$docs", 'prefix|Text to add at the start of each name|'

$c_replace = @'
$f = "<<folder>>"; $a = "<<find>>"; $b = "<<replace>>"; $n = 0
Get-ChildItem -LiteralPath $f -File | Where-Object { $_.Name.Contains($a) } | ForEach-Object { try { Rename-Item -LiteralPath $_.FullName -NewName $_.Name.Replace($a, $b) -ErrorAction Stop; $n++ } catch { "Skipped: $($_.Name)" } }
"Renamed $n files."
'@
T files 'Replace text in file names' 'Finds a piece of text in the names of all files in a folder and swaps it for something else. Leave the replacement empty to remove the text.' $c_replace ps caution '' 'The search is case-sensitive. Only files directly inside the folder are renamed.' -Ask "folder|Which folder?|$docs", 'find|Text to find in the names|', 'replace|Replace it with (leave empty to remove)|'

T files 'Create a dated folder' 'Creates a folder named with today''s date, like 2026-10-04, and opens it. A handy habit for daily work.' 'Set-Location $env:USERPROFILE; $p = Join-Path "<<folder>>" (Get-Date -Format yyyy-MM-dd); New-Item $p -ItemType Directory -Force | Out-Null; "Created: $p"; Start-Process explorer.exe $p' ps safe '' '' -Ask "folder|Where should it be created?|$docs"

T files 'Create several folders at once' 'Creates many folders in one go from a list of names separated by commas.' '$base = "<<folder>>"; "<<names>>" -split "," | ForEach-Object { $_.Trim() } | Where-Object { $_ } | ForEach-Object { $p = Join-Path $base $_; New-Item $p -ItemType Directory -Force | Out-Null; "Created: $p" }' ps safe '' '' -Ask "folder|Create them inside which folder?|$docs", 'names|Folder names, separated by commas|Invoices,Contracts,Photos,Archive'

$c_remEmpty = @'
$f = "<<folder>>"; $n = 0
Get-ChildItem -LiteralPath $f -Recurse -Directory -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending | ForEach-Object { if (-not (Get-ChildItem -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue)) { Remove-Item -LiteralPath $_.FullName -Force; "Removed: $($_.FullName)"; $n++ } }
"Done. Removed $n empty folders."
'@
T files 'Remove empty folders' 'Deletes every folder that has nothing inside it, anywhere under the folder you choose.' $c_remEmpty ps caution '' 'Only empty folders are deleted. Files are never touched.' -Ask "folder|Which folder should I clean?|$docs"

# ---- Files and folders: reports, zip, backup ----
$c_tree = @'
$f = "<<folder>>"; $out = Join-Path $env:USERPROFILE "Desktop\folder-tree.txt"
Get-ChildItem -LiteralPath $f -Recurse -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring($f.TrimEnd('\').Length) + $(if ($_.PSIsContainer) { '\' } else { '' }) } | Set-Content $out -Encoding UTF8
"Saved the list to $out"
'@
T files 'Export a folder tree to a text file' 'Writes the list of every file and subfolder to folder-tree.txt on your Desktop.' $c_tree ps safe '' '' -Ask "folder|Which folder?|$docs"

T files 'Zip a folder' 'Compresses a folder into a .zip file with the date in its name and saves it on your Desktop.' '$f = "<<folder>>"; $out = Join-Path $env:USERPROFILE ("Desktop\" + (Split-Path $f -Leaf) + "-" + (Get-Date -Format yyyyMMdd-HHmm) + ".zip"); Compress-Archive -LiteralPath $f -DestinationPath $out -CompressionLevel Optimal; "Created: $out"' ps safe '1-10 min' '' -Ask "folder|Which folder should I zip?|$docs"

T files 'Unzip a file' 'Extracts a .zip file into a folder of your choice.' 'Expand-Archive -LiteralPath "<<zip>>" -DestinationPath "<<dest>>" -Force; "Extracted to <<dest>>"' ps safe '' 'Files with the same name in the destination are overwritten.' -Ask 'zip|Full path of the .zip file|', "dest|Extract to which folder?|$env:USERPROFILE\Desktop\Extracted"

T files 'Back up a folder with today''s date' 'Copies a folder into a new dated subfolder of your backup location, so every backup is kept separately.' '$s = "<<src>>"; $d = Join-Path "<<dest>>" ((Split-Path $s -Leaf) + "_" + (Get-Date -Format yyyy-MM-dd_HHmm)); robocopy $s $d /E /Z /R:2 /W:2 /NP; if ($LASTEXITCODE -lt 8) { "Backup finished: $d" } else { "Backup finished with errors. Exit code $LASTEXITCODE" }' ps caution '' 'Uses extra disk space for every backup you make.' -Ask "src|Folder to back up|$docs", 'dest|Back up into which folder?|D:\Backups'

T files 'Schedule a daily backup' 'Creates a Windows task that copies a folder to your backup location every day at the time you choose. Runs even when you are not signed in.' 'schtasks /create /tn "Cmdchest Daily Backup" /tr "robocopy \"<<src>>\" \"<<dest>>\" /E /R:2 /W:2 /NP" /sc daily /st <<time>> /ru SYSTEM /f' cmd caution '' 'Existing files in the backup are updated, never deleted. Make sure the backup drive is connected at that time.' -Ask "src|Folder to back up|$docs", 'dest|Back up into which folder?|D:\Backups\Documents', 'time|At what time? (24-hour, like 21:30)|21:00'
T files 'Show the scheduled backup' 'Shows the daily backup task, including when it runs next and whether the last run worked.' 'schtasks /query /tn "Cmdchest Daily Backup" /fo list' cmd safe
T files 'Remove the scheduled backup' 'Deletes the daily backup task. Your backed-up files stay where they are.' 'schtasks /delete /tn "Cmdchest Daily Backup" /f' cmd caution

# ---- Files and folders: Explorer view ----
T files 'Show file extensions and hidden files' 'Makes Explorer show real file endings like .pdf or .exe and hidden files. Helps you spot fake files such as invoice.pdf.exe.' '$k = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Set-ItemProperty $k HideFileExt 0; Set-ItemProperty $k Hidden 1; Stop-Process -Name explorer -Force; Start-Sleep 3; if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }; "File extensions and hidden files are now visible."' ps caution '' 'The taskbar flickers for a moment.'
T files 'Hide hidden files again' 'Goes back to Explorer''s default and hides system and hidden files. File extensions stay visible.' '$k = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Set-ItemProperty $k Hidden 2; Stop-Process -Name explorer -Force; Start-Sleep 3; if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }; "Hidden files are hidden again."' ps caution '' 'The taskbar flickers for a moment.'

# ---- Productivity ----
$c_ws = @'
"<<items>>" -split ';' | ForEach-Object { $i = $_.Trim(); if ($i) { try { Start-Process $i -ErrorAction Stop; "Opened: $i" } catch { "Could not open: $i" } } }
'@
T prod 'Open my workspace' 'Opens all the apps, folders and websites you list, in one go. Save it as a .bat file to start your workday with a double-click.' $c_ws ps safe '' 'Separate the items with a semicolon. Websites need the full address, like https://example.com' -Ask 'items|Apps, folders or websites, separated by ;|notepad;calc;https://www.google.com' -Quick
T prod 'Add a quick note' 'Adds one line with the date and time to Quick-Notes.txt on your Desktop.' '$f = Join-Path $env:USERPROFILE "Desktop\Quick-Notes.txt"; Add-Content -Path $f -Value ("[" + (Get-Date -Format "yyyy-MM-dd HH:mm") + "] <<note>>") -Encoding UTF8; "Note added to $f"' ps safe '' '' -Ask 'note|Your note|'
T prod 'Open my quick notes' 'Opens the Quick-Notes.txt file from your Desktop.' 'notepad "%USERPROFILE%\Desktop\Quick-Notes.txt"' launch safe
T prod 'Remind me in a few minutes' 'Starts a quiet timer and shows a message box when the time is up. You can keep using Cmdchest meanwhile.' 'powershell -NoProfile -WindowStyle Hidden -Command "Start-Sleep -Seconds (60*<<minutes>>); Add-Type -AssemblyName PresentationFramework; [void][System.Windows.MessageBox]::Show(''Your timer has finished.'',''Cmdchest reminder'')"' launch safe '' '' -Ask 'minutes|Remind me in how many minutes?|25'
T prod 'Keep the PC awake' 'Stops the screen from locking and the PC from sleeping for a set time, for example during a long download or presentation. Close the window to stop it.' 'powershell -NoProfile -Command "Add-Type -AssemblyName System.Windows.Forms; $end=(Get-Date).AddMinutes(<<minutes>>); while((Get-Date) -lt $end){[System.Windows.Forms.SendKeys]::SendWait(''{F15}''); Start-Sleep 50}; Write-Host Done"' window safe '' 'Runs in its own window. Close that window to let the PC sleep again.' -Ask 'minutes|Keep the PC awake for how many minutes?|60'
T prod 'Copy the current date and time' 'Copies the date and time, like 2026-10-04 14:30, to the clipboard so you can paste it anywhere.' '$t = Get-Date -Format "yyyy-MM-dd HH:mm"; Set-Clipboard $t; "Copied to the clipboard: $t"' ps safe
T prod 'Switch Windows to dark mode' 'Turns on the dark theme for Windows and apps. Easier on the eyes at night.' '$k = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"; Set-ItemProperty $k AppsUseLightTheme 0; Set-ItemProperty $k SystemUsesLightTheme 0; "Dark mode is on."' ps caution
T prod 'Switch Windows to light mode' 'Turns the light theme back on for Windows and apps.' '$k = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"; Set-ItemProperty $k AppsUseLightTheme 1; Set-ItemProperty $k SystemUsesLightTheme 1; "Light mode is on."' ps caution
T prod 'Snipping Tool' 'Take a screenshot of an area, a window or the whole screen.' 'snippingtool' launch safe
T prod 'Calculator' 'Opens the Windows calculator.' 'calc' launch safe
T prod 'Notepad' 'Opens a blank text file for quick notes.' 'notepad' launch safe
T prod 'Clipboard history settings' 'Turn on clipboard history, then press Windows + V to paste anything you copied recently.' 'ms-settings:clipboard' launch safe
T prod 'All Windows settings in one folder' 'Opens the hidden "God Mode" folder that lists every Windows setting in one searchable place.' 'explorer shell:::{ED7BA470-8E54-465E-825C-99712043E01C}' launch safe
T prod 'Open Documents' 'Opens your Documents folder.' 'shell:Personal' launch safe
T prod 'Open Desktop' 'Opens your Desktop folder.' 'shell:Desktop' launch safe
T prod 'Open the Temp folder' 'Opens the folder where programs keep temporary files.' 'explorer "%TEMP%"' launch safe

# ---- Security and privacy ----
$c_audit = @'
function Chk($ok, $label, $detail) { $m = if ($ok) { "[ OK ]" } else { "[ !! ]" }; "$m $label : $detail" }
$d = Get-MpComputerStatus -ErrorAction SilentlyContinue
if ($d) {
  Chk $d.RealTimeProtectionEnabled "Virus protection (real-time)" $(if ($d.RealTimeProtectionEnabled) { "on" } else { "OFF - turn it on in Windows Security" })
  $age = ((Get-Date) - $d.AntivirusSignatureLastUpdated).Days
  Chk ($age -le 7) "Virus definitions" "$age day(s) old"
} else { Chk $false "Virus protection" "Windows Defender is not reporting (another antivirus may be active)" }
foreach ($p in (Get-NetFirewallProfile)) { Chk ([bool]$p.Enabled) ("Firewall - " + $p.Name) $(if ($p.Enabled) { "on" } else { "OFF" }) }
$uac = (Get-ItemProperty "HKLM:\Software\Microsoft\Windows\CurrentVersion\Policies\System" -ErrorAction SilentlyContinue).EnableLUA
Chk ($uac -eq 1) "User Account Control" $(if ($uac -eq 1) { "on" } else { "OFF" })
$rdp = (Get-ItemProperty "HKLM:\System\CurrentControlSet\Control\Terminal Server" -ErrorAction SilentlyContinue).fDenyTSConnections
Chk ($rdp -eq 1) "Remote Desktop" $(if ($rdp -eq 1) { "off" } else { "ON - turn it off if you do not use it" })
$g = Get-LocalUser -Name Guest -ErrorAction SilentlyContinue
if ($g) { Chk (-not $g.Enabled) "Guest account" $(if ($g.Enabled) { "ENABLED" } else { "disabled" }) }
$smb = Get-WindowsOptionalFeature -Online -FeatureName SMB1Protocol -ErrorAction SilentlyContinue
if ($smb) { Chk ($smb.State -ne "Enabled") "Old SMBv1 file sharing" $smb.State }
$bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction SilentlyContinue
if ($bl) { Chk ($bl.ProtectionStatus -eq "On") "Drive encryption (BitLocker)" $bl.ProtectionStatus }
$hf = Get-HotFix -ErrorAction SilentlyContinue | Where-Object InstalledOn | Sort-Object InstalledOn -Descending | Select-Object -First 1
if ($hf) { $days = ((Get-Date) - $hf.InstalledOn).Days; Chk ($days -le 45) "Latest Windows update" "$days day(s) ago" }
""
"Administrators: " + ((Get-LocalGroupMember -Group Administrators -ErrorAction SilentlyContinue).Name -join ", ")
"[ OK ] = fine     [ !! ] = worth a look"
'@
T sec 'Security checkup' 'Checks the most important protections in one go: virus protection, firewall, UAC, Remote Desktop, Guest account, encryption and update age. Each line is marked OK or worth a look.' $c_audit ps safe '' 'Only reads settings. Nothing is changed.' -Quick
T sec 'Scheduled tasks to review' 'Lists automatic tasks that do not come from Microsoft. Malware often hides here, so anything you do not recognise deserves a look.' 'Get-ScheduledTask | Where-Object { $_.TaskPath -notlike "\Microsoft\*" -and $_.State -ne "Disabled" } | Select-Object TaskName, TaskPath, State | Format-Table -AutoSize | Out-String -Width 200' ps safe
T sec 'Recent failed sign-ins' 'Shows the last 20 times someone typed a wrong password on this PC, with the account name and where it came from.' 'try { Get-WinEvent -FilterHashtable @{LogName="Security"; Id=4625} -MaxEvents 20 -ErrorAction Stop | Select-Object TimeCreated, @{n="Account";e={$_.Properties[5].Value}}, @{n="From";e={$_.Properties[19].Value}} | Format-Table -AutoSize | Out-String -Width 200 } catch { "No failed sign-in attempts found." }' ps safe
T sec 'Defender exclusions' 'Shows folders, file types and programs that Windows Defender is told to ignore. Malware sometimes adds itself here.' '$p = Get-MpPreference; "Excluded folders and files:"; $p.ExclusionPath; ""; "Excluded file types:"; $p.ExclusionExtension; ""; "Excluded programs:"; $p.ExclusionProcess; ""; "Anything you do not recognise deserves a closer look."' ps safe
T sec 'Turn on virus protection' 'Switches Windows Defender real-time protection back on.' 'Set-MpPreference -DisableRealtimeMonitoring $false; "Real-time protection is on."' ps caution '' 'Does nothing if another antivirus or a company policy manages protection.'
T sec 'Turn on the firewall' 'Turns the Windows Firewall on for all network types.' 'netsh advfirewall set allprofiles state on' cmd caution
T sec 'Scan a file or folder for viruses' 'Asks Windows Defender to scan one file or folder, for example a download you are not sure about.' 'Start-MpScan -ScanType CustomScan -ScanPath "<<path>>"; "Scan finished. Open Threats found so far to see the result."' ps safe '1-30 min' '' -Ask 'path|Full path of the file or folder|'
T sec 'Check a file''s digital signature' 'Shows whether a program is signed by a known publisher and was not changed after signing.' 'Get-AuthenticodeSignature -FilePath "<<file>>" | Format-List Status, StatusMessage, @{n="Signed by";e={$_.SignerCertificate.Subject}} | Out-String -Width 200' ps safe '' 'Status Valid means the signature is intact. NotSigned is common for small tools and is not proof of danger.' -Ask 'file|Full path of the file|'
T sec 'Block a program from the internet' 'Adds a firewall rule that stops one program from sending data out.' 'netsh advfirewall firewall add rule name="Cmdchest Block" dir=out action=block program="<<file>>" enable=yes profile=any' cmd caution '' 'The program may stop working properly if it needs the internet.' -Ask 'file|Full path of the program (.exe)|'
T sec 'List programs I blocked' 'Shows the programs blocked with the tool above.' 'netsh advfirewall firewall show rule name="Cmdchest Block" | findstr /i /c:"Rule Name" /c:"Program" /c:"Action"' cmd safe
T sec 'Unblock all programs I blocked' 'Removes every firewall block created with Cmdchest.' 'netsh advfirewall firewall delete rule name="Cmdchest Block"' cmd caution
T sec 'Turn off Remote Desktop' 'Stops other computers from connecting to this PC with Remote Desktop. Safer if you never use it.' 'reg add "HKLM\SYSTEM\CurrentControlSet\Control\Terminal Server" /v fDenyTSConnections /t REG_DWORD /d 1 /f' cmd caution
$c_pw = @'
$n = [int]<<length>>; if ($n -lt 8) { $n = 8 }
$chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%&*?'
$rng = [Security.Cryptography.RandomNumberGenerator]::Create()
$pw = -join (1..$n | ForEach-Object { $b = New-Object byte[] 4; $rng.GetBytes($b); $chars[[BitConverter]::ToUInt32($b, 0) % $chars.Length] })
Set-Clipboard $pw
"Your new password (also copied to the clipboard):"
$pw
'@
T sec 'Generate a strong password' 'Creates a random password that is hard to guess and copies it to the clipboard. Confusing characters like 0 and O are left out.' $c_pw ps safe '' 'Paste it into your password manager right away. It is not saved anywhere.' -Ask 'length|How many characters? (at least 8)|16'
T sec 'Clear the clipboard' 'Erases whatever you last copied, such as a password.' 'Set-Clipboard -Value $null; "Clipboard cleared."' ps safe
T sec 'Clear the recent files list' 'Removes the list of recently opened files that Windows keeps for your account.' 'Remove-Item "$env:APPDATA\Microsoft\Windows\Recent\*" -Recurse -Force -ErrorAction SilentlyContinue; "Recent files list cleared."' ps caution
T sec 'Wipe free space on a drive' 'Overwrites the empty space of a drive so that files you deleted earlier can no longer be recovered. Your normal files are not touched.' 'cipher /w:<<drive>>:\' window caution 'hours' 'Takes a long time on big drives and slows the PC meanwhile. After this, deleted files cannot be recovered.' -Ask 'drive|Which drive letter? (for example C)|C'


# ================== NEW IN v3 ==================
# Helpers that build registry commands (the text runs later in a child PowerShell)
function RegSet([string]$p, [string]$n, $v, [string]$t = 'DWord') { "if (-not (Test-Path '$p')) { New-Item -Path '$p' -Force | Out-Null }; Set-ItemProperty -Path '$p' -Name '$n' -Value $v -Type $t -Force" }
function RegDel([string]$p, [string]$n) { "Remove-ItemProperty -Path '$p' -Name '$n' -ErrorAction SilentlyContinue" }
function J($a) { ($a -join "`n") }
$ex = 'Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue; Start-Sleep 2; if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }'
$adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
$pers = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
$cdm = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'

# =====================================================================
# DEBLOAT AND PRIVACY  (community tools are flagged with -Community; undo tools are never hidden)
# =====================================================================
T debloat 'List preinstalled apps' 'Lists the Store apps installed for your account, with their exact names. Use it before removing anything.' 'Get-AppxPackage | Where-Object { -not $_.IsFramework -and -not $_.NonRemovable } | Sort-Object Name | Select-Object Name, Version | Format-Table -AutoSize | Out-String -Width 200' ps safe

$c_promo = @'
$names = '*CandyCrush*','*BubbleWitch*','*FarmVille*','*MarchofEmpires*','SpotifyAB.SpotifyMusic','Disney.*','*Netflix*','*Facebook*','*Instagram*','*TikTok*','*Twitter*','*LinkedIn*','*AmazonPrimeVideo*','*Hulu*','*Duolingo*','*Flipboard*','*PicsArt*'
$n = 0
foreach ($p in $names) { foreach ($a in @(Get-AppxPackage -Name $p -ErrorAction SilentlyContinue)) { try { Remove-AppxPackage -Package $a.PackageFullName -ErrorAction Stop; "Removed: $($a.Name)"; $n++ } catch { "Could not remove: $($a.Name)" } } }
"Done. Removed $n promotional apps."
'@
T debloat 'Remove promo and sponsored apps' 'Removes games, social and streaming apps that Windows installs as ads (Candy Crush, TikTok, Facebook, Netflix and similar) for your account.' $c_promo ps caution '1-3 min' 'Only your own account is changed. You can get any of them back from the Microsoft Store.' -Community -Src 'Win11Debloat' -Undo 'Reinstall built-in apps'

$c_extras = @'
$names = 'Microsoft.BingNews','Microsoft.BingWeather','Microsoft.BingFinance','Microsoft.BingSports','Microsoft.GetHelp','Microsoft.Getstarted','Microsoft.MicrosoftOfficeHub','Microsoft.MicrosoftSolitaireCollection','Microsoft.People','Microsoft.PowerAutomateDesktop','Microsoft.WindowsFeedbackHub','Microsoft.WindowsMaps','Microsoft.SkypeApp','Microsoft.MixedReality.Portal','Microsoft.Microsoft3DViewer','Microsoft.Print3D','Microsoft.549981C3F5F10','Clipchamp.Clipchamp','MicrosoftTeams','MSTeams'
$n = 0
foreach ($p in $names) { foreach ($a in @(Get-AppxPackage -Name $p -ErrorAction SilentlyContinue)) { try { Remove-AppxPackage -Package $a.PackageFullName -ErrorAction Stop; "Removed: $($a.Name)"; $n++ } catch { "Could not remove: $($a.Name)" } } }
"Done. Removed $n apps. Photos, Calculator, Notepad, Paint, the Store and Xbox are kept."
'@
T debloat 'Remove rarely used Microsoft apps' 'Removes Microsoft apps most people never open: News, Weather, Tips, Office hub, Solitaire, Feedback Hub, Maps, Skype, 3D tools, Clipchamp and Teams (personal).' $c_extras ps caution '1-3 min' 'Only your own account is changed. Photos, Calculator, Notepad, Paint, the Store and Xbox are kept.' -Community -Src 'Win11Debloat' -Undo 'Reinstall built-in apps'

$c_oneApp = @'
$m = @(Get-AppxPackage -Name "*<<name>>*" -ErrorAction SilentlyContinue)
if ($m.Count -eq 0) { "No installed app matches that name. Run List preinstalled apps to see the exact names."; exit 0 }
foreach ($a in $m) { try { Remove-AppxPackage -Package $a.PackageFullName -ErrorAction Stop; "Removed: $($a.Name)" } catch { "Could not remove: $($a.Name) - $($_.Exception.Message)" } }
'@
T debloat 'Remove one app by name' 'Removes every installed Store app whose name contains your text, for example Weather or Clipchamp.' $c_oneApp ps caution '' 'Check the name with List preinstalled apps first. A short text can match more than one app.' -Ask 'name|Part of the app name (for example Clipchamp)|' -Community -Src 'Win11Debloat' -Undo 'Reinstall built-in apps'

T debloat 'Reinstall built-in apps' 'Re-registers the Windows apps for every user. Brings back removed apps and often fixes a broken Start menu, Settings or Store.' 'Get-AppxPackage -AllUsers | ForEach-Object { try { Add-AppxPackage -DisableDevelopmentMode -Register "$($_.InstallLocation)\AppXManifest.xml" -ErrorAction Stop } catch { } }; "Built-in apps were re-registered. Apps that were fully removed may need the Microsoft Store."' ps caution '3-10 min' 'Red error text is normal here. Some packages simply cannot be registered again.'

$c_od = @'
Get-Process OneDrive -ErrorAction SilentlyContinue | Stop-Process -Force
$s = "$env:SystemRoot\SysWOW64\OneDriveSetup.exe"; if (-not (Test-Path $s)) { $s = "$env:SystemRoot\System32\OneDriveSetup.exe" }
if (Test-Path $s) { Start-Process $s -ArgumentList '/uninstall' -Wait; "OneDrive was uninstalled. Files already in your OneDrive folder stay on this PC." } else { "OneDrive setup was not found. It may already be removed." }
'@
T debloat 'Uninstall OneDrive' 'Removes the OneDrive app. Files that are already downloaded in your OneDrive folder stay on this PC.' $c_od ps danger '1-2 min' 'Files that exist only in the cloud are NOT on this PC. Make sure everything has finished syncing and is available offline first.' -Community -Src 'Community tip' -Undo 'Install OneDrive again'
T debloat 'Install OneDrive again' 'Installs the current OneDrive from the Windows package manager.' 'winget install --id Microsoft.OneDrive -e --accept-package-agreements --accept-source-agreements' ps caution '2-5 min' 'Needs the Windows Package Manager (winget) and internet.'

# ---- telemetry ----
$c_tel = J @(
 'foreach ($s in "DiagTrack","dmwappushservice") { Stop-Service $s -Force -ErrorAction SilentlyContinue; Set-Service $s -StartupType Disabled -ErrorAction SilentlyContinue; "Service $s disabled." }'
 (RegSet 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 0)
 'foreach ($t in @("\Microsoft\Windows\Application Experience\|Microsoft Compatibility Appraiser", "\Microsoft\Windows\Application Experience\|ProgramDataUpdater", "\Microsoft\Windows\Customer Experience Improvement Program\|Consolidator", "\Microsoft\Windows\Customer Experience Improvement Program\|UsbCeip")) { $p = $t.Split("|"); Disable-ScheduledTask -TaskPath $p[0] -TaskName $p[1] -ErrorAction SilentlyContinue | Out-Null }'
 '"Telemetry services, policy and data-collection tasks are turned down. Windows still sends the minimum required data."')
T debloat 'Turn down telemetry' 'Stops the Connected User Experiences (DiagTrack) service, lowers the diagnostic data policy and disables Microsoft data-collection scheduled tasks.' $c_tel ps caution '' 'Windows Home and Pro always keep a minimum of required diagnostic data. This cannot remove it completely.' -Community -Src 'Win11Debloat' -Undo 'Restore telemetry defaults'
$c_telU = J @(
 'Set-Service DiagTrack -StartupType Automatic -ErrorAction SilentlyContinue; Start-Service DiagTrack -ErrorAction SilentlyContinue'
 'Set-Service dmwappushservice -StartupType Manual -ErrorAction SilentlyContinue'
 (RegDel 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry')
 'foreach ($t in @("\Microsoft\Windows\Application Experience\|Microsoft Compatibility Appraiser", "\Microsoft\Windows\Application Experience\|ProgramDataUpdater", "\Microsoft\Windows\Customer Experience Improvement Program\|Consolidator", "\Microsoft\Windows\Customer Experience Improvement Program\|UsbCeip")) { $p = $t.Split("|"); Enable-ScheduledTask -TaskPath $p[0] -TaskName $p[1] -ErrorAction SilentlyContinue | Out-Null }'
 '"Telemetry services and tasks are back to their defaults."')
T debloat 'Restore telemetry defaults' 'Reverses Turn down telemetry: services, policy and scheduled tasks go back to Windows defaults.' $c_telU ps caution

# ---- ads and suggestions ----
$c_ads = J @(
 '$k = "' + $cdm + '"; ' + 'foreach ($n in "SystemPaneSuggestionsEnabled","SoftLandingEnabled","SubscribedContent-338387Enabled","SubscribedContent-338388Enabled","SubscribedContent-338389Enabled","SubscribedContent-338393Enabled","SubscribedContent-353694Enabled","SubscribedContent-353696Enabled","SubscribedContent-310093Enabled","SilentInstalledAppsEnabled","PreInstalledAppsEnabled","OemPreInstalledAppsEnabled","ContentDeliveryAllowed") { Set-ItemProperty -Path $k -Name $n -Value 0 -Type DWord -Force }'
 (RegSet 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0)
 '"Suggestions, tips, promoted apps and the advertising ID are turned off. Sign out and in to see every change."')
T debloat 'Turn off ads and suggestions' 'Stops promoted apps and suggestions in Start, Settings and the lock screen, silent app installs, and your advertising ID.' $c_ads ps caution '' 'Applies to your account. Sign out and back in to see all changes.' -Community -Src 'Win11Debloat' -Undo 'Restore ads and suggestions'
$c_adsU = J @(
 '$k = "' + $cdm + '"; ' + 'foreach ($n in "SystemPaneSuggestionsEnabled","SoftLandingEnabled","SubscribedContent-338387Enabled","SubscribedContent-338388Enabled","SubscribedContent-338389Enabled","SubscribedContent-338393Enabled","SubscribedContent-353694Enabled","SubscribedContent-353696Enabled","SubscribedContent-310093Enabled","SilentInstalledAppsEnabled","PreInstalledAppsEnabled","OemPreInstalledAppsEnabled","ContentDeliveryAllowed") { Set-ItemProperty -Path $k -Name $n -Value 1 -Type DWord -Force }'
 (RegSet 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 1)
 '"Suggestions and the advertising ID are back to the Windows defaults."')
T debloat 'Restore ads and suggestions' 'Reverses Turn off ads and suggestions.' $c_adsU ps caution

# ---- activity history ----
$ah = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'
$c_act = J @((RegSet $ah 'EnableActivityFeed' 0), (RegSet $ah 'PublishUserActivities' 0), (RegSet $ah 'UploadUserActivities' 0), '"Activity history is turned off."')
T debloat 'Turn off activity history' 'Stops Windows from recording and uploading the apps, files and sites you used (the Timeline and activity feed).' $c_act ps caution '' '' -Community -Src 'Win11Debloat' -Undo 'Restore activity history'
$c_actU = J @((RegDel $ah 'EnableActivityFeed'), (RegDel $ah 'PublishUserActivities'), (RegDel $ah 'UploadUserActivities'), '"Activity history policies were removed."')
T debloat 'Restore activity history' 'Reverses Turn off activity history.' $c_actU ps caution

# ---- Bing in Start ----
$c_bing = J @((RegSet 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1), (RegSet 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' 0), $ex, '"Start search now shows only results from your PC."')
T debloat 'Turn off Bing web results in Start' 'Keeps Start and Windows search local: no web results, no Bing suggestions.' $c_bing ps caution '' 'The taskbar flickers while Explorer restarts.' -Community -Src 'Win11Debloat' -Undo 'Restore Bing web results in Start'
$c_bingU = J @((RegDel 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions'), (RegSet 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' 1), $ex, '"Web results in Start search are back."')
T debloat 'Restore Bing web results in Start' 'Reverses Turn off Bing web results in Start.' $c_bingU ps caution

# ---- Recall ----
$wai = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'
$c_recall = J @((RegSet $wai 'DisableAIDataAnalysis' 1), 'dism.exe /Online /Disable-Feature /FeatureName:Recall /NoRestart', '"Recall is turned off. Restart Windows to finish."')
T debloat 'Turn off Windows Recall' 'Stops Windows Recall from saving snapshots of your screen: sets the policy and switches the Recall feature off.' $c_recall ps caution '1-2 min' 'Only exists on Windows 11 24H2 or newer. An error that Recall is unknown just means your PC does not have it.' -Community -Src 'Win11Debloat, WinUtil' -Undo 'Bring Windows Recall back'
$c_recallU = J @((RegDel $wai 'DisableAIDataAnalysis'), 'dism.exe /Online /Enable-Feature /FeatureName:Recall /NoRestart', '"Recall policy removed and the feature enabled again. Restart Windows to finish."')
T debloat 'Bring Windows Recall back' 'Reverses Turn off Windows Recall.' $c_recallU ps caution '1-2 min'

# ---- Copilot ----
$c_cop = J @((RegSet 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1), (RegSet 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot' 1), 'foreach ($a in @(Get-AppxPackage -Name "Microsoft.Copilot" -ErrorAction SilentlyContinue)) { Remove-AppxPackage -Package $a.PackageFullName -ErrorAction SilentlyContinue; "Removed: $($a.Name)" }', '"Copilot is turned off."')
T debloat 'Turn off Microsoft Copilot' 'Sets the policy that turns Copilot off and removes the Copilot app from your account.' $c_cop ps caution '' 'Microsoft changes how Copilot works from time to time, so on very new builds part of this may have no effect.' -Community -Src 'Win11Debloat' -Undo 'Bring Microsoft Copilot back'
$c_copU = J @((RegDel 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot'), (RegDel 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' 'TurnOffWindowsCopilot'), '"Copilot policies were removed. If the app is gone, install it again from the Microsoft Store."')
T debloat 'Bring Microsoft Copilot back' 'Reverses Turn off Microsoft Copilot. The app itself comes back from the Microsoft Store.' $c_copU ps caution

# ---- Widgets ----
$c_wid = J @((RegSet 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0), '"Widgets are turned off. Restart Windows to finish."')
T debloat 'Turn off Widgets' 'Turns off the Widgets panel and its news feed, which also stops its background processes.' $c_wid ps caution '' 'Restart Windows for the change to apply everywhere.' -Community -Src 'Win11Debloat' -Undo 'Turn Widgets back on'
T debloat 'Turn Widgets back on' 'Reverses Turn off Widgets.' (J @((RegDel 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests'), '"Widgets policy removed. Restart Windows to finish."')) ps caution

# ---- Game Bar ----
$c_gb = J @((RegSet 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0), (RegSet 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0), '"Game recording and the capture overlay are off."')
T debloat 'Turn off Game Bar recording' 'Turns off background game recording and the capture overlay. Can reduce stutter in some games.' $c_gb ps caution '' 'Your Xbox Game Bar shortcut (Windows + G) may stop working.' -Community -Src 'Community tip' -Undo 'Turn Game Bar recording back on'
T debloat 'Turn Game Bar recording back on' 'Reverses Turn off Game Bar recording.' (J @((RegSet 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 1), (RegSet 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 1), '"Game recording is back on."')) ps caution

# ---- Delivery Optimization ----
$do = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'
T debloat 'Stop sharing updates with other PCs' 'Turns off peer-to-peer update sharing (Delivery Optimization), so your PC no longer uploads Windows updates to strangers over your internet connection.' (J @((RegSet $do 'DODownloadMode' 0), '"Updates now download only from Microsoft."')) ps caution '' '' -Community -Src 'Community tip' -Undo 'Allow update sharing again'
T debloat 'Allow update sharing again' 'Reverses Stop sharing updates with other PCs.' (J @((RegDel $do 'DODownloadMode'), '"Update sharing policy removed."')) ps caution

# ---- bundle ----
$c_priv = J @($c_tel, $c_ads, $c_act, $c_bing, (RegSet $do 'DODownloadMode' 0), '"Privacy essentials applied."')
T debloat 'Privacy essentials (all in one)' 'Applies five privacy tweaks together: telemetry down, no ads and suggestions, no activity history, no Bing in Start, no update sharing.' $c_priv ps caution '1 min' 'Nothing is removed from Windows. Each tweak has its own undo, and Restore everything below reverses all five.' -Community -Src 'Win11Debloat' -Undo 'Restore privacy defaults'
$c_privU = J @($c_telU, $c_adsU, $c_actU, $c_bingU, (RegDel $do 'DODownloadMode'), '"Privacy defaults restored."')
T debloat 'Restore privacy defaults' 'Reverses Privacy essentials (all in one) in one go.' $c_privU ps caution '1 min'

# =====================================================================
# WINDOWS TWEAKS (customization, community)
# =====================================================================
T tweaks 'Classic right-click menu (Windows 11)' 'Shows the full old-style context menu straight away, with no extra "Show more options" click.' ('reg add "HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32" /f /ve | Out-Null; ' + $ex + '; "Classic right-click menu is on."') ps caution '' 'Windows 11 only. The taskbar flickers while Explorer restarts.' -Community -Src 'Win11Debloat' -Undo 'Modern right-click menu (Windows 11)'
T tweaks 'Modern right-click menu (Windows 11)' 'Reverses Classic right-click menu: back to the short Windows 11 menu.' ('reg delete "HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}" /f | Out-Null; ' + $ex + '; "Modern right-click menu is back."') ps caution
T tweaks 'Taskbar icons on the left' 'Moves the Start button and taskbar icons to the left edge, like Windows 10.' (J @((RegSet $adv 'TaskbarAl' 0), $ex, '"Taskbar icons are on the left."')) ps caution '' 'Windows 11 only.' -Community -Src 'Win11Debloat' -Undo 'Taskbar icons in the center'
T tweaks 'Taskbar icons in the center' 'Reverses Taskbar icons on the left.' (J @((RegSet $adv 'TaskbarAl' 1), $ex, '"Taskbar icons are centered."')) ps caution
T tweaks 'Clean up the taskbar' 'Hides the Search box and the Task View button to free taskbar space.' (J @((RegSet 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'SearchboxTaskbarMode' 0), (RegSet $adv 'ShowTaskViewButton' 0), $ex, '"Taskbar cleaned up."')) ps caution '' 'You can still search by pressing the Windows key and typing.' -Community -Src 'Community tip' -Undo 'Show Search and Task View again'
T tweaks 'Show Search and Task View again' 'Reverses Clean up the taskbar.' (J @((RegSet 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'SearchboxTaskbarMode' 2), (RegSet $adv 'ShowTaskViewButton' 1), $ex, '"Search box and Task View button are back."')) ps caution
T tweaks 'Explorer opens to This PC' 'Makes File Explorer start at This PC (your drives) instead of Home.' (J @((RegSet $adv 'LaunchTo' 1), '"Explorer will open to This PC."')) ps caution '' '' -Community -Src 'Community tip' -Undo 'Explorer opens to Home'
T tweaks 'Explorer opens to Home' 'Reverses Explorer opens to This PC.' (J @((RegSet $adv 'LaunchTo' 2), '"Explorer will open to Home."')) ps caution
T tweaks 'Turn off transparency effects' 'Turns off the see-through blur on Start, taskbar and windows. Slightly faster on weak graphics.' (J @((RegSet $pers 'EnableTransparency' 0), '"Transparency effects are off."')) ps caution '' '' -Community -Src 'Win11Debloat' -Undo 'Turn transparency effects back on'
T tweaks 'Turn transparency effects back on' 'Reverses Turn off transparency effects.' (J @((RegSet $pers 'EnableTransparency' 1), '"Transparency effects are on."')) ps caution
T tweaks 'Stop the Sticky Keys popup' 'Stops the "Sticky Keys" popup that appears when you press Shift five times, a common annoyance in games.' (J @((RegSet 'HKCU:\Control Panel\Accessibility\StickyKeys' 'Flags' '"506"' 'String'), (RegSet 'HKCU:\Control Panel\Accessibility\Keyboard Response' 'Flags' '"122"' 'String'), (RegSet 'HKCU:\Control Panel\Accessibility\ToggleKeys' 'Flags' '"58"' 'String'), '"Sticky, Filter and Toggle Keys shortcuts are off. Sign out and in to apply."')) ps caution '' 'Sign out and back in to apply.' -Community -Src 'Community tip' -Undo 'Restore the Sticky Keys shortcut'
T tweaks 'Restore the Sticky Keys shortcut' 'Reverses Stop the Sticky Keys popup.' (J @((RegSet 'HKCU:\Control Panel\Accessibility\StickyKeys' 'Flags' '"510"' 'String'), (RegSet 'HKCU:\Control Panel\Accessibility\Keyboard Response' 'Flags' '"126"' 'String'), (RegSet 'HKCU:\Control Panel\Accessibility\ToggleKeys' 'Flags' '"62"' 'String'), '"Shortcuts restored. Sign out and in to apply."')) ps caution
T tweaks 'Turn off mouse acceleration' 'Turns off "Enhance pointer precision" so the cursor moves the same distance no matter how fast you swipe. Popular for gaming and design.' (J @((RegSet 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '"0"' 'String'), (RegSet 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '"0"' 'String'), (RegSet 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '"0"' 'String'), '"Mouse acceleration is off. Sign out and in to apply."')) ps caution '' 'Sign out and back in to apply.' -Community -Src 'Community tip' -Undo 'Turn mouse acceleration back on'
T tweaks 'Turn mouse acceleration back on' 'Reverses Turn off mouse acceleration.' (J @((RegSet 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '"1"' 'String'), (RegSet 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '"6"' 'String'), (RegSet 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '"10"' 'String'), '"Mouse acceleration is on. Sign out and in to apply."')) ps caution
T tweaks 'Turn off Fast Startup' 'Makes Shut down a true shutdown. Fixes odd problems after shutting down, updates that never finish and dual-boot trouble.' (J @((RegSet 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 0), '"Fast Startup is off."')) ps caution '' 'Cold boots can be a few seconds slower.' -Community -Src 'Community tip' -Undo 'Turn Fast Startup back on'
T tweaks 'Turn Fast Startup back on' 'Reverses Turn off Fast Startup.' (J @((RegSet 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled' 1), '"Fast Startup is on."')) ps caution
T tweaks 'Allow very long file paths' 'Lifts the old 260-character path limit for apps that support it. Helpful for developers and deep folder trees.' (J @((RegSet 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'LongPathsEnabled' 1), '"Long paths are enabled. Restart apps to use them."')) ps caution '' 'Documented by Microsoft. Apps must opt in to benefit.' -Undo 'Go back to short file paths'
T tweaks 'Go back to short file paths' 'Reverses Allow very long file paths.' (J @((RegSet 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'LongPathsEnabled' 0), '"Long paths are disabled."')) ps caution
$c_ult = @'
$out = powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 2>&1 | Out-String
if ($out -match '([0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12})') { powercfg /setactive $Matches[1]; "Ultimate Performance plan is now active." } else { "Could not add the plan on this PC:"; $out }
'@
T tweaks 'Enable Ultimate Performance power plan' 'Adds the hidden Ultimate Performance plan and switches to it. It keeps the CPU at full speed and cuts micro-delays.' $c_ult ps caution '' 'Uses more power and heat. Not offered on some laptops. Go back with Power plan: Balanced.' -Community -Src 'WinUtil' -Undo 'Power plan: Balanced'

# =====================================================================
# SERVICES AND CONTROL
# =====================================================================
$svcQ = 'service|Service name (for example Spooler, wuauserv, bthserv)|Spooler'
T ctrl 'Restart a service' 'Stops and starts a Windows service. The classic fix for a feature that stopped working.' 'Restart-Service -Name "<<service>>" -Force -ErrorAction Stop; Get-Service "<<service>>" | Format-Table Name, Status, StartType -AutoSize | Out-String' ps caution '' 'Programs that depend on the service may pause for a moment.' -Ask $svcQ
T ctrl 'Stop a service' 'Stops a running Windows service until it is started again or the PC restarts.' 'Stop-Service -Name "<<service>>" -Force -ErrorAction Stop; Get-Service "<<service>>" | Format-Table Name, Status, StartType -AutoSize | Out-String' ps caution '' 'Stopping system services can break features. Use List running services to check names.' -Ask $svcQ
T ctrl 'Start a service' 'Starts a Windows service that is stopped.' 'Start-Service -Name "<<service>>" -ErrorAction Stop; Get-Service "<<service>>" | Format-Table Name, Status, StartType -AutoSize | Out-String' ps safe '' '' -Ask $svcQ
T ctrl 'Disable a service' 'Stops a service AND stops it from starting with Windows. Use this to keep something you never need from running.' 'Stop-Service -Name "<<service>>" -Force -ErrorAction SilentlyContinue; Set-Service -Name "<<service>>" -StartupType Disabled -ErrorAction Stop; Get-Service "<<service>>" | Format-Table Name, Status, StartType -AutoSize | Out-String' ps danger '' 'Disabling the wrong service can stop Windows features from working. Write down the name so you can set it back to Automatic in Services.' -Ask $svcQ
T ctrl 'List running services' 'Lists the services that are running right now.' 'Get-Service | Where-Object Status -eq "Running" | Sort-Object DisplayName | Select-Object Name, DisplayName | Format-Table -AutoSize | Out-String -Width 200' ps safe
T ctrl 'End a program by name' 'Forcefully closes every running copy of a program, for example one that is frozen.' 'taskkill /f /im <<exe>>' cmd caution '' 'Unsaved work in that program is lost.' -Ask 'exe|Program file name (for example notepad.exe)|'
T ctrl 'End programs that are not responding' 'Forcefully closes every program that Windows has marked as not responding.' 'taskkill /f /fi "status eq not responding"' cmd caution '' 'Unsaved work in those programs is lost.'
T ctrl 'Run a scheduled task now' 'Starts one of the Windows scheduled tasks immediately, for example your daily backup.' 'schtasks /run /tn "<<task>>"' cmd caution '' 'Use the exact task name from Task Scheduler.' -Ask 'task|Task name (for example Cmdchest Daily Backup)|'
T ctrl 'Show the PATH entries' 'Shows every folder in your PATH, one per line. Useful when a command is not found.' '$env:Path -split ";" | Where-Object { $_ }' ps safe
T ctrl 'Add a folder to my PATH' 'Adds a folder to the PATH of your account, so you can run its programs from any terminal window.' '$f = "<<folder>>"; $p = [Environment]::GetEnvironmentVariable("Path", "User"); if (($p -split ";") -contains $f) { "Already in PATH." } else { [Environment]::SetEnvironmentVariable("Path", ($p.TrimEnd(";") + ";" + $f), "User"); "Added. Open a new terminal window to use it." }' ps caution '' 'Only affects your account. Open a new terminal afterwards.' -Ask 'folder|Folder to add|C:\Tools'

# =====================================================================
# NETWORK additions
# =====================================================================
$dnsSet = { param($a, $b) 'foreach ($i in @(Get-NetAdapter | Where-Object Status -eq "Up")) { Set-DnsClientServerAddress -InterfaceIndex $i.ifIndex -ServerAddresses ("' + $a + '","' + $b + '"); "DNS set for $($i.Name)" }; Clear-DnsClientCache' }
T net 'Use Cloudflare DNS (1.1.1.1)' 'Switches your active connections to Cloudflare DNS. Often faster and more private than your provider''s DNS.' (& $dnsSet '1.1.1.1' '1.0.0.1') ps caution '' 'Go back with Use automatic DNS.' -Undo 'Use automatic DNS'
T net 'Use Google DNS (8.8.8.8)' 'Switches your active connections to Google Public DNS.' (& $dnsSet '8.8.8.8' '8.8.4.4') ps caution '' 'Go back with Use automatic DNS.' -Undo 'Use automatic DNS'
T net 'Use Quad9 DNS (9.9.9.9)' 'Switches your active connections to Quad9, which blocks known malicious sites.' (& $dnsSet '9.9.9.9' '149.112.112.112') ps caution '' 'Go back with Use automatic DNS.' -Undo 'Use automatic DNS'
T net 'Use automatic DNS' 'Gives control of DNS back to your router or provider on all active connections.' 'foreach ($i in @(Get-NetAdapter | Where-Object Status -eq "Up")) { Set-DnsClientServerAddress -InterfaceIndex $i.ifIndex -ResetServerAddresses; "DNS reset for $($i.Name)" }; Clear-DnsClientCache' ps caution
T net 'Wi-Fi history report' 'Builds a detailed report of your Wi-Fi connections and failures over the last days and opens it in your browser.' 'netsh wlan show wlanreport && start "" "%ProgramData%\Microsoft\Windows\WlanReport\wlan-report-latest.html"' cmd safe '' 'Laptops and PCs with Wi-Fi only.'
T net 'Nearby Wi-Fi networks' 'Lists the Wi-Fi networks in range with signal strength and channel. Handy for finding a free channel.' 'netsh wlan show networks mode=bssid' cmd safe
T net 'Test if a port is open' 'Checks whether a computer or server accepts connections on a specific port, for example 443 for secure websites.' 'Test-NetConnection -ComputerName "<<host>>" -Port <<port>> | Format-List ComputerName, RemoteAddress, RemotePort, TcpTestSucceeded | Out-String' ps safe '' '' -Ask 'host|Address or website|google.com', 'port|Port number|443'
$c_speed = @'
$sw = [Diagnostics.Stopwatch]::StartNew()
$r = Invoke-WebRequest -Uri 'https://speed.cloudflare.com/__down?bytes=25000000' -UseBasicParsing -TimeoutSec 60
$sw.Stop(); $mb = $r.RawContentLength / 1MB
"Downloaded {0:N1} MB in {1:N1} s = about {2:N0} Mbit/s" -f $mb, $sw.Elapsed.TotalSeconds, ($mb * 8 / $sw.Elapsed.TotalSeconds)
'@
T net 'Quick download speed test' 'Downloads a 25 MB test file and tells you your approximate download speed.' $c_speed ps safe '' 'Uses about 25 MB of data and contacts speed.cloudflare.com.'
T net 'Network adapter speeds' 'Lists your network adapters with their status, link speed and MAC address.' 'Get-NetAdapter | Select-Object Name, InterfaceDescription, Status, LinkSpeed, MacAddress | Format-Table -AutoSize | Out-String -Width 220' ps safe
T net 'Restart network adapters' 'Turns every active network adapter off and on again. Fixes a connection that is up but stuck.' 'Get-NetAdapter | Where-Object Status -eq "Up" | Restart-NetAdapter -Confirm:$false; "Adapters restarted."' ps caution '' 'Your connection drops for a few seconds.'
T net 'Export saved Wi-Fi networks' 'Saves every Wi-Fi profile, including passwords, as files on your Desktop. A handy backup before reinstalling Windows.' 'netsh wlan export profile key=clear folder="%USERPROFILE%\Desktop"' cmd caution '' 'The files contain your Wi-Fi passwords in plain text. Keep them private and delete them when done.'
T net 'Sync the clock' 'Asks an internet time server to correct your PC clock. Fixes certificate and sign-in errors caused by a wrong time.' 'net start w32time >nul 2>&1 & w32tm /resync' cmd safe
T net 'Open the hosts file' 'Opens the hosts file in Notepad. It maps website names to addresses and is often used to block sites.' 'notepad "%SystemRoot%\System32\drivers\etc\hosts"' launch caution '' 'Take a backup first. A wrong line can make websites unreachable.'
T net 'Back up the hosts file' 'Copies the hosts file to your Desktop.' 'copy "%SystemRoot%\System32\drivers\etc\hosts" "%USERPROFILE%\Desktop\hosts-backup.txt"' cmd safe
T net 'Show the hosts file' 'Prints the hosts file here.' 'type "%SystemRoot%\System32\drivers\etc\hosts"' cmd safe
$c_block = @'
$h = "$env:SystemRoot\System32\drivers\etc\hosts"
$d = ("<<domain>>").Trim().ToLower() -replace '^https?://', '' -replace '/.*$', '' -replace '^www\.', ''
if ($d -notmatch '^[a-z0-9.-]+\.[a-z]{2,}$') { "That does not look like a website name."; exit 1 }
Add-Content -Path $h -Value @("0.0.0.0 $d # Cmdchest", "0.0.0.0 www.$d # Cmdchest") -Encoding ASCII
ipconfig /flushdns | Out-Null
"Blocked: $d and www.$d on this PC."
'@
T net 'Block a website on this PC' 'Adds the site to the hosts file so it cannot be opened in any browser on this PC. Good for cutting distractions.' $c_block ps caution '' 'Only affects this PC. Remove it again with Unblock sites I blocked.' -Ask 'domain|Website to block (for example example.com)|' -Undo 'Unblock sites I blocked'
$c_unblock = @'
$h = "$env:SystemRoot\System32\drivers\etc\hosts"
$keep = @(Get-Content $h | Where-Object { $_ -notmatch '# Cmdchest$' })
Set-Content -Path $h -Value $keep -Encoding ASCII
ipconfig /flushdns | Out-Null
"All sites blocked with Cmdchest are unblocked."
'@
T net 'Unblock sites I blocked' 'Removes every site that was blocked with Cmdchest from the hosts file. Your own lines stay untouched.' $c_unblock ps caution

# =====================================================================
# REPAIR additions
# =====================================================================
T repair 'Fix the Microsoft Store' 'Clears the Store cache. Fixes a Store that will not open, load or download.' 'wsreset.exe' launch safe '' 'A blank window appears for a moment, then the Store opens.'
$c_shell = @'
foreach ($n in 'Microsoft.Windows.ShellExperienceHost','Microsoft.Windows.StartMenuExperienceHost','MicrosoftWindows.Client.CBS','Microsoft.Windows.Search') { foreach ($a in @(Get-AppxPackage -AllUsers -Name $n -ErrorAction SilentlyContinue)) { try { Add-AppxPackage -DisableDevelopmentMode -Register "$($a.InstallLocation)\AppXManifest.xml" -ErrorAction Stop; "Re-registered: $($a.Name)" } catch { "Skipped: $($a.Name)" } } }
"Done. If Start or the taskbar still misbehave, restart the PC."
'@
T repair 'Repair Start menu and taskbar' 'Re-registers the apps that draw the Start menu, taskbar and search. Fixes an unresponsive Start button or a blank taskbar.' $c_shell ps caution '1-2 min' 'Restart the PC afterwards.' -Community -Src 'Community fix'
T repair 'Rebuild icon and thumbnail cache' 'Deletes the icon and thumbnail cache so Windows redraws them. Fixes blank, wrong or old icons.' 'Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue; Start-Sleep 1; Remove-Item "$env:LOCALAPPDATA\IconCache.db" -Force -ErrorAction SilentlyContinue; Remove-Item "$env:LOCALAPPDATA\Microsoft\Windows\Explorer\iconcache*" -Force -ErrorAction SilentlyContinue; Remove-Item "$env:LOCALAPPDATA\Microsoft\Windows\Explorer\thumbcache*" -Force -ErrorAction SilentlyContinue; Start-Process explorer.exe; "Icon and thumbnail cache cleared."' ps caution '' 'The taskbar flickers and folders redraw their previews slowly at first.' -Community -Src 'Community fix'
T repair 'Rebuild the search index' 'Deletes the Windows Search index so it is rebuilt from scratch. Fixes search that finds nothing or uses lots of CPU.' 'Stop-Service WSearch -Force -ErrorAction SilentlyContinue; Remove-Item "$env:ProgramData\Microsoft\Search\Data\Applications\Windows\Windows.edb" -Force -ErrorAction SilentlyContinue; Start-Service WSearch -ErrorAction SilentlyContinue; "The search index will rebuild in the background. Results may be incomplete for a while."' ps caution '' 'Rebuilding can take from minutes to hours.' -Community -Src 'Community fix'
T repair 'Fix Bluetooth' 'Restarts the Bluetooth services. Fixes devices that will not connect or disappear.' 'Get-Service bthserv, BTAGService -ErrorAction SilentlyContinue | Restart-Service -Force; "Bluetooth services restarted."' ps caution '' 'Connected Bluetooth devices disconnect for a moment.'
T repair 'Boot into Safe Mode on next restart' 'Makes Windows start in Safe Mode the next time. Useful to remove stubborn software or drivers.' 'bcdedit /set {current} safeboot minimal' cmd danger '' 'Windows keeps booting into Safe Mode until you run Return to normal startup.' -Undo 'Return to normal startup'
T repair 'Return to normal startup' 'Removes the Safe Mode setting so Windows starts normally again.' 'bcdedit /deletevalue {current} safeboot' cmd caution

# =====================================================================
# DISKS, INFO, APPS, TOOLS, SECURITY, PRODUCTIVITY additions
# =====================================================================
T disk 'Disk reliability counters' 'Shows temperature, wear and read/write errors the drive reports about itself, when it supports it.' 'Get-PhysicalDisk | ForEach-Object { $c = $_ | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue; [pscustomobject]@{ Disk = $_.FriendlyName; "Temp C" = $c.Temperature; "Wear %" = $c.Wear; "Read errors" = $c.ReadErrorsTotal; "Write errors" = $c.WriteErrorsTotal; "Power-on hours" = $c.PowerOnHours } } | Format-Table -AutoSize | Out-String -Width 200' ps safe
T info 'Memory (RAM) modules' 'Shows each memory stick: size, speed, manufacturer and slot.' 'Get-CimInstance Win32_PhysicalMemory | Select-Object BankLabel, @{n="GB";e={[math]::Round($_.Capacity/1GB)}}, Speed, Manufacturer, PartNumber | Format-Table -AutoSize | Out-String -Width 200' ps safe
T info 'Motherboard and BIOS' 'Shows the motherboard model, BIOS version and date, and the PC model.' '$b = Get-CimInstance Win32_BaseBoard; $s = Get-CimInstance Win32_BIOS; $c = Get-CimInstance Win32_ComputerSystem; "PC:          $($c.Manufacturer) $($c.Model)"; "Motherboard: $($b.Manufacturer) $($b.Product)"; "BIOS:        $($s.Manufacturer) $($s.SMBIOSBIOSVersion) ($($s.ReleaseDate))"; "Serial:      $($s.SerialNumber)"' ps safe
T info 'Performance benchmark (WinSAT)' 'Runs the built-in Windows benchmark for CPU, memory, disk and graphics, then shows the scores.' 'winsat formal' window safe '3-6 min' 'Do not use the PC while it runs, for accurate scores.'
T apps 'Export my app list' 'Saves a list of your installed apps to your Desktop, so you can reinstall them all on a new PC.' 'winget export -o "$env:USERPROFILE\Desktop\winget-apps.json" --accept-source-agreements; "Saved to your Desktop: winget-apps.json"' ps safe '1-2 min' 'Needs the Windows Package Manager (winget).'
T apps 'Install apps from a list' 'Installs every app from a list you exported earlier with Export my app list.' 'winget import -i "<<file>>" --accept-package-agreements --accept-source-agreements --ignore-unavailable' ps caution '5-60 min' 'Installs many apps at once.' -Ask 'file|Full path of the .json list|'
T apps 'Install popular free apps' 'Installs 7-Zip, VLC, Notepad++, PowerToys and Everything search, five free tools most people end up wanting.' 'foreach ($id in "7zip.7zip","VideoLAN.VLC","Notepad++.Notepad++","Microsoft.PowerToys","voidtools.Everything") { "--- $id"; winget install --id $id -e --accept-package-agreements --accept-source-agreements --silent }' ps caution '5-15 min' 'Needs winget and internet.'
T tools 'Install Windows Subsystem for Linux' 'Installs WSL with Ubuntu so you can run Linux commands inside Windows.' 'wsl --install' window caution '5-15 min' 'Needs a restart afterwards.'
T tools 'Update Windows Subsystem for Linux' 'Updates the WSL component to the latest version.' 'wsl --update' window safe
T tools 'Turn on Windows Sandbox' 'Enables a disposable, throw-away Windows to test risky files safely.' 'Enable-WindowsOptionalFeature -Online -FeatureName Containers-DisposableClientVM -All -NoRestart' ps caution '1-3 min' 'Needs Windows Pro or newer. Restart afterwards.'
T tools 'Turn on Hyper-V' 'Enables Microsoft virtual machines.' 'Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -All -NoRestart' ps caution '1-3 min' 'Needs Windows Pro or newer. Restart afterwards.'
T tools 'Turn on .NET Framework 3.5' 'Installs the old .NET 3.5 that some older programs and games still need.' 'Enable-WindowsOptionalFeature -Online -FeatureName NetFx3 -All -NoRestart' ps caution '2-10 min' 'Needs internet access.'
T tools 'Sound control panel' 'The classic sound window: playback and recording devices.' 'mmsys.cpl' launch safe
T tools 'Mouse settings' 'The classic mouse window: buttons, pointer speed and scrolling.' 'main.cpl' launch safe
T tools 'Internet options' 'The classic Internet Options window: proxy, certificates and old browser settings.' 'inetcpl.cpl' launch safe
T tools 'Local Users and Groups' 'Create, disable or reset local user accounts. Not available on Windows Home.' 'lusrmgr.msc' launch safe
T tools 'Local Security Policy' 'Advanced password, audit and security rules. Not available on Windows Home.' 'secpol.msc' launch caution '' 'Wrong policies can lock you out of features or accounts.'
T tools 'Windows Firewall (advanced)' 'The detailed firewall console with inbound and outbound rules.' 'wf.msc' launch safe
T tools 'Performance Monitor' 'Live graphs and logs of CPU, memory, disk and network counters.' 'perfmon' launch safe
T tools 'Resource Monitor' 'See which program uses CPU, memory, disk and network right now.' 'resmon' launch safe
T tools 'Remote Desktop Connection' 'Connect to another PC with Remote Desktop.' 'mstsc' launch safe
T tools 'Automatic sign-in settings' 'Set Windows to sign in without a password, or manage user accounts.' 'netplwiz' launch caution '' 'Automatic sign-in lets anyone who has the PC open your account.'
T tools 'Malicious Software Removal Tool' 'Microsoft''s own malware scanner that comes with Windows updates.' 'mrt' launch safe
T sec 'Turn off old SMBv1 file sharing' 'Disables the outdated SMBv1 protocol that old ransomware used to spread.' 'Disable-WindowsOptionalFeature -Online -FeatureName SMB1Protocol -NoRestart; "SMBv1 is disabled. Restart Windows to finish."' ps caution '1 min' 'Very old devices, such as ancient NAS boxes or scanners, may stop connecting.'
T sec 'Turn on ransomware protection' 'Turns on Controlled folder access, which blocks unknown programs from changing your Documents, Pictures and Desktop.' 'Set-MpPreference -EnableControlledFolderAccess Enabled; "Controlled folder access is on."' ps caution '' 'A trusted program that is blocked must be allowed in Windows Security.' -Undo 'Turn off ransomware protection'
T sec 'Turn off ransomware protection' 'Reverses Turn on ransomware protection.' 'Set-MpPreference -EnableControlledFolderAccess Disabled; "Controlled folder access is off."' ps caution
T sec 'Block potentially unwanted apps' 'Makes Defender block adware and bundled junk software during downloads and installs.' 'Set-MpPreference -PUAProtection Enabled; "Potentially unwanted app blocking is on."' ps safe
T prod 'Create a Cmdchest shortcut on the Desktop' 'Puts a Cmdchest icon on your Desktop that starts the tool (it asks for admin rights by itself).' '$t = $env:WT_SELF; if (-not $t -or -not (Test-Path $t)) { "Could not find the Cmdchest file."; exit 1 }; $w = New-Object -ComObject WScript.Shell; $l = $w.CreateShortcut((Join-Path $env:USERPROFILE "Desktop\Cmdchest.lnk")); $l.TargetPath = "powershell.exe"; $l.Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$t`""; $l.WorkingDirectory = Split-Path $t; $l.IconLocation = "shell32.dll,21"; $l.Save(); "Shortcut created on your Desktop."' ps safe

# =====================================================================
# SETTINGS SHORTCUTS
# =====================================================================
T settings 'Display' 'Screen resolution, scale, night light and multiple monitors.' 'ms-settings:display' launch safe
T settings 'Sound' 'Volume, output and input devices.' 'ms-settings:sound' launch safe
T settings 'Bluetooth and devices' 'Pair Bluetooth devices, manage printers, mouse and touchpad.' 'ms-settings:bluetooth' launch safe
T settings 'Default apps' 'Choose which app opens each kind of file and link.' 'ms-settings:defaultapps' launch safe
T settings 'Privacy and security' 'Permissions for camera, microphone, location and more.' 'ms-settings:privacy' launch safe
T settings 'Accounts' 'Your account, sign-in options and other users.' 'ms-settings:yourinfo' launch safe
T settings 'Date and time' 'Time zone, clock and automatic time.' 'ms-settings:dateandtime' launch safe
T settings 'Game Mode' 'Prioritizes games for smoother play.' 'ms-settings:gaming-gamemode' launch safe
T settings 'Accessibility' 'Text size, magnifier, narrator, captions and more.' 'ms-settings:easeofaccess' launch safe
T settings 'Power and battery' 'Sleep timers, battery saver and power mode.' 'ms-settings:powersleep' launch safe
T settings 'Night light' 'Warms the screen colors in the evening.' 'ms-settings:nightlight' launch safe
T settings 'Taskbar settings' 'Choose what the taskbar shows and where it sits.' 'ms-settings:taskbar' launch safe
T settings 'About this PC' 'Windows version, edition, device name and specifications.' 'ms-settings:about' launch safe

# ------------------------------------------------------------------
# Arabic translations. Key = English tool name.
# Value = name, description, note, then one question per input field.
# ------------------------------------------------------------------
$script:Ar = @{
# ---- Windows repair ----
'Full Windows repair' = @('إصلاح ويندوز الكامل','يصلح ويندوز على خطوتين: أولاً صورة ويندوز ثم كل ملفات النظام المحمية. أفضل أول خطوة عند تعطل ويندوز أو سوء عمل التطبيقات أو توقف بعض الميزات.','يعمل بشكل أفضل مع وجود إنترنت. أبقِ الجهاز موصولاً بالكهرباء ولا تطفئه أثناء العمل.')
'Scan and repair system files (SFC)' = @('فحص وإصلاح ملفات النظام (SFC)','يفحص كل ملفات ويندوز المحمية ويستبدل التالف منها بنسخة سليمة.')
'Verify system files only (SFC)' = @('التحقق من ملفات النظام فقط (SFC)','يفحص الملفات المحمية بحثاً عن تلف دون تغيير أي شيء. مناسب لفحص صحي سريع.')
'Quick image check (DISM)' = @('فحص سريع للصورة (DISM)','فحص سريع لمعرفة هل سجّل ويندوز وجود تلف في مخزن المكونات.')
'Deep image scan (DISM)' = @('فحص عميق للصورة (DISM)','يفحص مخزن مكونات ويندوز بدقة بحثاً عن التلف دون إصلاح أي شيء.')
'Repair Windows image (DISM)' = @('إصلاح صورة ويندوز (DISM)','ينزّل نسخاً سليمة من المكونات التالفة عبر Windows Update ويصلح الصورة. شغّله عندما لا يستطيع SFC إصلاح كل شيء.','يحتاج إلى اتصال بالإنترنت.')
'Analyze component store' = @('تحليل مخزن المكونات','يعرض الحجم الحقيقي لمجلد WinSxS وهل التنظيف مفيد.')
'Clean up old Windows components' = @('تنظيف مكونات ويندوز القديمة','يحذف نسخاً قديمة من مكونات ويندوز خلّفتها التحديثات لتوفير مساحة.')
'Deep component cleanup (ResetBase)' = @('تنظيف عميق للمكونات (ResetBase)','مثل التنظيف السابق لكنه يزيل كل المكونات القديمة لتوفير أقصى مساحة.','بعد ذلك لا يمكنك إلغاء تثبيت التحديثات المثبّتة حالياً. استخدمه فقط إذا كنت تحتاج المساحة فعلاً.')
'Create a restore point' = @('إنشاء نقطة استعادة','يحفظ لقطة من إعدادات ويندوز لتتمكن من الرجوع إليها إذا ساء تغيير ما. أنشئ واحدة قبل أي خطوة محفوفة بالمخاطر.','يسمح ويندوز عادةً بنقطة استعادة واحدة كل 24 ساعة. يجب أن تكون حماية النظام مفعّلة.')
'Fix printer problems' = @('إصلاح مشاكل الطابعة','يمسح قائمة الطباعة العالقة ويعيد تشغيل خدمة الطباعة. يحل مشكلة المستندات التي لا تُطبع أو التي تعطل كل ما بعدها.','تُلغى كل المستندات المنتظرة للطباعة.')
'Fix no sound' = @('إصلاح انعدام الصوت','يعيد تشغيل خدمة الصوت في ويندوز. يحل مشكلة توقف الصوت أو ظهور علامة × على أيقونة السماعة.','يتوقف الصوت لحظة أثناء ذلك.')
'Open System Restore' = @('فتح استعادة النظام','أعد ويندوز إلى نقطة استعادة سابقة إن كانت لديك نقطة من قبل ظهور المشكلة.')
'List restore points' = @('عرض نقاط الاستعادة','يعرض نقاط الاستعادة والنسخ الظلية الموجودة على هذا الجهاز.')
'Recovery environment status' = @('حالة بيئة الاسترداد','يعرض هل بيئة استرداد ويندوز (القائمة الزرقاء للإصلاح) مفعّلة.')
'Show boot configuration' = @('عرض إعدادات الإقلاع','يعرض مدخلات الإقلاع التي يستخدمها ويندوز للبدء. مفيد عند تشخيص مشاكل بدء التشغيل.')
'Back up boot configuration' = @('نسخ احتياطي لإعدادات الإقلاع','يحفظ نسخة من إعدادات الإقلاع على سطح المكتب لتستعيدها إن تلفت.','ينشئ ملفاً باسم bcd-backup على سطح المكتب.')

# ---- Disks and storage ----
'Free space on all drives' = @('المساحة الحرة على كل الأقراص','يعرض المساحة المستخدمة والحرة لكل قرص.')
'Disk health status' = @('حالة صحة الأقراص','يسأل كل قرص فعلي عن حالته (سليم، تحذير، معطوب). افحصها إذا كان جهازك يتجمد أو تختفي ملفاتك.')
'Scan drive for errors (read-only)' = @('فحص قرص بحثاً عن أخطاء (للقراءة فقط)','يفحص القرص بحثاً عن أخطاء نظام الملفات بينما يواصل ويندوز العمل. لا يتغير شيء.','','أي حرف قرص؟ (مثلاً C)')
'Fix drive errors' = @('إصلاح أخطاء القرص','يجد أخطاء نظام الملفات ويصلحها. إذا كان القرص قيد الاستخدام يعرض ويندوز إجراء ذلك عند إعادة التشغيل.','أجب بـ Y عندما يُسأل عن جدولة الفحص لإعادة التشغيل القادمة.','أي حرف قرص؟ (مثلاً C)')
'Deep scan for bad sectors' = @('فحص عميق للقطاعات التالفة','يبحث عن مناطق تالفة فيزيائياً على القرص ويحاول استرجاع البيانات المقروءة.','قد يستغرق ساعات ويجهد القرص المتعطل. إذا كنت تشك أن القرص يموت فانسخ ملفاتك احتياطياً أولاً.','أي حرف قرص؟ (مثلاً C)')
'Optimize drive (TRIM / defrag)' = @('تحسين القرص (TRIM / إلغاء التجزئة)','يشغّل التحسين المناسب لنوع قرصك: TRIM للأقراص SSD وإلغاء التجزئة للأقراص الصلبة.','','أي حرف قرص؟ (مثلاً C)')
'Find the largest files in a folder' = @('إيجاد أكبر الملفات في مجلد','يعرض أكبر 20 ملفاً في مجلد لتعرف ما الذي يستهلك مساحتك.','','أي مجلد أبحث فيه؟')
'Size of each subfolder' = @('حجم كل مجلد فرعي','يعرض المساحة التي يأخذها كل مجلد فرعي مرتبة من الأكبر. أسرع طريقة لمعرفة ما يملأ القرص.','','أي مجلد أقيس؟')
'Open Disk Cleanup' = @('فتح تنظيف القرص','الأداة الكلاسيكية لحذف الملفات المؤقتة والصور المصغرة والتحديثات القديمة وغيرها.')
'Open Disk Management' = @('فتح إدارة الأقراص','أنشئ أو قلّص أو هيّئ أو أعد تسمية الأقسام.')
'Open Storage settings' = @('فتح إعدادات التخزين','نظرة عامة على التخزين في ويندوز 10/11 مع ميزة استشعار التخزين للتنظيف التلقائي.')

# ---- Network ----
'Fix internet problems' = @('إصلاح مشاكل الإنترنت','يمسح ذاكرة DNS ويعيد ضبط Winsock وTCP/IP والوكيل. يحل أغلب حالات «متصل لكن بلا إنترنت».','أعد تشغيل الجهاز بعد ذلك. تُعاد إلى الافتراضي عناوين IP والوكيل التي ضبطتها يدوياً.')
'Show network configuration' = @('عرض إعدادات الشبكة','يعرض عنوان IP والبوابة وخوادم DNS وعنوان MAC لكل محوّل.')
'Show my public IP address' = @('عرض عنوان IP العام','يسأل خدمة ويب عن عنوان IP العام الذي يستخدمه اتصالك بالإنترنت.','يتصل بالموقع api.ipify.org.')
'Clear DNS cache' = @('مسح ذاكرة DNS','ينسى عناوين المواقع المخزنة ليبحث ويندوز عنها من جديد. يفيد عندما لا يفتح موقع أو يشير إلى مكان خاطئ.')
'Release and renew IP address' = @('تحرير عنوان IP وتجديده','يعيد عنوان IP إلى الراوتر ويطلب عنواناً جديداً.','ينقطع اتصالك لثوانٍ.')
'Reset Winsock and TCP/IP' = @('إعادة ضبط Winsock وTCP/IP','يعيد ضبط نواة الشبكة في ويندوز إلى الافتراضي. استخدمه إذا تعطل الإنترنت بعد برنامج خبيث أو VPN.','أعد تشغيل الجهاز بعد ذلك. تُعاد عناوين IP المضبوطة يدوياً إلى الافتراضي.')
'Reset proxy settings' = @('إعادة ضبط الوكيل','يزيل وكيلاً متبقياً في النظام قد يحجب الإنترنت.')
'Test connection (ping)' = @('اختبار الاتصال (ping)','يرسل حزماً تجريبية إلى خادم ويعرض هل يرد وبأي سرعة.','','أي عنوان أو موقع؟')
'Trace route' = @('تتبع المسار','يعرض كل نقطة بينك وبين الخادم. يساعد في معرفة أين يبطؤ الاتصال أو ينقطع.','','أي عنوان أو موقع؟')
'Look up a DNS name' = @('البحث عن اسم في DNS','يتحقق من عنوان IP الذي يشير إليه اسم موقع.','','أي موقع؟')
'Active connections' = @('الاتصالات النشطة','يعرض اتصالات الشبكة المفتوحة والبرنامج (رقم العملية) الذي يملك كلاً منها.')
'Saved Wi-Fi networks' = @('شبكات الواي فاي المحفوظة','يعرض كل شبكة واي فاي اتصل بها هذا الجهاز من قبل.')
'Show a saved Wi-Fi password' = @('عرض كلمة مرور واي فاي محفوظة','يكشف كلمة المرور المخزنة لشبكة واي فاي استخدمتها.','تظهر كلمة المرور نصاً صريحاً، فتأكد أن لا أحد ينظر إلى شاشتك.','اسم شبكة الواي فاي (كما هو في القائمة تماماً)')
'Open network settings' = @('فتح إعدادات الشبكة','إعدادات الشبكة والإنترنت في ويندوز.')
'Open network adapters' = @('فتح محوّلات الشبكة','القائمة الكلاسيكية للمحوّلات، حيث يمكنك تعطيل محوّل وإعادة تفعيله.')

# ---- Cleanup and speed ----
'Clear temporary files' = @('مسح الملفات المؤقتة','يحذف الملفات المؤقتة من ملفك الشخصي ومن ويندوز. تُتجاوز الملفات المستخدمة حالياً.','أغلق تطبيقاتك أولاً ليقل عدد الملفات المقفلة.')
'Empty Recycle Bin' = @('إفراغ سلة المحذوفات','يحذف نهائياً كل ما في سلة المحذوفات على جميع الأقراص.','لا يمكن استرجاع الملفات المحذوفة بعد ذلك.')
'Restart Explorer' = @('إعادة تشغيل مستكشف الملفات','يعيد تشغيل شريط المهام وسطح المكتب. يحل تجمّد شريط المهام أو قائمة ابدأ أو سطح المكتب دون إعادة تشغيل الجهاز.','تومض الشاشة لحظة.')
'Set up Disk Cleanup profile' = @('إعداد ملف تعريف لتنظيف القرص','يفتح تنظيف القرص لتحدد ما يجب تنظيفه. يُحفظ اختيارك كملف التعريف رقم 1.')
'Run saved Disk Cleanup profile' = @('تشغيل ملف تعريف تنظيف القرص المحفوظ','يشغّل التنظيف الذي اخترته في «إعداد ملف تعريف لتنظيف القرص» دون أي أسئلة.','شغّل أداة الإعداد أعلاه أولاً.')
'Apps using the most memory' = @('التطبيقات الأكثر استهلاكاً للذاكرة','يعرض أكثر 10 برامج تستهلك الذاكرة الآن.')
'Apps using the most CPU' = @('التطبيقات الأكثر استهلاكاً للمعالج','يعرض أكثر 10 برامج استخدمت وقت المعالج.')
'Programs that start with Windows' = @('البرامج التي تبدأ مع ويندوز','يعرض التطبيقات التي تعمل عند بدء التشغيل. كلما قلّت زادت سرعة الإقلاع.')
'Manage startup apps' = @('إدارة تطبيقات بدء التشغيل','صفحة إعدادات ويندوز لتشغيل أو إيقاف تطبيقات بدء التشغيل.')
'Turn hibernation off' = @('إيقاف الإسبات','يحذف ملف الإسبات ويوفر عدة جيجابايت. يوقف أيضاً البدء السريع.','تفقد الإسبات والبدء السريع حتى تعيد تفعيلهما.')
'Turn hibernation on' = @('تشغيل الإسبات','يعيد الإسبات والبدء السريع.')
'Power plan: High performance' = @('خطة الطاقة: أداء عالٍ','يبدّل إلى الخطة التي تبقي المعالج سريعاً. تستهلك طاقة أكثر في اللابتوب.','بعض اللابتوبات الحديثة لا توفر هذه الخطة.')
'Power plan: Balanced' = @('خطة الطاقة: متوازنة','يعود إلى الخطة الافتراضية التي توازن بين السرعة والبطارية.')

# ---- Windows Update ----
'Fix Windows Update' = @('إصلاح تحديث ويندوز','يوقف خدمات التحديث ويعيد تسمية مجلدات ذاكرة التحديث ليبنيها ويندوز من جديد ثم يعيد تشغيل الخدمات. يحل مشكلة التحديثات العالقة أو الفاشلة.','قد يبدو سجل التحديثات فارغاً بعد ذلك. أعد تشغيل الجهاز قبل البحث عن التحديثات.')
'Open Windows Update' = @('فتح تحديث ويندوز','صفحة تحديث ويندوز المعتادة.')
'Start an update scan' = @('بدء البحث عن تحديثات','يطلب من ويندوز البحث عن تحديثات جديدة الآن.','هذا الأمر غير موثّق ولا يفعل شيئاً في بعض إصدارات ويندوز.')
'Installed updates' = @('التحديثات المثبّتة','يعرض آخر 15 تحديثاً تم تثبيته.')
'Recent update errors' = @('أخطاء التحديث الأخيرة','يعرض آخر 20 حدثاً من سجل تحديث ويندوز، وهي تكشف غالباً سبب فشل التحديث.')
'Update service status' = @('حالة خدمة التحديث','يتحقق هل خدمة تحديث ويندوز تعمل.')

# ---- Security and privacy ----
'Update virus definitions' = @('تحديث تعريفات الفيروسات','ينزّل أحدث تواقيع Microsoft Defender.')
'Quick virus scan' = @('فحص سريع للفيروسات','يفحص الأماكن التي تختبئ فيها البرمجيات الخبيثة عادةً. يستغرق دقائق.')
'Full virus scan' = @('فحص كامل للفيروسات','يفحص كل ملف على كل قرص عبر Microsoft Defender.','قد يصبح الجهاز أبطأ أثناء الفحص.')
'Defender status' = @('حالة Defender','يعرض هل الحماية مفعّلة ومتى جرى آخر تحديث وفحص.')
'Threats found so far' = @('التهديدات المكتشفة حتى الآن','يعرض التهديدات التي اكتشفها Defender سابقاً.')
'Firewall status' = @('حالة الجدار الناري','يعرض هل جدار ويندوز الناري مفعّل لكل نوع من الشبكات.')
'Reset firewall to defaults' = @('إعادة الجدار الناري إلى الافتراضي','يحذف كل قواعد الجدار الناري المخصصة ويعيد إعدادات المصنع.','تضيع القواعد التي أنشأتها التطبيقات والألعاب والخوادم، وقد تتوقف عن العمل حتى تسمح لها من جديد.')
'Disk encryption (BitLocker)' = @('تشفير القرص (BitLocker)','يعرض الأقراص المشفّرة.')
'Windows activation' = @('تفعيل ويندوز','يعرض هل ويندوز مفعّل.')
'User accounts' = @('حسابات المستخدمين','يعرض الحسابات المحلية على هذا الجهاز.')
'Who is an administrator' = @('من هو المسؤول','يعرض الحسابات ذات صلاحيات المسؤول. أي حساب لا تعرفه يستحق نظرة أدق.')
'Programs listening on the network' = @('البرامج التي تنتظر اتصالات الشبكة','يعرض المنافذ المفتوحة التي تنتظر اتصالات واردة والبرنامج وراء كل منها.')
'Open Windows Security' = @('فتح أمن ويندوز','تطبيق أمن ويندوز: الحماية من الفيروسات والجدار الناري وأمان الجهاز.')
'Security checkup' = @('فحص أمني شامل','يتحقق من أهم وسائل الحماية دفعة واحدة: الحماية من الفيروسات والجدار الناري وUAC وسطح المكتب البعيد وحساب الضيف والتشفير وعمر التحديثات. كل سطر يحمل علامة OK أو يستحق نظرة.','يقرأ الإعدادات فقط ولا يغيّر شيئاً.')
'Scheduled tasks to review' = @('مهام مجدولة تستحق المراجعة','يعرض المهام التلقائية التي لا تتبع مايكروسوفت. كثيراً ما تختبئ فيها البرمجيات الخبيثة، فأي مهمة لا تعرفها تستحق نظرة.')
'Recent failed sign-ins' = @('محاولات تسجيل دخول فاشلة حديثة','يعرض آخر 20 مرة كُتبت فيها كلمة مرور خاطئة على هذا الجهاز مع اسم الحساب ومصدر المحاولة.')
'Defender exclusions' = @('استثناءات Defender','يعرض المجلدات وأنواع الملفات والبرامج التي يُطلب من Defender تجاهلها. أحياناً تضيف البرمجيات الخبيثة نفسها هنا.')
'Turn on virus protection' = @('تشغيل الحماية من الفيروسات','يعيد تشغيل الحماية الفورية في Windows Defender.','لا يفعل شيئاً إذا كان برنامج آخر لمكافحة الفيروسات أو سياسة المؤسسة تدير الحماية.')
'Turn on the firewall' = @('تشغيل الجدار الناري','يشغّل جدار ويندوز الناري لكل أنواع الشبكات.')
'Scan a file or folder for viruses' = @('فحص ملف أو مجلد بحثاً عن فيروسات','يطلب من Windows Defender فحص ملف أو مجلد واحد، مثل ملف حمّلته ولست واثقاً منه.','','المسار الكامل للملف أو المجلد')
'Check a file''s digital signature' = @('التحقق من التوقيع الرقمي لملف','يعرض هل البرنامج موقّع من ناشر معروف ولم يتغير بعد التوقيع.','الحالة Valid تعني أن التوقيع سليم. أما NotSigned فشائعة في الأدوات الصغيرة ولا تعني بالضرورة وجود خطر.','المسار الكامل للملف')
'Block a program from the internet' = @('حظر برنامج من الإنترنت','يضيف قاعدة في الجدار الناري تمنع برنامجاً واحداً من إرسال البيانات إلى الخارج.','قد لا يعمل البرنامج جيداً إذا كان يحتاج الإنترنت.','المسار الكامل للبرنامج (.exe)')
'List programs I blocked' = @('عرض البرامج التي حظرتها','يعرض البرامج المحظورة بالأداة السابقة.')
'Unblock all programs I blocked' = @('إلغاء حظر كل البرامج التي حظرتها','يزيل كل حظر في الجدار الناري أُنشئ عبر Cmdchest.')
'Turn off Remote Desktop' = @('إيقاف سطح المكتب البعيد','يمنع الأجهزة الأخرى من الاتصال بهذا الجهاز عبر سطح المكتب البعيد. أكثر أماناً إن كنت لا تستخدمه.')
'Generate a strong password' = @('توليد كلمة مرور قوية','ينشئ كلمة مرور عشوائية يصعب تخمينها وينسخها إلى الحافظة. تُستبعد الأحرف المتشابهة مثل 0 وO.','الصقها في مدير كلمات المرور فوراً. فهي لا تُحفظ في أي مكان.','كم عدد الأحرف؟ (8 على الأقل)')
'Clear the clipboard' = @('مسح الحافظة','يمسح آخر ما نسخته، مثل كلمة مرور.')
'Clear the recent files list' = @('مسح قائمة الملفات الأخيرة','يزيل قائمة الملفات المفتوحة مؤخراً التي يحتفظ بها ويندوز لحسابك.')
'Wipe free space on a drive' = @('محو المساحة الفارغة في قرص','يكتب فوق المساحة الفارغة في القرص فلا يمكن استرجاع الملفات التي حذفتها سابقاً. ملفاتك العادية لا تُمس.','يستغرق وقتاً طويلاً على الأقراص الكبيرة ويبطئ الجهاز أثناءه. بعده لا يمكن استرجاع الملفات المحذوفة.','أي حرف قرص؟ (مثلاً C)')

# ---- System info and health ----
'PC summary' = @('ملخص الجهاز','إصدار ويندوز والمعالج والذاكرة وبطاقة الرسوميات ومدة التشغيل.')
'Full system report' = @('تقرير النظام الكامل','تقرير مفصل عن ويندوز والعتاد (تاريخ التثبيت والتحديثات وبطاقات الشبكة وغيرها).')
'Battery health report' = @('تقرير صحة البطارية','ينشئ تقرير البطارية على سطح المكتب ويفتحه. قارن السعة التصميمية بسعة الشحن الكامل لتعرف مقدار التآكل.','للابتوب والأجهزة اللوحية فقط.')
'Energy efficiency report' = @('تقرير كفاءة الطاقة','يراقب الجهاز 60 ثانية ويكتب تقريراً عن مشاكل الطاقة على سطح المكتب.','اترك الجهاز خاملاً أثناء ذلك.')
'What keeps the PC awake' = @('ما الذي يمنع الجهاز من النوم','يعرض التطبيقات والتعريفات التي تمنع الجهاز من الدخول في وضع السكون.')
'What woke the PC up' = @('ما الذي أيقظ الجهاز','يعرض ما أيقظ الجهاز من السكون في المرة الأخيرة.')
'Devices with problems' = @('أجهزة بها مشاكل','يعرض العتاد الذي يبلّغ ويندوز أنه لا يعمل جيداً.')
'Installed drivers' = @('التعريفات المثبّتة','يعرض كل التعريفات المحمّلة على هذا الجهاز.')
'Recent critical errors' = @('أخطاء حرجة حديثة','يعرض آخر 20 حدثاً حرجاً أو خطأً من سجل النظام.')
'Installed programs' = @('البرامج المثبّتة','يعرض برامج سطح المكتب المثبّتة على هذا الجهاز.')
'Reliability Monitor' = @('مراقب الموثوقية','جدول زمني للانهيارات والأعطال، ممتاز لمعرفة متى بدأت المشكلة.')
'Memory test (RAM)' = @('اختبار الذاكرة (RAM)','يعيد تشغيل الجهاز ويفحص الذاكرة بحثاً عن أخطاء.','يسألك ويندوز هل تريد إعادة التشغيل الآن أم لاحقاً.')
'System Information' = @('معلومات النظام','النظرة الكلاسيكية المفصلة على العتاد والبرامج.')
'DirectX / graphics diagnostics' = @('تشخيص DirectX والرسوميات','يعرض تعريفات الرسوميات وتفاصيل DirectX.')

# ---- Windows tools ----
'Task Manager' = @('مدير المهام','شاهد التطبيقات العاملة واستهلاك المعالج والذاكرة والقرص، وأنهِ البرامج المعلقة.')
'Services' = @('الخدمات','شغّل خدمات الخلفية أو أوقفها أو اضبطها.')
'Device Manager' = @('إدارة الأجهزة','حدّث التعريفات أو عطّلها أو ارجع بها إلى إصدار سابق.')
'Event Viewer' = @('عارض الأحداث','السجل المفصل لكل ما يحدث على الجهاز.')
'Task Scheduler' = @('مجدول المهام','شاهد المهام التي تعمل تلقائياً وعدّلها.')
'Computer Management' = @('إدارة الكمبيوتر','الأقراص والمستخدمون والخدمات والمجلدات المشاركة في مكان واحد.')
'Installed apps' = @('التطبيقات المثبّتة','أزل البرامج أو غيّرها.')
'Windows features' = @('ميزات ويندوز','شغّل ميزات ويندوز الاختيارية مثل Hyper-V أو .NET أو أوقفها.')
'Environment variables' = @('متغيرات البيئة','عدّل PATH ومتغيرات البيئة الأخرى.')
'Startup folder' = @('مجلد بدء التشغيل','البرامج الموضوعة في هذا المجلد تبدأ مع تسجيل دخولك إلى ويندوز.')
'Power options' = @('خيارات الطاقة','إعدادات السكون والشاشة وزر الطاقة.')
'System properties' = @('خصائص النظام','اسم الجهاز والوصول عن بُعد وإعدادات الأداء.')
'Group Policy Editor' = @('محرر نهج المجموعة','سياسات ويندوز المتقدمة. غير متاح في ويندوز Home.','السياسات الخاطئة قد تقفل ميزات أو إعدادات.')
'Registry Editor' = @('محرر السجل','قاعدة إعدادات ويندوز منخفضة المستوى.','التغييرات الخاطئة قد توقف ويندوز عن العمل. صدّر المفتاح قبل تعديله.')

# ---- Power and session ----
'Cancel scheduled shutdown' = @('إلغاء الإغلاق المجدول','يوقف إغلاقاً أو إعادة تشغيل يجري العد التنازلي له.')
'Shut down after a delay' = @('إغلاق بعد مهلة','يغلق الجهاز بعد عدد الثواني الذي تختاره. ألغِه بالأداة السابقة.','احفظ عملك. تُغلق التطبيقات عند انتهاء المؤقت.','بعد كم ثانية يُغلق الجهاز؟ (3600 = ساعة)')
'Lock the PC' = @('قفل الجهاز','يقفل الشاشة فوراً.')
'Sign out' = @('تسجيل الخروج','يسجّل خروجك من ويندوز ويغلق تطبيقاتك.','يضيع العمل غير المحفوظ.')
'Sleep' = @('السكون','يضع الجهاز في وضع السكون.')
'Restart now' = @('إعادة التشغيل الآن','يعيد تشغيل الجهاز فوراً.','يضيع العمل غير المحفوظ.')
'Shut down now' = @('إغلاق الجهاز الآن','يغلق الجهاز فوراً.','يضيع العمل غير المحفوظ.')
'Restart into recovery options' = @('إعادة التشغيل إلى خيارات الاسترداد','يعيد التشغيل إلى القائمة الزرقاء التي فيها الوضع الآمن وإصلاح بدء التشغيل واستعادة النظام.','يُجبر التطبيقات على الإغلاق. يضيع العمل غير المحفوظ.')
'Restart into BIOS / UEFI' = @('إعادة التشغيل إلى BIOS / UEFI','يعيد التشغيل مباشرة إلى إعدادات البرنامج الثابت في الأجهزة التي تدعم ذلك.','يضيع العمل غير المحفوظ.')

# ---- Apps (winget) ----
'Check for app updates' = @('البحث عن تحديثات التطبيقات','يعرض التطبيقات المثبّتة التي يتوفر لها إصدار أحدث.','يحتاج إلى مدير حزم ويندوز (winget).')
'Update all apps' = @('تحديث كل التطبيقات','يحدّث كل تطبيق يعرفه winget بصمت ودون أسئلة.','قد تُغلق التطبيقات المفتوحة أو تُتجاوز.')
'List installed apps' = @('عرض التطبيقات المثبّتة','يعرض كل تطبيق يستطيع winget رؤيته على هذا الجهاز.')
'Search for an app' = @('البحث عن تطبيق','يبحث في فهرس winget بالاسم.','','ما التطبيق الذي تبحث عنه؟')
'Install an app' = @('تثبيت تطبيق','يثبّت تطبيقاً من فهرس winget بمعرّفه (اعثر على المعرّف بأداة البحث أعلاه).','','معرّف التطبيق (مثلاً 7zip.7zip)')

# ---- Files and folders ----
'Back up Documents' = @('نسخ احتياطي للمستندات','ينسخ مجلد المستندات إلى مكان آخر مثل قرص خارجي. لا تُحذف الملفات الموجودة.','النتيجة بكود أقل من 8 تعني نجاح النسخ.','النسخ الاحتياطي إلى أي مجلد؟')
'Mirror a folder' = @('مطابقة مجلد','يجعل الوجهة نسخة مطابقة تماماً للمصدر ويحذف من الوجهة أي شيء غير موجود في المصدر.','اختيار مجلدات خاطئة هنا قد يمحو بيانات. تأكد جيداً من الوجهة.','مجلد المصدر','مجلد الوجهة')
'Sort Downloads into folders' = @('ترتيب التنزيلات في مجلدات','ينقل الملفات في مجلد التنزيلات إلى مجلدات: صور ومستندات وفيديو وموسيقى وأرشيف وبرامج التثبيت.','الملفات تُنقل ولا يُحذف شيء. الملفات ذات الامتدادات الأخرى تبقى مكانها.')
'Check a file hash (SHA-256)' = @('فحص بصمة ملف (SHA-256)','يحسب بصمة الملف لتتأكد أن ما نزّلته أصلي.','','المسار الكامل للملف')
'Open the Downloads folder' = @('فتح مجلد التنزيلات','يفتح مجلد التنزيلات.')
'Sort a folder by file type' = @('ترتيب مجلد حسب نوع الملف','ينقل ملفات أي مجلد إلى مجلدات فرعية: صور ومستندات وفيديو وموسيقى وأرشيف وبرامج تثبيت وأكواد. الملفات الأخرى تبقى مكانها.','تُنقل الملفات الموجودة مباشرة داخل المجلد فقط. لا يُحذف شيء.','أي مجلد أرتّب؟')
'Sort files into folders by month' = @('تقسيم الملفات في مجلدات حسب الشهر','يجمع ملفات المجلد في مجلدات فرعية باسم الشهر الذي عُدّلت فيه آخر مرة، مثل 2026-10. ممتاز للصور ولقطات الشاشة.','تُنقل الملفات الموجودة مباشرة داخل المجلد فقط. لا يُحذف شيء.','أي مجلد أرتّب؟')
'Archive old files' = @('أرشفة الملفات القديمة','ينقل الملفات التي لم تلمسها منذ عدد من الأيام إلى مجلد فرعي باسم Archive مرتبة حسب السنة. يبقي المجلد المزدحم مرتباً.','لا يُحذف شيء. يمكنك إعادة الملفات في أي وقت.','أي مجلد أنظّف؟','انقل الملفات الأقدم من كم يوماً؟')
'Find duplicate files' = @('إيجاد الملفات المكررة','يجد الملفات المتطابقة تماماً حتى لو اختلفت أسماؤها ويعرض المساحة التي تهدرها. لا يتغير شيء.','','أي مجلد أفحص؟')
'Move duplicate files aside' = @('إبعاد الملفات المكررة','يبقي نسخة واحدة من كل ملف مكرر وينقل النسخ الزائدة إلى مجلد فرعي _Duplicates لتراجعها قبل حذف أي شيء.','لا يُحذف شيء. تذهب النسخ الزائدة إلى _Duplicates.','أي مجلد أنظّف؟')
'Find files by name' = @('البحث عن ملفات بالاسم','يبحث في مجلد وكل ما بداخله عن أسماء ملفات تحتوي نصك. يعرض أول 100 نتيجة.','','أين أبحث؟','جزء من اسم الملف')
'Find files not used for a long time' = @('إيجاد ملفات لم تُستخدم منذ مدة','يعرض الملفات التي لم تتغير منذ عدد من الأيام، الأقدم أولاً. مفيد قبل التنظيف.','','أي مجلد أفحص؟','لم تتغير منذ كم يوماً؟')
'Count files by type' = @('عدّ الملفات حسب النوع','يعرض عدد الملفات من كل نوع في مجلد والمساحة التي يستهلكها كل نوع.','','أي مجلد أعدّ؟')
'Add a prefix to file names' = @('إضافة بادئة لأسماء الملفات','يضع النص نفسه أمام اسم كل ملف في مجلد، مثل 2026_ أو Invoice_.','تُعاد تسمية الملفات الموجودة مباشرة داخل المجلد فقط.','أي مجلد؟','النص المراد إضافته في بداية كل اسم')
'Replace text in file names' = @('استبدال نص في أسماء الملفات','يجد جزءاً من النص في أسماء كل ملفات مجلد ويستبدله بنص آخر. اترك البديل فارغاً لحذف النص.','البحث حساس لحالة الأحرف. تُعاد تسمية الملفات الموجودة مباشرة داخل المجلد فقط.','أي مجلد؟','النص المراد إيجاده في الأسماء','استبدله بـ (اتركه فارغاً للحذف)')
'Create a dated folder' = @('إنشاء مجلد بتاريخ اليوم','ينشئ مجلداً باسم تاريخ اليوم مثل 2026-10-04 ويفتحه. عادة مفيدة للعمل اليومي.','','أين يُنشأ المجلد؟')
'Create several folders at once' = @('إنشاء عدة مجلدات دفعة واحدة','ينشئ مجلدات كثيرة دفعة واحدة من قائمة أسماء مفصولة بفواصل.','','داخل أي مجلد أنشئها؟','أسماء المجلدات مفصولة بفواصل')
'Remove empty folders' = @('حذف المجلدات الفارغة','يحذف كل مجلد لا يحتوي شيئاً في أي مكان تحت المجلد الذي تختاره.','تُحذف المجلدات الفارغة فقط. الملفات لا تُمس أبداً.','أي مجلد أنظّف؟')
'Export a folder tree to a text file' = @('تصدير شجرة مجلد إلى ملف نصي','يكتب قائمة كل ملف ومجلد فرعي في ملف folder-tree.txt على سطح المكتب.','','أي مجلد؟')
'Zip a folder' = @('ضغط مجلد إلى ZIP','يضغط مجلداً في ملف .zip يحمل التاريخ في اسمه ويحفظه على سطح المكتب.','','أي مجلد أضغط؟')
'Unzip a file' = @('فك ضغط ملف ZIP','يستخرج ملف .zip إلى مجلد من اختيارك.','تُستبدل الملفات التي لها الاسم نفسه في الوجهة.','المسار الكامل لملف .zip','استخرج إلى أي مجلد؟')
'Back up a folder with today''s date' = @('نسخ مجلد احتياطياً بتاريخ اليوم','ينسخ مجلداً إلى مجلد فرعي جديد يحمل التاريخ داخل مكان النسخ الاحتياطي، فتُحفظ كل نسخة على حدة.','كل نسخة تستهلك مساحة قرص إضافية.','المجلد المراد نسخه','انسخ إلى أي مجلد؟')
'Schedule a daily backup' = @('جدولة نسخ احتياطي يومي','ينشئ مهمة في ويندوز تنسخ مجلداً إلى مكان النسخ الاحتياطي كل يوم في الوقت الذي تختاره. تعمل حتى لو لم تكن مسجلاً الدخول.','تُحدَّث الملفات الموجودة في النسخة ولا تُحذف. تأكد أن قرص النسخ متصل في ذلك الوقت.','المجلد المراد نسخه','انسخ إلى أي مجلد؟','في أي وقت؟ (نظام 24 ساعة مثل 21:30)')
'Show the scheduled backup' = @('عرض النسخ الاحتياطي المجدول','يعرض مهمة النسخ اليومي، ومتى تعمل المرة القادمة وهل نجحت آخر مرة.')
'Remove the scheduled backup' = @('حذف النسخ الاحتياطي المجدول','يحذف مهمة النسخ اليومي. تبقى ملفاتك المنسوخة في مكانها.')
'Show file extensions and hidden files' = @('إظهار امتدادات الملفات والملفات المخفية','يجعل المستكشف يعرض نهايات الملفات الحقيقية مثل .pdf أو .exe والملفات المخفية. يساعد في كشف الملفات المزيفة مثل invoice.pdf.exe.','يومض شريط المهام لحظة.')
'Hide hidden files again' = @('إخفاء الملفات المخفية من جديد','يعود إلى الوضع الافتراضي للمستكشف ويخفي ملفات النظام والملفات المخفية. تبقى امتدادات الملفات ظاهرة.','يومض شريط المهام لحظة.')

# ---- Productivity ----
'Open my workspace' = @('فتح مساحة عملي','يفتح كل التطبيقات والمجلدات والمواقع التي تسردها دفعة واحدة. احفظه كملف .bat لتبدأ يوم عملك بنقرتين.','افصل بين العناصر بفاصلة منقوطة. المواقع تحتاج العنوان الكامل مثل https://example.com','تطبيقات أو مجلدات أو مواقع مفصولة بـ ;')
'Add a quick note' = @('إضافة ملاحظة سريعة','يضيف سطراً بالتاريخ والوقت إلى ملف Quick-Notes.txt على سطح المكتب.','','ملاحظتك')
'Open my quick notes' = @('فتح ملاحظاتي السريعة','يفتح ملف Quick-Notes.txt من سطح المكتب.')
'Remind me in a few minutes' = @('ذكّرني بعد دقائق','يبدأ مؤقتاً هادئاً ويعرض رسالة عند انتهاء الوقت. يمكنك مواصلة استخدام Cmdchest في الأثناء.','','ذكّرني بعد كم دقيقة؟')
'Keep the PC awake' = @('إبقاء الجهاز مستيقظاً','يمنع قفل الشاشة ونوم الجهاز لمدة محددة، مثلاً أثناء تنزيل طويل أو عرض تقديمي. أغلق النافذة لإيقافه.','يعمل في نافذة مستقلة. أغلق تلك النافذة ليعود الجهاز إلى النوم.','أبقِ الجهاز مستيقظاً كم دقيقة؟')
'Copy the current date and time' = @('نسخ التاريخ والوقت الحاليين','ينسخ التاريخ والوقت مثل 2026-10-04 14:30 إلى الحافظة لتلصقهما في أي مكان.')
'Switch Windows to dark mode' = @('تحويل ويندوز إلى الوضع الداكن','يشغّل السمة الداكنة لويندوز والتطبيقات. أريح للعين ليلاً.')
'Switch Windows to light mode' = @('تحويل ويندوز إلى الوضع الفاتح','يعيد السمة الفاتحة لويندوز والتطبيقات.')
'Snipping Tool' = @('أداة القصاصة','التقط صورة لمنطقة أو نافذة أو الشاشة كاملة.')
'Calculator' = @('الآلة الحاسبة','يفتح حاسبة ويندوز.')
'Notepad' = @('المفكرة','يفتح ملفاً نصياً فارغاً لملاحظات سريعة.')
'Clipboard history settings' = @('إعدادات سجل الحافظة','فعّل سجل الحافظة ثم اضغط Windows + V للصق أي شيء نسخته مؤخراً.')
'All Windows settings in one folder' = @('كل إعدادات ويندوز في مجلد واحد','يفتح مجلد «وضع الإله» المخفي الذي يسرد كل إعدادات ويندوز في مكان واحد قابل للبحث.')
'Open Documents' = @('فتح المستندات','يفتح مجلد المستندات.')
'Open Desktop' = @('فتح سطح المكتب','يفتح مجلد سطح المكتب.')
'Open the Temp folder' = @('فتح مجلد Temp','يفتح المجلد الذي تحفظ فيه البرامج ملفاتها المؤقتة.')
}


# ---- Arabic translations for v3 tools (merged into $script:Ar) ----
$script:Ar3 = @{
# ---- Debloat and privacy ----
'List preinstalled apps' = @('عرض التطبيقات المثبّتة مسبقاً','يعرض تطبيقات المتجر المثبّتة لحسابك مع أسمائها الدقيقة. استخدمه قبل إزالة أي شيء.')
'Remove promo and sponsored apps' = @('إزالة التطبيقات الدعائية والمموّلة','يزيل الألعاب وتطبيقات التواصل والبث التي يثبّتها ويندوز كإعلانات (Candy Crush وTikTok وFacebook وNetflix وأمثالها) من حسابك.','يتغير حسابك فقط. يمكنك استرجاع أي منها من متجر Microsoft.')
'Remove rarely used Microsoft apps' = @('إزالة تطبيقات مايكروسوفت قليلة الاستخدام','يزيل تطبيقات لا يفتحها أغلب الناس: الأخبار والطقس والنصائح ومركز Office وسوليتير وملاحظات الأداء والخرائط وSkype وأدوات 3D وClipchamp وTeams الشخصي.','يتغير حسابك فقط. تبقى Photos والآلة الحاسبة والمفكرة وPaint والمتجر وXbox.')
'Remove one app by name' = @('إزالة تطبيق واحد بالاسم','يزيل كل تطبيق مثبّت من المتجر يحتوي اسمه نصك، مثل Weather أو Clipchamp.','تحقق من الاسم أولاً بأداة عرض التطبيقات المثبّتة مسبقاً. النص القصير قد يطابق أكثر من تطبيق.','جزء من اسم التطبيق (مثلاً Clipchamp)')
'Reinstall built-in apps' = @('إعادة تثبيت التطبيقات المدمجة','يعيد تسجيل تطبيقات ويندوز لكل المستخدمين. يرجع التطبيقات المحذوفة وكثيراً ما يصلح قائمة ابدأ أو الإعدادات أو المتجر المعطلة.','ظهور نص أحمر للأخطاء أمر طبيعي هنا. بعض الحزم لا يمكن تسجيلها مجدداً.')
'Uninstall OneDrive' = @('إزالة OneDrive','يزيل تطبيق OneDrive. الملفات المنزّلة مسبقاً في مجلد OneDrive تبقى على هذا الجهاز.','الملفات الموجودة في السحابة فقط ليست على هذا الجهاز. تأكد أن المزامنة اكتملت وأن كل شيء متاح دون إنترنت أولاً.')
'Install OneDrive again' = @('إعادة تثبيت OneDrive','يثبّت أحدث OneDrive عبر مدير حزم ويندوز.','يحتاج إلى winget وإنترنت.')
'Turn down telemetry' = @('تقليل التتبع (Telemetry)','يوقف خدمة DiagTrack ويخفض سياسة بيانات التشخيص ويعطّل مهام جمع البيانات المجدولة.','يحتفظ ويندوز Home وPro دائماً بحد أدنى من بيانات التشخيص المطلوبة، ولا يمكن إزالته تماماً.')
'Restore telemetry defaults' = @('استعادة إعدادات التتبع الافتراضية','يعكس «تقليل التتبع»: تعود الخدمات والسياسة والمهام المجدولة إلى الوضع الافتراضي.')
'Turn off ads and suggestions' = @('إيقاف الإعلانات والاقتراحات','يوقف التطبيقات المروَّج لها والاقتراحات في ابدأ والإعدادات وشاشة القفل، والتثبيت الصامت للتطبيقات، ومعرّف الإعلانات.','يسري على حسابك. سجّل الخروج ثم الدخول لترى كل التغييرات.')
'Restore ads and suggestions' = @('استعادة الإعلانات والاقتراحات','يعكس «إيقاف الإعلانات والاقتراحات».')
'Turn off activity history' = @('إيقاف سجل النشاط','يمنع ويندوز من تسجيل ورفع التطبيقات والملفات والمواقع التي استخدمتها (الخط الزمني وتغذية النشاط).')
'Restore activity history' = @('استعادة سجل النشاط','يعكس «إيقاف سجل النشاط».')
'Turn off Bing web results in Start' = @('إيقاف نتائج Bing في ابدأ','يبقي البحث في ابدأ وويندوز محلياً: بلا نتائج ويب ولا اقتراحات Bing.','يومض شريط المهام أثناء إعادة تشغيل المستكشف.')
'Restore Bing web results in Start' = @('استعادة نتائج Bing في ابدأ','يعكس «إيقاف نتائج Bing في ابدأ».')
'Turn off Windows Recall' = @('إيقاف Windows Recall','يمنع Recall من حفظ لقطات لشاشتك: يضبط السياسة ويوقف ميزة Recall.','موجود فقط في ويندوز 11 الإصدار 24H2 أو أحدث. ظهور خطأ أن Recall غير معروف يعني أن جهازك لا يملكه.')
'Bring Windows Recall back' = @('إعادة Windows Recall','يعكس «إيقاف Windows Recall».')
'Turn off Microsoft Copilot' = @('إيقاف Microsoft Copilot','يضبط السياسة التي توقف Copilot ويزيل تطبيق Copilot من حسابك.','تغيّر مايكروسوفت طريقة عمل Copilot من حين لآخر، فقد لا يؤثر جزء من هذا في الإصدارات الحديثة جداً.')
'Bring Microsoft Copilot back' = @('إعادة Microsoft Copilot','يعكس «إيقاف Microsoft Copilot». يعود التطبيق نفسه من متجر Microsoft.')
'Turn off Widgets' = @('إيقاف عناصر واجهة ويندوز (Widgets)','يوقف لوحة Widgets وخلاصة الأخبار فيها، مما يوقف عملياتها في الخلفية أيضاً.','أعد تشغيل ويندوز ليسري التغيير في كل مكان.')
'Turn Widgets back on' = @('تشغيل Widgets من جديد','يعكس «إيقاف Widgets».')
'Turn off Game Bar recording' = @('إيقاف تسجيل Game Bar','يوقف تسجيل الألعاب في الخلفية وطبقة الالتقاط. قد يقلل التقطع في بعض الألعاب.','قد يتوقف اختصار Xbox Game Bar (Windows + G).')
'Turn Game Bar recording back on' = @('تشغيل تسجيل Game Bar من جديد','يعكس «إيقاف تسجيل Game Bar».')
'Stop sharing updates with other PCs' = @('إيقاف مشاركة التحديثات مع أجهزة أخرى','يوقف مشاركة التحديثات بين الأجهزة (تحسين التسليم)، فلا يرفع جهازك تحديثات ويندوز لغرباء عبر إنترنتك.')
'Allow update sharing again' = @('السماح بمشاركة التحديثات من جديد','يعكس «إيقاف مشاركة التحديثات مع أجهزة أخرى».')
'Privacy essentials (all in one)' = @('أساسيات الخصوصية (دفعة واحدة)','يطبّق خمسة تعديلات للخصوصية معاً: تقليل التتبع، بلا إعلانات واقتراحات، بلا سجل نشاط، بلا Bing في ابدأ، وبلا مشاركة التحديثات.','لا يُحذف شيء من ويندوز. لكل تعديل أداة تراجع خاصة به، و«استعادة الخصوصية الافتراضية» تعكس الخمسة معاً.')
'Restore privacy defaults' = @('استعادة الخصوصية الافتراضية','يعكس «أساسيات الخصوصية (دفعة واحدة)» دفعة واحدة.')

# ---- Windows tweaks ----
'Classic right-click menu (Windows 11)' = @('قائمة النقر الأيمن الكلاسيكية (ويندوز 11)','يعرض القائمة القديمة الكاملة مباشرة دون نقرة إضافية على «إظهار المزيد من الخيارات».','لويندوز 11 فقط. يومض شريط المهام أثناء إعادة تشغيل المستكشف.')
'Modern right-click menu (Windows 11)' = @('قائمة النقر الأيمن الحديثة (ويندوز 11)','يعكس «قائمة النقر الأيمن الكلاسيكية»: تعود قائمة ويندوز 11 المختصرة.')
'Taskbar icons on the left' = @('أيقونات شريط المهام إلى اليسار','ينقل زر ابدأ وأيقونات شريط المهام إلى الحافة اليسرى كما في ويندوز 10.','لويندوز 11 فقط.')
'Taskbar icons in the center' = @('أيقونات شريط المهام في الوسط','يعكس «أيقونات شريط المهام إلى اليسار».')
'Clean up the taskbar' = @('تنظيف شريط المهام','يخفي مربع البحث وزر عرض المهام لتوفير مساحة.','يمكنك البحث بالضغط على مفتاح Windows والكتابة.')
'Show Search and Task View again' = @('إظهار البحث وعرض المهام من جديد','يعكس «تنظيف شريط المهام».')
'Explorer opens to This PC' = @('فتح المستكشف على «هذا الكمبيوتر»','يجعل مستكشف الملفات يبدأ على «هذا الكمبيوتر» (الأقراص) بدلاً من الصفحة الرئيسية.')
'Explorer opens to Home' = @('فتح المستكشف على الصفحة الرئيسية','يعكس «فتح المستكشف على هذا الكمبيوتر».')
'Turn off transparency effects' = @('إيقاف تأثيرات الشفافية','يوقف التمويه الشفاف في ابدأ وشريط المهام والنوافذ. أسرع قليلاً على بطاقات الرسوميات الضعيفة.')
'Turn transparency effects back on' = @('تشغيل تأثيرات الشفافية','يعكس «إيقاف تأثيرات الشفافية».')
'Stop the Sticky Keys popup' = @('إيقاف نافذة Sticky Keys','يوقف نافذة «المفاتيح اللاصقة» التي تظهر عند ضغط Shift خمس مرات، وهي إزعاج شائع في الألعاب.','سجّل الخروج ثم الدخول ليسري التغيير.')
'Restore the Sticky Keys shortcut' = @('استعادة اختصار Sticky Keys','يعكس «إيقاف نافذة Sticky Keys».')
'Turn off mouse acceleration' = @('إيقاف تسارع الماوس','يوقف «تحسين دقة المؤشر» فيتحرك المؤشر المسافة نفسها مهما كانت سرعة الحركة. شائع في الألعاب والتصميم.','سجّل الخروج ثم الدخول ليسري التغيير.')
'Turn mouse acceleration back on' = @('تشغيل تسارع الماوس','يعكس «إيقاف تسارع الماوس».')
'Turn off Fast Startup' = @('إيقاف البدء السريع','يجعل «إيقاف التشغيل» إيقافاً حقيقياً. يحل مشاكل غريبة بعد الإغلاق وتحديثات لا تكتمل ومشاكل الإقلاع المزدوج.','قد يكون الإقلاع البارد أبطأ بثوانٍ.')
'Turn Fast Startup back on' = @('تشغيل البدء السريع','يعكس «إيقاف البدء السريع».')
'Allow very long file paths' = @('السماح بمسارات ملفات طويلة جداً','يرفع حد المسار القديم (260 حرفاً) للتطبيقات التي تدعم ذلك. مفيد للمطورين والمجلدات المتداخلة بعمق.','موثّق من مايكروسوفت. يجب أن تفعّل التطبيقات الدعم بنفسها.')
'Go back to short file paths' = @('العودة إلى المسارات القصيرة','يعكس «السماح بمسارات ملفات طويلة جداً».')
'Enable Ultimate Performance power plan' = @('تفعيل خطة طاقة الأداء الفائق','يضيف خطة الأداء الفائق المخفية ويبدّل إليها. تُبقي المعالج بأقصى سرعة وتقلل التأخيرات الصغيرة.','تستهلك طاقة وحرارة أكثر. غير متوفرة في بعض اللابتوبات. للرجوع استخدم «خطة الطاقة: متوازنة».')

# ---- Services and control ----
'Restart a service' = @('إعادة تشغيل خدمة','يوقف خدمة ويندوز ثم يشغّلها. الحل الكلاسيكي لميزة توقفت عن العمل.','قد تتوقف البرامج المعتمدة على الخدمة لحظة.','اسم الخدمة (مثلاً Spooler أو wuauserv أو bthserv)')
'Stop a service' = @('إيقاف خدمة','يوقف خدمة ويندوز تعمل حتى تُشغَّل من جديد أو يُعاد تشغيل الجهاز.','إيقاف خدمات النظام قد يعطّل ميزات. استخدم «عرض الخدمات العاملة» للتحقق من الأسماء.','اسم الخدمة (مثلاً Spooler أو wuauserv أو bthserv)')
'Start a service' = @('تشغيل خدمة','يشغّل خدمة ويندوز متوقفة.','','اسم الخدمة (مثلاً Spooler أو wuauserv أو bthserv)')
'Disable a service' = @('تعطيل خدمة','يوقف الخدمة ويمنعها من البدء مع ويندوز. استخدمه لإبقاء شيء لا تحتاجه من العمل.','تعطيل خدمة خاطئة قد يوقف ميزات في ويندوز. دوّن الاسم لتعيدها إلى «تلقائي» من نافذة الخدمات.','اسم الخدمة (مثلاً Spooler أو wuauserv أو bthserv)')
'List running services' = @('عرض الخدمات العاملة','يعرض الخدمات التي تعمل الآن.')
'End a program by name' = @('إنهاء برنامج بالاسم','يغلق بالقوة كل نسخة قيد التشغيل من برنامج، مثلاً برنامج معلّق.','يضيع العمل غير المحفوظ في ذلك البرنامج.','اسم ملف البرنامج (مثلاً notepad.exe)')
'End programs that are not responding' = @('إنهاء البرامج التي لا تستجيب','يغلق بالقوة كل برنامج وسمه ويندوز بأنه لا يستجيب.','يضيع العمل غير المحفوظ في تلك البرامج.')
'Run a scheduled task now' = @('تشغيل مهمة مجدولة الآن','يبدأ إحدى مهام ويندوز المجدولة فوراً، مثل نسخك الاحتياطي اليومي.','استخدم اسم المهمة الدقيق من مجدول المهام.','اسم المهمة (مثلاً Cmdchest Daily Backup)')
'Show the PATH entries' = @('عرض مدخلات PATH','يعرض كل مجلد في PATH، واحداً في كل سطر. مفيد عندما لا يُعثر على أمر.')
'Add a folder to my PATH' = @('إضافة مجلد إلى PATH','يضيف مجلداً إلى PATH لحسابك لتشغّل برامجه من أي نافذة طرفية.','يؤثر على حسابك فقط. افتح نافذة طرفية جديدة بعد ذلك.','المجلد المراد إضافته')

# ---- Network ----
'Use Cloudflare DNS (1.1.1.1)' = @('استخدام DNS من Cloudflare (1.1.1.1)','يحوّل اتصالاتك النشطة إلى DNS من Cloudflare. غالباً أسرع وأكثر خصوصية من DNS مزوّدك.','للرجوع استخدم «استخدام DNS تلقائي».')
'Use Google DNS (8.8.8.8)' = @('استخدام DNS من Google (8.8.8.8)','يحوّل اتصالاتك النشطة إلى Google Public DNS.','للرجوع استخدم «استخدام DNS تلقائي».')
'Use Quad9 DNS (9.9.9.9)' = @('استخدام DNS من Quad9 (9.9.9.9)','يحوّل اتصالاتك النشطة إلى Quad9 الذي يحجب المواقع الخبيثة المعروفة.','للرجوع استخدم «استخدام DNS تلقائي».')
'Use automatic DNS' = @('استخدام DNS تلقائي','يعيد التحكم في DNS إلى الراوتر أو المزوّد على كل الاتصالات النشطة.')
'Wi-Fi history report' = @('تقرير سجل الواي فاي','ينشئ تقريراً مفصلاً عن اتصالات الواي فاي وأعطالها في الأيام الأخيرة ويفتحه في المتصفح.','للأجهزة التي فيها واي فاي فقط.')
'Nearby Wi-Fi networks' = @('شبكات الواي فاي القريبة','يعرض الشبكات في النطاق مع قوة الإشارة والقناة. مفيد لإيجاد قناة خالية.')
'Test if a port is open' = @('اختبار هل المنفذ مفتوح','يتحقق هل يقبل جهاز أو خادم اتصالات على منفذ محدد، مثل 443 للمواقع الآمنة.','','العنوان أو الموقع','رقم المنفذ')
'Quick download speed test' = @('اختبار سريع لسرعة التنزيل','ينزّل ملف اختبار بحجم 25 ميغابايت ويخبرك بسرعة التنزيل التقريبية.','يستهلك نحو 25 ميغابايت من البيانات ويتصل بالموقع speed.cloudflare.com.')
'Network adapter speeds' = @('سرعات محوّلات الشبكة','يعرض محوّلات الشبكة مع حالتها وسرعة الارتباط وعنوان MAC.')
'Restart network adapters' = @('إعادة تشغيل محوّلات الشبكة','يطفئ كل محوّل شبكة نشط ويشغّله. يحل اتصالاً عالقاً.','ينقطع اتصالك لثوانٍ.')
'Export saved Wi-Fi networks' = @('تصدير شبكات الواي فاي المحفوظة','يحفظ كل ملفات الواي فاي، بكلمات المرور، على سطح المكتب. نسخة مفيدة قبل إعادة تثبيت ويندوز.','الملفات تحتوي كلمات مرور الواي فاي نصاً صريحاً. أبقِها خاصة واحذفها بعد الانتهاء.')
'Sync the clock' = @('مزامنة الساعة','يطلب من خادم وقت على الإنترنت تصحيح ساعة جهازك. يحل أخطاء الشهادات وتسجيل الدخول الناتجة عن وقت خاطئ.')
'Open the hosts file' = @('فتح ملف hosts','يفتح ملف hosts في المفكرة. يربط أسماء المواقع بالعناوين ويُستخدم كثيراً لحجب المواقع.','خذ نسخة احتياطية أولاً. سطر خاطئ قد يجعل المواقع لا تفتح.')
'Back up the hosts file' = @('نسخ ملف hosts احتياطياً','ينسخ ملف hosts إلى سطح المكتب.')
'Show the hosts file' = @('عرض ملف hosts','يطبع ملف hosts هنا.')
'Block a website on this PC' = @('حجب موقع على هذا الجهاز','يضيف الموقع إلى ملف hosts فلا يفتح في أي متصفح على هذا الجهاز. مناسب لتقليل المشتتات.','يؤثر على هذا الجهاز فقط. أزله بـ «إلغاء حجب المواقع التي حجبتها».','الموقع المراد حجبه (مثلاً example.com)')
'Unblock sites I blocked' = @('إلغاء حجب المواقع التي حجبتها','يزيل من ملف hosts كل موقع حُجب عبر Cmdchest. أسطرك الخاصة لا تُمس.')

# ---- Repair ----
'Fix the Microsoft Store' = @('إصلاح متجر Microsoft','يمسح ذاكرة المتجر المؤقتة. يحل مشكلة متجر لا يفتح أو لا يحمّل أو لا ينزّل.','تظهر نافذة فارغة لحظة ثم يفتح المتجر.')
'Repair Start menu and taskbar' = @('إصلاح قائمة ابدأ وشريط المهام','يعيد تسجيل التطبيقات التي ترسم قائمة ابدأ وشريط المهام والبحث. يحل زر ابدأ لا يستجيب أو شريط مهام فارغاً.','أعد تشغيل الجهاز بعد ذلك.')
'Rebuild icon and thumbnail cache' = @('إعادة بناء ذاكرة الأيقونات والصور المصغرة','يحذف ذاكرة الأيقونات والصور المصغرة ليعيد ويندوز رسمها. يحل الأيقونات الفارغة أو الخاطئة أو القديمة.','يومض شريط المهام وتظهر معاينات المجلدات ببطء في البداية.')
'Rebuild the search index' = @('إعادة بناء فهرس البحث','يحذف فهرس بحث ويندوز ليُبنى من الصفر. يحل بحثاً لا يجد شيئاً أو يستهلك المعالج كثيراً.','قد تستغرق إعادة البناء من دقائق إلى ساعات.')
'Fix Bluetooth' = @('إصلاح البلوتوث','يعيد تشغيل خدمات البلوتوث. يحل أجهزة لا تتصل أو تختفي.','تنقطع أجهزة البلوتوث المتصلة لحظة.')
'Boot into Safe Mode on next restart' = @('الإقلاع في الوضع الآمن عند إعادة التشغيل القادمة','يجعل ويندوز يبدأ في الوضع الآمن في المرة القادمة. مفيد لإزالة برامج أو تعريفات عنيدة.','يبقى ويندوز يقلع في الوضع الآمن حتى تشغّل «العودة إلى بدء التشغيل العادي».')
'Return to normal startup' = @('العودة إلى بدء التشغيل العادي','يزيل إعداد الوضع الآمن ليبدأ ويندوز عادياً من جديد.')

# ---- Disk / info / apps / tools / security / productivity ----
'Disk reliability counters' = @('عدّادات موثوقية القرص','يعرض الحرارة والتآكل وأخطاء القراءة والكتابة التي يبلّغ بها القرص عن نفسه إن كان يدعم ذلك.')
'Memory (RAM) modules' = @('شرائح الذاكرة (RAM)','يعرض كل شريحة ذاكرة: الحجم والسرعة والشركة المصنّعة والموضع.')
'Motherboard and BIOS' = @('اللوحة الأم وBIOS','يعرض طراز اللوحة الأم وإصدار BIOS وتاريخه وطراز الجهاز.')
'Performance benchmark (WinSAT)' = @('اختبار الأداء (WinSAT)','يشغّل اختبار الأداء المدمج في ويندوز للمعالج والذاكرة والقرص والرسوميات ثم يعرض الدرجات.','لا تستخدم الجهاز أثناء التشغيل للحصول على درجات دقيقة.')
'Export my app list' = @('تصدير قائمة تطبيقاتي','يحفظ قائمة تطبيقاتك المثبّتة على سطح المكتب لتعيد تثبيتها كلها على جهاز جديد.','يحتاج إلى مدير حزم ويندوز (winget).')
'Install apps from a list' = @('تثبيت تطبيقات من قائمة','يثبّت كل تطبيق في قائمة صدّرتها سابقاً بأداة «تصدير قائمة تطبيقاتي».','يثبّت تطبيقات كثيرة دفعة واحدة.','المسار الكامل لقائمة .json')
'Install popular free apps' = @('تثبيت تطبيقات مجانية شائعة','يثبّت 7-Zip وVLC وNotepad++ وPowerToys وبحث Everything، خمس أدوات مجانية ينتهي أغلب الناس بحاجتها.','يحتاج إلى winget وإنترنت.')
'Install Windows Subsystem for Linux' = @('تثبيت نظام ويندوز الفرعي لـ Linux','يثبّت WSL مع Ubuntu لتشغّل أوامر Linux داخل ويندوز.','يحتاج إلى إعادة تشغيل بعد ذلك.')
'Update Windows Subsystem for Linux' = @('تحديث نظام ويندوز الفرعي لـ Linux','يحدّث مكوّن WSL إلى أحدث إصدار.')
'Turn on Windows Sandbox' = @('تشغيل Windows Sandbox','يفعّل ويندوز مؤقتاً يُرمى بعد الاستخدام لتجربة الملفات الخطرة بأمان.','يحتاج إلى ويندوز Pro أو أحدث. أعد التشغيل بعد ذلك.')
'Turn on Hyper-V' = @('تشغيل Hyper-V','يفعّل الأجهزة الافتراضية من مايكروسوفت.','يحتاج إلى ويندوز Pro أو أحدث. أعد التشغيل بعد ذلك.')
'Turn on .NET Framework 3.5' = @('تشغيل .NET Framework 3.5','يثبّت .NET 3.5 القديم الذي ما زالت تحتاجه بعض البرامج والألعاب القديمة.','يحتاج إلى اتصال بالإنترنت.')
'Sound control panel' = @('لوحة تحكم الصوت','نافذة الصوت الكلاسيكية: أجهزة التشغيل والتسجيل.')
'Mouse settings' = @('إعدادات الماوس','نافذة الماوس الكلاسيكية: الأزرار وسرعة المؤشر والتمرير.')
'Internet options' = @('خيارات الإنترنت','نافذة خيارات الإنترنت الكلاسيكية: الوكيل والشهادات وإعدادات المتصفح القديمة.')
'Local Users and Groups' = @('المستخدمون والمجموعات المحلية','أنشئ حسابات محلية أو عطّلها أو أعد ضبطها. غير متاح في ويندوز Home.')
'Local Security Policy' = @('سياسة الأمان المحلية','قواعد متقدمة لكلمات المرور والتدقيق والأمان. غير متاحة في ويندوز Home.','السياسات الخاطئة قد تقفل عليك ميزات أو حسابات.')
'Windows Firewall (advanced)' = @('جدار ويندوز الناري (متقدم)','وحدة تحكم مفصلة للجدار الناري بقواعد الوارد والصادر.')
'Performance Monitor' = @('مراقب الأداء','رسوم وسجلات حية لعدّادات المعالج والذاكرة والقرص والشبكة.')
'Resource Monitor' = @('مراقب الموارد','شاهد أي برنامج يستخدم المعالج والذاكرة والقرص والشبكة الآن.')
'Remote Desktop Connection' = @('اتصال سطح المكتب البعيد','اتصل بجهاز آخر عبر سطح المكتب البعيد.')
'Automatic sign-in settings' = @('إعدادات تسجيل الدخول التلقائي','اضبط ويندوز على الدخول دون كلمة مرور، أو أدر حسابات المستخدمين.','تسجيل الدخول التلقائي يتيح لمن يملك الجهاز فتح حسابك.')
'Malicious Software Removal Tool' = @('أداة إزالة البرامج الضارة','ماسح البرمجيات الخبيثة من مايكروسوفت الذي يأتي مع تحديثات ويندوز.')
'Turn off old SMBv1 file sharing' = @('إيقاف مشاركة الملفات القديمة SMBv1','يعطّل بروتوكول SMBv1 القديم الذي استخدمته برمجيات الفدية القديمة للانتشار.','الأجهزة القديمة جداً، مثل أجهزة NAS أو الماسحات العتيقة، قد تتوقف عن الاتصال.')
'Turn on ransomware protection' = @('تشغيل الحماية من برامج الفدية','يفعّل «الوصول المتحكَّم به إلى المجلدات» الذي يمنع البرامج المجهولة من تعديل المستندات والصور وسطح المكتب.','البرنامج الموثوق الذي يُحجب يجب السماح له من أمن ويندوز.')
'Turn off ransomware protection' = @('إيقاف الحماية من برامج الفدية','يعكس «تشغيل الحماية من برامج الفدية».')
'Block potentially unwanted apps' = @('حجب التطبيقات غير المرغوب فيها','يجعل Defender يحجب البرامج الإعلانية والمرافقة المزعجة أثناء التنزيل والتثبيت.')
'Create a Cmdchest shortcut on the Desktop' = @('إنشاء اختصار Cmdchest على سطح المكتب','يضع أيقونة Cmdchest على سطح المكتب تشغّل الأداة (وتطلب صلاحيات المسؤول بنفسها).')

# ---- Settings shortcuts ----
'Display' = @('العرض','دقة الشاشة والتحجيم والإضاءة الليلية وتعدد الشاشات.')
'Sound' = @('الصوت','مستوى الصوت وأجهزة الإخراج والإدخال.')
'Bluetooth and devices' = @('البلوتوث والأجهزة','اقرن أجهزة البلوتوث وأدر الطابعات والماوس ولوحة اللمس.')
'Default apps' = @('التطبيقات الافتراضية','اختر التطبيق الذي يفتح كل نوع من الملفات والروابط.')
'Privacy and security' = @('الخصوصية والأمان','أذونات الكاميرا والميكروفون والموقع وغيرها.')
'Accounts' = @('الحسابات','حسابك وخيارات تسجيل الدخول والمستخدمون الآخرون.')
'Date and time' = @('التاريخ والوقت','المنطقة الزمنية والساعة والوقت التلقائي.')
'Game Mode' = @('وضع الألعاب','يعطي الألعاب أولوية لتشغيل أكثر سلاسة.')
'Accessibility' = @('سهولة الوصول','حجم النص والمكبّر والراوي والترجمة النصية وغيرها.')
'Power and battery' = @('الطاقة والبطارية','مؤقتات السكون وموفّر البطارية ووضع الطاقة.')
'Night light' = @('الإضاءة الليلية','يجعل ألوان الشاشة أدفأ في المساء.')
'Taskbar settings' = @('إعدادات شريط المهام','اختر ما يعرضه شريط المهام ومكانه.')
'About this PC' = @('حول هذا الجهاز','إصدار ويندوز وطبعته واسم الجهاز ومواصفاته.')
}
foreach ($k in $script:Ar3.Keys) { $script:Ar[$k] = $script:Ar3[$k] }

# ------------------------------------------------------------------
# 5. Language and text helpers
# ------------------------------------------------------------------
$script:S = @{
    app_tag      = 'Fix and manage Windows with one click', 'أصلح ويندوز وأدره بنقرة واحدة'
    ready_out    = 'Cmdchest is ready. Results of live tools appear here. Tip: create a restore point (Windows repair) before trying anything marked Risky.', 'Cmdchest جاهز. تظهر نتائج الأدوات المباشرة هنا. نصيحة: أنشئ نقطة استعادة (إصلاح ويندوز) قبل تجربة أي أداة مصنّفة كخطر.'
    admin_on     = '●  Running as administrator', '●  يعمل بصلاحيات المسؤول'
    admin_off    = '●  Not administrator. Most repair tools will fail until you restart with admin rights.', '●  لا يعمل بصلاحيات المسؤول. معظم أدوات الإصلاح ستفشل حتى تعيد التشغيل بصلاحيات المسؤول.'
    admin_btn    = 'Restart as administrator', 'إعادة التشغيل كمسؤول'
    admin_cancel = 'Administrator request was cancelled', 'أُلغي طلب صلاحيات المسؤول'
    add_btn      = '＋  Add my own command', '＋  أضف أمري الخاص'
    export_btn   = '⬇  Export favorites as .bat', '⬇  تصدير المفضلة كملف .bat'
    confirm_chk  = 'Ask before running changes', 'اسأل قبل تنفيذ التغييرات'
    search_hint  = 'Search all tools (try: wifi, slow, disk)', 'ابحث في كل الأدوات (جرّب: wifi أو disk أو بطيء)'
    leg_safe     = 'Safe: only reads information or opens a tool', 'آمن: يعرض معلومات أو يفتح أداة فقط'
    leg_caution  = 'Caution: changes settings or deletes temporary data', 'احتياط: يغيّر الإعدادات أو يحذف بيانات مؤقتة'
    leg_risky    = 'Risky: can disrupt Windows or lose data (always asks first)', 'خطر: قد يعطّل ويندوز أو يفقدك بيانات (يسأل دائماً قبل التنفيذ)'
    risk_safe    = 'Safe', 'آمن'
    risk_caution = 'Caution', 'احتياط'
    risk_danger  = 'Risky', 'خطر'
    mode_live    = 'Live output', 'النتيجة تظهر هنا مباشرة'
    mode_window  = 'Opens its own window', 'يفتح في نافذة مستقلة'
    mode_launch  = 'Opens an app', 'يفتح تطبيقاً'
    btn_stop     = '■  Stop', '■  إيقاف'
    btn_copyout  = 'Copy output', 'نسخ النتيجة'
    btn_save     = 'Save log', 'حفظ السجل'
    btn_clear    = 'Clear', 'مسح'
    status_ready = 'Ready. Pick a tool and press Run.', 'جاهز. اختر أداة واضغط تشغيل.'
    run          = '▶  Run', '▶  تشغيل'
    open         = 'Open', 'فتح'
    fav_tip      = 'Pin to Favorites', 'تثبيت في المفضلة'
    more_tip     = 'More options', 'خيارات أخرى'
    menu_copy    = 'Copy command', 'نسخ الأمر'
    menu_bat     = 'Save as .bat file...', 'حفظ كملف .bat...'
    menu_delete  = 'Delete this command', 'حذف هذا الأمر'
    search_title = 'Search results', 'نتائج البحث'
    search_desc  = '{0} tools match "{1}" across every category.', 'يوجد {0} أداة تطابق "{1}" في كل الفئات.'
    empty_search = 'Nothing matches that search. Try a simpler word, like "wifi", "disk" or "slow".', 'لا شيء يطابق هذا البحث. جرّب كلمة أبسط مثل wifi أو disk أو بطيء.'
    empty_fav    = 'No favorites yet. Click the ☆ on any tool to pin it here.', 'لا توجد مفضلة بعد. اضغط ☆ على أي أداة لتثبيتها هنا.'
    empty_custom = 'Nothing here yet. Click "Add my own command" in the left bar to create one.', 'لا شيء هنا بعد. اضغط «أضف أمري الخاص» في الشريط الجانبي لتنشئ أمراً.'
    dlg_cancel   = 'Cancel', 'إلغاء'
    dlg_ok       = 'Continue', 'متابعة'
    dlg_intro    = 'Fill in the details, then continue. {0}', 'املأ التفاصيل ثم تابع. {0}'
    fill_all     = 'Please fill in every field.', 'يرجى ملء كل الحقول.'
    bad_drive    = 'Please enter a single drive letter, like C.', 'يرجى إدخال حرف قرص واحد فقط، مثل C.'
    bad_chars    = 'Please remove special characters such as & | < > ^ % and quotation marks.', 'يرجى إزالة الرموز الخاصة مثل & | < > ^ % وعلامات الاقتباس.'
    bad_number   = 'Please enter a whole number.', 'يرجى إدخال رقم صحيح.'
    bad_time     = 'Please enter the time as HH:mm, for example 21:30.', 'يرجى إدخال الوقت بصيغة HH:mm مثل 21:30.'
    confirm_t    = 'Please confirm', 'يرجى التأكيد'
    confirm_q    = 'Run it now?', 'هل تريد تشغيله الآن؟'
    st_opened    = 'Opened: {0}', 'تم الفتح: {0}'
    st_window    = 'Started in its own window: {0}', 'بدأ في نافذة مستقلة: {0}'
    st_running   = 'Running: {0}', 'قيد التشغيل: {0}'
    st_finished  = '✔ Finished: {0}', '✔ انتهى: {0}'
    st_stopped   = '■ Stopped: {0}', '■ أُوقف: {0}'
    st_exit      = '⚠ Finished with exit code {0}: {1}', '⚠ انتهى برمز خروج {0}: {1}'
    st_nostart   = 'Could not start the command', 'تعذّر بدء الأمر'
    busy_msg     = 'Another tool is still running. Wait for it to finish or press Stop first.', 'أداة أخرى ما زالت تعمل. انتظر حتى تنتهي أو اضغط إيقاف أولاً.'
    copied_cmd   = 'Command copied to the clipboard', 'نُسخ الأمر إلى الحافظة'
    copied_out   = 'Output copied to the clipboard', 'نُسخت النتيجة إلى الحافظة'
    log_saved    = 'Log saved to {0}', 'حُفظ السجل في {0}'
    del_confirm  = 'Delete "{0}" from your commands?', 'هل تريد حذف "{0}" من أوامرك؟'
    add_title    = 'Add your own command', 'أضف أمرك الخاص'
    add_intro    = 'It is saved on this PC and shown under "My commands".', 'يُحفظ على هذا الجهاز ويظهر ضمن «أوامري».'
    add_name     = 'Name', 'الاسم'
    add_desc     = 'What does it do?', 'ماذا يفعل؟'
    add_cmd      = 'Command', 'الأمر'
    add_mode     = 'How to run it: cmd, ps (PowerShell) or window', 'طريقة التشغيل: cmd أو ps (PowerShell) أو window'
    add_need     = 'A name and a command are required.', 'الاسم والأمر مطلوبان.'
    custom_desc  = 'Your own command.', 'أمرك الخاص.'
    custom_note  = 'Your own command. It runs exactly as you typed it.', 'أمرك الخاص. يُنفَّذ تماماً كما كتبته.'
    bat_saved    = 'Saved: {0}', 'تم الحفظ: {0}'
    bat_none     = 'You have no favorites yet. Click the ☆ on some tools first, then export.', 'لا توجد أدوات في المفضلة بعد. اضغط ☆ على بعض الأدوات أولاً ثم صدّرها.'
    bat_done     = 'Exported {0} tools to {1}', 'تم تصدير {0} أداة إلى {1}'
    chip_comm    = 'Community', 'مجتمعي'
    comm_src     = 'Community tweak. Source: {0}. Not made by Microsoft.', 'تعديل من المجتمع. المصدر: {0}. ليس من تطوير مايكروسوفت.'
    undo_line    = 'Undo with: {0}', 'للتراجع استخدم: {0}'
    show_comm    = 'Show community tools', 'إظهار أدوات المجتمع'
    rp_chk       = 'Make a restore point before community tweaks', 'إنشاء نقطة استعادة قبل تعديلات المجتمع'
    menu_src     = 'Open the project page', 'فتح صفحة المشروع'
    empty_hidden = 'Community tools are hidden. Turn on "Show community tools" in the left bar to see them.', 'أدوات المجتمع مخفية. فعّل «إظهار أدوات المجتمع» في الشريط الجانبي لعرضها.'
    comm_confirm = 'This is a community tweak. It changes Windows in a way Microsoft does not officially support. A restore point is made first if that option is on.', 'هذا تعديل من المجتمع يغيّر ويندوز بطريقة لا تدعمها مايكروسوفت رسمياً. يُنشأ نقطة استعادة أولاً إذا كان الخيار مفعّلاً.'
}
$script:RpSnippet = @'
try { Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction SilentlyContinue; Checkpoint-Computer -Description "Cmdchest before community tweak" -RestorePointType MODIFY_SETTINGS -ErrorAction Stop; "Restore point created." } catch { "No new restore point (Windows allows one per 24 hours, or System Protection is off). Continuing." }
'@
function Get-UndoName([string]$n) { $t = @($script:Catalog | Where-Object { $_.Name -eq $n })[0]; if ($t) { return (Tx $t 0) } else { return $n } }
function Get-PackItem([string]$name) {
    if (-not $script:Pack) { return $null }
    $p = $script:Pack.items.PSObject.Properties[$name]
    if ($p) { return $p.Value }
    return $null
}
function Get-ItemText($item) {    # returns the localized array for this tool, or $null
    if (-not $item -or $item.Custom -or $script:Lang -eq 'en') { return $null }
    if ($script:Lang -eq 'ar') { return $script:Ar[$item.Name] }
    return (Get-PackItem $item.Name)
}
function L([string]$k) {
    if ($script:Pack) {
        $pv = $script:Pack.ui.PSObject.Properties[$k]
        if ($pv -and $pv.Value) { return [string]$pv.Value }
    }
    $v = $script:S[$k]; if (-not $v) { return $k }
    if ($script:Lang -eq 'ar') { return $v[1] } else { return $v[0] }
}
function Tx($item, [int]$idx) {    # 0 = name, 1 = description, 2 = note
    $en = @($item.Name, $item.Desc, $item.Note)[$idx]
    $a = Get-ItemText $item
    if ($a -and $a.Count -gt $idx -and $a[$idx]) { return $a[$idx] }
    return $en
}
function Get-Asks($item) {
    $out = @(); $n = 0
    $a = Get-ItemText $item
    foreach ($ask in @($item.Ask)) {
        if (-not $ask) { continue }
        $p = $ask.Split('|')
        if ($a -and $a.Count -gt (3 + $n) -and $a[3 + $n]) { $p[1] = $a[3 + $n] }
        $out += ($p -join '|'); $n++
    }
    return $out
}
function Loc-Time([string]$t) {
    if ($script:Lang -ne 'ar' -or -not $t) { return $t }
    return ($t -replace 'under 1 min', 'أقل من دقيقة' -replace 'several', 'عدة' -replace 'hours', 'ساعات' -replace 'min', 'دقيقة' -replace 'sec', 'ثانية')
}
function CatT($c) {
    if ($script:Lang -eq 'ar') { return $c.ta }
    if ($script:Pack) { $p = $script:Pack.cats.PSObject.Properties[$c.k]; if ($p -and $p.Value.t) { return $p.Value.t } }
    return $c.t
}
function CatD($c) {
    if ($script:Lang -eq 'ar') { return $c.da }
    if ($script:Pack) { $p = $script:Pack.cats.PSObject.Properties[$c.k]; if ($p -and $p.Value.d) { return $p.Value.d } }
    return $c.d
}

if ($DumpStrings) {
    $uiOut = [ordered]@{}; foreach ($k in @($script:S.Keys)) { $v = $script:S[$k]; $uiOut["$k"] = if ($v -is [array]) { [string]($v[0]) } else { [string]$v } }
    $catOut = [ordered]@{}; foreach ($cc in @($script:Cats)) { $ck = [string]($cc['k']); $catOut[$ck] = [ordered]@{ t = [string]($cc['t']); d = [string]($cc['d']) } }
    $itemOut = [ordered]@{}
    foreach ($it in $script:Catalog) {
        if ($itemOut.Contains($it.Name)) { continue }
        $arr = New-Object 'Collections.ArrayList'
        [void]$arr.Add($it.Name); [void]$arr.Add($it.Desc); [void]$arr.Add($it.Note)
        foreach ($ask in @($it.Ask)) { if ($ask) { [void]$arr.Add($ask.Split('|')[1]) } }
        $itemOut[$it.Name] = $arr.ToArray()
    }
    @{ ui = $uiOut; cats = $catOut; items = $itemOut } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $env:CMDOUT_STRINGS -Encoding UTF8
    exit 0
}

function Get-UndoName([string]$n) { $t = @($script:Catalog | Where-Object { $_.Name -eq $n })[0]; if ($t) { return (Tx $t 0) } else { return $n } }
function Get-PackItem([string]$name) {
    if (-not $script:Pack) { return $null }
    $p = $script:Pack.items.PSObject.Properties[$name]
    if ($p) { return $p.Value }
    return $null
}
function Get-ItemText($item) {    # returns the localized array for this tool, or $null
    if (-not $item -or $item.Custom -or $script:Lang -eq 'en') { return $null }
    if ($script:Lang -eq 'ar') { return $script:Ar[$item.Name] }
    return (Get-PackItem $item.Name)
}
function L([string]$k) {
    if ($script:Pack) {
        $pv = $script:Pack.ui.PSObject.Properties[$k]
        if ($pv -and $pv.Value) { return [string]$pv.Value }
    }
    $v = $script:S[$k]; if (-not $v) { return $k }
    if ($script:Lang -eq 'ar') { return $v[1] } else { return $v[0] }
}
function Tx($item, [int]$idx) {    # 0 = name, 1 = description, 2 = note
    $en = @($item.Name, $item.Desc, $item.Note)[$idx]
    $a = Get-ItemText $item
    if ($a -and $a.Count -gt $idx -and $a[$idx]) { return $a[$idx] }
    return $en
}
function Get-Asks($item) {
    $out = @(); $n = 0
    $a = Get-ItemText $item
    foreach ($ask in @($item.Ask)) {
        if (-not $ask) { continue }
        $p = $ask.Split('|')
        if ($a -and $a.Count -gt (3 + $n) -and $a[3 + $n]) { $p[1] = $a[3 + $n] }
        $out += ($p -join '|'); $n++
    }
    return $out
}
function Loc-Time([string]$t) {
    if ($script:Lang -ne 'ar' -or -not $t) { return $t }
    return ($t -replace 'under 1 min', 'أقل من دقيقة' -replace 'several', 'عدة' -replace 'hours', 'ساعات' -replace 'min', 'دقيقة' -replace 'sec', 'ثانية')
}
function CatT($c) {
    if ($script:Lang -eq 'ar') { return $c.ta }
    if ($script:Pack) { $p = $script:Pack.cats.PSObject.Properties[$c.k]; if ($p -and $p.Value.t) { return $p.Value.t } }
    return $c.t
}
function CatD($c) {
    if ($script:Lang -eq 'ar') { return $c.da }
    if ($script:Pack) { $p = $script:Pack.cats.PSObject.Properties[$c.k]; if ($p -and $p.Value.d) { return $p.Value.d } }
    return $c.d
}

if ($DumpStrings) {
    $ui = [ordered]@{}; foreach ($k in @($script:S.Keys)) { $v = $script:S[$k]; $ui["$k"] = if ($v -is [array]) { [string]($v[0]) } else { [string]$v } }
    $cats = [ordered]@{}; $dbg = @(); foreach ($cc in @($script:Cats)) { $ck = [string]($cc['k']); $dbg += ($cc.GetType().Name + ':' + $ck + ':' + [string]($cc['t'])); $cats[$ck] = [ordered]@{ t = [string]($cc['t']); d = [string]($cc['d']) } }
    [Console]::Error.WriteLine($dbg -join ' || ')
    $items = [ordered]@{}
    foreach ($i in $script:Catalog) {
        if ($items.Contains($i.Name)) { continue }
        $arr = New-Object 'Collections.ArrayList'
        [void]$arr.Add($i.Name); [void]$arr.Add($i.Desc); [void]$arr.Add($i.Note)
        foreach ($ask in @($i.Ask)) { if ($ask) { [void]$arr.Add($ask.Split('|')[1]) } }
        $items[$i.Name] = $arr.ToArray()
    }
    @{ ui = $ui; cats = $cats; items = $items } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $env:CMDOUT_STRINGS -Encoding UTF8
    exit 0
}

function Get-UndoName([string]$n) { $t = @($script:Catalog | Where-Object { $_.Name -eq $n })[0]; if ($t) { return (Tx $t 0) } else { return $n } }
function Get-PackItem([string]$name) {
    if (-not $script:Pack) { return $null }
    $p = $script:Pack.items.PSObject.Properties[$name]
    if ($p) { return $p.Value }
    return $null
}
function Get-ItemText($item) {    # returns the localized array for this tool, or $null
    if (-not $item -or $item.Custom -or $script:Lang -eq 'en') { return $null }
    if ($script:Lang -eq 'ar') { return $script:Ar[$item.Name] }
    return (Get-PackItem $item.Name)
}
function L([string]$k) {
    if ($script:Pack) {
        $pv = $script:Pack.ui.PSObject.Properties[$k]
        if ($pv -and $pv.Value) { return [string]$pv.Value }
    }
    $v = $script:S[$k]; if (-not $v) { return $k }
    if ($script:Lang -eq 'ar') { return $v[1] } else { return $v[0] }
}
function Tx($item, [int]$idx) {    # 0 = name, 1 = description, 2 = note
    $en = @($item.Name, $item.Desc, $item.Note)[$idx]
    $a = Get-ItemText $item
    if ($a -and $a.Count -gt $idx -and $a[$idx]) { return $a[$idx] }
    return $en
}
function Get-Asks($item) {
    $out = @(); $n = 0
    $a = Get-ItemText $item
    foreach ($ask in @($item.Ask)) {
        if (-not $ask) { continue }
        $p = $ask.Split('|')
        if ($a -and $a.Count -gt (3 + $n) -and $a[3 + $n]) { $p[1] = $a[3 + $n] }
        $out += ($p -join '|'); $n++
    }
    return $out
}
function Loc-Time([string]$t) {
    if ($script:Lang -ne 'ar' -or -not $t) { return $t }
    return ($t -replace 'under 1 min', 'أقل من دقيقة' -replace 'several', 'عدة' -replace 'hours', 'ساعات' -replace 'min', 'دقيقة' -replace 'sec', 'ثانية')
}
function CatT($c) {
    if ($script:Lang -eq 'ar') { return $c.ta }
    if ($script:Pack) { $p = $script:Pack.cats.PSObject.Properties[$c.k]; if ($p -and $p.Value.t) { return $p.Value.t } }
    return $c.t
}
function CatD($c) {
    if ($script:Lang -eq 'ar') { return $c.da }
    if ($script:Pack) { $p = $script:Pack.cats.PSObject.Properties[$c.k]; if ($p -and $p.Value.d) { return $p.Value.d } }
    return $c.d
}

function Get-UndoName([string]$n) { $t = @($script:Catalog | Where-Object { $_.Name -eq $n })[0]; if ($t) { return (Tx $t 0) } else { return $n } }
function Get-PackItem([string]$name) {
    if (-not $script:Pack) { return $null }
    $p = $script:Pack.items.PSObject.Properties[$name]
    if ($p) { return $p.Value }
    return $null
}
function Get-ItemText($item) {    # returns the localized array for this tool, or $null
    if (-not $item -or $item.Custom -or $script:Lang -eq 'en') { return $null }
    if ($script:Lang -eq 'ar') { return $script:Ar[$item.Name] }
    return (Get-PackItem $item.Name)
}
function L([string]$k) {
    if ($script:Pack) {
        $pv = $script:Pack.ui.PSObject.Properties[$k]
        if ($pv -and $pv.Value) { return [string]$pv.Value }
    }
    $v = $script:S[$k]; if (-not $v) { return $k }
    if ($script:Lang -eq 'ar') { return $v[1] } else { return $v[0] }
}
function Tx($item, [int]$idx) {    # 0 = name, 1 = description, 2 = note
    $en = @($item.Name, $item.Desc, $item.Note)[$idx]
    $a = Get-ItemText $item
    if ($a -and $a.Count -gt $idx -and $a[$idx]) { return $a[$idx] }
    return $en
}
function Get-Asks($item) {
    $out = @(); $n = 0
    $a = Get-ItemText $item
    foreach ($ask in @($item.Ask)) {
        if (-not $ask) { continue }
        $p = $ask.Split('|')
        if ($a -and $a.Count -gt (3 + $n) -and $a[3 + $n]) { $p[1] = $a[3 + $n] }
        $out += ($p -join '|'); $n++
    }
    return $out
}
function Loc-Time([string]$t) {
    if ($script:Lang -ne 'ar' -or -not $t) { return $t }
    return ($t -replace 'under 1 min', 'أقل من دقيقة' -replace 'several', 'عدة' -replace 'hours', 'ساعات' -replace 'min', 'دقيقة' -replace 'sec', 'ثانية')
}
function CatT($c) {
    if ($script:Lang -eq 'ar') { return $c.ta }
    if ($script:Pack) { $p = $script:Pack.cats.PSObject.Properties[$c.k]; if ($p -and $p.Value.t) { return $p.Value.t } }
    return $c.t
}
function CatD($c) {
    if ($script:Lang -eq 'ar') { return $c.da }
    if ($script:Pack) { $p = $script:Pack.cats.PSObject.Properties[$c.k]; if ($p -and $p.Value.d) { return $p.Value.d } }
    return $c.d
}

if ($DumpStrings) {
    $ui = [ordered]@{}; foreach ($k in @($script:S.Keys)) { $v = $script:S[$k]; $ui["$k"] = if ($v -is [array]) { [string]($v[0]) } else { [string]$v } }
    $cats = [ordered]@{}; $dbg = @(); foreach ($cc in @($script:Cats)) { $ck = [string]($cc['k']); $dbg += ($cc.GetType().Name + ':' + $ck + ':' + [string]($cc['t'])); $cats[$ck] = [ordered]@{ t = [string]($cc['t']); d = [string]($cc['d']) } }
    [Console]::Error.WriteLine($dbg -join ' || ')
    $items = [ordered]@{}
    foreach ($i in $script:Catalog) {
        if ($items.Contains($i.Name)) { continue }
        $arr = New-Object 'Collections.ArrayList'
        [void]$arr.Add($i.Name); [void]$arr.Add($i.Desc); [void]$arr.Add($i.Note)
        foreach ($ask in @($i.Ask)) { if ($ask) { [void]$arr.Add($ask.Split('|')[1]) } }
        $items[$i.Name] = $arr.ToArray()
    }
    @{ ui = $ui; cats = $cats; items = $items } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $env:CMDOUT_STRINGS -Encoding UTF8
    exit 0
}

function Get-UndoName([string]$n) { $t = @($script:Catalog | Where-Object { $_.Name -eq $n })[0]; if ($t) { return (Tx $t 0) } else { return $n } }
function Get-PackItem([string]$name) {
    if (-not $script:Pack) { return $null }
    $p = $script:Pack.items.PSObject.Properties[$name]
    if ($p) { return $p.Value }
    return $null
}
function Get-ItemText($item) {    # returns the localized array for this tool, or $null
    if (-not $item -or $item.Custom -or $script:Lang -eq 'en') { return $null }
    if ($script:Lang -eq 'ar') { return $script:Ar[$item.Name] }
    return (Get-PackItem $item.Name)
}
function L([string]$k) {
    if ($script:Pack) {
        $pv = $script:Pack.ui.PSObject.Properties[$k]
        if ($pv -and $pv.Value) { return [string]$pv.Value }
    }
    $v = $script:S[$k]; if (-not $v) { return $k }
    if ($script:Lang -eq 'ar') { return $v[1] } else { return $v[0] }
}
function Tx($item, [int]$idx) {    # 0 = name, 1 = description, 2 = note
    $en = @($item.Name, $item.Desc, $item.Note)[$idx]
    $a = Get-ItemText $item
    if ($a -and $a.Count -gt $idx -and $a[$idx]) { return $a[$idx] }
    return $en
}
function Get-Asks($item) {
    $out = @(); $n = 0
    $a = Get-ItemText $item
    foreach ($ask in @($item.Ask)) {
        if (-not $ask) { continue }
        $p = $ask.Split('|')
        if ($a -and $a.Count -gt (3 + $n) -and $a[3 + $n]) { $p[1] = $a[3 + $n] }
        $out += ($p -join '|'); $n++
    }
    return $out
}
function Loc-Time([string]$t) {
    if ($script:Lang -ne 'ar' -or -not $t) { return $t }
    return ($t -replace 'under 1 min', 'أقل من دقيقة' -replace 'several', 'عدة' -replace 'hours', 'ساعات' -replace 'min', 'دقيقة' -replace 'sec', 'ثانية')
}
function CatT($c) {
    if ($script:Lang -eq 'ar') { return $c.ta }
    if ($script:Pack) { $p = $script:Pack.cats.PSObject.Properties[$c.k]; if ($p -and $p.Value.t) { return $p.Value.t } }
    return $c.t
}
function CatD($c) {
    if ($script:Lang -eq 'ar') { return $c.da }
    if ($script:Pack) { $p = $script:Pack.cats.PSObject.Properties[$c.k]; if ($p -and $p.Value.d) { return $p.Value.d } }
    return $c.d
}

if ($DumpStrings) {
    $ui = [ordered]@{}; foreach ($k in @($script:S.Keys)) { $v = $script:S[$k]; $ui["$k"] = if ($v -is [array]) { [string]$v[0] } else { [string]$v } }
    [Console]::Error.WriteLine("DBG cats type=" + $script:Cats.GetType().FullName + " count=" + @($script:Cats).Count + " first=" + @($script:Cats)[0].GetType().FullName + " keys=" + ((@($script:Cats)[0].Keys) -join ','))
    $cats = [ordered]@{}; foreach ($c in @($script:Cats)) { $ck = [string]$c['k']; $cats[$ck] = [ordered]@{ t = [string]$c['t']; d = [string]$c['d'] } }
    $items = [ordered]@{}
    foreach ($i in $script:Catalog) {
        if ($items.Contains($i.Name)) { continue }
        $arr = New-Object 'Collections.ArrayList'
        [void]$arr.Add($i.Name); [void]$arr.Add($i.Desc); [void]$arr.Add($i.Note)
        foreach ($ask in @($i.Ask)) { if ($ask) { [void]$arr.Add($ask.Split('|')[1]) } }
        $items[$i.Name] = $arr.ToArray()
    }
    @{ ui = $ui; cats = $cats; items = $items } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $env:CMDOUT_STRINGS -Encoding UTF8
    exit 0
}

# ------------------------------------------------------------------
# 6. UI helpers
# ------------------------------------------------------------------
function Esc($t) { [Security.SecurityElement]::Escape([string]$t) }
function Get-Brush($hex) { (New-Object Windows.Media.BrushConverter).ConvertFromString($hex) }
function Msg($text, $caption, $button = 'OK', $icon = 'Information') {
    $opt = if ($script:Lang -eq 'ar') { [Windows.MessageBoxOptions]'RightAlign, RtlReading' } else { [Windows.MessageBoxOptions]'None' }
    return [Windows.MessageBox]::Show($script:Win, [string]$text, [string]$caption, [Windows.MessageBoxButton]$button, [Windows.MessageBoxImage]$icon, [Windows.MessageBoxResult]'None', $opt)
}
function Add-Out($text) {
    $o = $script:Out
    $o.AppendText($text)
    if ($o.Text.Length -gt 300000) { $o.Text = $o.Text.Substring($o.Text.Length - 200000) }
    $o.ScrollToEnd()
}
function Set-Status($text, $hex = '#E8EDF4') { $script:Status.Text = $text; $script:Status.Foreground = Get-Brush $hex }

function Get-View([string]$key, [string]$q) {
    $all = @($script:Catalog) + @($script:Custom)
    if (-not $script:ShowCommunity) { $all = @($all | Where-Object { -not $_.Community }) }
    if ($q) {
        $words = $q.ToLower().Split(' ', [StringSplitOptions]::RemoveEmptyEntries)
        return @($all | Where-Object {
            $hay = $_.Name + ' ' + $_.Desc + ' ' + $_.Cmd + ' ' + $_.Cat
            $a = Get-ItemText $_; if ($a) { $hay += ' ' + $a[0] + ' ' + $a[1] }; if ($script:Pack) { $p = $script:Pack.cats.PSObject.Properties[$_.Cat]; if ($p) { $hay += ' ' + $p.Value.t } }
            if ($_.Community) { $hay += ' community مجتمعي' }
            $hay = $hay.ToLower()
            $ok = $true; foreach ($w in $words) { if (-not $hay.Contains($w)) { $ok = $false; break } }; $ok })
    }
    switch ($key) {
        'quick' { return @($all | Where-Object { $_.Quick }) }
        'fav'   { return @($all | Where-Object { $script:Favs -contains $_.Id }) }
        'all'   { return $all }
        default { return @($all | Where-Object { $_.Cat -eq $key }) }
    }
}
function Update-Counts {
    foreach ($k in $script:NavItems.Keys) {
        $script:NavItems[$k].Content.Children[1].Text = [string]@(Get-View $k '').Count
    }
}

# ---- small dialog that asks for text values; returns an ordered dictionary or $null ----
function Show-Input($title, $intro, $fields) {
    $x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="500" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="NoResize" ShowInTaskbar="False"
        Background="#F1F3F7" FontFamily="Segoe UI">
  <StackPanel Margin="24,20,24,22">
    <TextBlock x:Name="Intro" TextWrapping="Wrap" Foreground="#4A5666" FontSize="13"/>
    <StackPanel x:Name="Rows"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,22,0,0">
      <Button x:Name="Cancel" IsCancel="True" Margin="0,0,8,0" MinWidth="84"/>
      <Button x:Name="Ok" IsDefault="True" MinWidth="104"/>
    </StackPanel>
  </StackPanel>
</Window>
'@
    $w = [Windows.Markup.XamlReader]::Parse($x)
    $w.Title = $title; $w.Owner = $script:Win; $w.FlowDirection = $script:Win.FlowDirection
    $w.FindName('Intro').Text = $intro
    $cancel = $w.FindName('Cancel'); $cancel.Content = L 'dlg_cancel'; $cancel.Style = $script:Win.FindResource('Soft')
    $ok = $w.FindName('Ok'); $ok.Content = L 'dlg_ok'; $ok.Style = $script:Win.FindResource('Primary')
    $boxes = [ordered]@{}
    foreach ($f in $fields) {
        $p = $f.Split('|')
        $row = [Windows.Markup.XamlReader]::Parse(('<StackPanel xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"><TextBlock Text="{0}" TextWrapping="Wrap" Foreground="#1B2430" FontSize="13" FontWeight="SemiBold" Margin="0,14,0,5"/><TextBox x:Name="tb" Text="{1}" FlowDirection="LeftToRight" FontSize="14" Padding="8,6" Foreground="#1B2430" BorderBrush="#B9C2D0"/></StackPanel>' -f (Esc $p[1]), (Esc $p[2])))
        $boxes[$p[0]] = $row.FindName('tb')
        [void]$w.FindName('Rows').Children.Add($row)
    }
    $w.Tag = $boxes
    $ok.Tag = $w
    $ok.Add_Click({ param($s, $e) $s.Tag.DialogResult = $true })
    $w.Add_Loaded({ param($s, $e) $first = @($s.Tag.Values)[0]; if ($first) { $first.Focus() | Out-Null; $first.SelectAll() } })
    if ($w.ShowDialog()) {
        $res = [ordered]@{}
        foreach ($k in $boxes.Keys) { $res[$k] = $boxes[$k].Text.Trim() }
        return $res
    }
    return $null
}

# ------------------------------------------------------------------
# 7. Exporting .bat files
# ------------------------------------------------------------------
function BatText($t) { return (([string]$t -replace '%', '%%') -replace '([&|<>^])', '^$1') }
function Get-PsBatLines([string]$cmd) {
    $pre = '$ProgressPreference = "SilentlyContinue"; '
    $head = 'powershell -NoProfile -ExecutionPolicy Bypass -EncodedCommand '
    $enc = { param($t) [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($t)) }
    $one = & $enc ($pre + $cmd)
    if ($one.Length -le 7000) { return @($head + $one) }
    # too long for one line: split between lines, but only if every line is a complete statement on its own
    $src = @($cmd -split "`r?`n" | Where-Object { $_.Trim() })
    foreach ($l in $src) { $t = $null; $e = $null; [void][Management.Automation.Language.Parser]::ParseInput($l, [ref]$t, [ref]$e); if ($e.Count) { return @($head + $one) } }
    $out = New-Object 'Collections.Generic.List[string]'; $chunk = ''
    foreach ($l in $src) {
        $try = if ($chunk) { $chunk + "`n" + $l } else { $l }
        if ($chunk -and (& $enc ($pre + $try)).Length -gt 7000) { $out.Add($head + (& $enc ($pre + $chunk))); $chunk = $l } else { $chunk = $try }
    }
    if ($chunk) { $out.Add($head + (& $enc ($pre + $chunk))) }
    return $out.ToArray()
}
function Get-BatLines($item) {
    $lines = New-Object 'Collections.Generic.List[string]'
    $cmd = $item.Cmd
    foreach ($a in @($item.Ask)) {
        if (-not $a) { continue }
        $p = $a.Split('|'); $k = $p[0]
        $q = ($p[1] -replace '[&|<>^"%]', ''); $d = $p[2]; $dd = ($d -replace '[&|<>^"%]', '')
        $lines.Add(('set "wt_{0}={1}"' -f $k, $d))
        $prompt = if ($d) { $q + ' [' + $dd + ']: ' } else { $q + ': ' }
        $lines.Add(('set /p "wt_{0}={1}"' -f $k, $prompt))
        if ($item.Mode -eq 'ps') { $cmd = $cmd.Replace("<<$k>>", ('$env:wt_' + $k)) } else { $cmd = $cmd.Replace("<<$k>>", ('%wt_' + $k + '%')) }
    }
    if ($item.Mode -eq 'ps') {
        foreach ($pl in (Get-PsBatLines $cmd)) { $lines.Add($pl) }
    }
    elseif ($item.Mode -eq 'launch') { $lines.Add('start "" ' + $cmd) }
    else { foreach ($ln in ($cmd -split "`r?`n")) { $lines.Add($ln) } }
    return $lines.ToArray()
}
function Get-BatHeader([string]$title) {
    $h = New-Object 'Collections.Generic.List[string]'
    $h.Add('@echo off'); $h.Add('title ' + $title)
    $h.Add('net session >nul 2>&1'); $h.Add('if %errorLevel% neq 0 (')
    $h.Add('    echo Administrator rights are needed. Asking Windows for permission...')
    $h.Add('    powershell -NoProfile -Command "Start-Process -FilePath ''%~f0'' -Verb RunAs"')
    $h.Add('    exit /b'); $h.Add(')')
    return $h.ToArray()
}
function Save-Bat($item) {
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $nm = ($item.Name -replace '[^A-Za-z0-9]+', '_').Trim('_'); if (-not $nm) { $nm = 'MyCommand' }
    $dlg.FileName = $nm + '.bat'; $dlg.Filter = 'Batch file (*.bat)|*.bat'
    $dlg.InitialDirectory = [Environment]::GetFolderPath('Desktop')
    if (-not $dlg.ShowDialog()) { return }
    $title = ($item.Name -replace '[&|<>^%"]', '')
    $all = New-Object 'Collections.Generic.List[string]'
    $all.AddRange([string[]](Get-BatHeader $title))
    $all.Add('echo ===== ' + $title + ' ====='); $all.Add('echo.')
    $all.AddRange([string[]]@(Get-BatLines $item))
    $all.Add('echo.'); $all.Add('pause')
    [IO.File]::WriteAllText($dlg.FileName, (($all.ToArray() -join "`r`n") + "`r`n"), $script:OemEnc)
    Set-Status ((L 'bat_saved') -f $dlg.FileName)
}
function Export-FavBat {
    $items = @(Get-View 'fav' '')
    if ($items.Count -eq 0) { [void](Msg (L 'bat_none') 'Cmdchest'); return }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.FileName = 'My_Toolbox.bat'; $dlg.Filter = 'Batch file (*.bat)|*.bat'
    $dlg.InitialDirectory = [Environment]::GetFolderPath('Desktop')
    if (-not $dlg.ShowDialog()) { return }
    $all = New-Object 'Collections.Generic.List[string]'
    $all.AddRange([string[]](Get-BatHeader 'My Toolbox'))
    $all.Add(':menu'); $all.Add('cls')
    $all.Add('echo =============================================='); $all.Add('echo   My Toolbox (made with Cmdchest)'); $all.Add('echo =============================================='); $all.Add('echo.')
    $n = 0
    foreach ($i in $items) { $n++; $all.Add(('echo   {0}. {1}' -f $n, (BatText $i.Name))) }
    $all.Add('echo   0. Exit'); $all.Add('echo.'); $all.Add('set "pick="')
    $all.Add('set /p "pick=Type a number and press Enter: "'); $all.Add('if "%pick%"=="0" exit /b')
    for ($k = 1; $k -le $n; $k++) { $all.Add(('if "%pick%"=="{0}" goto t{0}' -f $k)) }
    $all.Add('goto menu')
    $n = 0
    foreach ($i in $items) {
        $n++
        $all.Add(''); $all.Add(':t' + $n); $all.Add('cls'); $all.Add('echo ===== ' + (BatText $i.Name) + ' ====='); $all.Add('echo.')
        $all.AddRange([string[]]@(Get-BatLines $i))
        $all.Add('echo.'); $all.Add('pause'); $all.Add('goto menu')
    }
    [IO.File]::WriteAllText($dlg.FileName, (($all.ToArray() -join "`r`n") + "`r`n"), $script:OemEnc)
    Set-Status ((L 'bat_done') -f $items.Count, $dlg.FileName)
}

# ------------------------------------------------------------------
# 8. Running things
# ------------------------------------------------------------------
function Start-Tool($item) {
    $cmd = $item.Cmd
    $title = Tx $item 0
    if ($item.Ask) {
        $vals = Show-Input $title ((L 'dlg_intro') -f (Tx $item 1)) @(Get-Asks $item)
        if (-not $vals) { return }
        foreach ($k in $vals.Keys) {
            $v = $vals[$k]
            if (-not $v -and $k -ne 'replace') { [void](Msg (L 'fill_all') $title); return }
            if ($k -eq 'drive') {
                if ($v -notmatch '^[A-Za-z]:?\\?$') { [void](Msg (L 'bad_drive') $title); return }
                $v = $v.Substring(0, 1).ToUpper()
            }
            if (@('seconds', 'minutes', 'days', 'length', 'port') -contains $k -and $v -notmatch '^\d{1,6}$') { [void](Msg (L 'bad_number') $title); return }
            if ($k -eq 'time' -and $v -notmatch '^([01]?\d|2[0-3]):[0-5]\d$') { [void](Msg (L 'bad_time') $title); return }
            if ($item.Mode -eq 'ps') {
                [Environment]::SetEnvironmentVariable("wt_$k", $v, 'Process')
                $cmd = $cmd.Replace("<<$k>>", ('$env:wt_' + $k))
            } else {
                if ($v -match '[&|<>^%"]') { [void](Msg (L 'bad_chars') $title); return }
                if ($v.Length -gt 3 -and $v.EndsWith('\')) { $v = $v.TrimEnd('\') }
                $cmd = $cmd.Replace("<<$k>>", $v)
            }
        }
    }
    $forceComm = ($item.Community -and $item.Risk -ne 'safe')
    $mustAsk = ($item.Risk -eq 'danger') -or ($item.Risk -eq 'caution' -and $script:Chk.IsChecked) -or $forceComm
    if ($mustAsk) {
        $msg = $title + "`n`n" + (Tx $item 1) + "`n`n"
        $note = Tx $item 2
        if ($note) { $msg += $note + "`n`n" }
        if ($item.Community) { $msg += ((L 'comm_confirm') + "`n`n") }
        if ($item.Undo) { $msg += (((L 'undo_line') -f (Get-UndoName $item.Undo)) + "`n`n") }
        $msg += (L 'confirm_q')
        $icon = if ($item.Risk -eq 'danger') { 'Warning' } else { 'Question' }
        if ((Msg $msg (L 'confirm_t') 'YesNo' $icon) -ne 'Yes') { return }
    }
    $line = ($cmd -replace '\s+', ' ')
    if ($item.Community -and $item.Risk -ne 'safe' -and $item.Mode -eq 'ps' -and $script:RpChk.IsChecked) { $cmd = $script:RpSnippet + "`n" + $cmd }
    switch ($item.Mode) {
        'launch' {
            Start-Process cmd.exe -WindowStyle Hidden -ArgumentList ('/d /s /c "start "" {0}"' -f $cmd)
            Set-Status ((L 'st_opened') -f $title)
        }
        'window' {
            Start-Process cmd.exe -ArgumentList ('/d /s /c "title Cmdchest - {0} & {1} & echo. & echo ===== Finished. You can close this window. ===== & pause >nul"' -f ($item.Name -replace '[&|<>^%"]', ''), $cmd)
            Set-Status ((L 'st_window') -f $title)
            Add-Out ("▶ {0}  (opened in a separate console window)`n   {1}`n`n" -f $item.Name, $line)
        }
        default { Start-Live $item $cmd $line }
    }
}

function Start-Live($item, $cmd, $line) {
    if ($script:Runner -and -not $script:Runner.P.HasExited) { [void](Msg (L 'busy_msg') 'Cmdchest'); return }
    if ($item.Mode -eq 'ps') {
        $pre = '[Console]::OutputEncoding = [Text.Encoding]::UTF8; $ProgressPreference = ''SilentlyContinue''; '
        $b64 = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($pre + $cmd))
        $file = 'powershell.exe'; $arg = '-NoProfile -ExecutionPolicy Bypass -InputFormat None -OutputFormat Text -EncodedCommand ' + $b64
        $enc = [Text.Encoding]::UTF8
    } else {
        $file = $env:ComSpec; $arg = '/d /s /c "' + $cmd + '"'; $enc = $script:OemEnc
    }
    Add-Out ("▶ {0}   [{1}]`n   {2}`n`n" -f $item.Name, (Get-Date -Format 'HH:mm:ss'), $line)
    $script:Runner = New-Object ProcRunner
    try { $script:Runner.Start($file, $arg, $enc) }
    catch { Add-Out ("Could not start: $_`n`n"); $script:Runner = $null; Set-Status (L 'st_nostart') '#FF8A80'; return }
    $script:RunItem = $item; $script:Stopped = $false
    $script:Sw = [Diagnostics.Stopwatch]::StartNew()
    $script:StopBtn.IsEnabled = $true; $script:Spin.Visibility = 'Visible'
    Set-Status ((L 'st_running') -f (Tx $item 0))
    $script:Timer.Start()
}

function Step-Timer {
    $r = $script:Runner
    if (-not $r) { $script:Timer.Stop(); return }
    $done = $false
    if ($r.P.HasExited) { $r.P.WaitForExit(); $done = $true }
    $sb = New-Object Text.StringBuilder
    $ln = $null
    $nm = Tx $script:RunItem 0
    while ($r.Lines.TryDequeue([ref]$ln)) {
        if ($ln.Length -gt 0 -and $ln[0] -eq [char]1) { Set-Status (((L 'st_running') -f $nm) + '  ' + $ln.Substring(1)) }
        else { [void]$sb.AppendLine($ln) }
    }
    if ($sb.Length -gt 0) { Add-Out $sb.ToString() }
    $script:Elapsed.Text = '{0:mm\:ss}' -f $script:Sw.Elapsed
    if ($done) {
        $script:Timer.Stop()
        $code = $r.P.ExitCode; $secs = [int]$script:Sw.Elapsed.TotalSeconds
        $okay = ($code -eq 0) -or ($script:RunItem.Cmd -match 'robocopy' -and $code -lt 8)
        $script:Spin.Visibility = 'Collapsed'; $script:StopBtn.IsEnabled = $false
        if ($script:Stopped) { Set-Status ((L 'st_stopped') -f $nm) '#F5C26B' }
        elseif ($okay)      { Set-Status ((L 'st_finished') -f $nm) '#6FE3A8' }
        else                { Set-Status ((L 'st_exit') -f $code, $nm) '#F5C26B' }
        Add-Out ("`n-- finished in $secs s, exit code $code --`n`n")
        $script:Runner = $null
    }
}

# ------------------------------------------------------------------
# 9. Cards
# ------------------------------------------------------------------
function New-Chip($text, $bg, $fg) {
    if (-not $text) { return '' }
    '<Border Background="{0}" CornerRadius="4" Padding="7,2" Margin="0,0,6,2" VerticalAlignment="Center"><TextBlock Text="{1}" FontSize="11.5" Foreground="{2}"/></Border>' -f $bg, (Esc $text), $fg
}

$script:CardTpl = @'
<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Background="White" BorderBrush="#DDE2EA" BorderThickness="1" CornerRadius="8" Margin="0,0,0,10">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="6"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <Border Background="@@BAR@@" CornerRadius="@@RADIUS@@"/>
    <StackPanel Grid.Column="1" Margin="16,13,12,13">
      <WrapPanel>
        <TextBlock Text="@@NAME@@" FontSize="15.5" FontWeight="SemiBold" Foreground="#1B2430" Margin="0,0,10,2" VerticalAlignment="Center"/>
        @@CHIPS@@
      </WrapPanel>
      <TextBlock Text="@@DESC@@" TextWrapping="Wrap" Foreground="#4A5666" FontSize="13" LineHeight="19" Margin="0,3,0,0"/>
      @@NOTE@@
      <TextBlock Text="@@CMD@@" FlowDirection="LeftToRight" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" Foreground="#7A8697" TextTrimming="CharacterEllipsis" Margin="0,8,0,0" ToolTip="@@CMDTIP@@"/>
    </StackPanel>
    <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,14,0">
      <Button x:Name="FavBtn" Content="@@STAR@@" Margin="0,0,6,0" ToolTip="@@FAVTIP@@"/>
      <Button x:Name="MoreBtn" Content="⋯" Margin="0,0,6,0" ToolTip="@@MORETIP@@"/>
      <Button x:Name="RunBtn" Content="@@RUNTXT@@" MinWidth="88"/>
    </StackPanel>
  </Grid>
</Border>
'@

function Build-CardXaml($i, [bool]$ar) {
    $m = $script:RiskMeta[$i.Risk]; if (-not $m) { $m = $script:RiskMeta['caution'] }
    $mode = if ($i.Mode -eq 'launch') { 'mode_launch' } elseif ($i.Mode -eq 'window') { 'mode_window' } else { 'mode_live' }
    $chips = (New-Chip (L ('risk_' + $i.Risk)) $m.Bg $m.Fg) + (New-Chip (L $mode) '#EAEEF4' '#5A6677')
    if ($i.Community) { $chips += New-Chip (L 'chip_comm') '#EDE7FB' '#5B3BB5' }
    if ($i.Time) { $chips += New-Chip ('⏱ ' + (Loc-Time $i.Time)) '#EAEEF4' '#5A6677' }
    $noteTxt = Tx $i 2
    $note = ''
    if ($noteTxt) { $note = '<TextBlock Text="{0}" TextWrapping="Wrap" Foreground="{1}" FontSize="12.5" Margin="0,6,0,0"/>' -f (Esc ($m.Mark + ' ' + $noteTxt)), $m.NoteFg }
    $uc = if ($i.Community) { '#5B3BB5' } else { '#3C5A8A' }
    if ($i.Community) { $note += '<TextBlock Text="{0}" TextWrapping="Wrap" Foreground="#5B3BB5" FontSize="12.5" Margin="0,6,0,0"/>' -f (Esc ('👥 ' + ((L 'comm_src') -f $i.Src))) }
    if ($i.Undo) { $note += '<TextBlock Text="{0}" TextWrapping="Wrap" Foreground="{1}" FontSize="12.5" Margin="0,4,0,0"/>' -f (Esc ('↩ ' + ((L 'undo_line') -f (Get-UndoName $i.Undo)))), $uc }
    $one = ($i.Cmd -replace '\s+', ' ')
    $star = if ($script:Favs -contains $i.Id) { '★' } else { '☆' }
    $runTxt = if ($i.Mode -eq 'launch') { L 'open' } else { L 'run' }
    $radius = if ($ar) { '0,7,7,0' } else { '7,0,0,7' }
    return $script:CardTpl.Replace('@@BAR@@', $m.Bar).Replace('@@RADIUS@@', $radius).Replace('@@NAME@@', (Esc (Tx $i 0))).Replace('@@CHIPS@@', $chips).Replace('@@DESC@@', (Esc (Tx $i 1))).Replace('@@NOTE@@', $note).Replace('@@CMD@@', (Esc $one)).Replace('@@CMDTIP@@', (Esc $one)).Replace('@@STAR@@', $star).Replace('@@RUNTXT@@', (Esc $runTxt)).Replace('@@FAVTIP@@', (Esc (L 'fav_tip'))).Replace('@@MORETIP@@', (Esc (L 'more_tip')))
}

function New-Card($i) {
    $card = [Windows.Markup.XamlReader]::Parse((Build-CardXaml $i ($script:Lang -eq 'ar')))
    $run = $card.FindName('RunBtn'); $more = $card.FindName('MoreBtn'); $fav = $card.FindName('FavBtn')
    $run.Style = $script:Win.FindResource('Primary')
    foreach ($b in $more, $fav) { $b.Style = $script:Win.FindResource('Soft') }
    if ($script:Favs -contains $i.Id) { $fav.Foreground = Get-Brush '#D98A12' }
    $run.Tag = $i; $more.Tag = $i; $fav.Tag = $i
    $run.Add_Click({ param($s, $e) Start-Tool $s.Tag })
    $fav.Add_Click({ param($s, $e)
        $id = $s.Tag.Id
        if ($script:Favs -contains $id) { $script:Favs = @($script:Favs | Where-Object { $_ -ne $id }); $s.Content = '☆'; $s.Foreground = Get-Brush '#2B3645' }
        else { $script:Favs = @($script:Favs) + $id; $s.Content = '★'; $s.Foreground = Get-Brush '#D98A12' }
        Save-Config; Update-Counts
        if ($script:CurKey -eq 'fav') { Show-Cards } })
    $more.Add_Click({ param($s, $e)
        $it = $s.Tag
        $cm = New-Object Windows.Controls.ContextMenu
        $cm.FlowDirection = $script:Win.FlowDirection
        $m1 = New-Object Windows.Controls.MenuItem; $m1.Header = L 'menu_copy'; $m1.Tag = $it
        $m1.Add_Click({ param($s2, $e2) [Windows.Clipboard]::SetText($s2.Tag.Cmd); Set-Status (L 'copied_cmd') })
        [void]$cm.Items.Add($m1)
        $m2 = New-Object Windows.Controls.MenuItem; $m2.Header = L 'menu_bat'; $m2.Tag = $it
        $m2.Add_Click({ param($s2, $e2) Save-Bat $s2.Tag })
        [void]$cm.Items.Add($m2)
        $srcKey = if ($it.Src) { ($it.Src -split ',')[0].Trim() } else { '' }
        if ($srcKey -and $script:SrcUrl[$srcKey]) {
            $m4 = New-Object Windows.Controls.MenuItem; $m4.Header = L 'menu_src'; $m4.Tag = $script:SrcUrl[$srcKey]
            $m4.Add_Click({ param($s2, $e2) Start-Process $s2.Tag })
            [void]$cm.Items.Add($m4)
        }
        if ($it.Custom) {
            $m3 = New-Object Windows.Controls.MenuItem; $m3.Header = L 'menu_delete'; $m3.Tag = $it
            $m3.Add_Click({ param($s2, $e2)
                $t = $s2.Tag
                if ((Msg ((L 'del_confirm') -f $t.Name) (L 'confirm_t') 'YesNo' 'Question') -eq 'Yes') {
                    $script:Custom = @($script:Custom | Where-Object { $_.Id -ne $t.Id }); $script:Favs = @($script:Favs | Where-Object { $_ -ne $t.Id })
                    Save-Config; Update-Counts; Show-Cards } })
            [void]$cm.Items.Add($m3)
        }
        $cm.PlacementTarget = $s; $cm.IsOpen = $true })
    return $card
}

function Show-Cards {
    $q = $script:Search.Text.Trim()
    $items = @(Get-View $script:CurKey $q)
    $script:Cards.Children.Clear()
    if ($q) { $script:CatTitle.Text = L 'search_title'; $script:CatDesc.Text = (L 'search_desc') -f $items.Count, $q }
    else {
        $c = $script:Cats | Where-Object { $_.k -eq $script:CurKey }
        $script:CatTitle.Text = CatT $c; $script:CatDesc.Text = CatD $c
    }
    if ($items.Count -eq 0) {
        $hiddenOnly = (-not $script:ShowCommunity) -and (-not $q) -and (@($script:Catalog | Where-Object { $_.Cat -eq $script:CurKey -and $_.Community }).Count -gt 0)
        $msg = if ($hiddenOnly) { L 'empty_hidden' } elseif ($q) { L 'empty_search' } elseif ($script:CurKey -eq 'fav') { L 'empty_fav' } else { L 'empty_custom' }
        $tb = New-Object Windows.Controls.TextBlock
        $tb.Text = $msg; $tb.Foreground = Get-Brush '#5F6B7C'; $tb.FontSize = 14; $tb.Margin = '4,20,0,0'; $tb.TextWrapping = 'Wrap'
        [void]$script:Cards.Children.Add($tb)
    }
    foreach ($i in $items) { [void]$script:Cards.Children.Add((New-Card $i)) }
    $script:Scroll.ScrollToTop()
}

function Set-AdminText {
    if ($script:IsAdmin) { $script:AdminTxt.Text = L 'admin_on'; $script:AdminTxt.Foreground = Get-Brush '#58D69B' }
    else { $script:AdminTxt.Text = L 'admin_off'; $script:AdminTxt.Foreground = Get-Brush '#F5B84A' }
}

function Apply-Language {
    $ar = ($script:Lang -eq 'ar')
    $script:Win.FlowDirection = $(if ($ar) { 'RightToLeft' } else { 'LeftToRight' })
    $script:Out.FlowDirection = 'LeftToRight'
    $script:Tagline.Text = L 'app_tag'
    if ($script:LangBox -and (-not $script:LangBox.SelectedItem -or $script:LangBox.SelectedItem.Code -ne $script:Lang)) {
        $script:LangInit = $true
        foreach ($li in $script:LangBox.Items) { if ($li.Code -eq $script:Lang) { $script:LangBox.SelectedItem = $li; break } }
        $script:LangInit = $false
    }
    $script:AddBtn.Content = L 'add_btn'; $script:ExportBtn.Content = L 'export_btn'
    $script:ConfirmTxt.Text = L 'confirm_chk'; $script:ShowCommTxt.Text = L 'show_comm'; $script:RpTxt.Text = L 'rp_chk'
    $script:AdminBtn.Content = L 'admin_btn'
    $script:SearchHint.Text = L 'search_hint'
    $script:LegSafe.Text = L 'leg_safe'; $script:LegCaution.Text = L 'leg_caution'; $script:LegRisky.Text = L 'leg_risky'
    $script:StopBtn.Content = L 'btn_stop'; $script:CopyOutBtn.Content = L 'btn_copyout'; $script:SaveBtn.Content = L 'btn_save'; $script:ClearBtn.Content = L 'btn_clear'
    Set-AdminText
    foreach ($c in $script:Cats) { $script:NavItems[$c.k].Content.Children[0].Text = $c.i + '  ' + (CatT $c) }
    if (-not $script:Runner) { Set-Status (L 'status_ready') }
    Show-Cards
}

# ------------------------------------------------------------------
# 10. Main window
# ------------------------------------------------------------------
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Cmdchest" Width="1240" Height="840" MinWidth="980" MinHeight="640" Background="#F1F3F7"
        FontFamily="Segoe UI" WindowStartupLocation="CenterScreen">
  <Window.Resources>
    <Style x:Key="Soft" TargetType="Button">
      <Setter Property="Foreground" Value="#2B3645"/><Setter Property="Background" Value="#E8ECF2"/>
      <Setter Property="Padding" Value="13,7"/><Setter Property="FontSize" Value="13"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.8"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource Soft}">
      <Setter Property="Foreground" Value="White"/><Setter Property="Background" Value="#2B59E0"/><Setter Property="FontWeight" Value="SemiBold"/>
    </Style>
    <Style x:Key="Mini" TargetType="Button" BasedOn="{StaticResource Soft}">
      <Setter Property="Foreground" Value="#D5DCE6"/><Setter Property="Background" Value="#2A3543"/>
      <Setter Property="Padding" Value="10,4"/><Setter Property="FontSize" Value="12"/>
    </Style>
    <Style x:Key="NavItem" TargetType="ListBoxItem">
      <Setter Property="Padding" Value="12,7"/><Setter Property="Margin" Value="0,1"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
        <Border x:Name="b" CornerRadius="7" Background="Transparent" Padding="{TemplateBinding Padding}"><ContentPresenter/></Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#1F2C3B"/></Trigger>
          <Trigger Property="IsSelected" Value="True"><Setter TargetName="b" Property="Background" Value="#2B4263"/></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="256"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>

    <Border Grid.Column="0" Background="#16202C">
      <Grid Margin="12,16,12,14">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <StackPanel Margin="8,0,8,12">
          <StackPanel Orientation="Horizontal">
            <Image x:Name="LogoImg" Width="34" Height="34" Margin="0,0,8,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="HighQuality"/>
            <TextBlock Text="Cmdchest" FontSize="22" FontWeight="Bold" Foreground="#F2F5F9" VerticalAlignment="Center"/>
          </StackPanel>
          <TextBlock x:Name="Tagline" FontSize="12" Foreground="#8C9BB0" Margin="0,4,0,10" TextWrapping="Wrap"/>
          <TextBlock x:Name="AdminTxt" FontSize="12" FontWeight="SemiBold" TextWrapping="Wrap"/>
          <Button x:Name="AdminBtn" Visibility="Collapsed" Margin="0,8,0,0"/>
          <ComboBox x:Name="LangBox" Margin="0,10,0,0" FontSize="13" Background="White" Foreground="#1B2430" BorderBrush="#3A4D63" ToolTip="Language / اللغة"/>
        </StackPanel>
        <ListBox x:Name="Nav" Grid.Row="1" Background="Transparent" BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
        <StackPanel Grid.Row="2" Margin="0,10,0,0">
          <Button x:Name="AddBtn"/>
          <Button x:Name="ExportBtn" Margin="0,6,0,0"/>
          <CheckBox x:Name="ConfirmChk" IsChecked="True" Foreground="#B5C1D2" FontSize="12.5" Margin="4,12,0,0"><TextBlock x:Name="ConfirmTxt" TextWrapping="Wrap"/></CheckBox>
          <CheckBox x:Name="ShowCommChk" IsChecked="True" Foreground="#B5C1D2" FontSize="12.5" Margin="4,8,0,0"><TextBlock x:Name="ShowCommTxt" TextWrapping="Wrap"/></CheckBox>
          <CheckBox x:Name="RpChk" IsChecked="True" Foreground="#B5C1D2" FontSize="12.5" Margin="4,8,0,0"><TextBlock x:Name="RpTxt" TextWrapping="Wrap"/></CheckBox>
        </StackPanel>
      </Grid>
    </Border>

    <Grid Grid.Column="1">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="5"/><RowDefinition Height="260" MinHeight="120"/>
      </Grid.RowDefinitions>

      <Grid Grid.Row="0" Margin="26,20,26,8">
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="300"/></Grid.ColumnDefinitions>
        <StackPanel>
          <TextBlock x:Name="CatTitle" FontSize="24" FontWeight="Bold" Foreground="#1B2430"/>
          <TextBlock x:Name="CatDesc" FontSize="13.5" Foreground="#5F6B7C" Margin="0,3,24,0" TextWrapping="Wrap"/>
        </StackPanel>
        <Grid Grid.Column="1" VerticalAlignment="Top">
          <TextBox x:Name="Search" FontSize="14" Padding="10,8" Foreground="#1B2430" BorderBrush="#B9C2D0" Background="White"/>
          <TextBlock x:Name="SearchHint" Foreground="#8A95A5" FontSize="13.5" Margin="12,0,12,0" VerticalAlignment="Center" IsHitTestVisible="False" TextTrimming="CharacterEllipsis"/>
        </Grid>
      </Grid>

      <WrapPanel Grid.Row="1" Margin="26,0,26,8">
        <StackPanel Orientation="Horizontal" Margin="0,0,22,0"><Border Width="10" Height="10" CornerRadius="2" Background="#2A9D6B" VerticalAlignment="Center"/><TextBlock x:Name="LegSafe" FontSize="12" Foreground="#5F6B7C" Margin="6,0,6,0"/></StackPanel>
        <StackPanel Orientation="Horizontal" Margin="0,0,22,0"><Border Width="10" Height="10" CornerRadius="2" Background="#E09A1A" VerticalAlignment="Center"/><TextBlock x:Name="LegCaution" FontSize="12" Foreground="#5F6B7C" Margin="6,0,6,0"/></StackPanel>
        <StackPanel Orientation="Horizontal"><Border Width="10" Height="10" CornerRadius="2" Background="#D9483F" VerticalAlignment="Center"/><TextBlock x:Name="LegRisky" FontSize="12" Foreground="#5F6B7C" Margin="6,0,6,0"/></StackPanel>
      </WrapPanel>

      <ScrollViewer x:Name="Scroll" Grid.Row="2" VerticalScrollBarVisibility="Auto">
        <StackPanel x:Name="Cards" Margin="26,4,26,16"/>
      </ScrollViewer>

      <GridSplitter Grid.Row="3" Height="5" HorizontalAlignment="Stretch" Background="#CBD3DF" ResizeDirection="Rows"/>

      <Grid Grid.Row="4" Background="#10161E">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
        <Border Background="#1A222D" Padding="16,8">
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <StackPanel Orientation="Horizontal">
              <TextBlock x:Name="Status" FontSize="13" FontWeight="SemiBold" Foreground="#E8EDF4" VerticalAlignment="Center"/>
              <TextBlock x:Name="Elapsed" Foreground="#8C9BB0" FontSize="12.5" Margin="14,0,14,0" VerticalAlignment="Center"/>
              <ProgressBar x:Name="Spin" IsIndeterminate="True" Width="90" Height="4" Visibility="Collapsed" VerticalAlignment="Center"/>
            </StackPanel>
            <StackPanel Grid.Column="1" Orientation="Horizontal">
              <Button x:Name="StopBtn" IsEnabled="False" Margin="0,0,6,0"/>
              <Button x:Name="CopyOutBtn" Margin="0,0,6,0"/>
              <Button x:Name="SaveBtn" Margin="0,0,6,0"/>
              <Button x:Name="ClearBtn"/>
            </StackPanel>
          </Grid>
        </Border>
        <TextBox x:Name="Out" Grid.Row="1" IsReadOnly="True" AcceptsReturn="True" TextWrapping="Wrap" Background="#10161E" Foreground="#D5DCE6"
                 BorderThickness="0" Padding="16,10" FontFamily="Cascadia Mono, Consolas" FontSize="12.5" FlowDirection="LeftToRight"
                 VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled"/>
      </Grid>
    </Grid>
  </Grid>
</Window>
'@

Load-Config
if ($UiLang -and $script:LangNames.Contains($UiLang) -and ((Get-LocaleCodes) -contains $UiLang)) { $script:Lang = $UiLang; Load-LocalePack $script:Lang }
$script:IsAdmin = $isAdmin
$script:Win = [Windows.Markup.XamlReader]::Parse($xaml)
foreach ($n in 'Nav','AddBtn','ExportBtn','LangBox','LogoImg','Tagline','AdminTxt','AdminBtn','Search','SearchHint','CatTitle','CatDesc','Scroll','Cards','Out','Status','Elapsed','Spin','StopBtn','CopyOutBtn','SaveBtn','ClearBtn','ConfirmTxt','ShowCommTxt','RpTxt','LegSafe','LegCaution','LegRisky') {
    Set-Variable -Name $n -Scope Script -Value $script:Win.FindName($n)
}
$icoPath = Join-Path $script:AppRoot 'cmdchest.ico'
if (Test-Path -LiteralPath $icoPath) { try { $script:Win.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([Uri]$icoPath) } catch { } }
$logoPath = Join-Path $script:AppRoot 'cmdchest-transparent.png'
if (Test-Path -LiteralPath $logoPath) {
    try {
        $bi = New-Object Windows.Media.Imaging.BitmapImage
        $bi.BeginInit(); $bi.UriSource = [Uri]$logoPath; $bi.CacheOption = 'OnLoad'; $bi.EndInit()
        $script:LogoImg.Source = $bi
    } catch { }
} else { $script:LogoImg.Visibility = 'Collapsed' }
$script:LangInit = $true
foreach ($lc in (Get-LocaleCodes)) {
    $script:LangBox.Items.Add([pscustomobject]@{ Code = $lc; Name = $script:LangNames[$lc] }) | Out-Null
}
$script:LangBox.DisplayMemberPath = 'Name'
$script:LangBox.SelectedItem = @($script:LangBox.Items | Where-Object { $_.Code -eq $script:Lang })[0]
$script:LangInit = $false
Load-LocalePack $script:Lang
$script:Chk = $script:Win.FindName('ConfirmChk')
$script:CommChk = $script:Win.FindName('ShowCommChk'); $script:RpChk = $script:Win.FindName('RpChk')
$script:CommChk.IsChecked = $script:ShowCommunity; $script:RpChk.IsChecked = $script:RestorePoint
$script:AddBtn.Style = $script:Win.FindResource('Soft')
$script:ExportBtn.Style = $script:Win.FindResource('Soft')
$script:AdminBtn.Style = $script:Win.FindResource('Primary')
foreach ($b in $script:StopBtn, $script:CopyOutBtn, $script:SaveBtn, $script:ClearBtn) { $b.Style = $script:Win.FindResource('Mini') }
$script:Nav.ItemContainerStyle = $script:Win.FindResource('NavItem')
if (-not $isAdmin) { $script:AdminBtn.Visibility = 'Visible' }

foreach ($c in $script:Cats) {
    $x = '<ListBoxItem xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" Tag="{0}"><Grid><TextBlock FontSize="14" Foreground="#DCE3EC" TextTrimming="CharacterEllipsis" Margin="0,0,34,0"/><TextBlock Text="0" HorizontalAlignment="Right" FontSize="12" Foreground="#7F8EA3"/></Grid></ListBoxItem>' -f $c.k
    $li = [Windows.Markup.XamlReader]::Parse($x)
    [void]$script:Nav.Items.Add($li); $script:NavItems[$c.k] = $li
}

$script:Timer = New-Object Windows.Threading.DispatcherTimer
$script:Timer.Interval = [TimeSpan]::FromMilliseconds(200)
$script:Timer.Add_Tick({ Step-Timer })

$script:Nav.Add_SelectionChanged({
    if ($script:Nav.SelectedItem) {
        $script:CurKey = $script:Nav.SelectedItem.Tag
        $script:Busy = $true; $script:Search.Text = ''; $script:Busy = $false
        Show-Cards
    } })
$script:Search.Add_TextChanged({
    $script:SearchHint.Visibility = if ($script:Search.Text) { 'Collapsed' } else { 'Visible' }
    if (-not $script:Busy) { Show-Cards } })

$script:LangBox.Add_SelectionChanged({
    if ($script:LangInit -or -not $script:LangBox.SelectedItem) { return }
    $script:Lang = $script:LangBox.SelectedItem.Code
    Load-LocalePack $script:Lang
    $script:Busy = $true; Save-Config; $script:Busy = $false
    Apply-Language })
$script:StopBtn.Add_Click({ if ($script:Runner) { $script:Stopped = $true; $script:Runner.Kill(); Add-Out "[stop requested]`n" } })
$script:ClearBtn.Add_Click({ $script:Out.Clear(); $script:Elapsed.Text = '' })
$script:CopyOutBtn.Add_Click({ if ($script:Out.Text) { [Windows.Clipboard]::SetText($script:Out.Text); Set-Status (L 'copied_out') } })
$script:SaveBtn.Add_Click({
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.FileName = 'Cmdchest-log.txt'; $dlg.Filter = 'Text file (*.txt)|*.txt'
    if ($dlg.ShowDialog()) { Set-Content -Path $dlg.FileName -Value $script:Out.Text -Encoding UTF8; Set-Status ((L 'log_saved') -f $dlg.FileName) } })
$script:ExportBtn.Add_Click({ Export-FavBat })
$script:CommChk.Add_Click({ $script:ShowCommunity = [bool]$script:CommChk.IsChecked; Save-Config; Update-Counts; Show-Cards })
$script:RpChk.Add_Click({ $script:RestorePoint = [bool]$script:RpChk.IsChecked; Save-Config })
$script:AdminBtn.Add_Click({
    try { Start-Process powershell.exe -ArgumentList $base -Verb RunAs -ErrorAction Stop; $script:Win.Close() }
    catch { Set-Status (L 'admin_cancel') '#F5C26B' } })
$script:AddBtn.Add_Click({
    $v = Show-Input (L 'add_title') (L 'add_intro') @(('name|' + (L 'add_name') + '|'), ('desc|' + (L 'add_desc') + '|'), ('cmd|' + (L 'add_cmd') + '|'), ('mode|' + (L 'add_mode') + '|cmd'))
    if (-not $v) { return }
    if (-not $v.name -or -not $v.cmd) { [void](Msg (L 'add_need') 'Cmdchest'); return }
    $mode = if (@('cmd', 'ps', 'window') -contains $v.mode.ToLower()) { $v.mode.ToLower() } else { 'cmd' }
    $item = [pscustomobject]@{ Id = 'custom/' + [guid]::NewGuid().ToString('N'); Cat = 'custom'; Name = $v.name; Desc = $(if ($v.desc) { $v.desc } else { L 'custom_desc' })
        Cmd = $v.cmd; Mode = $mode; Risk = 'caution'; Time = ''; Note = (L 'custom_note'); Ask = $null; Quick = $false; Custom = $true }
    $script:Custom = @($script:Custom) + $item
    Save-Config; Update-Counts
    $script:Nav.SelectedItem = $script:NavItems['custom']
    Show-Cards })
$script:Win.Add_Closing({ if ($script:Runner -and -not $script:Runner.P.HasExited) { $script:Runner.Kill() } })

Update-Counts
$script:Nav.SelectedItem = $script:NavItems['quick']
Apply-Language
Load-LocalePack $script:Lang
Apply-Language
Add-Out ((L 'ready_out') + "`n`n")
if ($SelfTest) {
    $script:Nav.SelectedItem = $script:NavItems['quick']
    Show-Cards
    $script:TestTimer = New-Object Windows.Threading.DispatcherTimer
    $script:TestTimer.Interval = [TimeSpan]::FromMilliseconds(1200)
    $script:TestTimer.Add_Tick({ param($s, $e) $s.Stop(); $script:Win.Close() })
    $script:TestTimer.Start()
}
[void]$script:Win.ShowDialog()
if ($SelfTest -and $env:CMDOUT_SELFTEST) { Set-Content -LiteralPath $env:CMDOUT_SELFTEST -Value ('OK lang=' + $script:Lang + ' cards=' + @($script:Catalog).Count + ' title=' + $script:CatTitle.Text) -Encoding UTF8 }

} catch {
    if ($DumpStrings) { [Console]::Error.WriteLine(('ERR: {0} @ line {1}' -f $_.Exception.Message, $_.InvocationInfo.ScriptLineNumber)); exit 1 }
    [void][Windows.MessageBox]::Show(("Cmdchest hit an error:`n`n{0}`n`nLine {1}" -f $_.Exception.Message, $_.InvocationInfo.ScriptLineNumber), 'Cmdchest', 'OK', 'Error')
}
