@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0DownloadStudio_Patcher.ps1" -Unpatch %*
