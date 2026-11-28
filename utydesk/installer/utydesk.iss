; UtyDesk installer (Inno Setup 6.4+).
; Unpacks the UtyDesk build to a temp folder and lets UtyDesk install itself
; (service, autostart, tray, shortcuts, firewall, uninstall entry) via --silent-install,
; then sets a random 6-digit permanent password and shows computer / ID / password.
; The same three values are appended to utydesk-passwords.csv next to the installer
; (falls back to Documents when that folder is read-only).
;
; Build: ISCC.exe /DAppVersion=1.5.3 /DDistDir=<folder with UtyDesk.exe> utydesk.iss

; Variant "client" (/DVariant=client, DistDir with UtyDeskClient.exe): outgoing-only
; client for reading stations - no service, no password, nobody can connect to it.
; Installs per user into %LOCALAPPDATA%\Programs\UtyDeskClient without admin rights.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef DistDir
  #define DistDir "..\..\rustdesk"
#endif
#ifndef Variant
  #define Variant "server"
#endif
#if Variant == "client"
  #define AppTitle "UtyDesk Клиент"
  #define ExeName "UtyDeskClient"
  #define SetupName "UtyDesk-Client-Setup"
#else
  #define AppTitle "UtyDesk"
  #define ExeName "UtyDesk"
  #define SetupName "UtyDesk-Setup"
#endif

