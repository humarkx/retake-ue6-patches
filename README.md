# Retake UE6 source patches

These patches produce an independently maintained modified build of Unreal Engine for Retake. Unreal Engine code and these modifications are governed by the accompanying [Unreal Engine EULA](LICENSE.txt). Start with Epic's [public Unreal Engine source repository](https://github.com/UnrealEngine/UnrealEngine).

## What this reproduces

The [manifest](manifest.json) lists **16 ordered patches across 47 source files**. Applying them to [Epic’s ue6-main commit d7c63d59c8](https://github.com/UnrealEngine/UnrealEngine/commit/d7c63d59c809d85498ead986cbb6af862c734c7e) produces Git tree `fef4a585c2015284e7cba3356097f6fbc81575d6`.

This release adds [RHI-001](patches/RHI-001.patch). It waits until the render graph has enqueued a GPU message copy before polling the readback. This prevents a race with D3D12 fence updates and keeps stale messages from being delivered twice.

A full Retake build also needs the project, its plugins and a separate lobby-schema fix from the integration checkout. For Rider debugging, install JetBrains’ bundled RiderLink once at engine level. The EOS vendor archive comes from Epic.

## Install on an existing public ue6-main checkout

Use a clean source checkout, Git for Windows, PowerShell and a short path such as `D:\UE6`. Close the editor and finish any builds first. Run these commands from a directory outside the engine. Replace the engine path with your checkout root.

```powershell
git clone https://github.com/humarkx/retake-ue6-patches.git
.\retake-ue6-patches\Install.ps1 -EnginePath 'D:\UE6'
```

If you already cloned this package, update its `main` branch with `git -C .\retake-ue6-patches pull --ff-only` and run the installer. Add `-CheckOnly` to preview the installation.

The script checks the live public `ue6-main` tip and accepts that commit or a descendant. It leaves your branch and HEAD in place. If a clean stock `ue6-main` is behind, update it with `git -C D:\UE6 pull --ff-only origin ue6-main` and retry. For a custom branch, review your local commits before rebasing.

The installer verifies SHA-256 hashes and dependencies, applies the series in a temporary Git index, then reverses it to check the original tree. It checks the combined diff against your checkout before staging the verified result. Review with `git -C D:\UE6 diff --cached --stat`. Save the patches on your own branch before making other changes. A rerun recognizes a complete staged or committed series. If Git reports a conflict, partial installation or possible upstream replacement, review that patch against Epic's revision before proceeding.

The manifest's exact tree hashes apply only at the reference commit. On a newer revision the installer checks the forward and reverse results against your source. Review and test that combination before release.

If you installed the [previous 15-patch release](https://github.com/humarkx/retake-ue6-patches/tree/ue6-main-d24b059802), save your work on its own branch first. Run the new installer on a clean, current Epic checkout to apply the complete series once.

## Install dependencies and the pinned EOS SDK

1. Run `.\Setup.bat` from your engine root and let it finish.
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
