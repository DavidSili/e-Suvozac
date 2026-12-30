@echo off
setlocal
cd /d "%~dp0.."
set PYTHONUTF8=1
".tools\trainer\Scripts\python.exe" tool\replay.py %*
pause
