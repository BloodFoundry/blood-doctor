# Blood Doctor

Install [Blood 0.0.28](https://github.com/anomalyco/blood/releases/tag/v0.0.28), diagnose missing build tools, and open a developer shell on Windows or Linux. Built by [BloodFoundry](https://github.com/BloodFoundry) in Blood, PowerShell and Bash.

## Downloads

**v0.3.1** · [Release notes](https://github.com/BloodFoundry/blood-doctor/releases/tag/v0.3.1) · [SHA-256 checksums](https://github.com/BloodFoundry/blood-doctor/releases/download/v0.3.1/Blood-Doctor-0.3.1-SHA256SUMS.txt) · [Older releases](https://github.com/BloodFoundry/blood-doctor/releases)

| Platform | Complete download | After extracting |
| --- | --- | --- |
| Windows 10 or 11 x64 | **[Windows ZIP](https://github.com/BloodFoundry/blood-doctor/releases/download/v0.3.1/Blood-Doctor-0.3.1-Windows-x64.zip)** | Double-click `Blood-Doctor.bat` |
| Linux x64 with glibc | **[Linux tar.gz](https://github.com/BloodFoundry/blood-doctor/releases/download/v0.3.1/Blood-Doctor-0.3.1-Linux-x64.tar.gz)** | Run `bash Blood-Doctor.sh` |

Each kit includes the compiler archive, a diagnostic executable, source code and tests. The Windows executable is an unsigned cross-build. Option **1** builds a native copy on your PC.

## First run

1. Extract the whole kit into a new writable folder. Keep older projects and reports in their current folders.
2. Open the launcher. Select **1** to install or repair. Review any missing tools and choose **Y** to install or **N** to cancel.
3. Select **8** for a developer shell. It opens after a successful build and test run. Type `exit` to return.

![Blood Doctor Windows menu preview with the BloodFoundry header, status indicators and numbered shortcuts](.github/launcher.png)

## Reference

<details>
<summary><strong>Menu shortcuts and developer shell</strong></summary>

| Key | Action |
| --- | --- |
| 1 | Install or repair the toolchain and build Doctor |
| 2 | Inspect installed tools and paths |
| 3 | Compile and run an isolated native test |
| 4 | Run unit tests and rebuild |
| 5 | Run a fresh native test and save a timestamped JSON report under `reports/` |
| 6 | Show tool versions and paths |
| 7 | Open the project folder on Windows or print its path on Linux |
| 8 | Verify compilation, then open a configured PowerShell or Bash session |
| 0 | Exit |

Options 2–4 and 8 also offer setup if a prerequisite is missing. Options 5–7 never install packages. Reports can include local paths. Review them before sharing. Doctor sends no reports.

Choose **8**. Doctor compiles and runs a small program first. When the prompt opens, try `blood --version`, `blood check` and `blood test`, or change to a different Blood project. Type `exit` to return. Doctor selects Clang with `BLOOD_CC` and prepares the compiler search path. On Windows, the shell also inherits the x64 MSVC and SDK paths in `LIB` and `LIBPATH`. Toolset overrides stay within this session.

</details>

<details>
<summary><strong>Reports, diagnostic codes and fixes</strong></summary>

A quick scan can find every tool even when linking is broken. Choose **3** for a native test or **5** to save the result. The JSON field `native_status` is `NOT_RUN` for a quick scan, `SKIPPED` when the pinned compiler is unavailable, `PASS` after successful execution, or `FAIL` after a failed attempt. A failed full check saves the report and returns a failing status. Each check contains a stable `code` and a suggested `fix` when action is needed.

| Code | What to check |
| --- | --- |
| BD-1001 | Blood missing or unusable. Choose 1 or inspect the executable with 6. |
| BD-1002 | Clang 16 or newer and `BLOOD_CC` |
| BD-1003 | Windows LLVM linker, `lld-link.exe` |
| BD-1004 | MSVC x64 runtime libraries. Choose 1 to load detected paths and test the link. |
| BD-1005 | Matching Windows SDK x64 UM and UCRT libraries |
| BD-1006 | Optional WebAssembly linker |
| BD-1007 | Select Blood 0.0.28 on PATH. Doctor leaves other versions in place. |
| BD-1008 | Native linker and C development libraries |
| BD-1010 | Native build, execution or temporary project problem. Read the accompanying detail. |

</details>

<details>
<summary><strong>Windows requirements and script permissions</strong></summary>

Run as a regular user in Windows PowerShell 5.1 or newer. Doctor checks for the pinned compiler, Clang 16+, lld-link, MSVC runtime libraries and x64 Windows SDK libraries. It looks for a complete matching set, adds its paths to the current process, then links a test program before starting the unit tests. This handles cases where Visual Studio is installed but the linker cannot find msvcrt.lib, vcruntime.lib or legacy_stdio_definitions.lib.

After approval, Doctor can install LLVM via WinGet and add missing components to Visual Studio 2022 or newer. If there is no suitable Visual Studio installation, it requests Visual Studio 2022 Build Tools via WinGet. These packages may need internet, disk space, administrator approval or a restart. Close Visual Studio before modifying it. If Windows asks for a restart, restart and run option 1 again.

The upstream installer puts Blood under `%LOCALAPPDATA%\Programs\Blood` and adds its bin directory to the user PATH. Open a new terminal after installation. Visual Studio and LLVM overrides stay local to Doctor. The batch launcher checks for Windows download marks on required scripts. For marked scripts, it compares SHA-256 hashes with the release and asks before unblocking the listed files. Only approve files from a trusted release. A changed download stops the launch. Explicit Restricted or AllSigned policies are respected. The launcher does not change your saved PowerShell policy. Windows support in Blood 0.x is experimental.

</details>

<details>
<summary><strong>Linux requirements and installation</strong></summary>

Requires x86-64 Linux with Bash, glibc, standard GNU utilities and a CPU supported by the upstream compiler. APT and DNF are supported for system packages. Doctor can request a compatible Clang, native build tools and archive utilities. Other distributions can use an existing Clang 16+ with a working C linker. Only the package manager uses sudo when needed. Run the launcher as your ordinary user.

On a new Blood install, the upstream installer uses `~/.blood`. Doctor adds a guarded PATH entry to regular ~/.profile and ~/.bashrc files, skipping symbolic links. Open a new Bash session or run `export PATH="$HOME/.blood/bin:$PATH"`. Other shells may need an equivalent PATH setting.

</details>

<details>
<summary><strong>Source builds, CLI flags and verification</strong></summary>

The release kits include a pinned compiler archive, upstream installer and checksum manifest. An existing compiler of another version is left in place and must be switched before proceeding. Source checkouts download the pinned upstream files on demand. The launchers verify SHA-256 before using installation files. An accepted system installation can change the machine even if a later step fails.

The bundled CLI in offline/ is for diagnostics before building. The Windows preview is unsigned and cross-compiled using Blood's Windows IR, Clang, LLD and MinGW-w64. Option 1 rebuilds for the host in out/. The Linux executable is built with Blood on x86-64 Linux. BloodFoundry code uses the MIT license. Bundled third-party components retain their own licenses and notices.

To check an extracted kit without installing anything, run `./Setup.ps1 -VerifyOnly` in PowerShell or `bash Blood-Doctor.sh verify` on Linux. Run `./Test-Setup.ps1` in a fresh PowerShell process to test the Windows installer with simulated dependencies.

For a source checkout, use the launcher above or run `blood check`, `blood lint`, and `blood test`. The native CLI accepts `check`, `check --smoke`, `check --json` and `check --smoke --json`. For direct access to the developer shell use `./Setup.ps1 -Action Shell` or `bash Blood-Doctor.sh shell`. Use `out/blood-doctor` on Linux or `out\blood-doctor.exe` on Windows. Direct CLI checks never install software. Exit codes are 0 for success, 1 for failed checks and 2 for invalid arguments.

</details>

[Report a problem](https://github.com/BloodFoundry/blood-doctor/issues/new) · [Run history](https://github.com/BloodFoundry/blood-doctor/actions) · [MIT license](LICENSE)
