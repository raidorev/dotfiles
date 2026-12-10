{ __findFile, ... }:
{
  den.aspects.forms-designer = {
    includes = [ <windows-vm> ];

    # Builds the worktree (\\tsclient\dev = ~/dev) and opens the designer.
    # Build output stays on the guest's disk: MSBuild over a network share crawls.
    # SignManifests/GenerateManifests are ClickOnce-publish only and need the
    # Authenticode cert, so they're off. Build errors keep the console open.
    homeManager.windowsVm.apps.forms-designer = {
      name = "Forms Designer";
      script = ''
        set PROJ=\\tsclient\dev\plumsail\forms\designer\Designer\Designer.csproj
        set OUT=C:\build\designer
        for /f "usebackq delims=" %%i in (`"%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -find MSBuild\**\Bin\MSBuild.exe`) do set MSBUILD=%%i
        "%MSBUILD%" "%PROJ%" -restore -m -v:minimal -p:Configuration=Debug -p:BaseIntermediateOutputPath=%OUT%\obj\ -p:OutputPath=%OUT%\bin\ -p:AppendTargetFrameworkToOutputPath=false -p:SignManifests=false -p:GenerateManifests=false || (pause & exit /b 1)
        start "" "%OUT%\bin\SPDesigner.exe"
      '';
    };
  };
}
