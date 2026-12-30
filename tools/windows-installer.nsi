; Groove's Windows installer (NSIS 3; tools/release.sh builds it on the Mac):
;   makensis -DVERSION=0.0.10 -DSRC=build/Groove-windows -DOUT=build/Groove-0.0.10-windows-setup.exe tools/windows-installer.nsi
; Installs for the current user (no admin password) into
; %LOCALAPPDATA%\Programs\Groove, with Start menu and desktop shortcuts and an
; uninstaller listed in Windows' Apps settings. Riding data lives apart, in
; %APPDATA%\Groove, and is never touched.
; The in-app updater (core/update/updater.gd) runs it as
;   Groove-x-windows-setup.exe /S /RELAUNCH      (the folder comes from the registry, InstallDirRegKey below)
; after Groove quits: it waits for Groove.exe to be free, replaces it quietly
; and starts the new version.
; The window is dark, in the game's colours, with the menu's mountains on the
; first and last page (tools/installer/*.bmp, drawn by tools/installer_art.py).
; The progress bar: NSIS moves it one step per instruction, not per byte, and
; Groove is two very large files, so it would stand still and then jump to the
; end. With -DPIECES=<folder> (made by tools/installer-pieces.sh, as release.sh
; does) the large files go in as many small pieces, each put back onto the end
; of its file as it lands, so the bar moves as the bytes do.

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

!ifndef NUMERIC          ; a beta ("0.0.21-beta.1") passes its plain numbers: Windows takes no words here
  !define NUMERIC "${VERSION}"
!endif
VIProductVersion "${NUMERIC}.0"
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

!ifdef PIECES
Var Buffer                    ; where a piece is held between reading and writing it
Var Whole                     ; the file being put together, open (as <name>.part until it is whole)
!define PIECE_BUFFER 1048576

Function PiecesBroken
  System::Call 'kernel32::CloseHandle(p $Whole)'
  SetDetailsPrint both
  DetailPrint "Could not copy Groove to $INSTDIR"
  IfSilent +2
  MessageBox MB_OK|MB_ICONSTOP "Groove could not be copied to $INSTDIR. Is the disk full?"
  Abort
FunctionEnd

; Put one piece (its path is on the stack) on the end of the file being put together.
Function AppendPiece
  Pop $R0
  System::Call 'kernel32::CreateFileW(w R0, i 0x80000000, i 1, p 0, i 3, i 0x80, p 0) p .R2'   ; read, existing
  StrCpy $R7 1                ; went well
  ${If} $R2 == -1
    StrCpy $R7 0
  ${Else}
    ${Do}
      System::Call 'kernel32::ReadFile(p R2, p $Buffer, i ${PIECE_BUFFER}, *i .R4, p 0) i .R5'
      ${If} $R5 == 0
        StrCpy $R7 0
      ${EndIf}
      ${If} $R7 == 0
      ${OrIf} $R4 == 0
        ${ExitDo}
      ${EndIf}
      System::Call 'kernel32::WriteFile(p $Whole, p $Buffer, i R4, *i .R6, p 0) i .R5'
      ${If} $R5 == 0
      ${OrIf} $R6 != $R4
        StrCpy $R7 0
        ${ExitDo}
      ${EndIf}
    ${Loop}
    System::Call 'kernel32::CloseHandle(p R2)'
  ${EndIf}
  Delete $R0
  ${If} $R7 == 0
    Call PiecesBroken
  ${EndIf}
FunctionEnd

; The lines of pieces.nsh: a file that goes in whole, and a file that comes in
; pieces (Cut, its Pieces, Done). The file is written under <name>.part and kept
; open until it is whole: closing a half-written Groove.exe after every piece
; would have the virus scanner read it again each time.
!macro Whole NAME
  File "${SRC}\${NAME}"
!macroend
!macro Cut NAME
  SetDetailsPrint both
  DetailPrint "Copying ${NAME}"
  SetDetailsPrint none
  System::Call 'kernel32::CreateFileW(w "$INSTDIR\${NAME}.part", i 0x40000000, i 0, p 0, i 2, i 0x80, p 0) p .s'   ; write, new
  Pop $Whole
  ${If} $Whole == -1
    Call PiecesBroken
  ${EndIf}
!macroend
!macro Piece PIECE
  File "${PIECES}\${PIECE}"
  Push "$INSTDIR\${PIECE}"
  Call AppendPiece
!macroend
!macro Done NAME
  System::Call 'kernel32::CloseHandle(p $Whole)'
  Delete "$INSTDIR\${NAME}"
  ClearErrors
  Rename "$INSTDIR\${NAME}.part" "$INSTDIR\${NAME}"
  ${If} ${Errors}
    StrCpy $Whole 0
    Call PiecesBroken
  ${EndIf}
!macroend
!endif

; These three are functions, not lines of the section, because of the progress
; bar: it counts the section's instructions, and ${GetSize} and its like bring
; some 340 of their own that are stepped over in one go, which is the bar
; leaping to the end. In a function they are not counted.

; Groove may still be closing (an in-app update): wait up to 30 s for its exe.
Function WaitForGroove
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
FunctionEnd

; The size Windows' Apps settings show for Groove.
Function RecordSize
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  WriteRegDWORD HKCU "${UNINST_KEY}" "EstimatedSize" $0
FunctionEnd

; An in-app update: start the new Groove (an install by hand offers it on the last page).
Function RelaunchIfAsked
  ${GetParameters} $0
  ClearErrors
  ${GetOptions} $0 "/RELAUNCH" $1
  IfErrors +2
  Exec '"$INSTDIR\Groove.exe"'
FunctionEnd

Section "Groove"
  SetOutPath "$INSTDIR"
  Call WaitForGroove

!ifdef PIECES
  System::Alloc ${PIECE_BUFFER}
  Pop $Buffer
  !include "${PIECES}\pieces.nsh"
  System::Free $Buffer
  SetDetailsPrint both
!else
  File "${SRC}\Groove.exe"
  File "${SRC}\Groove.pck"
  File "${SRC}\*.dll"
!endif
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
  Call RecordSize
  Call RelaunchIfAsked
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
