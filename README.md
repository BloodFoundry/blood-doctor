# Blood Doctor

A Windows-first command-line diagnostic for [Blood](https://github.com/anomalyco/blood) built by BloodFoundry. This is an independent project. Version 0.1.0 is a preview targeting Blood 0.0.28.

## Windows 10 and 11 on x64

1. Extract the complete kit to a writable local folder. The source checkout works too, with internet access.
2. Review the setup files. Double-click **Blood-Doctor.bat**, press **1**, then **Y** from the extracted folder as your normal Windows user. If your device restricts scripts, follow its policy. For a downloaded ZIP, Windows may require reviewing and unblocking the trusted ZIP in its Properties before extracting it.
3. Use the menu, or open a new terminal in the project folder to run the CLI directly.

| Key | Action |
| --- | --- |
| 1 | Install Blood 0.0.28 for this user and build Blood Doctor |
| 2 | Check the toolchain |
| 3 | Compile and run an isolated test program |
| 4 | Test and rebuild Doctor without installing anything |
| 5 | Save a timestamped JSON report in the reports folder |
| 6 | Show tool versions and executable paths |
| 7 | Open the project folder in Explorer |
| 0 | Exit |

The standalone .bat distribution extracts its embedded source on option 1 to `%LOCALAPPDATA%\BloodFoundry\blood-doctor-0.1.0` and fetches the pinned official compiler if needed. Keep the launcher to reopen the menu. The repository and offline ZIP use their own folder instead. The offline ZIP also includes the compiler and a preview of the CLI. `Setup.cmd` is a direct installation shortcut for source checkouts and offline kits.

```powershell
blood --version
.\out\blood-doctor.exe check --smoke
.\out\blood-doctor.exe check --json
```

Setup verifies the release files, runs Anomaly's per-user installer, checks and tests the source, builds the CLI, and runs its isolated compile-and-run check. The installer adds the compiler's bin folder under `%LOCALAPPDATA%\Programs\Blood` to the user PATH. An existing 0.0.28 on PATH is reused. A conflicting compiler causes setup to stop before replacing it. The Doctor executable stays in the project. The setup script does not install system-wide dependencies, edit GitHub, or send diagnostic reports anywhere.

The offline kit contains an unsigned cross-built preview in `offline\blood-doctor.exe` for running even when a native build is impossible. For example, run `.\offline\blood-doctor.exe check` in a fresh terminal if setup stops after installing Blood. The CLI runs discovered compiler binaries with `--version` and may run Visual Studio's vswhere. Use a trusted PATH. Run `.\Setup.ps1 -VerifyOnly` to check kit hashes without installing.

### If the build fails

- **Clang / lld-link** — install [LLVM for Windows](https://github.com/llvm/llvm-project/releases) with Clang 16+ and lld-link. For a custom installation, put both on PATH or set BLOOD_CC to the full path to clang.exe.
- **MSVC / SDK** — use [Visual Studio Build Tools](https://visualstudio.microsoft.com/visual-cpp-build-tools/) with Desktop development with C++, MSVC x64 tools, and a Windows 10 or 11 SDK. Try the x64 Native Tools prompt. Re-run setup after installing prerequisites.
- **wasm-ld** — optional for WebAssembly. Absence alone does not fail native checks.
- Follow the [pinned upstream Windows guide](https://github.com/anomalyco/blood/blob/v0.0.28/docs/windows-bootstrap.md) for nonstandard environments. Native Windows support is experimental.

## What it measures

`check` reports Blood and Clang versions and looks for the Wasm linker. Windows builds also look for lld-link, matching x64 SDK import libraries and MSVC runtime libraries. Discovery considers PATH, BLOOD_CC, common LLVM and Scoop directories, and Visual Studio (VSINSTALLDIR or vswhere). A library detection warning can reflect a custom installation. It is not proof that linking fails.

`--smoke` asks the discovered Blood compiler to build a tiny, dependency-free program offline in a fresh temporary directory. It runs the result and checks its output, with a 120-second build budget, a 10-second run budget and best-effort cleanup. Blood can populate its usual compiler cache. The check never builds the caller's project.

`--json` prints a single object with version, platform, passed, warnings, failed and checks. Reports include local paths. Review them before posting to a public issue. Exit codes are 0 for no failures, 1 for failed checks and 2 for invalid arguments. The CLI does not perform repairs.

## Development

```powershell
blood check
blood lint
blood test
blood build --offline -o blood-doctor.exe
.\blood-doctor.exe check --smoke --json
```

On Linux use `blood build --offline -o blood-doctor` and `./blood-doctor check --smoke`. Linux checks skip Windows-specific probes. See main.blood for the CLI and report schema, probes.blood for process handling and windows.blood for platform discovery. Tests include simulated SDK layouts.

## Distribution

The source is MIT licensed. The offline folder is excluded from Git. It contains the unmodified official [0.0.28 archive and checksums](https://github.com/anomalyco/blood/releases/tag/v0.0.28), the [upstream installer](https://github.com/anomalyco/blood/blob/v0.0.28/tools/install/install.ps1) and its notices. The preview uses Blood's x86_64-pc-windows-msvc IR, Clang 19, LLD and MinGW-w64 runtime libraries. The regular Windows build uses the upstream MSVC toolchain. The preview was cross-compiled and inspected on Linux. Validate the native build on Windows before relying on this release.
