; Installateur Windows de Clairemomix (Inno Setup 6).
; Compilé automatiquement par GitHub Actions :
;   ISCC.exe /DAppVersion=1.0.0 installer\mijote.iss

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#define AppName "Clairemomix"
#define AppExe "clairemomix.exe"
#define BuildDir "..\build\windows\x64\runner\Release"

[Setup]
AppId={{6B0F3C2E-8F57-4B9D-9E3A-2C1D7A5E4F10}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=Clairemomix
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
; Installation pour l'utilisateur courant, sans droits administrateur : les mises à jour
; automatiques s'installent en silence, sans demande d'autorisation.
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build\installer
OutputBaseFilename=Clairemomix-{#AppVersion}-Windows-Installation
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
UninstallDisplayName={#AppName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "french"; MessagesFile: "compiler:Languages\French.isl"

[Tasks]
Name: "desktopicon"; Description: "Créer un raccourci sur le Bureau"; GroupDescription: "Raccourcis :"

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
; Autorise la synchronisation locale (réseau privé uniquement) quand l'installation a les droits administrateur.
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall add rule name=""Clairemomix (synchronisation locale)"" dir=in action=allow program=""{app}\{#AppExe}"" profile=private enable=yes"; Flags: runhidden; Check: IsAdminInstallMode
Filename: "{app}\{#AppExe}"; Description: "Lancer Clairemomix"; Flags: nowait postinstall skipifsilent
; Mise à jour automatique (installation silencieuse) : relance l'application.
Filename: "{app}\{#AppExe}"; Flags: nowait; Check: WizardSilent

[UninstallRun]
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""Clairemomix (synchronisation locale)"""; Flags: runhidden; Check: IsAdminInstallMode; RunOnceId: "ClairemomixFirewall"

[Code]
// À la désinstallation, les recettes sont conservées par défaut.
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  DataDir: String;
begin
  if CurUninstallStep = usPostUninstall then
  begin
    DataDir := ExpandConstant('{userappdata}\Clairemomix');
    if DirExists(DataDir) and not UninstallSilent then
      if MsgBox('Supprimer aussi vos recettes, photos et sauvegardes enregistrées sur ce PC ?' + #13#10 + #13#10 +
                'Choisissez « Non » pour les conserver (recommandé si vous comptez réinstaller Clairemomix).',
                mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
        DelTree(DataDir, True, True, True);
  end;
end;
