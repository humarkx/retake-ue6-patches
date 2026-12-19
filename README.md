# Retake UE6 source patches

These patches produce an independently maintained modified build of Unreal Engine for Retake. Unreal Engine code and these modifications are governed by the accompanying [Unreal Engine EULA](LICENSE.txt). Start with Epic's [public Unreal Engine source repository](https://github.com/UnrealEngine/UnrealEngine).

## What this reproduces

The [manifest](manifest.json) pins Epic's `ue6-main` commit `d24b059802cba6bf25ff7e5d40d4a882c90f2849` and lists 15 ordered patches across 46 source files. The expected patched Git tree is `4a4435b1db498f2aeaa5368982f0af06296252ab`.

The package covers the maintained engine patches. A full Retake build also needs the Retake project and plugins. The local integration checkout carries a separate lobby-schema fix and workstation tooling, including JetBrains' stock RiderLink. Those are outside this patch package. The EOS vendor archive comes from Epic.

## Get and verify the source

Run these commands in PowerShell from a short path such as `D:\src` so generated engine paths fit on Windows. Use Git and the Windows C++ toolchain supported by the pinned engine. [Epic source setup](https://dev.epicgames.com/documentation/en-us/unreal-engine/downloading-source-code-in-unreal-engine)

```powershell
git clone --branch ue6-main-d24b059802 --depth 1 https://github.com/humarkx/retake-ue6-patches.git RetakeUE6Patches
$patchRoot = (Resolve-Path .\RetakeUE6Patches).Path
$manifest = Get-Content -LiteralPath (Join-Path $patchRoot 'manifest.json') -Raw | ConvertFrom-Json

git init UE6-Retake
Set-Location .\UE6-Retake
git config core.longpaths true
git remote add origin $manifest.engineRepository
git fetch --depth 1 origin $manifest.engineBase
if ($LASTEXITCODE) { throw 'Could not fetch the pinned Epic revision' }
git switch --detach FETCH_HEAD
if ($LASTEXITCODE -or (git rev-parse HEAD).Trim() -ne $manifest.engineBase) {
    throw 'The checkout differs from the patch baseline'
}

foreach ($patch in $manifest.patches) {
    $file = Join-Path $patchRoot $patch.file
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $patch.sha256) {
        throw "Patch hash differs for $($patch.id)"
    }
}
foreach ($patch in $manifest.patches) {
    $file = Join-Path $patchRoot $patch.file
    git -c core.safecrlf=false apply --index --whitespace=error-all $file
    if ($LASTEXITCODE) { throw "Patch failed for $($patch.id). Diagnose it before continuing" }
}
if ((git write-tree).Trim() -ne $manifest.patchedSourceTree) {
    throw 'The patched tree differs from the verified source'
}
```

The patches are staged in the engine checkout. The tree check covers the patched source before adding EOS. Use the same tagged patch package for everyone working from this pin.

## Install dependencies and the pinned EOS SDK

1. Run `Setup.bat` from `UE6-Retake` and let it finish.
2. Obtain the PC C SDK archive for **EOS 1.20.0.3-60063259** through Epic. Both the headers and the libraries must match that version. [Epic Developer Portal](https://dev.epicgames.com/portal)
3. If you have the Retake project, register this engine to its `EngineAssociation` and run the project's supported installer and verifier from the project root.

```powershell
python -I Scripts/Build/eos_sdk.py install 'C:\Downloads\EOS-SDK-1.20.0.3.zip'
python -I Scripts/Build/eos_sdk.py verify
```

For a standalone Windows checkout, follow Epic's instructions in `Engine/Source/ThirdParty/EOSSDK/ReadMe.txt` using that same archive. Install the headers, Windows binaries, and import libraries together. The destination for the SDK tree is `Engine/Source/ThirdParty/EOSSDK/SDK`. Keep separate platform headers and libraries if you need their corresponding targets. Verify `eos_version.h` reports `1.20.0.3` and the Windows runtime DLL carries `1.20.0.3-60063259`.

If dependency setup later asks to overwrite the pinned EOS files, decline that overwrite and verify the SDK again.

## Build on Windows

From the engine checkout, generate the solution and build the standalone editor and shader worker.

```powershell
.\GenerateProjectFiles.bat
if ($LASTEXITCODE) { throw 'Project generation failed' }
.\Engine\Build\BatchFiles\Build.bat '-Target=UnrealEditor Win64 Development' '-Target=ShaderCompileWorker Win64 Development -Quiet' -WaitMutex
if ($LASTEXITCODE) { throw 'Editor build failed' }
```

For Retake development, use the project's generated **RetakeEditor Win64 Development** build with **ShaderCompileWorker**. UnrealBuildTool compiles the engine modules required by that project target. Match the project revision and toolchain separately when exact build parity matters.
