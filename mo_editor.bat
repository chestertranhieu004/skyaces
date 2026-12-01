@echo off
rem Mo project Sky Aces 1917 trong Godot Editor
rem Neu Godot nam o cho khac: dat bien moi truong GODOT=duong\dan\toi\Godot.exe
rem (hoac them Godot vao PATH voi ten godot.exe).
setlocal
if not defined GODOT set "GODOT=D:\Godot\Godot_v4.7.2-stable_win64.exe"
if not exist "%GODOT%" for /f "delims=" %%i in ('where godot 2^>nul') do set "GODOT=%%i"
if not exist "%GODOT%" (
  echo Khong tim thay Godot 4.7. Hay dat bien moi truong GODOT tro toi file Godot .exe
  pause
  exit /b 1
)
start "" "%GODOT%" --path "%~dp0" -e
