#ifndef BuildVersion
  #error BuildVersion must be supplied by the packaging script
#endif
#ifndef BundleDir
  #error BundleDir must point to a complete Windows release
#endif

#define AppGuid "{F4B2D3C5-387E-4985-ABCB-F51B5D518D2B}"

[Setup]
AppId={{F4B2D3C5-387E-4985-ABCB-F51B5D518D2B}
AppName=vrout
AppVersion={#BuildVersion}
AppPublisher=vrout
AppPublisherURL=https://github.com/sellerrest/vrout
AppUpdatesURL=https://github.com/sellerrest/vrout/releases/latest
DefaultDirName={localappdata}\Programs\vrout
DefaultGroupName=vrout
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\vrout.exe
CloseApplications=yes
CloseApplicationsFilter=vrout.exe,mihomo.exe,flutter_windows.dll,app.so
RestartApplications=no
Compression=lzma2
SolidCompression=yes
OutputBaseFilename=vrout-{#BuildVersion}-windows-x64-setup

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[CustomMessages]
english.UpdateButton=&Update
english.UpdateTitle=Ready to update vrout
english.UpdateDescription=Setup will update vrout to {#BuildVersion}. Your profiles and routing settings will be kept.
english.PortableFolder=This folder contains a portable copy of vrout. Choose a different installation folder.
russian.UpdateButton=&Обновить
russian.UpdateTitle=Всё готово к обновлению vrout
russian.UpdateDescription=Установщик обновит vrout до версии {#BuildVersion}. Профили и настройки маршрутизации сохранятся.
russian.PortableFolder=В этой папке находится портативный vrout. Выберите другую папку для установки.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#BundleDir}\vrout.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#BundleDir}\mihomo.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#BundleDir}\flutter_windows.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#BundleDir}\data\*"; DestDir: "{app}\data"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#BundleDir}\licenses\*"; DestDir: "{app}\licenses"; Flags: ignoreversion recursesubdirs createallsubdirs

[INI]
Filename: "{app}\vrout.installed"; Section: "vrout"; Key: "version"; String: "{#BuildVersion}"; Flags: uninsdeletesection

[UninstallDelete]
Type: files; Name: "{app}\vrout.installed"

[Icons]
Name: "{autoprograms}\vrout"; Filename: "{app}\vrout.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\vrout"; Filename: "{app}\vrout.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\vrout.exe"; Parameters: "{code:LaunchArguments}"; WorkingDir: "{app}"; Description: "{cm:LaunchProgram,vrout}"; Flags: nowait postinstall skipifsilent

[Code]
var
  Updating: Boolean;

procedure InitializeWizard;
var
  InstallPath: String;
begin
  Updating := RegQueryStringValue(HKCU64,
    'Software\Microsoft\Windows\CurrentVersion\Uninstall\{#AppGuid}_is1',
    'InstallLocation', InstallPath) and FileExists(AddBackslash(InstallPath) + 'vrout.exe');
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := Updating and ((PageID = wpSelectDir) or (PageID = wpSelectTasks));
end;

procedure CurPageChanged(PageID: Integer);
begin
  if Updating and (PageID = wpReady) then
  begin
    WizardForm.NextButton.Caption := CustomMessage('UpdateButton');
    WizardForm.PageNameLabel.Caption := CustomMessage('UpdateTitle');
    WizardForm.PageDescriptionLabel.Caption := CustomMessage('UpdateDescription');
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  if FileExists(AddBackslash(WizardDirValue) + 'vrout.portable') then
    Result := CustomMessage('PortableFolder');
end;

function LaunchArguments(Param: String): String;
begin
  Result := '';
  if Updating and (ExpandConstant('{param:VROUTRECONNECT|0}') = '1') then
    Result := '--connect-after-update';
end;
