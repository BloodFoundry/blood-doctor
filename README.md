# Blood Doctor 0.2.0

BloodFoundry's independent installer and diagnostic tool for [Blood 0.0.28](https://github.com/anomalyco/blood/releases/tag/v0.0.28). The diagnostic CLI is written in Blood. PowerShell and Bash handle setup so you can start without an existing compiler.

## Get started

Download the matching archive from [Releases](https://github.com/BloodFoundry/blood-doctor/releases). Extract it into a **new, writable folder**. Keep the whole folder together. No separate repair download is needed.

| System | Start here |
| --- | --- |
| Windows 10 or 11, x64 | Double-click **Blood-Doctor.bat**. |
| Linux x86-64, glibc | Open a terminal in the extracted folder and run **bash Blood-Doctor.sh**. |

Choose **1**. Doctor checks the machine first and lists the missing components. Answer **Y** to install them, or **N** to cancel. It rechecks the tools, runs the tests, builds the CLI and compiles and runs a small program. If a tool is still missing, Doctor stops with the remaining list. It never loops through repeated installation attempts. The optional WebAssembly linker does not block native builds.

**Upgrading from 0.1.0** — Extract 0.2.0 separately. Run its launcher and press 1. Doctor reuses a matching Blood installation. You can keep your earlier source edits and reports in the old folder.

## Menu

| Key | Action |
| --- | --- |
| 1 | Install or repair the toolchain and build Doctor |
| 2 | Check the toolchain |
| 3 | Compile and run an isolated native test |
| 4 | Run unit tests and rebuild |
| 5 | Save a timestamped JSON report under reports/ |
| 6 | Show tool versions and paths |
| 7 | Open the project folder on Windows or print its path on Linux |
| 0 | Exit |

Options 2–4 also offer setup if a prerequisite is missing. Options 5–7 never install packages. Reports can include local paths. Review them before sharing. Doctor sends no reports.

## Windows

Run as a regular user in Windows PowerShell 5.1 or newer. Doctor checks for the pinned compiler, Clang 16+, lld-link, MSVC runtime libraries and x64 Windows SDK libraries. It looks for a complete matching set, adds its paths to the current process, then links a test program before starting the unit tests. This handles cases where Visual Studio is installed but the linker cannot find msvcrt.lib, vcruntime.lib or legacy_stdio_definitions.lib.

After approval, Doctor can install LLVM via WinGet and add missing components to Visual Studio 2022 or newer. If there is no suitable Visual Studio installation, it requests Visual Studio 2022 Build Tools via WinGet. These packages may need internet, disk space, administrator approval or a restart. Close Visual Studio before modifying it. If Windows asks for a restart, restart and run option 1 again.

The upstream installer puts Blood under `%LOCALAPPDATA%\Programs\Blood` and adds its bin directory to the user PATH. Open a new terminal after installation. Visual Studio and LLVM overrides stay local to Doctor. If Windows restricts downloaded scripts, follow your device's policy and review the files before running them. Windows support in Blood 0.x is experimental.

## Linux

Requires x86-64 Linux with Bash, glibc, standard GNU utilities and a CPU supported by the upstream compiler. APT and DNF are supported for system packages. Doctor can request a compatible Clang, native build tools and archive utilities. Other distributions can use an existing Clang 16+ with a working C linker. Only the package manager uses sudo when needed. Run the launcher as your ordinary user.

On a new Blood install, the upstream installer uses `~/.blood`. Doctor adds a guarded PATH entry to regular ~/.profile and ~/.bashrc files, skipping symbolic links. Open a new Bash session or run `export PATH="$HOME/.blood/bin:$PATH"`. Other shells may need an equivalent PATH setting.

## Distribution and development

The release kits include a pinned compiler archive, upstream installer and checksum manifest. An existing compiler of another version is left in place and must be switched before proceeding. Source checkouts download the pinned upstream files on demand. The launchers verify SHA-256 before using installation files. An accepted system installation can change the machine even if a later step fails.

The bundled CLI in offline/ is for diagnostics before building. The Windows preview is unsigned and cross-compiled using Blood's Windows IR, Clang, LLD and MinGW-w64. Option 1 rebuilds for the host in out/. The Linux executable is built with Blood on x86-64 Linux. BloodFoundry code uses the MIT license. Bundled third-party components retain their own licenses and notices.

To check an extracted kit without installing anything, run `./Setup.ps1 -VerifyOnly` in PowerShell or `bash Blood-Doctor.sh verify` on Linux. Run `./Test-Setup.ps1` in a fresh PowerShell process to test the Windows installer with simulated dependencies.

For a source checkout, use the launcher above or run `blood check`, `blood lint`, and `blood test`. The native CLI accepts `check`, `check --smoke`, and `check --json`. Use `out/blood-doctor` on Linux or `out\blood-doctor.exe` on Windows. Direct CLI checks never install software. Exit codes are 0 for success, 1 for failed checks and 2 for invalid arguments.
