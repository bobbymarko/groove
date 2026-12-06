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
; The window is dark, in the game's colours, with the menu's mountains on the
; first and last page (tools/installer/*.bmp, drawn by tools/installer_art.py).

Unicode true
!include "MUI2.nsh"
!include "FileFunc.nsh"
!include "LogicLib.nsh"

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

; The dark look. INK is the menu picture's dark blue, PAPER the text on it.
!define INK "01112B"
!define PAPER "EAF2FA"
!define DIM "8EA2B8"
!define MUI_BGCOLOR "${INK}"
!define MUI_TEXTCOLOR "${PAPER}"
!define MUI_WELCOMEFINISHPAGE_BITMAP "installer\welcome.bmp"
!define MUI_UNWELCOMEFINISHPAGE_BITMAP "installer\welcome.bmp"
!define MUI_HEADERIMAGE
!define MUI_HEADERIMAGE_RIGHT
!define MUI_HEADERIMAGE_BITMAP "installer\header.bmp"
!define MUI_HEADERIMAGE_UNBITMAP "installer\header.bmp"
!define MUI_HEADERIMAGE_BITMAP_STRETCH "FitControl"
!define MUI_HEADERIMAGE_UNBITMAP_STRETCH "FitControl"
!define MUI_INSTFILESPAGE_COLORS "${PAPER} ${INK}"
!define MUI_INSTFILESPAGE_PROGRESSBAR "smooth"
!define MUI_CUSTOMFUNCTION_GUIINIT DarkWindow
!define MUI_CUSTOMFUNCTION_UNGUIINIT un.DarkWindow

!define MUI_WELCOMEPAGE_TITLE "Groove ${VERSION}"
!define MUI_WELCOMEPAGE_TEXT "Indoor cycling that feels like a game.$\r$\n$\r$\nThis puts Groove on your computer, with a shortcut on the desktop and in the Start menu. It needs no admin password, and your rides are never touched.$\r$\n$\r$\nPress Install to begin."
!define MUI_FINISHPAGE_TITLE "Groove is ready"
!define MUI_FINISHPAGE_TEXT "Groove ${VERSION} is installed.$\r$\n$\r$\nGroove keeps itself up to date: when a new version is out, it offers it to you."

!insertmacro MUI_PAGE_WELCOME
!define MUI_PAGE_CUSTOMFUNCTION_SHOW DarkPage
!insertmacro MUI_PAGE_INSTFILES
!define MUI_PAGE_CUSTOMFUNCTION_SHOW DarkFinish
!insertmacro MUI_PAGE_FINISH
!define MUI_PAGE_CUSTOMFUNCTION_SHOW un.DarkPage
!insertmacro MUI_UNPAGE_CONFIRM
!define MUI_PAGE_CUSTOMFUNCTION_SHOW un.DarkPage
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

; Windows draws an installer light grey; these paint the rest of it dark: the
; title bar, the frame, the strip under the pages, the buttons, and each page's
; own texts. (The welcome and finish pages and the header follow MUI_BGCOLOR.)
!macro DARK un
Function ${un}DarkWindow
  System::Call 'uxtheme::#135(i 1)'                                   ; this program may use dark controls
  System::Call 'dwmapi::DwmSetWindowAttribute(p $HWNDPARENT, i 20, *i 1, i 4)'   ; a dark title bar
  SetCtlColors $HWNDPARENT 0x${PAPER} 0x${INK}
  ; The frame's own pieces: the line, the branding text, the three buttons.
  GetDlgItem $0 $HWNDPARENT 1028
  SetCtlColors $0 0x${DIM} 0x${INK}
  GetDlgItem $0 $HWNDPARENT 1256
  SetCtlColors $0 0x${DIM} 0x${INK}
  ${For} $1 1 3
    GetDlgItem $0 $HWNDPARENT $1
    System::Call 'uxtheme::SetWindowTheme(p $0, w "DarkMode_Explorer", p 0)'
  ${Next}
FunctionEnd

Function ${un}DarkPage
  FindWindow $0 "#32770" "" $HWNDPARENT
  SetCtlColors $0 0x${PAPER} 0x${INK}
  ; The page's texts (status line, the uninstaller's two lines and its folder box).
  ${For} $1 1000 1040
    GetDlgItem $2 $0 $1
    ${If} $2 != 0
    ${AndIf} $1 != 1004     ; the progress bar keeps its own colours
    ${AndIf} $1 != 1016     ; so does the details list (MUI_INSTFILESPAGE_COLORS)
      SetCtlColors $2 0x${PAPER} 0x${INK}
    ${EndIf}
  ${Next}
  GetDlgItem $2 $0 1004     ; the progress bar: the game's cyan on a darker blue (colours are 0xBBGGRR)
  System::Call 'uxtheme::SetWindowTheme(p $2, w " ", w " ")'
  SendMessage $2 0x0409 0 0x00E8B018
  SendMessage $2 0x2001 0 0x004A2A0C
  GetDlgItem $2 $0 1027     ; the "Show details" button
  System::Call 'uxtheme::SetWindowTheme(p $2, w "DarkMode_Explorer", p 0)'
FunctionEnd
!macroend
; The last page's tick box: Windows' own style draws its words black, so it gets the plain style.
Function DarkFinish
  System::Call 'uxtheme::SetWindowTheme(p $mui.FinishPage.Run, w " ", w " ")'
  SetCtlColors $mui.FinishPage.Run 0x${PAPER} 0x${INK}
FunctionEnd
!insertmacro DARK ""
!insertmacro DARK "un."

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
