@echo off
rem Canterlot site visit: runs the game from this source folder (not the installed game), with its own save folder so
rem your real saves are untouched, and puts you in flight above the foothills facing the site.
rem   Space up, Ctrl down, Shift faster, \ walk/fly, ` console (type "home" to go back to Ponyville).
set ROOT=%~dp0..\..\..
set APPDATA=%LOCALAPPDATA%\canterlot_site_visit
if not exist "%APPDATA%" mkdir "%APPDATA%"
"C:\Tools\Godot\godot.exe" --xr-mode off --path "%ROOT%" -- --new-game --skip-title --weather clear --lab res://tools/town_planner/canterlot/lab_visit.gd %*
