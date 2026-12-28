; 霞岛EX Windows 安装包脚本（Inno Setup 6）。
;
; 版本号、源目录和输出位置都由调用方通过 ISCC 的 /D 参数传入，
; 例如 CI 中执行：
;   ISCC.exe /DAppVersion=0.0.1 /DAppBuild=1 ^
;     /DSourceDir=build\windows\x64\runner\Release ^
;     /DOutputDir=dist ^
;     /DOutputBaseFilename=xiadaoex-0.0.1-1-windows-x64-setup ^
;     windows\installer\xiadaoex.iss
; 不传参数时使用下面的默认值，方便本地直接编译验证。
;
; 安装版与便携版共用同一份用户数据：饼干、设置和历史记录保存在
; 系统的 AppData 应用支持目录里，不在程序目录中，所以安装、升级
; 和卸载都不会触碰用户数据，两种包之间切换也不会丢失数据。

#ifndef AppVersion
  #define AppVersion "0.0.1"
#endif
#ifndef AppBuild
  #define AppBuild "1"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\dist"
#endif
#ifndef OutputBaseFilename
  #define OutputBaseFilename "xiadaoex-" + AppVersion + "-" + AppBuild + "-windows-x64-setup"
#endif

[Setup]
; AppId 是安装版的固定身份标识，写死后不要再改，
; 这样以后每个新版本都能识别出旧安装并覆盖升级。
AppId={{401DA02D-4657-4EA8-9901-4751533D38A4}
AppName=霞岛EX
AppVersion={#AppVersion}
AppVerName=霞岛EX {#AppVersion} (build {#AppBuild})
AppPublisher=霞岛EX
VersionInfoVersion={#AppVersion}.{#AppBuild}
; 按系统级安装，程序装到 Program Files，不往用户目录里散落程序文件；
; 安装时需要管理员权限。目录名用英文，避免中文路径的兼容问题。
PrivilegesRequired=admin
DefaultDirName={autopf}\xiadaoex
DefaultGroupName=霞岛EX
DisableProgramGroupPage=yes
AllowNoIcons=yes
LicenseFile=..\..\LICENSE
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\nmbxd.exe
UninstallDisplayName=霞岛EX
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBaseFilename}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
MinVersion=10.0
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; 主程序启动时创建并全程持有同名命名互斥量，退出时释放。
; 安装器和卸载器启动时会检查这个互斥量：如果程序还在运行，
; 就提示用户先关闭程序，关闭后才继续，不会带着被占用的文件往下安装。
AppMutex=xiadaoex_nmbxd_app_mutex
; 不再使用 Windows Restart Manager 自动关闭/重启程序。之前开启
; CloseApplications=yes 时，Restart Manager 无法可靠关闭本程序，
; 导致 Inno Setup 把被占用的文件排到重启后替换并弹窗要求重启电脑。
; 现在改由 AppMutex 在安装前强制用户先关闭程序，文件不再被占用；
; 同时显式关闭这两个选项，避免 Restart Manager 再走入强制重启路径。
; 安装完成后仍可通过 [Run] 的“运行霞岛EX”选项手动启动程序。
CloseApplications=no
RestartApplications=no

[Languages]
; 简体中文语言文件随仓库一起提供，来源见 languages 目录下的说明，
; 这样 CI 和本地编译都不需要再去网上临时下载语言文件。
Name: "chinesesimplified"; MessagesFile: "languages\ChineseSimplified.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\霞岛EX"; Filename: "{app}\nmbxd.exe"
Name: "{autodesktop}\霞岛EX"; Filename: "{app}\nmbxd.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\nmbxd.exe"; Description: "{cm:LaunchProgram,霞岛EX}"; Flags: nowait postinstall skipifsilent
