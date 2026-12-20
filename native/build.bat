@echo off
rem Builds bin/vg_native.windows.x86_64.dll with the Visual Studio C++ compiler
rem (Visual Studio or the VS Build Tools with "Desktop development with C++").
setlocal
set "VCVARS="
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if exist "%VSWHERE%" (
  for /f "usebackq delims=" %%i in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -find VC\Auxiliary\Build\vcvars64.bat`) do set "VCVARS=%%i"
)
if not defined VCVARS (
  for %%e in (BuildTools Community Professional Enterprise) do (
    if exist "%ProgramFiles(x86)%\Microsoft Visual Studio\2022\%%e\VC\Auxiliary\Build\vcvars64.bat" set "VCVARS=%ProgramFiles(x86)%\Microsoft Visual Studio\2022\%%e\VC\Auxiliary\Build\vcvars64.bat"
    if exist "%ProgramFiles%\Microsoft Visual Studio\2022\%%e\VC\Auxiliary\Build\vcvars64.bat" set "VCVARS=%ProgramFiles%\Microsoft Visual Studio\2022\%%e\VC\Auxiliary\Build\vcvars64.bat"
  )
)
if not defined VCVARS (
  echo Visual Studio C++ tools not found.
  exit /b 1
)
call "%VCVARS%" >nul
cd /d "%~dp0"
if not exist ..\bin mkdir ..\bin
if not exist build mkdir build
rem An open Godot editor locks the DLL: move it aside first (renaming works).
if exist ..\bin\vg_native.windows.x86_64.dll move /y ..\bin\vg_native.windows.x86_64.dll build\old_%RANDOM%.dll >nul
cl /nologo /O2 /fp:precise /EHsc /std:c++17 /LD /MD src\vg_native.cpp /Fobuild\ /Fe..\bin\vg_native.windows.x86_64.dll /link /NOLOGO /IMPLIB:build\vg_native.lib
exit /b %ERRORLEVEL%
