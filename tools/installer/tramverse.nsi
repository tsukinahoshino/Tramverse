; Setup-Programm (.exe). Aufruf über tools/installer/bauen.py. Installiert nur für das eigene Benutzerkonto, ohne Administratorrechte.
Unicode true
Target amd64-unicode
SetCompressor /SOLID lzma
!include MUI2.nsh
!define KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\Tramverse"
Name "Tramverse ${VERSION}"
OutFile "${ZIEL}"
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\Programs\Tramverse"
InstallDirRegKey HKCU "Software\Tramverse" "Setup"
VIProductVersion "${NUMMER}.0"
VIAddVersionKey /LANG=0 "ProductName" "Tramverse"
VIAddVersionKey /LANG=0 "FileDescription" "Tramverse Setup"
VIAddVersionKey /LANG=0 "FileVersion" "${VERSION}"
VIAddVersionKey /LANG=0 "ProductVersion" "${VERSION}"
VIAddVersionKey /LANG=0 "LegalCopyright" "Tramverse"
!define MUI_ICON "${SYMBOL}"
!define MUI_UNICON "${SYMBOL}"
!define MUI_FINISHPAGE_RUN "$INSTDIR\Tramverse.exe"
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "German"
!insertmacro MUI_LANGUAGE "English"

Section
  SetOutPath "$INSTDIR"
  File "${QUELLE}/Tramverse.exe"
  File "${QUELLE}/Tramverse.pck"
  File "${QUELLE}/${KERN}"
  File "/oname=Tramverse.ico" "${SYMBOL}"
  WriteUninstaller "$INSTDIR\Deinstallieren.exe"
  CreateShortcut "$SMPROGRAMS\Tramverse.lnk" "$INSTDIR\Tramverse.exe" "" "$INSTDIR\Tramverse.ico"
  CreateShortcut "$DESKTOP\Tramverse.lnk" "$INSTDIR\Tramverse.exe" "" "$INSTDIR\Tramverse.ico"
  WriteRegStr HKCU "Software\Tramverse" "Setup" "$INSTDIR"
  WriteRegStr HKCU "${KEY}" "DisplayName" "Tramverse ${VERSION}"
  WriteRegStr HKCU "${KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${KEY}" "Publisher" "Tramverse"
  WriteRegStr HKCU "${KEY}" "DisplayIcon" "$INSTDIR\Tramverse.ico"
  WriteRegStr HKCU "${KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${KEY}" "UninstallString" '"$INSTDIR\Deinstallieren.exe"'
  WriteRegStr HKCU "${KEY}" "QuietUninstallString" '"$INSTDIR\Deinstallieren.exe" /S'
  WriteRegDWORD HKCU "${KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${KEY}" "NoRepair" 1
SectionEnd

; Nur die eigenen Dateien entfernen, nie den ganzen Ordner: Er kann vom Benutzer gewählt sein. Spielstände bleiben.
Section "Uninstall"
  Delete "$INSTDIR\Tramverse.exe"
  Delete "$INSTDIR\Tramverse.pck"
  Delete "$INSTDIR\${KERN}"
  Delete "$INSTDIR\Tramverse.ico"
  Delete "$INSTDIR\Deinstallieren.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\Tramverse.lnk"
  Delete "$DESKTOP\Tramverse.lnk"
  DeleteRegKey HKCU "${KEY}"
  DeleteRegValue HKCU "Software\Tramverse" "Setup"
  DeleteRegKey /ifempty HKCU "Software\Tramverse"
SectionEnd
