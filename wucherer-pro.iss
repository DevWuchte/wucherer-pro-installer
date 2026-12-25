; Wucherer.Pro Installer für unbeaufsichtigte Fernwartung.
; Die GitHub Action lädt RustDesk und baut den Installer aus diesen Projektdateien.

[Setup]
AppId={{6F1B7C3A-2D4E-4B8A-9E5C-1A7D3F0B9C42}
AppName=Wucherer.Pro Remote Support
AppVersion=1.0
CreateAppDir=no
Uninstallable=no
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=output
OutputBaseFilename=Wucherer-Pro
SetupIconFile=wucherer-pro.ico
WizardSmallImageFile=wucherer-pro-installer.bmp
Compression=lzma2
SolidCompression=yes
DisableProgramGroupPage=yes
DisableWelcomePage=yes
DisableReadyPage=yes
WizardStyle=modern

[Languages]
Name: "de"; MessagesFile: "compiler:Languages\German.isl"

[Messages]
SetupWindowTitle=Wucherer.Pro Remote Support – %1

[Files]
Source: "rustdesk.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall

[Code]
const
  { In RustDesk: Einstellungen > Netzwerk > "Server-Konfiguration exportieren" }
  ServerConfig = '==Qfi0DMQFGV5ZTQJVVM1lWO01keaVUcZNWVthFaVVTVX5GWNFWT0QTZhRUdUlnNiojI5V2aiwiIiojIpBXYiwiIiojI5FGblJnIsIybyBnLyVmclh2Y1dlLlR3btVmUiojI0N3boJye';
  ServerHost = 'remote.wucherer.pro';
  { Öffentlicher Schlüssel des Servers, kein Geheimnis. }
  ServerKey = '6yTuDae44MaMXnWU5UhXmUcYqEZzMt9iu1UIA6yTaP0=';
  ApiBaseUrl = 'https://admin.wucherer.pro';

var
  InfoPage: TWizardPage;
  ChkInstall: TNewCheckBox;
  InstallSummary: String;
  InstallSucceeded: Boolean;

{ Kryptografisch sicherer Zufall von Windows (RtlGenRandom) }
function SystemFunction036(var Buffer: Cardinal; BufferLength: Cardinal): Integer;
  external 'SystemFunction036@advapi32.dll stdcall';

function SecureRandom(Range: Integer): Integer;
var
  Buf: Cardinal;
begin
  Buf := 0;
  if (SystemFunction036(Buf, 4) and $FF) = 0 then
    RaiseException('Zufallsgenerator nicht verfuegbar');
  { Die geringe Modulo-Verzerrung ist bei den hier verwendeten Bereichen klein. }
  Result := Integer(Buf mod Cardinal(Range));
end;

function RunHidden(const FileName, Params: String): Integer;
var
  RC: Integer;
begin
  if not Exec(FileName, Params, '', SW_HIDE, ewWaitUntilTerminated, RC) then
    RC := -1;
  Result := RC;
end;

procedure ToggleChkInstall(Sender: TObject);
begin
  ChkInstall.Checked := not ChkInstall.Checked;
end;

function JsonEscape(const Value: String): String;
var
  i: Integer;
  c: String;
begin
  Result := '';
  for i := 1 to Length(Value) do
  begin
    c := Value[i];
    if c = '\' then Result := Result + '\\'
    else if c = '"' then Result := Result + '\"'
    else if c = #13 then Result := Result + '\r'
    else if c = #10 then Result := Result + '\n'
    else Result := Result + c;
  end;
end;

function MakePassword: String;
var
  i: Integer;
  letters, digits: String;
begin
  letters := 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';
  digits := '23456789';
  Result := letters[SecureRandom(Length(letters)) + 1] + digits[SecureRandom(Length(digits)) + 1];
  for i := 1 to 18 do
  begin
    if SecureRandom(2) = 0 then Result := Result + letters[SecureRandom(Length(letters)) + 1]
    else Result := Result + digits[SecureRandom(Length(digits)) + 1];
  end;
end;

function Hex32(Value: Cardinal): String;
var
  I, Digit: Integer;
  HexDigits: String;
begin
  HexDigits := '0123456789abcdef';
  Result := '';
  for I := 1 to 8 do
  begin
    Digit := Integer(Value mod 16);
    Result := HexDigits[Digit + 1] + Result;
    Value := Value div 16;
  end;
end;

function MakeDeviceKey: String;
var
  I: Integer;
  Buf: Cardinal;
begin
  Result := '';
  for I := 1 to 8 do
  begin
    Buf := 0;
    if (SystemFunction036(Buf, 4) and $FF) = 0 then
      RaiseException('Zufallsgenerator nicht verfuegbar');
    Result := Result + Hex32(Buf);
  end;
end;

function GetOrCreateDeviceKey: String;
begin
  if not RegQueryStringValue(HKLM64, 'Software\Wucherer.Pro', 'DeviceKey', Result) then
  begin
    Result := MakeDeviceKey();
    if not RegWriteStringValue(HKLM64, 'Software\Wucherer.Pro', 'DeviceKey', Result) then
      RaiseException('Geraeteschluessel konnte nicht gespeichert werden');
  end;
end;

function GetEnrollmentToken: String;
var
  SourceName, Prefix: String;
  I: Integer;
begin
  SourceName := ExtractFileName(ExpandConstant('{srcexe}'));
  Prefix := 'Wucherer.Pro-Client-';
  if Pos(Prefix, SourceName) <> 1 then Prefix := 'Wucherer-Pro-';
  if (Pos(Prefix, SourceName) = 1) and (ExtractFileExt(SourceName) = '.exe') then
    Result := Copy(SourceName, Length(Prefix) + 1, Length(SourceName) - Length(Prefix) - Length('.exe'))
  else
    Result := '';
  { Browser-downloads may add " (1)" when the same file is downloaded again. }
  for I := 1 to Length(Result) do
    if not (((Result[I] >= 'A') and (Result[I] <= 'Z')) or ((Result[I] >= 'a') and (Result[I] <= 'z')) or
      ((Result[I] >= '0') and (Result[I] <= '9')) or (Result[I] = '-') or (Result[I] = '_')) then
    begin
      Result := Copy(Result, 1, I - 1);
      Break;
    end;
end;

function IsValidEnrollmentToken(const Token: String): Boolean;
var
  I: Integer;
  C: Char;
begin
  Result := (Length(Token) >= 40) and (Length(Token) <= 60);
  if not Result then Exit;
  for I := 1 to Length(Token) do
  begin
    C := Token[I];
    if not (((C >= 'A') and (C <= 'Z')) or ((C >= 'a') and (C <= 'z')) or
      ((C >= '0') and (C <= '9')) or (C = '-') or (C = '_')) then
    begin
      Result := False;
      Exit;
    end;
  end;
end;

function InitializeSetup(): Boolean;
var
  Token: String;
begin
  Token := GetEnrollmentToken();
  Result := IsValidEnrollmentToken(Token);
  if not Result then
    MsgBox('Dieser Installer kann nur über deinen persönlichen Einladungslink gestartet werden. Öffne bitte den Link aus der E-Mail und lade den Installer dort herunter.', mbError, MB_OK);
end;

function RegisterDevice(const Token, DeviceId, DeviceName, DeviceKey, Password: String; var ErrorMessage: String; var NeedsConfirmation: Boolean): Boolean;
var
  Request: Variant;
  Payload: String;
begin
  Result := False;
  NeedsConfirmation := False;
  ErrorMessage := '';
  if not IsValidEnrollmentToken(Token) then begin ErrorMessage := 'Der persönliche Installationslink ist ungültig oder abgelaufen.'; Exit; end;
  if (DeviceId = '') or (DeviceId = '(nicht lesbar)') then begin ErrorMessage := 'Die Geräte-ID konnte nach der Installation nicht ausgelesen werden.'; Exit; end;
  Payload := '{"enrollmentToken":"' + JsonEscape(Token) + '","rustdeskId":"' + JsonEscape(DeviceId) + '","deviceKey":"' + JsonEscape(DeviceKey) + '","name":"' + JsonEscape(DeviceName) + '","platform":"Windows","publicKey":null,"credential":"' + JsonEscape(Password) + '"}';
  try
    Request := CreateOleObject('WinHttp.WinHttpRequest.5.1');
    Request.SetTimeouts(10000, 10000, 30000, 30000);
    Request.Open('POST', ApiBaseUrl + '/v1/devices/register', False);
    Request.SetRequestHeader('Content-Type', 'application/json');
    Request.Send(Payload);
    Result := (Request.Status = 200) or (Request.Status = 201);
    if Result then NeedsConfirmation := Pos('"accessMode":"confirm"', String(Request.ResponseText)) > 0;
    if not Result then ErrorMessage := 'Die Geräteanmeldung wurde vom Server abgelehnt (' + IntToStr(Request.Status) + ').';
  except
    ErrorMessage := 'Der Server konnte nicht erreicht werden.';
  end;
end;

procedure InitializeWizard;
var
  BodyLbl, ConsentLbl: TNewStaticText;
  Margin, IndentLeft: Integer;
begin
  InfoPage := CreateCustomPage(wpWelcome, 'Wucherer.Pro Remote Support',
    'Hinweise zum Fernzugriff für den IT-Support.');

  Margin := ScaleX(8);
  IndentLeft := Margin + ScaleX(28);

  BodyLbl := TNewStaticText.Create(InfoPage);
  BodyLbl.Parent := InfoPage.Surface;
  BodyLbl.Left := Margin;
  BodyLbl.Top := ScaleY(8);
  BodyLbl.Width := InfoPage.SurfaceWidth - (Margin * 2);
  BodyLbl.WordWrap := True;
  BodyLbl.Caption :=
    'Dieser Installer richtet den Fernzugriff für den IT-Support ein.' + #13#10#13#10 +
    'Der Fernwartungsdienst wird als Windows-Dienst installiert und läuft im Hintergrund. ' +
    'Autorisierte Support-Administratoren können sich mit den entsprechenden Zugangsdaten ' +
    'mit diesem Computer verbinden – je nach Vereinbarung erst nach Ihrer Bestätigung oder jederzeit, ' +
    'auch wenn kein Benutzer angemeldet ist.' + #13#10#13#10 +
    'Bitte führen Sie die Installation nur aus, wenn der Fernzugriff mit Ihrem zuständigen ' +
    'IT-Administrator abgestimmt wurde.' + #13#10#13#10 +
    'Bei Fragen oder zur Deaktivierung des Fernzugriffs wenden Sie sich bitte an Ihren IT-Administrator.';
  BodyLbl.AdjustHeight;

  ChkInstall := TNewCheckBox.Create(InfoPage);
  ChkInstall.Parent := InfoPage.Surface;
  ChkInstall.Caption := '';
  ChkInstall.Left := Margin;
  ChkInstall.Top := BodyLbl.Top + BodyLbl.Height + ScaleY(18);
  ChkInstall.Width := ScaleX(24);
  ChkInstall.Height := ScaleY(24);

  ConsentLbl := TNewStaticText.Create(InfoPage);
  ConsentLbl.Parent := InfoPage.Surface;
  ConsentLbl.Left := IndentLeft;
  ConsentLbl.Top := ChkInstall.Top;
  ConsentLbl.Width := InfoPage.SurfaceWidth - IndentLeft - Margin;
  ConsentLbl.WordWrap := True;
  ConsentLbl.OnClick := @ToggleChkInstall;
  ConsentLbl.Caption :=
    'Ich bestätige, dass der Fernzugriff mit meinem zuständigen IT-Administrator abgestimmt ist ' +
    'und ich zur Installation auf diesem PC berechtigt bin.';
  ConsentLbl.AdjustHeight;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if (InfoPage <> nil) and (CurPageID = InfoPage.ID) then
  begin
    if not ChkInstall.Checked then
    begin
      MsgBox('Bitte bestätigen Sie die Abstimmung mit Ihrem IT-Administrator und Ihre Berechtigung zur Installation.',
        mbError, MB_OK);
      Result := False;
    end;
  end;
end;

function ReadClientOption(const Exe, Name: String): String;
var
  OutFile: String;
  S: AnsiString;
begin
  Result := '';
  OutFile := ExpandConstant('{tmp}\option.txt');
  RunHidden(ExpandConstant('{cmd}'), '/c ""' + Exe + '" --option ' + Name + ' > "' + OutFile + '" 2>&1"');
  if LoadStringFromFile(OutFile, S) then
    Result := Trim(String(S));
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  i: Integer;
  Exe, Pw, Id, IdFile, Token, HostName, DeviceKey, RegistrationError, ServerWarning: String;
  Registered, NeedsConfirmation: Boolean;
  S: AnsiString;
begin
  if CurStep <> ssPostInstall then
    Exit;

  InstallSummary := '';
  InstallSucceeded := False;

  Exe := ExpandConstant('{commonpf64}\RustDesk\rustdesk.exe');
  Pw := MakePassword;
  Token := GetEnrollmentToken;
  HostName := GetEnv('COMPUTERNAME');
  if HostName = '' then HostName := 'Windows-Gerät';

  { 1. Still installieren (als Dienst) }
  RunHidden(ExpandConstant('{tmp}\rustdesk.exe'), '--silent-install');
  for i := 1 to 30 do
  begin
    if FileExists(Exe) then
      Break;
    Sleep(2000);
  end;
  Sleep(10000);

  { Desktop-Verknüpfung entfernen, die --silent-install automatisch anlegt }
  DeleteFile(ExpandConstant('{commondesktop}\RustDesk.lnk'));
  DeleteFile(ExpandConstant('{userdesktop}\RustDesk.lnk'));

  { 2. Server-Konfiguration, Dauerpasswort und Einstellungen setzen }
  RunHidden(Exe, '--config "' + ServerConfig + '"');
  { Zusätzlich einzeln setzen: Eine fehlerhafte ServerConfig ignoriert der Client ohne Meldung. }
  if ServerHost <> '' then
  begin
    RunHidden(Exe, '--option custom-rendezvous-server ' + ServerHost);
    RunHidden(Exe, '--option key ' + ServerKey);
  end;
  RunHidden(Exe, '--password ' + Pw);
  RunHidden(Exe, '--option allow-auto-update Y');
  RunHidden(Exe, '--option verification-method use-permanent-password');
  RunHidden(Exe, '--option approve-mode password');
  RunHidden(Exe, '--option allow-remote-config-modification N');
  RunHidden(Exe, '--option enable-keyboard Y');
  RunHidden(Exe, '--option enable-clipboard Y');
  RunHidden(Exe, '--option enable-file-transfer Y');
  { Ungetestet: ob sich das Verbindungsfenster so verstecken lässt, ist unklar.
    Diese Option gehört normalerweise zum kostenpflichtigen Custom Client Generator. }
  RunHidden(Exe, '--option allow-hide-cm N');

  { 3. Dienst neu starten, damit die Konfiguration greift }
  RunHidden(ExpandConstant('{sys}\net.exe'), 'stop RustDesk');
  Sleep(3000);
  RunHidden(ExpandConstant('{sys}\net.exe'), 'start RustDesk');
  Sleep(8000);

  ServerWarning := '';
  if (ServerHost <> '') and (CompareText(ReadClientOption(Exe, 'custom-rendezvous-server'), ServerHost) <> 0) then
    ServerWarning := #13#10#13#10 + 'Achtung: Die Server-Einstellung konnte nicht bestätigt werden. Bitte informieren Sie Ihren Administrator.';

  { 4. ID auslesen (ohne "more", das sonst hängen bleiben kann) }
  IdFile := ExpandConstant('{tmp}\rid.txt');
  RunHidden(ExpandConstant('{cmd}'), '/c ""' + Exe + '" --get-id > "' + IdFile + '" 2>&1"');
  if LoadStringFromFile(IdFile, S) then
    Id := Trim(String(S))
  else
    Id := '(nicht lesbar)';

  { 5. Einladung einlösen und Zugangsdaten an die Admin-API melden. }
  if (Id = '') or (Id = '(nicht lesbar)') then
  begin
    Registered := False;
    RegistrationError := 'Die Geräte-ID konnte nach der Installation nicht ausgelesen werden.';
  end
  else
  begin
    DeviceKey := GetOrCreateDeviceKey();
    Registered := RegisterDevice(Token, Id, HostName, DeviceKey, Pw, RegistrationError, NeedsConfirmation);
    if NeedsConfirmation then
    begin
      { Die Verwaltung verlangt, dass der Kunde jeden Zugriff bestätigt. }
      RunHidden(Exe, '--option approve-mode click');
      if CompareText(ReadClientOption(Exe, 'approve-mode'), 'click') <> 0 then
        ServerWarning := ServerWarning + #13#10#13#10 + 'Achtung: Die Bestätigung vor jedem Zugriff konnte nicht eingerichtet werden. Bitte informieren Sie Ihren Administrator.';
    end;
  end;
  InstallSucceeded := Registered;
  if Registered then
    InstallSummary := 'Das Gerät wurde automatisch Ihrem Kundenkonto zugeordnet.' + #13#10#13#10 +
      'Geräte-ID: ' + Id + #13#10#13#10 +
      'Ihr Administrator findet die ID und das automatisch eingerichtete Passwort in der Admin-Oberfläche unter „Geräte“ → „Passwort anzeigen“.'
  else if Token <> '' then
    InstallSummary := 'Die Installation ist abgeschlossen, aber die automatische Anmeldung an die Verwaltung ist fehlgeschlagen.' + #13#10 +
      RegistrationError + #13#10#13#10 +
      'Geräte-ID: ' + Id + #13#10#13#10 +
      'Neues Zugangspasswort: ' + Pw + #13#10#13#10 +
      'Bitte geben Sie ID und Passwort nur direkt an Ihren Administrator weiter. Ein früheres Passwort gilt nicht mehr.'
  else
    InstallSummary := 'Die Installation ist abgeschlossen.' + #13#10#13#10 +
      'Geräte-ID: ' + Id + #13#10 +
      'Zugangspasswort: ' + Pw + #13#10#13#10 +
      'Bitte teilen Sie die Verbindungsdaten nur direkt mit Ihrem Administrator.';
  InstallSummary := InstallSummary + ServerWarning;
end;

procedure CurPageChanged(CurPageID: Integer);
begin
  if CurPageID = wpFinished then
  begin
    if InstallSucceeded then
      WizardForm.FinishedHeadingLabel.Caption := 'Wucherer.Pro Remote Support ist eingerichtet'
    else
      WizardForm.FinishedHeadingLabel.Caption := 'Einrichtung abgeschlossen – Anmeldung prüfen';
    WizardForm.FinishedLabel.Caption := InstallSummary;
    WizardForm.AdjustLabelHeight(WizardForm.FinishedLabel);
  end;
end;
