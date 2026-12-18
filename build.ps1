# 构建脚本：编译启动器 exe 并打包发布 zip
param(
    [string]$Version = '1.0.0'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$src  = Join-Path $root 'src'
$dist = Join-Path $root 'dist'
$out  = Join-Path $root ('release\RoNModInstaller-v' + $Version)

Write-Host "清理输出..." -ForegroundColor Cyan
foreach ($d in @($dist, $out)) {
    if (Test-Path $d) { Remove-Item $d -Recurse -Force }
    New-Item -ItemType Directory -Path $d -Force | Out-Null
}

Write-Host "编译启动器 exe（Add-Type，无需安装编译器）..." -ForegroundColor Cyan
$code = [System.IO.File]::ReadAllText((Join-Path $src 'Launcher.cs'), [System.Text.Encoding]::UTF8)
Add-Type -TypeDefinition $code `
         -ReferencedAssemblies @('System.Windows.Forms', 'System.Drawing') `
         -OutputAssembly (Join-Path $dist 'RoNModInstaller.exe') `
         -OutputType WindowsApplication
Write-Host ("  已生成: " + (Join-Path $dist 'RoNModInstaller.exe')) -ForegroundColor Green

Write-Host "复制文件到发布目录..." -ForegroundColor Cyan
New-Item -ItemType Directory -Path (Join-Path $dist 'src') -Force | Out-Null
Copy-Item (Join-Path $src 'RoNModInstaller.ps1') (Join-Path $dist 'src') -Force
foreach ($f in @('README.md', 'LICENSE', '合规声明.md')) {
    $p = Join-Path $root $f
    if (Test-Path $p) { Copy-Item $p (Join-Path $dist $f) -Force }
}
if (-not (Test-Path (Join-Path $dist '下载'))) { New-Item -ItemType Directory -Path (Join-Path $dist '下载') -Force | Out-Null }

Write-Host "打包 zip..." -ForegroundColor Cyan
Copy-Item (Join-Path $dist '*') $out -Recurse -Force
$zip = Join-Path $root ('release\RoNModInstaller-v' + $Version + '.zip')
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $out '*') -DestinationPath $zip -Force

Write-Host ""
Write-Host "完成：" -ForegroundColor Green
Write-Host ("  可执行: " + (Join-Path $dist 'RoNModInstaller.exe'))
Write-Host ("  发行包: " + $zip)
