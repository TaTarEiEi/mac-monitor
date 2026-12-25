@echo off
title MacMonitor Cross-Platform (Beta v0.9)
cd /d "%~dp0"

where python >nul 2>nul
if %errorlevel% neq 0 (
    echo [Error] Python 3 is not installed. Please install Python from https://www.python.org/downloads/
    pause
    exit /b 1
)

python -c "import psutil" >nul 2>nul
if %errorlevel% neq 0 (
    echo Installing required package (psutil)...
    pip install -r requirements.txt
)

echo Starting MacMonitor Dashboard at http://127.0.0.1:8765 ...
python monitor.py
pause