[Setup]
AppId={#ExeName}Setup
AppName={#AppTitle}
AppVersion={#AppVersion}
AppPublisher=UtyDesk
VersionInfoProductName={#AppTitle}
VersionInfoDescription={#AppTitle} Setup
#if Variant == "client"
; Per-user install: no administrator rights, no service; regular uninstall entry.
PrivilegesRequired=lowest
DefaultDirName={localappdata}\Programs\{#ExeName}
DisableDirPage=yes
Uninstallable=yes
UninstallDisplayName={#AppTitle}
UninstallDisplayIcon={app}\{#ExeName}.exe
#else
CreateAppDir=no
Uninstallable=no
PrivilegesRequired=admin
#endif
DisableProgramGroupPage=yes
DisableReadyPage=no
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern
SetupIconFile=..\..\res\icon.ico
OutputBaseFilename={#SetupName}-{#AppVersion}
Compression=lzma2/max
SolidCompression=yes

[Languages]
Name: "ru"; MessagesFile: "compiler:Languages\Russian.isl"

[Messages]
#if Variant == "client"
ru.WelcomeLabel2=Будет установлен UtyDesk Клиент — программа для подключения к компьютерам клиник.%n%nК этому компьютеру подключиться через UtyDesk будет нельзя: клиент работает только на исходящие подключения.
#else
ru.WelcomeLabel2=Будет установлен UtyDesk — удалённый доступ к этому компьютеру.%n%nUtyDesk будет запускаться вместе с Windows и работать в фоне (значок в трее). Для подключения будет создан постоянный пароль из 6 цифр.
#endif
ru.ReadyLabel1=Всё готово к установке {#AppTitle}.
ru.ReadyLabel2a=Нажмите «Установить».

#if Variant == "client"
[Files]
Source: "{#DistDir}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{userdesktop}\{#AppTitle}"; Filename: "{app}\{#ExeName}.exe"
Name: "{userprograms}\{#AppTitle}"; Filename: "{app}\{#ExeName}.exe"

[Run]
Filename: "{app}\{#ExeName}.exe"; Description: "Запустить {#AppTitle}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{cmd}"; Parameters: "/c taskkill /F /IM {#ExeName}.exe"; Flags: runhidden; RunOnceId: "KillClient"
#else
[Files]
Source: "{#DistDir}\*"; DestDir: "{tmp}\utydesk"; Flags: recursesubdirs createallsubdirs ignoreversion deleteafterinstall
#endif

[Code]
var
  ResultText: String;

function InstalledExe: String;
begin
  Result := ExpandConstant('{commonpf64}\{#ExeName}\{#ExeName}.exe');
end;

function FirstLine(const Output: TExecOutput): String;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to GetArrayLength(Output.StdOut) - 1 do
    if Trim(Output.StdOut[I]) <> '' then
    begin
      Result := Trim(Output.StdOut[I]);
      Exit;
    end;
end;

function Capture(const FileName, Params: String): String;
var
  Code: Integer;
  Output: TExecOutput;
begin
  Result := '';
  if ExecAndCaptureOutput(FileName, Params, '', SW_HIDE, ewWaitUntilTerminated, Code, Output) then
    Result := FirstLine(Output);
end;

function NewSixDigitPassword: String;
begin
  { Cryptographic random from Windows; falls back to the Pascal PRNG if PowerShell is unavailable. }
  Result := Capture(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    '-NoProfile -NonInteractive -Command "$r=[Security.Cryptography.RandomNumberGenerator]::Create();' +
    '$b=New-Object byte[] 4;do{$r.GetBytes($b);$n=[BitConverter]::ToUInt32($b,0)}while($n -ge 4294000000);' +
    '''{0:D6}'' -f ($n % 1000000)"');
  if Length(Result) <> 6 then
    Result := Format('%.6d', [Random(1000000)]);
end;

function SaveRow(const FileName, Row: String): Boolean;
begin
  if not FileExists(FileName) then
    Result := SaveStringToFile(FileName, #$EF#$BB#$BF + 'Computer;ID;Password;Date' + #13#10 + Row + #13#10, False)
  else
    Result := SaveStringToFile(FileName, Row + #13#10, True);
end;

procedure DoInstall;
var
  Code, I: Integer;
  PwdSet: Boolean;
  Exe, Pwd, Id, Row, CsvPath: String;
begin
  Exe := InstalledExe;
  WizardForm.StatusLabel.Caption := 'Установка {#AppTitle}...';
  Exec(ExpandConstant('{tmp}\utydesk\{#ExeName}.exe'), '--silent-install', '', SW_HIDE, ewWaitUntilTerminated, Code);

  for I := 1 to 120 do
  begin
    if FileExists(Exe) then Break;
    Sleep(1000);
  end;
  if not FileExists(Exe) then
  begin
    ResultText := 'Не удалось установить {#AppTitle}: нет файла ' + Exe;
    Exit;
  end;

  WizardForm.StatusLabel.Caption := 'Запуск службы UtyDesk...';
  Exec(ExpandConstant('{sys}\sc.exe'), 'start UtyDesk', '', SW_HIDE, ewWaitUntilTerminated, Code);
  Sleep(5000);

  WizardForm.StatusLabel.Caption := 'Настройка пароля...';
  Pwd := NewSixDigitPassword;
  { --password goes over IPC to the service, which may still be starting: retry until it says Done! }
  PwdSet := False;
  for I := 1 to 30 do
  begin
    if Pos('Done!', Capture(Exe, '--password ' + Pwd)) > 0 then
    begin
      PwdSet := True;
      Break;
    end;
    Sleep(2000);
  end;
  if not PwdSet then Pwd := 'НЕ ЗАДАН';

  Id := '';
  for I := 1 to 30 do
  begin
    Id := Capture(Exe, '--get-id');
    if Id <> '' then Break;
    Sleep(1000);
  end;

  Row := GetComputerNameString + ';' + Id + ';' + Pwd + ';' + GetDateTimeString('yyyy-mm-dd hh:nn', '-', ':');
  CsvPath := ExpandConstant('{src}\utydesk-passwords.csv');
  if not SaveRow(CsvPath, Row) then
  begin
    CsvPath := ExpandConstant('{userdocs}\utydesk-passwords.csv');
    if not SaveRow(CsvPath, Row) then CsvPath := '(не удалось сохранить — перепишите вручную)';
  end;

  ResultText :=
    'UtyDesk установлен и будет запускаться вместе с Windows.' + #13#10#13#10 +
    'Компьютер:  ' + GetComputerNameString + #13#10 +
    'ID:  ' + Id + #13#10 +
    'Пароль:  ' + Pwd + #13#10#13#10 +
    'Эти данные записаны в файл:' + #13#10 + CsvPath;
  if not PwdSet then
    ResultText := ResultText + #13#10#13#10 +
      'ВНИМАНИЕ: служба UtyDesk не приняла пароль. Задайте его вручную в командной строке ' +
      'от имени администратора:' + #13#10 + '"' + Exe + '" --password <пароль>';
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
#if Variant == "client"
  if CurStep = ssPostInstall then
    ResultText := '{#AppTitle} установлен (права администратора не понадобились).' + #13#10#13#10 +
      'Ярлык — на рабочем столе и в меню «Пуск». Войдите под своей учётной записью UtyDesk ' +
      '(меню → «Войти»), чтобы увидеть адресную книгу.' + #13#10#13#10 +
      'К этому компьютеру подключиться через UtyDesk нельзя.';
#else
  if CurStep = ssPostInstall then DoInstall;
#endif
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if (CurPageID = wpFinished) and (ResultText <> '') then
  begin
    WizardForm.FinishedHeadingLabel.Caption := 'Готово';
    WizardForm.FinishedLabel.Caption := ResultText;
    WizardForm.FinishedLabel.Height := ScaleY(220);
  end;
end;
