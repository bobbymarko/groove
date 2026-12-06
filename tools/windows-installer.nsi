; Groove's Windows installer (NSIS 3; tools/release.sh builds it on the Mac):
;   makensis -DVERSION=0.0.10 -DSRC=build/Groove-windows -DOUT=build/Groove-0.0.10-windows-setup.exe tools/windows-installer.nsi
; Installs for the current user (no admin password) into
; %LOCALAPPDATA%\Programs\Groove, with Start menu and desktop shortcuts and an
; uninstaller listed in Windows' Apps settings. Riding data lives apart, in
; %APPDATA%\Groove, and is never touched.
; The in-app updater (core/update/updater.gd) runs it as
;   Groove-x-windows-setup.exe /S /RELAUNCH /D=<install folder>
; after Groove quits: it waits for Groove.exe to be free, replaces it quietly
; and starts the new version.

Unicode true
!include "MUI2.nsh"
!include "FileFunc.nsh"

!ifndef VERSION
  !error "pass -DVERSION=x.y.z"
!endif
!ifndef SRC
  !define SRC "..\build\Groove-windows"
!endif
!ifndef OUT
  !define OUT "..\build\Groove-${VERSION}-windows-setup.exe"
!endif

!define APP "Groove"
!define UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\Groove"

Name "${APP}"
OutFile "${OUT}"
InstallDir "$LOCALAPPDATA\Programs\${APP}"
InstallDirRegKey HKCU "Software\${APP}" "InstallDir"
RequestExecutionLevel user
SetCompressor /SOLID lzma
BrandingText " "

VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "${APP}"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "FileDescription" "${APP} installer"
VIAddVersionKey "CompanyName" "Bobby Marko"
VIAddVersionKey "LegalCopyright" "Copyright (c) 2026 Bobby Marko. MIT License."

!define MUI_ICON "..\assets\images\app-icon.ico"
!define MUI_UNICON "..\assets\images\app-icon.ico"
!define MUI_FINISHPAGE_RUN "$INSTDIR\Groove.exe"
!define MUI_FINISHPAGE_NOAUTOCLOSE

!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

Section "Groove"
  SetOutPath "$INSTDIR"
  ; Groove may still be closing (an in-app update): wait up to 30 s for its exe.
  StrCpy $1 0
  wait:
    IfFileExists "$INSTDIR\Groove.exe" 0 free
    ClearErrors
    FileOpen $0 "$INSTDIR\Groove.exe" a
    IfErrors 0 opened
    IntOp $1 $1 + 1
    IntCmp $1 60 busy 0 busy
    Sleep 500
    Goto wait
  busy:
    IfSilent +2
    MessageBox MB_OK|MB_ICONSTOP "Close Groove, then run the installer again."
    Abort
  opened:
    FileClose $0
  free:

  File "${SRC}\Groove.exe"
  File "${SRC}\Groove.pck"
  File "${SRC}\*.dll"
  WriteUninstaller "$INSTDIR\Uninstall Groove.exe"

  CreateShortcut "$SMPROGRAMS\${APP}.lnk" "$INSTDIR\Groove.exe"
  CreateShortcut "$DESKTOP\${APP}.lnk" "$INSTDIR\Groove.exe"

  WriteRegStr HKCU "Software\${APP}" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayName" "${APP}"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UNINST_KEY}" "Publisher" "Bobby Marko"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayIcon" "$INSTDIR\Groove.exe"
  WriteRegStr HKCU "${UNINST_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINST_KEY}" "UninstallString" '"$INSTDIR\Uninstall Groove.exe"'
  WriteRegStr HKCU "${UNINST_KEY}" "QuietUninstallString" '"$INSTDIR\Uninstall Groove.exe" /S'
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoRepair" 1
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  WriteRegDWORD HKCU "${UNINST_KEY}" "EstimatedSize" $0

  ; An in-app update: start the new Groove (an install by hand offers it on the last page).
  ${GetParameters} $0
  ClearErrors
  ${GetOptions} $0 "/RELAUNCH" $1
  IfErrors +2
  Exec '"$INSTDIR\Groove.exe"'
SectionEnd

Section "Uninstall"
  Delete "$INSTDIR\Groove.exe"
  Delete "$INSTDIR\Groove.pck"
  Delete "$INSTDIR\*.dll"
  Delete "$INSTDIR\Uninstall Groove.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\${APP}.lnk"
  Delete "$DESKTOP\${APP}.lnk"
  DeleteRegKey HKCU "${UNINST_KEY}"
  DeleteRegKey HKCU "Software\${APP}"
SectionEnd
