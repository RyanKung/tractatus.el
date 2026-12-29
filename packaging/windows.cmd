@echo off
rem SPDX-License-Identifier: GPL-3.0-or-later
rem Resolve the bundle from this launcher, even when the caller is elsewhere.
setlocal EnableExtensions DisableDelayedExpansion
set "bundle=%~dp0"
if /i "%~1"=="--batch" goto batch

rem Use the windowed launcher for a normal double-click.
"%bundle%runtime\bin\runemacs.exe" -Q --no-splash -l "%bundle%start.el"
exit /b %errorlevel%

:batch
rem Run the same bootstrap in the console and propagate the smoke test result.
if /i not "%~2"=="-l" exit /b 2
if "%~3"=="" exit /b 2
"%bundle%runtime\bin\emacs.exe" -Q --no-splash --batch -l "%bundle%start.el" -l "%~f3"
exit /b %errorlevel%
