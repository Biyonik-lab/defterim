; Defterim (sunucusuz yerel ağ sürümü) — Windows kurulum dosyası
; Derlemek için: kök klasördeki kurulum\olustur.ps1 veya ISCC /DAppVersion=x.y.z Defterim.iss

#define AppName "Defterim"
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#define AppExe "defterim.exe"
#define BuildDir "..\build\windows\x64\runner\Release"

[Setup]
AppId={{9D4F1A7B-2C8E-4B3D-8E6F-5A1C3B7D9E02}
AppName={#AppName}
AppVersion={#AppVersion}
VersionInfoVersion={#AppVersion}
AppPublisher=Defterim
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=Cikti
OutputBaseFilename=Defterim-Kurulum-{#AppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "turkish"; MessagesFile: "compiler:Languages\Turkish.isl"

[Messages]
turkish.FinishedLabel=Kurulum tamamlandı.%n%nİlk açılışta Windows güvenlik duvarı izin isterse "Özel ağlar" için izin verin; böylece telefonlar da bu bilgisayara bağlanabilir.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; Visual C++ çalışma dosyaları (bazı bilgisayarlarda eksik olabilir)
Source: "{sys}\msvcp140.dll"; DestDir: "{app}"; Flags: external ignoreversion skipifsourcedoesntexist
Source: "{sys}\vcruntime140.dll"; DestDir: "{app}"; Flags: external ignoreversion skipifsourcedoesntexist
Source: "{sys}\vcruntime140_1.dll"; DestDir: "{app}"; Flags: external ignoreversion skipifsourcedoesntexist

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{group}\{#AppName} kaldır"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
