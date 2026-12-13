; Inno Setup：把 Flutter Windows Release 目录打成单文件安装包
#define MyAppName "旗星影视"
#define MyAppVersion "1.0.0"
#define MyAppPublisher "旗星影视"
#define MyAppExeName "fs.exe"
#define ReleaseDir "build\windows\x64\runner\Release"

[Setup]
AppId={{A7E3C1B2-9D4F-4E8A-B6C1-2F5D8E0A7B34}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\旗星影视
DefaultGroupName={#MyAppName}
OutputDir=build\windows\installer
OutputBaseFilename=旗星影视安装包
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=ci\windows\app_icon.ico

[Languages]
Name: "chinesesimplified"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "附加图标"

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "立即启动"; Flags: nowait postinstall skipifsilent
