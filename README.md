# Ready Or Not Mod Installer

> 一个给《严阵以待 / Ready or Not》用的模组安装器。
> **本工具不包含、不下载任何模组文件**，只负责把你自己下载的压缩包装进游戏，并做依赖/冲突检查。

![界面截图](docs/screenshot-window.png)

![version](https://img.shields.io/badge/version-1.0.0-blue) ![platform](https://img.shields.io/badge/platform-Windows%2010%2F11-lightgrey)

## 功能

- **自动定位游戏**：Steam 库、`libraryfolders.vdf`、常见目录扫盘；找不到可手动选
- **批量安装**：把一堆 `.zip / .7z / .rar` 丢进「下载」文件夹，一次装完
- **三类安装目标自动分流**
  - `.pak / .utoc / .ucas` → `ReadyOrNot\Content\Paks\~mods`
  - UE4SS Lua 模组（`Mods\<名字>`）→ `Binaries\Win64\Mods` 并自动写入 `mods.txt`
  - `.bank` 音频 → 列出来提示你手动放 `FMOD\Desktop`
- **冲突 / 依赖检查**
  - 同功能重复（多个改 `BasePlayer`、多个改动画资源）
  - 同 chunk 号的同类 pak
  - 武器模组缺 `GTSI's Scopes` / `WeaponAttachmentsLoader` / `Attachment Expansion`
  - 有 Lua 模组但游戏没装 UE4SS
  - 已知高风险模组提示
- **安装记录 + 一键卸载**（`data\manifest.json`，卸载可回滚）
- **演练模式**：先看会装什么，不写文件
- **日志**：每次操作写 `logs\install-*.log`

## 使用

1. 解压发行包，双击 **`RoNModInstaller.exe`**
2. 首次运行会自动找游戏目录；找不到就点「浏览…」选 `Ready Or Not` 根目录（里面包含 `ReadyOrNot` 文件夹）
3. 把模组压缩包放进安装器目录下的 **`下载`** 文件夹（或任意目录后点「选择…」）
4. 点 **扫描** → 点 **冲突/依赖检查** 看提示 → 点 **开始安装**
5. 装错了？在「已安装」列表勾选 → **卸载勾选**

> `.7z / .rar` 的解压：优先用 7-Zip，没装则用 Windows 自带的 `tar`（Win10 1803+ 可用）。
> 部分模组需要 **7-Zip** 才能解，建议装一个：`winget install 7zip.7zip`

## 目录结构

```
RoNModInstaller.exe      启动器（调用 src 里的 PS 脚本）
src\RoNModInstaller.ps1  主程序（GUI + 安装逻辑）
data\                    设置 + 安装清单
logs\                    安装日志
下载\                    默认的待装目录
已安装\                  装完后自动归档的原始压缩包
```

## 命令行（进阶）

```powershell
# 无界面扫描 + 演练（不写游戏目录）
powershell -ExecutionPolicy Bypass -File src\RoNModInstaller.ps1 -Headless -DryRun -Source .\下载

# 指定游戏目录
powershell -ExecutionPolicy Bypass -File src\RoNModInstaller.ps1 -Headless -GamePath "D:\SteamLibrary\steamapps\common\Ready Or Not"
```

## 已知限制

- 只处理 `.pak / .utoc / .ucas / .bank` 和 UE4SS 的 `Mods\` 结构；其它文件类型（如 `.ini` 配置）不会自动放置
- 依赖检查基于文件名启发式，不是 100% 准确，最终以作者说明为准
- UE4SS 能否注入取决于游戏构建；部分版本可能不支持
- 不校验模组与游戏版本的兼容性——版本更新后模组失效属于正常现象

## 构建

```powershell
.\build.ps1 -Version 1.0.0
# 产物：dist\RoNModInstaller.exe + release\RoNModInstaller-v1.0.0.zip
```

修改 `src\RoNModInstaller.ps1` 后重新构建即可，无需编译器（用 PowerShell 的 `Add-Type` 编译启动器）。

## 许可

代码：MIT（见 LICENSE）。
**模组内容版权归各自作者**，本工具不打包、不分发任何模组文件。使用本工具安装模组前，请阅读并遵守对应模组页面的许可条款。
