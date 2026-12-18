#requires -Version 5.1
<#
    Ready or Not Mod Installer  (GUI)
    版本: 1.0.0
    本工具只负责“把用户自己下载的模组包装进游戏”，不包含、不下载任何模组文件。
    依赖: Windows PowerShell 5.1 / .NET Framework WinForms；解压 .7z/.rar 需 7-Zip 或系统自带 tar。
#>
param(
    [switch]$Headless,
    [switch]$DryRun,
    [string]$GamePath,
    [string]$Source,
    [string]$LogDir
)

$ErrorActionPreference = 'Stop'
$AppName    = 'Ready Or Not Mod Installer'
$AppVersion = '1.0.0'
$Root       = Split-Path -Parent $MyInvocation.MyCommand.Path
if ((Split-Path $Root -Leaf) -eq 'src') { $Root = Split-Path $Root -Parent }
$DataDir    = Join-Path $Root 'data'
$LogDir     = if ($LogDir) { $LogDir } else { Join-Path $Root 'logs' }
$Manifest   = Join-Path $DataDir 'manifest.json'
$Settings   = Join-Path $DataDir 'settings.json'
foreach ($d in @($Root, $DataDir, $LogDir)) { if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null } }

# ---------------------------------------------------------------- 日志
$script:LogFile = Join-Path $LogDir ("install-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + ".log")
function Log([string]$msg, [string]$level = 'INFO') {
    $line = "[{0}] [{1}] {2}" -f (Get-Date -Format 'HH:mm:ss'), $level, $msg
    Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8
    if ($Headless) { Write-Host $line }
}

# ---------------------------------------------------------------- 设置
function Get-Settings {
    if (Test-Path $Settings) {
        try { return (Get-Content $Settings -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { }
    }
    [pscustomobject]@{ GamePath = ''; SourceDir = ''; EulaAccepted = $false }
}
function Save-Settings($s) {
    $s | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $Settings -Encoding UTF8
}

# ---------------------------------------------------------------- 游戏定位
function Test-RonRoot([string]$p) {
    if (-not $p) { return $false }
    return (Test-Path (Join-Path $p 'ReadyOrNot\Content\Paks'))
}

function Find-RonGame {
    $libs = @()
    foreach ($sr in @('C:\Program Files (x86)\Steam', 'D:\Steam', 'E:\Steam', "$env:ProgramFiles\Steam")) {
        $vdf = Join-Path $sr 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            Get-Content $vdf | Select-String '"path"' | ForEach-Object {
                if ($_ -match '"path"\s+"([^"]+)"') { $libs += ($matches[1] -replace '\\\\', '\') }
            }
        }
    }
    foreach ($lib in ($libs | Select-Object -Unique)) {
        $cand = Join-Path $lib 'steamapps\common\Ready Or Not'
        if (Test-RonRoot $cand) { return $cand }
    }
    foreach ($drv in @('C:\', 'D:\', 'E:\', 'F:\')) {
        if (-not (Test-Path $drv)) { continue }
        $hit = Get-ChildItem $drv -Filter 'ReadyOrNot.exe' -File -Recurse -Depth 4 -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($hit -and (Test-RonRoot $hit.DirectoryName)) { return $hit.DirectoryName }
    }
    return $null
}

function Get-DefaultSource([string]$gamePath) {
    # 优先用安装器目录下的“下载”文件夹
    $p = Join-Path $Root '下载'
    if (-not (Test-Path $p)) { New-Item -ItemType Directory -Path $p -Force | Out-Null }
    return $p
}

# ---------------------------------------------------------------- 解压
$script:SevenZip = $null
foreach ($p in @('7z.exe', 'C:\Program Files\7-Zip\7z.exe', 'C:\Program Files (x86)\7-Zip\7z.exe')) {
    $c = Get-Command $p -ErrorAction SilentlyContinue
    if ($c) { $script:SevenZip = $c.Source; break }
}

function Expand-Package([string]$pkg, [string]$dest) {
    if (-not (Test-Path $dest)) { New-Item -ItemType Directory -Path $dest -Force | Out-Null }
    $ext = [IO.Path]::GetExtension($pkg).ToLower()
    if ($ext -eq '.zip') {
        try { Expand-Archive -LiteralPath $pkg -DestinationPath $dest -Force; return $true } catch { Log "zip 解压失败: $($_.Exception.Message)" 'ERROR'; return $false }
    }
    if ($script:SevenZip) {
        & $script:SevenZip x $pkg "-o$dest" -y | Out-Null
        if ($LASTEXITCODE -eq 0) { return $true }
    }
    $tar = Get-Command tar.exe -ErrorAction SilentlyContinue
    if ($tar) {
        & $tar.Source -xf $pkg -C $dest 2>$null
        if ($LASTEXITCODE -eq 0) { return $true }
    }
    Log "无法解压 $pkg（需要 7-Zip 或系统自带 tar）" 'ERROR'
    return $false
}

# ---------------------------------------------------------------- 包分析
function Get-Chunk([string]$fileName) {
    if ($fileName -match '(?i)pakchunk(\d+)') { return [int]$matches[1] }
    return -1
}

$script:Known = @(
    @{ P = 'Super_Legs';        N = 'Super Legs';            C = 'BasePlayer';  Note = '修改 BasePlayer（移动/腿伤）' },
    @{ P = 'Gunfighter';        N = 'Gunfighter';            C = 'BasePlayer';  Note = '含移动参数，可能与移速模组冲突' },
    @{ P = 'Ragdolls';         N = 'Ragdolls Return';       C = 'Animation';   Note = '死亡动画替换，部分构建会崩' },
    @{ P = 'FasterArrest|FasterDraw|FasterMelee|FasterShield|SteadyAim|FasterAim'; N = 'Faster Animations'; C = 'Animation'; Note = '动画时长替换' },
    @{ P = 'No_Stress';         N = 'No Stress';             C = 'Gameplay' },
    @{ P = 'LessTeammates|Less_Swat'; N = 'Less SWAT Teammates'; C = 'Gameplay' },
    @{ P = 'Attachment-Expansion'; N = 'Attachment Expansion'; C = 'Dep' },
    @{ P = 'WeaponAttachmentsLoader'; N = 'WeaponAttachmentsLoader'; C = 'Dep' },
    @{ P = 'AttachmentsLibGTSI'; N = 'GTSI''s Scopes';       C = 'Dep' },
    @{ P = 'Balaclava|Helmet|Customization|Outfit'; N = '外观/解锁'; C = 'Cosmetic' }
)

function Resolve-Mod([string]$pakName) {
    foreach ($k in $script:Known) {
        if ($pakName -match $k.P) { return $k }
    }
    return $null
}

function Get-PackageInfo([string]$pkgPath) {
    $tmp = Join-Path $env:TEMP ('ron-scan-' + [guid]::NewGuid().ToString('N'))
    $ok = Expand-Package $pkgPath $tmp
    if (-not $ok) { return $null }
    $files = Get-ChildItem $tmp -Recurse -File -ErrorAction SilentlyContinue
    $pak  = @($files | Where-Object { $_.Extension -eq '.pak' })
    $toc  = @($files | Where-Object { $_.Extension -eq '.utoc' })
    $bank = @($files | Where-Object { $_.Extension -eq '.bank' })
    $lua  = @($files | Where-Object { $_.Name -eq 'main.lua' -and $_.DirectoryName -match '(?i)\\Scripts$' })
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    [pscustomobject]@{
        Path    = $pkgPath
        Name    = Split-Path $pkgPath -Leaf
        SizeMB  = [math]::Round((Get-Item $pkgPath).Length / 1MB, 1)
        Paks    = @($pak | ForEach-Object { $_.Name })
        Baks    = @($toc | ForEach-Object { $_.Name })
        Banks   = @($bank | ForEach-Object { $_.Name })
        LuaMods = @($lua | ForEach-Object { Split-Path (Split-Path $_.FullName -Parent) -Leaf })
        Chunks  = @(@($pak + $toc) | ForEach-Object { Get-Chunk $_.Name } | Where-Object { $_ -ge 0 } | Select-Object -Unique)
        Kind    = if ($pak.Count -or $toc.Count) { 'pak' } elseif ($lua.Count) { 'ue4ss' } elseif ($bank.Count) { 'bank' } else { 'unknown' }
    }
}

function Get-Incoming([string]$dir) {
    if (-not (Test-Path $dir)) { return @() }
    Get-ChildItem $dir -File | Where-Object { $_.Extension -match '^\.(zip|7z|rar)$' } | ForEach-Object {
        try { Get-PackageInfo $_.FullName } catch { Log "扫描失败 $($_.Name): $($_.Exception.Message)" 'WARN' }
    }
}

# ---------------------------------------------------------------- 已安装清单
function Get-Manifest {
    if (Test-Path $Manifest) {
        try { return @(Get-Content $Manifest -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { }
    }
    return @()
}
function Save-Manifest($items) {
    @($items) | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $Manifest -Encoding UTF8
}

function Get-InstalledPaks([string]$gamePath) {
    $mods = Join-Path $gamePath 'ReadyOrNot\Content\Paks\~mods'
    if (-not (Test-Path $mods)) { return @() }
    Get-ChildItem $mods -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in '.pak', '.utoc', '.ucas' }
}

# ---------------------------------------------------------------- 冲突检查
function Test-Conflicts([string]$gamePath, [object[]]$incoming = @()) {
    $issues = New-Object System.Collections.Generic.List[object]
    $installed = Get-InstalledPaks $gamePath
    $allNames = @($installed | ForEach-Object { $_.Name })
    foreach ($p in $incoming) { $allNames += $p.Paks }

    # 1) 同类功能重复
    $byCat = @{}
    foreach ($n in ($allNames | Select-Object -Unique)) {
        $k = Resolve-Mod $n
        if (-not $k -or $k.C -eq 'Dep' -or $k.C -eq 'Cosmetic') { continue }
        if (-not $byCat.ContainsKey($k.C)) { $byCat[$k.C] = @() }
        if ($byCat[$k.C] -notcontains $k.N) { $byCat[$k.C] += $k.N }
    }
    foreach ($cat in @('BasePlayer', 'Animation')) {
        if ($byCat.ContainsKey($cat) -and $byCat[$cat].Count -gt 1) {
            $issues.Add([pscustomobject]@{
                Level = 'high'; Kind = '功能冲突'
                Text  = "同时存在多个修改 $(if($cat -eq 'BasePlayer'){'BasePlayer（移动/腿伤）'}else{'动画资源'}) 的模组：$($byCat[$cat] -join '、')。只会有一个生效，建议只保留一个。"
            })
        }
    }

    # 2) 相同 chunk 号（只在“同功能类别”之间提示，避免同 chunk 的无关模组刷屏）
    $chunkMap = @{}
    foreach ($n in ($allNames | Select-Object -Unique)) {
        $c = Get-Chunk $n
        if ($c -lt 0) { continue }
        $k = Resolve-Mod $n
        $cat = if ($k) { $k.C } else { 'Other' }
        if (-not $chunkMap.ContainsKey($c)) { $chunkMap[$c] = @() }
        $chunkMap[$c] += [pscustomobject]@{ Name = $n; Cat = $cat; Mod = if ($k) { $k.N } else { $n } }
    }
    foreach ($c in $chunkMap.Keys) {
        if ($chunkMap[$c].Count -le 1) { continue }
        $cats = @($chunkMap[$c] | ForEach-Object { $_.Cat } | Select-Object -Unique)
        if ($cats.Count -lt 2) {
            $issues.Add([pscustomobject]@{
                Level = 'high'; Kind = 'chunk 冲突'
                Text  = "chunk $c 被多个同类 pak 占用（$($chunkMap[$c].Mod -join '、')），加载顺序不确定。把其中一个文件名改成别的 pakchunk<N>- 前缀即可。"
            })
        }
    }

    # 3) 武器类缺少前置
    $hasScope = @($allNames | Where-Object { $_ -match 'AttachmentsLibGTSI' }).Count -gt 0
    $hasLoader = @($allNames | Where-Object { $_ -match 'WeaponAttachmentsLoader' }).Count -gt 0
    $hasExt = @($allNames | Where-Object { $_ -match 'Attachment-Expansion' }).Count -gt 0
    $weapons = @($allNames | Where-Object { $_ -match 'QJB|Vector|M249|QBZ|URG-I|NOVESKE|SPEAR|Steyr|P320|P226|P-10F|G36' })
    if ($weapons.Count -and -not $hasScope -and -not $hasLoader) {
        $issues.Add([pscustomobject]@{ Level='high'; Kind='缺少前置'; Text = "检测到武器模组（$($weapons -join '、')），但没找到 GTSI's Scopes 或 WeaponAttachmentsLoader。武器可能没有配件可选。" })
    }
    if ($weapons.Count -and -not $hasExt) {
        $issues.Add([pscustomobject]@{ Level='low'; Kind='建议'; Text = '建议安装 Attachment Expansion（附件资产库），否则部分武器模组的配件不全。' })
    }

    # 4) UE4SS 模组但没有 UE4SS
    $ue4ss = @($allNames | Where-Object { $_ -match 'PW_RunAnim|UE4SS' })
    $win64 = Join-Path $gamePath 'ReadyOrNot\Binaries\Win64'
    if ($ue4ss.Count -and -not (Test-Path (Join-Path $win64 'UE4SS.dll'))) {
        $issues.Add([pscustomobject]@{ Level='high'; Kind='缺少 UE4SS'; Text = '存在 UE4SS Lua 模组，但游戏目录没有 UE4SS。Lua 模组不会生效。' })
    }

    # 5) 已知不兼容
    foreach ($n in $allNames) {
        if ($n -match 'Ragdolls') {
            $issues.Add([pscustomobject]@{ Level='high'; Kind='已知风险'; Text = 'Ragdolls Return 在部分游戏构建上会启动崩溃（EXCEPTION_ACCESS_VIOLATION）。装前建议先单独启动验证。' })
        }
    }
    return $issues
}

# ---------------------------------------------------------------- 安装
function Install-Packages([string]$gamePath, [object[]]$packages) {
    $paksDir = Join-Path $gamePath 'ReadyOrNot\Content\Paks'
    $modsDir = Join-Path $paksDir '~mods'
    $win64   = Join-Path $gamePath 'ReadyOrNot\Binaries\Win64'
    $bankDir = Join-Path $gamePath 'ReadyOrNot\Content\FMOD\Desktop'
    if (-not (Test-Path $modsDir)) { New-Item -ItemType Directory -Path $modsDir -Force | Out-Null }

    $manifest = @(Get-Manifest)
    $man = New-Object System.Collections.Generic.List[object]
    foreach ($m in $manifest) { $man.Add($m) }

    $installed = 0; $banksPending = @(); $failed = @(); $luaList = @()
    foreach ($p in $packages) {
        Log "安装包: $($p.Name)  ($($p.SizeMB) MB, 类型 $($p.Kind))"
        $tmp = Join-Path $env:TEMP ('ron-inst-' + [guid]::NewGuid().ToString('N'))
        if (-not (Expand-Package $p.Path $tmp)) { $failed += $p.Name; continue }
        $assets = Get-ChildItem $tmp -Recurse -File -ErrorAction SilentlyContinue
        foreach ($a in ($assets | Where-Object { $_.Extension -in '.pak', '.utoc', '.ucas' })) {
            $target = Join-Path $modsDir $a.Name
            if ($DryRun) { Log "[DryRun] 将复制 $($a.Name) → ~mods" }
            else {
                Copy-Item $a.FullName $target -Force
                $man.Add([pscustomobject]@{ File = $a.Name; Update = (Split-Path (Split-Path $a.FullName -Parent) -Leaf); SourcePackage = $p.Name; InstalledAt = (Get-Date -Format 's'); Chunk = (Get-Chunk $a.Name) })
                Log "  已安装 $($a.Name)"
            }
            $installed++
        }
        foreach ($b in ($assets | Where-Object { $_.Extension -eq '.bank' })) {
            $banksPending += $b.FullName
        }
        $luaDirs = @($assets | Where-Object { $_.Name -eq 'main.lua' -and $_.DirectoryName -match '(?i)\\Scripts$' } | ForEach-Object { Split-Path (Split-Path $_.FullName -Parent) -Parent })
        foreach ($ld in ($luaDirs | Select-Object -Unique)) {
            if ($DryRun) { Log "[DryRun] 将安装 UE4SS 模组 $ld" }
            else {
                $name = Split-Path $ld -Leaf
                $dst = Join-Path $win64 ('Mods\' + $name)
                New-Item -ItemType Directory -Path (Split-Path $dst -Parent) -Force | Out-Null
                Copy-Item $ld $dst -Recurse -Force
                $mt = Join-Path $win64 'Mods\mods.txt'
                if (Test-Path $mt) {
                    $c = Get-Content $mt -Raw
                    if ($c -notmatch ("(?m)^\s*" + [regex]::Escape($name) + "\s*:")) { Add-Content -LiteralPath $mt -Value ("$name : 1") -Encoding ASCII }
                }
                Log "  已安装 UE4SS 模组 $name → Win64\Mods"
                $luaList += $name
            }
            $installed++
        }
        if (-not $DryRun) {
            $arch = Join-Path $Root '已安装'
            if (-not (Test-Path $arch)) { New-Item -ItemType Directory -Path $arch -Force | Out-Null }
            Move-Item -LiteralPath $p.Path -Destination (Join-Path $arch $p.Name) -Force -ErrorAction SilentlyContinue
        }
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (-not $DryRun) { Save-Manifest $man }
    [pscustomobject]@{
        Installed = $installed; Failed = $failed; Banks = $banksPending; Lua = $luaList
        BankDir = $bankDir; Manifest = $man
    }
}

function Uninstall-Paks([string]$gamePath, [string[]]$names) {
    $modsDir = Join-Path $gamePath 'ReadyOrNot\Content\Paks\~mods'
    $man = @(Get-Manifest)
    $keep = @(); $removed = 0
    foreach ($m in $man) {
        if ($names -contains $m.File) {
            $f = Join-Path $modsDir $m.File
            if (Test-Path $f) { Remove-Item $f -Force; $removed++; Log "已删除 $($m.File)" }
        } else { $keep += $m }
    }
    # 清单里没有的（手动放进去的）
    foreach ($n in $names) {
        $f = Join-Path $modsDir $n
        if (Test-Path $f) { Remove-Item $f -Force; $removed++; Log "已删除(未登记) $n" }
    }
    Save-Manifest $keep
    return $removed
}

# ---------------------------------------------------------------- 无界面模式（测试/自动化）
if ($Headless) {
    Log "Headless 模式，版本 $AppVersion"
    if (-not $GamePath) { $GamePath = Find-RonGame }
    if (-not $GamePath) { Log '未找到游戏目录' 'ERROR'; exit 1 }
    Log "游戏目录: $GamePath"
    if (-not $Source) { $Source = Get-DefaultSource $GamePath }
    Log "待装目录: $Source"
    $pkgs = @(Get-Incoming $Source)
    Log ("发现 " + $pkgs.Count + " 个压缩包")
    foreach ($p in $pkgs) { Log ("  " + $p.Name + " | " + $p.Kind + " | " + $p.SizeMB + "MB | paks=" + ($p.Paks -join ',') + " | lua=" + ($p.LuaMods -join ',')) }
    $issues = Test-Conflicts $GamePath $pkgs
    Log ("冲突/风险项: " + $issues.Count)
    foreach ($i in $issues) { Log ("  [" + $i.Level + "] " + $i.Kind + " - " + $i.Text) }
    if ($pkgs.Count) {
        $r = Install-Packages $GamePath $pkgs
        Log ("安装结果: 成功 " + $r.Installed + " 项, 失败 " + $r.Failed.Count)
        if ($r.Banks.Count) { Log ("待手动放置的音频: " + ($r.Banks -join ', ')) }
    }
    exit 0
}

# ---------------------------------------------------------------- GUI
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:SettingsObj = Get-Settings
$script:State = @{ GamePath = $script:SettingsObj.GamePath; SourceDir = $script:SettingsObj.SourceDir; Packages = @() }

$form = New-Object System.Windows.Forms.Form
$form.Text = "$AppName  v$AppVersion"
$form.Size = New-Object System.Drawing.Size(980, 720)
$form.MinimumSize = New-Object System.Drawing.Size(900, 640)
$form.StartPosition = 'CenterScreen'
$form.BackColor = [System.Drawing.Color]::FromArgb(20, 22, 28)
$form.ForeColor = [System.Drawing.Color]::FromArgb(230, 235, 244)
$form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)

$script:FormBg = [System.Drawing.Color]::FromArgb(20, 22, 28)
$script:FormFg = [System.Drawing.Color]::FromArgb(230, 235, 244)

function New-Label($text, $x, $y, $w = 120, $h = 22) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text; $l.Location = New-Object System.Drawing.Point($x, $y)
    $l.Size = New-Object System.Drawing.Size($w, $h)
    $l.ForeColor = [System.Drawing.Color]::FromArgb(160, 172, 190)
    $l.BackColor = $script:FormBg
    $l.AutoSize = $false
    return $l
}
function New-Button($text, $x, $y, $w = 100, $h = 30) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text; $b.Location = New-Object System.Drawing.Point($x, $y)
    $b.Size = New-Object System.Drawing.Size($w, $h)
    $b.FlatStyle = 'Flat'
    $b.UseVisualStyleBackColor = $false
    $b.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(60, 70, 88)
    $b.BackColor = [System.Drawing.Color]::FromArgb(33, 42, 56)
    $b.ForeColor = $script:FormFg
    return $b
}

# ---- 顶部：合规声明
$lblNotice = New-Object System.Windows.Forms.Label
$lblNotice.Text = "本工具不包含、不下载任何模组文件。模组请自行前往 Nexus Mods 获取并遵守作者许可。"
$lblNotice.Location = New-Object System.Drawing.Point(14, 10)
$lblNotice.Size = New-Object System.Drawing.Size(930, 20)
$lblNotice.ForeColor = [System.Drawing.Color]::FromArgb(255, 180, 84)
$form.Controls.Add($lblNotice)

# ---- 游戏路径
$form.Controls.Add((New-Label '游戏目录' 14 40 80))
$txtGame = New-Object System.Windows.Forms.TextBox
$txtGame.Location = New-Object System.Drawing.Point(96, 38); $txtGame.Size = New-Object System.Drawing.Size(620, 24)
$txtGame.Text = $script:State.GamePath
$form.Controls.Add($txtGame)
$btnDetect = New-Button '自动检测' 724 36 90
$form.Controls.Add($btnDetect)
$btnBrowseGame = New-Button '浏览…' 820 36 70
$form.Controls.Add($btnBrowseGame)

# ---- 待装目录
$form.Controls.Add((New-Label '待装模组目录' 14 74 100))
$txtSrc = New-Object System.Windows.Forms.TextBox
$txtSrc.Location = New-Object System.Drawing.Point(120, 72); $txtSrc.Size = New-Object System.Drawing.Size(596, 24)
$txtSrc.Text = $script:State.SourceDir
$form.Controls.Add($txtSrc)
$btnPaint = New-Button '选择…' 724 70 90
$form.Controls.Add($btnPaint)
$btnScan = New-Button '扫描' 820 70 70
$form.Controls.Add($btnScan)

# ---- 列表
$lv = New-Object System.Windows.Forms.ListView
$lv.Location = New-Object System.Drawing.Point(14, 106)
$lv.Size = New-Object System.Drawing.Size(930, 220)
$lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.GridLines = $false
$lv.BackColor = [System.Drawing.Color]::FromArgb(26, 30, 38); $lv.ForeColor = [System.Drawing.Color]::FromArgb(222, 230, 242)
$lv.Columns.Add('压缩包', 300) | Out-Null
$lv.Columns.Add('类型', 70) | Out-Null
$lv.Columns.Add('大小MB', 70) | Out-Null
$lv.Columns.Add('chunk', 60) | Out-Null
$lv.Columns.Add('识别为', 200) | Out-Null
$form.Controls.Add($lv)

# ---- 安装按钮
$btnInstall = New-Button '开始安装' 14 336 120 34
$btnInstall.BackColor = [System.Drawing.Color]::FromArgb(45, 90, 140)
$form.Controls.Add($btnInstall)
$btnCheck = New-Button '冲突/依赖检查' 144 336 130 34
$form.Controls.Add($btnCheck)
$chkDry = New-Object System.Windows.Forms.CheckBox
$chkDry.Text = '演练模式（不写文件）'; $chkDry.Location = New-Object System.Drawing.Point(290, 342)
$chkDry.Size = New-Object System.Drawing.Size(180, 22)
$chkDry.BackColor = $form.BackColor; $chkDry.ForeColor = [System.Drawing.Color]::FromArgb(160, 172, 190)
$form.Controls.Add($chkDry)

# ---- 已安装 / 卸载
$lblInst = New-Label '已安装（清单来自本工具的安装记录）' 14 380 400
$form.Controls.Add($lblInst)
$lvInst = New-Object System.Windows.Forms.ListView
$lvInst.Location = New-Object System.Drawing.Point(14, 402); $lvInst.Size = New-Object System.Drawing.Size(700, 150)
$lvInst.View = 'Details'; $lvInst.FullRowSelect = $true; $lvInst.CheckBoxes = $true
$lvInst.BackColor = [System.Drawing.Color]::FromArgb(26, 30, 38); $lvInst.ForeColor = [System.Drawing.Color]::FromArgb(222, 230, 242)
$lvInst.Columns.Add('文件', 360) | Out-Null
$lvInst.Columns.Add('来源包', 260) | Out-Null
$lvInst.Columns.Add('时间', 120) | Out-Null
$form.Controls.Add($lvInst)
$btnUninstall = New-Button '卸载勾选' 724 402 110 34
$btnUninstall.BackColor = [System.Drawing.Color]::FromArgb(120, 45, 45)
$form.Controls.Add($btnUninstall)
$btnOpenMods = New-Button '打开 ~mods' 724 442 110 30
$form.Controls.Add($btnOpenMods)
$btnOpenLogs = New-Button '打开日志' 724 476 110 30
$form.Controls.Add($btnOpenLogs)

# ---- 输出框
$txtOut = New-Object System.Windows.Forms.TextBox
$txtOut.Location = New-Object System.Drawing.Point(14, 562); $txtOut.Size = New-Object System.Drawing.Size(930, 100)
$txtOut.Multiline = $true; $txtOut.ScrollBars = 'Vertical'; $txtOut.ReadOnly = $true
$txtOut.BackColor = [System.Drawing.Color]::FromArgb(16, 18, 24); $txtOut.ForeColor = [System.Drawing.Color]::FromArgb(190, 205, 225)
$form.Controls.Add($txtOut)

function Out-Ui([string]$s) {
    $txtOut.AppendText(("[{0}] {1}`r`n" -f (Get-Date -Format 'HH:mm:ss'), $s))
}

function Refresh-Installed {
    $lvInst.Items.Clear()
    $game = $txtGame.Text
    foreach ($m in (Get-Manifest)) {
        $it = New-Object System.Windows.Forms.ListViewItem($m.File)
        $it.SubItems.Add([string]$m.SourcePackage) | Out-Null
        $it.SubItems.Add([string]$m.InstalledAt) | Out-Null
        $lvInst.Items.Add($it) | Out-Null
    }
}

function Do-Scan {
    $script:State.Packages = @(Get-Incoming $txtSrc.Text)
    $lv.Items.Clear()
    foreach ($p in $script:State.Packages) {
        $it = New-Object System.Windows.Forms.ListViewItem($p.Name)
        $it.SubItems.Add($p.Kind) | Out-Null
        $it.SubItems.Add([string]$p.SizeMB) | Out-Null
        $it.SubItems.Add((@($p.Chunks) -join ',')) | Out-Null
        $k = $null; foreach ($n in $p.Paks) { $k = Resolve-Mod $n; if ($k) { break } }
        $it.SubItems.Add($(if ($k) { $k.N } else { '未识别' })) | Out-Null
        $lv.Items.Add($it) | Out-Null
    }
    Out-Ui ("扫描完成：" + $script:State.Packages.Count + " 个压缩包")
}

$btnDetect.Add_Click({
    $p = Find-RonGame
    if ($p) { $txtGame.Text = $p; Out-Ui "检测到游戏目录：$p" } else { [System.Windows.Forms.MessageBox]::Show('没找到游戏目录，请手动选择 Ready Or Not 根目录（里面要有 ReadyOrNot 文件夹）。', $AppName) | Out-Null }
})
$btnBrowseGame.Add_Click({
    $fb = New-Object System.Windows.Forms.FolderBrowserDialog
    if ($fb.ShowDialog() -eq 'OK') { $txtGame.Text = $fb.SelectedPath }
})
$btnPaint.Add_Click({
    $fb = New-Object System.Windows.Forms.FolderBrowserDialog
    if ($fb.ShowDialog() -eq 'OK') { $txtSrc.Text = $fb.SelectedPath; Do-Scan }
})
$btnScan.Add_Click({ Do-Scan })
$btnCheck.Add_Click({
    $issues = Test-Conflicts $txtGame.Text $script:State.Packages
    if (-not $issues.Count) { Out-Ui '检查完成：未发现冲突或依赖问题。'; return }
    $txt = ($issues | ForEach-Object { "[" + $_.Level + "] " + $_.Kind + "：`r`n  " + $_.Text }) -join "`r`n`r`n"
    Out-Ui '检查发现以下问题：'
    foreach ($i in $issues) { Out-Ui ("  " + $i.Kind + " - " + $i.Text) }
    [System.Windows.Forms.MessageBox]::Show($txt, '冲突 / 依赖检查') | Out-Null
})
$btnInstall.Add_Click({
    if (-not $script:State.Packages.Count) { [System.Windows.Forms.MessageBox]::Show('先扫描待装目录。', $AppName) | Out-Null; return }
    $game = $txtGame.Text
    if (-not (Test-RonRoot $game)) { [System.Windows.Forms.MessageBox]::Show('游戏目录不正确：需要包含 ReadyOrNot\Content\Paks。', $AppName) | Out-Null; return }
    $script:DryRun = $chkDry.Checked
    $btnInstall.Enabled = $false
    try {
        $r = Install-Packages $game $script:State.Packages
        Out-Ui ("安装完成：成功 " + $r.Installed + " 项，失败 " + $r.Failed.Count + " 项")
        if ($r.Banks.Count) {
            Out-Ui ("以下音频需要手动放到 FMOD\Desktop：" + ($r.Banks -join ', '))
            [System.Windows.Forms.MessageBox]::Show(("有 " + $r.Banks.Count + " 个 .bank 音频文件需要手动放置。`r`n目标：" + $r.BankDir), $AppName) | Out-Null
        }
        Refresh-Installed
    } catch {
        Out-Ui ("出错：" + $_.Exception.Message)
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, '安装失败') | Out-Null
    } finally { $btnInstall.Enabled = $true }
})
$btnUninstall.Add_Click({
    $names = @()
    foreach ($it in $lvInst.CheckedItems) { $names += $it.Text }
    if (-not $names.Count) { [System.Windows.Forms.MessageBox]::Show('先勾选要卸载的文件。', $AppName) | Out-Null; return }
    if ([System.Windows.Forms.MessageBox]::Show(("确认删除 " + $names.Count + " 个文件？"), $AppName, 'YesNo') -eq 'Yes') {
        $n = Uninstall-Paks $txtGame.Text $names
        Out-Ui ("已删除 " + $n + " 个文件")
        Refresh-Installed
    }
})
$btnOpenMods.Add_Click({ $p = Join-Path $txtGame.Text 'ReadyOrNot\Content\Paks\~mods'; if (Test-Path $p) { Start-Process explorer.exe $p } })
$btnOpenLogs.Add_Click({ Start-Process explorer.exe $LogDir })

$form.Add_Shown({
    if (-not $txtGame.Text) {
        $g = Find-RonGame
        if ($g) { $txtGame.Text = $g; Out-Ui "自动检测到：$g" }
    }
    if (-not $txtSrc.Text) { $src = Get-DefaultSource $txtGame.Text; $txtSrc.Text = $src; Out-Ui "待装目录：$src" }
    $s = @{ GamePath = $txtGame.Text; SourceDir = $txtSrc.Text; EulaAccepted = $true }
    Save-Settings $s
    Refresh-Installed
    Out-Ui "已就绪。把下载好的模组压缩包放进「待装目录」后点扫描。"
})

[void]$form.ShowDialog()
