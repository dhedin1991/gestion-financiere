; Installateur Windows de « Gestion Financière ».
; Compilé automatiquement par GitHub Actions (voir .github/workflows/build.yml)
; avec : ISCC.exe /DAppVersion=<version> installer\gestion_financiere.iss
;
; Ce que fait l'installateur :
;  - installe le logiciel dans un dossier de programmes (sans droits
;    administrateur par défaut, ou pour tous les utilisateurs si choisi) ;
;  - crée un raccourci dans le menu Démarrer et, au choix, sur le Bureau ;
;  - propose de lancer le logiciel au démarrage de Windows ;
;  - ajoute une entrée « Applications et fonctionnalités » pour le désinstaller ;
;  - met à jour une version existante sans toucher aux données.
; Les données (base gestion_financiere.db, sauvegardes) vivent dans le dossier
; Documents de l'utilisateur : elles ne sont JAMAIS supprimées par l'installateur
; ni par la désinstallation.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#define AppName "Gestion Financière"
#define AppExe "gestion_financiere.exe"

[Setup]
AppId={{6F3C1B52-9D4E-4A27-8B61-5E0A7C94D2F1}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=Gestion Financière
DefaultDirName={autopf}\Gestion Financiere
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\installer_output
OutputBaseFilename=GestionFinanciere-Setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
UninstallDisplayName={#AppName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
VersionInfoVersion={#AppVersion}
VersionInfoProductName={#AppName}

[Languages]
Name: "french"; MessagesFile: "compiler:Languages\French.isl"

[Tasks]
Name: "desktopicon"; Description: "Créer un raccourci sur le Bureau"; GroupDescription: "Raccourcis :"
Name: "startupicon"; Description: "Lancer {#AppName} automatiquement au démarrage de Windows"; GroupDescription: "Démarrage :"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Registry]
; Démarrage automatique avec Windows (session de l'utilisateur) ; supprimé à la désinstallation.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "GestionFinanciere"; ValueData: """{app}\{#AppExe}"""; Flags: uninsdeletevalue; Tasks: startupicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "Lancer {#AppName} maintenant"; Flags: nowait postinstall skipifsilent
