@echo off
rem Builds a CurseForge/Wago zip into releases\<Addon>\<version>\.
rem Steps: 1) bump "## Version:" in <Addon>\<Addon>.toc
rem        2) add a "## <version>" section to changelogs\<Addon>.md
rem        3) release.bat <Addon>; upload the zip (game version: WoW Forever); commit; git tag <Addon>-v<version>
setlocal EnableDelayedExpansion
cd /d "%~dp0"
if "%~1"=="" ( echo Usage: release.bat AddonName & exit /b 1 )
set "NAME=%~1"
for /f "tokens=3" %%v in ('findstr /b /c:"## Version:" "%NAME%\%NAME%.toc"') do set "VERSION=%%v"
if "%VERSION%"=="" ( echo Could not read version from the .toc & exit /b 1 )
set "OUT=releases\%NAME%\%VERSION%"
if exist "%OUT%" ( echo %OUT% already exists. Released versions are never overwritten. & exit /b 1 )
set "CL=changelogs\%NAME%.md"
findstr /b /c:"## %VERSION%" "%CL%" >nul || ( echo %CL% has no "## %VERSION%" section. & exit /b 1 )

call "%~dp0test.bat" %NAME% || ( echo Tests failed - not releasing. & exit /b 1 )

for /f %%i in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss"') do set "BUILD=%%i"
for /f %%i in ('git rev-parse --short HEAD 2^>nul') do set "COMMIT=%%i"
set "STAGE=%TEMP%\%NAME%-release-%BUILD%"
mkdir "%STAGE%\%NAME%" || exit /b 1
robocopy "%NAME%" "%STAGE%\%NAME%" /MIR /NFL /NDL /NJH /NJS /NP
if !errorlevel! geq 8 ( echo Copy failed & exit /b 1 )
if exist LICENSE copy /Y LICENSE "%STAGE%\%NAME%\LICENSE" >nul
> "%STAGE%\%NAME%\Build.lua" echo local _, ns = ...; ns.build = "%BUILD%"

mkdir "%OUT%"
rem Windows' own bsdtar: Git's GNU tar ignores -a and writes a tar named .zip
"%SystemRoot%\System32\tar.exe" -a -c -f "%OUT%\%NAME%-%VERSION%.zip" -C "%STAGE%" %NAME% || exit /b 1

powershell -NoProfile -Command "$o=@(); $in=$false; foreach($l in Get-Content -Encoding UTF8 '%CL%'){ if($l -match '^## '){ $in=($l -eq '## %VERSION%') }; if($in){$o+=$l} }; $o | Set-Content -Encoding utf8 '%OUT%\CHANGELOG.md'"
> "%OUT%\manifest.txt" (
    echo version: %VERSION%
    echo build:   %BUILD%
    echo commit:  %COMMIT%
    echo.
    pushd "%STAGE%" && forfiles /s /c "cmd /c echo @relpath" & popd
)
rmdir /s /q "%STAGE%"
echo Released %NAME% v%VERSION% -^> %OUT%\%NAME%-%VERSION%.zip
exit /b 0
