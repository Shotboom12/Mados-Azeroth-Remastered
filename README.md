This is a modification of Saty's WoTLK decompile.

## December 7, 2026 source update

The current branch combines Madominator's December 7 source drop with the **PLUIE3** rain-lighting fix. Get the current source from **Code → Download ZIP**, or clone the repository and build the client. The downloadable player ZIP below is the November 24 build. See [source provenance and build exclusions](NOTICE.md#december-7-2026-source-update).

### What's new

- **DLSS.** Supports DLAA, Quality, Balanced, Performance, and Ultra Performance. Objects, characters, and wind-blown grass now supply motion data to DLSS, fixing the grass trails seen in the previous build. The DLSS path also uses a transparency mask.
- **Automatic texture sharpness.** The renderer adjusts texture LOD bias every frame in native, FSR, and DLSS modes. Upscaler and quality changes take effect without restarting.
- **Lower GPU frame time.** Native rendering took about 1 ms less GPU time per frame in the Goldshire benchmark below.
- **Threaded draw recording.** Draw recording moves back to the second thread when DLSS or FSR is active.
- **Simpler Waystone HD panel.** Open it with `/hd` or the gear button. It has Graphics, World, and Display pages, Low / Medium / High / Ultra presets, and a time-of-day slider. Use `/hd en` for English or `/hd fr` for French.
- **Graphics settings fixes.** Low and Medium grass settings now stick. Obsolete DirectX 9 options that had no effect under Vulkan have been removed.
- **PLUIE3 rain lighting.** Heavy rain has a brightness floor based on local clear-weather lighting at the same time of day. The saved setting `hdPluieLumiere` defaults to `60`. Use `/console hdPluieLumiere 0` to restore the original rain lighting.

### Performance compared with November 24

Goldshire on an RTX 3080 Ti at 3311 × 1386. Both builds were tested in the same session with the same settings. Results are averages across 00:00, 06:00, 12:00, and 18:00 in-game.

| Metric | November 24 | December 7 |
| --- | ---: | ---: |
| Native FPS | 90.1 | 98.3 (+9%) |
| Native GPU time per frame | 11.05 ms | 10.01 ms |
| DLSS Quality FPS | 101.3 | 97.6 |
| DLSS Quality GPU time per frame | 8.11 ms | 7.49 ms |
| DLSS Quality main-thread CPU time | 9.85 ms | 10.13 ms |

DLSS Quality reduced GPU time per frame, while FPS dipped slightly in this CPU-limited scene.

## Install the November 24 player build

1. Download the player ZIP from this repository's [latest release](../../releases/latest). The November 24, 2026 package is named `Azeroth.Remastered-2026-11-24-BRUME1-English-v1.0.4.zip`.
2. Extract the whole ZIP, open the extracted package folder, then double-click `Installer.bat`. Read the included `README.txt` first. The v1.0.4 community update includes an English guide and English in-game HD settings panel.
3. If prompted, select your 3.3.5a client folder (the one containing the `Data` folder).
4. Launch the game with the **Azeroth Remastered** desktop shortcut.

You need a complete WoW 3.3.5a (12340) client, Windows 10 or 11 (64-bit), and a Vulkan-compatible graphics card with an up-to-date driver. The installer does not remove the original game; `Wow.exe` remains untouched.

## November 24, 2026 player package

The supplied BRUME1 package includes the Vulkan HD renderer, Lumenveil lighting and fog, For Ever colours, AMD FSR 3.1, and NVIDIA DLSS. The package guide says upscaling and frame generation start off. DLSS requires a compatible NVIDIA RTX card; FSR also supports AMD and Intel cards. See the included guide for details.

The v1.0.4 English community update translates the November 24 WaystoneHD panel, tooltips and messages. Madominator's renderer binaries, assets, presets and third-party license notices are preserved. Lua 5.1 syntax and mock API checks pass; in-game layout remains unverified. No game was installed or launched during publication.

Already using BRUME1? Download `WaystoneHD-English-v1.0.4.zip` from the latest release for the small addon-only update. Close the game normally, back up `Interface/AddOns/WaystoneHD`, and extract into your client folder. See [English update instructions](docs/ENGLISH-UPDATE-v1.0.4.txt) for details and rollback.

## Source build requirements

- Windows 10 or 11
- Visual Studio 2022 with the **Desktop development with C++** workload (MSVC v143 and a Windows SDK)
- CMake 3.10 or newer (the version included with Visual Studio works)
- For Win32 builds only: [NASM](https://www.nasm.us/), on `PATH` or passed as `-DNASM_EXECUTABLE=<path>`, and `DivxDecoder.dll` from your 3.3.5a client copied to `ThirdParty/DivxDecoder/` (the build copies it next to the executables; x64 builds use their own decoder)
- A World of Warcraft **3.3.5a (12340)** client. No game data is included in this repository.

## Special thanks

Saty's work and contributions from:

- [binana](https://github.com/thunderbrewhq/binana)
- [thunderbrew](https://github.com/thunderbrewhq/thunderbrew)
- [whoa](https://github.com/whoahq/whoa)
- TOMRUS, for the initial IDB
- Everyone who has reported bugs so far
- The WoW modding community

