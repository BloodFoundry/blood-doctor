#!/usr/bin/env bash
# One Linux entry point. Invoking the menu never grants install permission.
set -uo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")" || exit 1
root=$(pwd -P)
version=0.0.28
archive="blood-$version-linux-x86_64.tar.gz"
expected=6722f48ec0407017595c0539682077132385607710f1657e3766884a6483365b
installer_hash=29e42b571c5a519500dd65a94a285d20ade25f9a953f78c935f139309b526251
sums_hash=4aeba791cf32f29ca111e3b9774d04d0cbb91a7f79244fd4e271384c8a890150
cli_hash=79b3571d6d27843a165434eb056d0c4488da49a3c2a09539b111ec9a3d636769
prefix="$HOME/.blood"
saved_offline=${BLOOD_OFFLINE-}
saved_toolchain=${BLOOD_TOOLCHAIN-}
export BLOOD_OFFLINE=1 BLOOD_TOOLCHAIN=local
fail() { printf '[STOP] %s\n' "$*" >&2; return 1; }
digest() {
    local line
    line=$(sha256sum < "$1") || return 1
    [[ ${line%% *} == "$2" ]] || fail "Unexpected SHA-256 for $1. Please re-download the release."
}
check_archive() {
    digest "$1/install.sh" "$installer_hash" &&
    digest "$1/SHA256SUMS.txt" "$sums_hash" &&
    digest "$1/$archive" "$expected"
}
install_blood() (
    set -e
    local source="$root/offline"
    if [[ ! -f "$source/$archive" && ! -f "$source/install.sh" ]]; then
        source=$(mktemp -d)
        trap 'rm -rf -- "$source"' EXIT
        local url="https://github.com/anomalyco/blood/releases/download/v$version"
        curl -q --proto '=https' --proto-redir '=https' -fsSL --retry 2 -o "$source/install.sh" "https://raw.githubusercontent.com/anomalyco/blood/v$version/tools/install/install.sh" || exit 1
        for asset in SHA256SUMS.txt "$archive"; do
            curl -q --proto '=https' --proto-redir '=https' -fsSL --retry 2 -o "$source/$asset" "$url/$asset" || exit 1
        done
    fi
    check_archive "$source" || exit 1
    sh "$source/install.sh" --version "$version" --root "$prefix" --archive "$source/$archive" --checksums "$source/SHA256SUMS.txt" || exit 1
    "$prefix/bin/blood" --version || exit 1
)
find_clang() {
    local candidate banner n
    local -a paths=("${BLOOD_CC:-}" clang)
    for ((n=26;n>=16;--n)); do paths+=("/usr/lib/llvm-$n/bin/clang" "clang-$n"); done
    for candidate in "${paths[@]}"; do
        [[ -n "$candidate" ]] || continue
        candidate=$(type -P -- "$candidate") || continue
        banner=$("$candidate" --version 2>/dev/null) || continue
        if [[ $banner =~ clang[[:space:]]version[[:space:]]([0-9]+)\. ]] && (( BASH_REMATCH[1] >= 16 )); then
            printf '%s\n' "$candidate"
            return 0
        fi
    done
    return 1
}
check_linker() (
    local tmp
    tmp=$(mktemp -d) || exit 1
    trap 'rm -rf -- "$tmp"' EXIT
    printf 'int main(void){return 0;}\n' | "$1" -x c - -o "$tmp/link" 2>"$tmp/err" || { cat "$tmp/err" >&2; exit 1; }
)
discover() {
    local banner util
    conflict=''
    missing=()
    system=()
    compiler=$(type -P blood || :)
    if [[ -z "$compiler" && -x "$prefix/bin/blood" ]]; then compiler="$prefix/bin/blood"; fi
    if [[ -n "$compiler" ]]; then
        if ! banner=$("$compiler" --version 2>/dev/null) || [[ "$banner" != "blood "* ]]; then
            conflict="BD-1001  Cannot identify $compiler. Check blood --version."
        elif [[ "${banner} " != "blood $version "* ]]; then
            conflict="BD-1007  Select Blood $version first. Leaving $compiler unchanged."
        fi
    else
        missing+=("BD-1001  Blood $version under ~/.blood, with PATH setup in ~/.profile and ~/.bashrc")
        if [[ ! -f "offline/$archive" ]] && ! type -P curl >/dev/null; then system+=(curl); fi
        for util in tar gzip sha256sum; do
            if ! type -P "$util" >/dev/null; then
                if [[ "$util" == sha256sum ]]; then system+=(coreutils); else system+=("$util"); fi
            fi
        done
    fi
    cc=$(find_clang || :)
    need_clang=0
    need_link=0
    if [[ -z "$cc" ]]; then
        need_clang=1
        missing+=('BD-1002  Clang 16 or later')
        if ! type -P ld >/dev/null || ! type -P gcc >/dev/null || [[ ! -f /usr/include/stdlib.h ]]; then need_link=1; fi
    elif [[ ${1:-} != quick ]] && ! check_linker "$cc"; then
        need_link=1
    fi
    if ((need_link)); then missing+=('BD-1008  C runtime development files and native linker'); fi
    if ((${#system[@]})); then missing+=("System utilities: ${system[*]}"); fi
}
install_system() {
    local -a elevate=() pkgs=("${system[@]}")
    local candidate name n
    if ((EUID != 0)); then
        type -P sudo >/dev/null || { fail 'sudo is required to install system packages.'; return 1; }
        elevate=(sudo)
    fi
    if type -P apt-get >/dev/null; then
        "${elevate[@]}" apt-get update || return 1
        if ((need_clang)); then
            name=''
            for ((n=26;n>=16;--n)); do
                candidate=$(LC_ALL=C apt-cache policy "clang-$n" 2>/dev/null | awk '/Candidate:/ {print $2}') || continue
                if [[ -n "$candidate" && "$candidate" != '(none)' ]]; then name="clang-$n"; break; fi
            done
            [[ -n "$name" ]] || { fail 'No Clang 16+ in the enabled APT repositories. Supply a supported LLVM repository and retry.'; return 1; }
            pkgs+=("$name")
        fi
        if ((need_link)); then pkgs+=(build-essential); fi
        "${elevate[@]}" apt-get install --no-remove -y "${pkgs[@]}"
    elif type -P dnf >/dev/null; then
        if ((need_clang)); then pkgs+=(clang); fi
        if ((need_link)); then pkgs+=(gcc glibc-devel binutils); fi
        "${elevate[@]}" dnf install -y "${pkgs[@]}"
    else
        fail 'Automatic system package installation requires APT or DNF. Install the listed tools with your distribution package manager, then retry.'
    fi
}
configure_path() {
    local file
    for file in "$HOME/.profile" "$HOME/.bashrc"; do
        if [[ -L "$file" || ( -e "$file" && ! -f "$file" ) ]]; then
            printf 'Skipping %s. For this shell use export PATH="$HOME/.blood/bin:$PATH"\n' "$file"
            continue
        fi
        if ! grep -Fq '# BloodFoundry Blood PATH' "$file" 2>/dev/null; then
            printf '\n%s\n%s\n' '# BloodFoundry Blood PATH' 'case ":$PATH:" in *":$HOME/.blood/bin:"*) ;; *) export PATH="$HOME/.blood/bin:$PATH" ;; esac' >>"$file" || return 1
        fi
    done
}
use_tools() {
    if [[ -n "$compiler" ]]; then export PATH="${compiler%/*}:$PATH"; fi
    if [[ -n "$cc" ]]; then export BLOOD_CC="$cc"; fi
}
choose_doctor() {
    doctor="$root/out/blood-doctor"
    if [[ ! -x "$doctor" ]]; then
        doctor="$root/offline/blood-doctor"
        [[ -x "$doctor" ]] || { fail 'Choose option 1 to build Blood Doctor first.'; return 1; }
        digest "$doctor" "$cli_hash" || return 1
    fi
}
build_doctor() {
    mkdir -p out || return 1
    "$compiler" check && "$compiler" test && "$compiler" build --offline -o "$root/out/blood-doctor" &&
        "$root/out/blood-doctor" check --smoke || { fail 'Build or native verification failed. Review the first error above.'; return 1; }
    printf 'Ready. Blood %s and Blood Doctor are working.\n' "$version"
}
show_health() {
    discover quick || return 1
    if [[ -n "$conflict" ]]; then printf '  %s\n' "$conflict"; fi
    if ((${#missing[@]})); then
        printf '  Setup needed. Select 1 to review repairs.\n'
        printf '    %s\n' "${missing[@]}"
    elif [[ -z "$conflict" ]]; then
        printf '  Found Blood and Clang. Select 3 to verify a native build.\n'
    fi
}
developer_shell() (
    if [[ -n "$saved_offline" ]]; then export BLOOD_OFFLINE="$saved_offline"; else unset BLOOD_OFFLINE; fi
    if [[ -n "$saved_toolchain" ]]; then export BLOOD_TOOLCHAIN="$saved_toolchain"; else unset BLOOD_TOOLCHAIN; fi
    printf 'Blood %s developer shell. Type exit to return.\n' "$version"
    printf 'Try blood --version, blood check or blood test.\n'
    export PS1='[Blood] \w \$ '
    exec bash --noprofile --norc
)
action() {
    local mode=$1 answer report repaired=0
    case "$mode" in
        versions|report) discover quick || return 1 ;;
        *) discover || return 1 ;;
    esac
    case "$mode" in
        versions)
            use_tools
            printf 'Project  %s\nBlood    %s\nClang    %s\n' "$root" "${compiler:-missing}" "${cc:-missing}"
            if [[ -n "$compiler" ]]; then "$compiler" --version; fi
            if [[ -n "$cc" ]]; then "$cc" --version; fi
            return 0 ;;
        report)
            use_tools
            choose_doctor || return 1
            mkdir -p reports || return 1
            report=$(mktemp "reports/doctor-$(date +%Y%m%d-%H%M%S)-XXXXXX.report.json") || return 1
            "$doctor" check --smoke --json >"$report"; local rc=$?
            if ((rc > 1)) || [[ ! -s "$report" ]]; then rm -f -- "$report"; return 1; fi
            printf 'Saved %s/%s. Review paths before sharing.\n' "$root" "$report"
            if ((rc)); then
                printf 'Native verification failed or was skipped. See the report for the diagnostic code.\n' >&2
            else
                printf 'Native build and run   PASS\n'
            fi
            return "$rc" ;;
    esac
    if [[ -n "$conflict" ]]; then fail "$conflict"; return 1; fi
    if ((${#missing[@]})); then
        printf 'Blood Doctor needs the following items to finish setup:\n'
        printf '  - %s\n' "${missing[@]}"
        if ((need_clang || need_link || ${#system[@]})); then
            printf 'System packages use APT or DNF, require network access and may ask for sudo.\n'
        else
            printf 'No system packages or administrator rights required.\n'
        fi
        if [[ -z "$compiler" ]]; then
            if [[ -f "offline/$archive" ]]; then printf 'Blood source: bundled archive.\n'
            else printf 'Blood source: pinned upstream download.\n'; fi
        fi
        printf 'Would you like to install them now? [Y/N] '
        IFS= read -r answer || answer=''
        case "${answer,,}" in y|yes) ;; *) echo 'Cancelled. No packages were installed.'; return 2 ;; esac
        if ((need_clang || need_link || ${#system[@]})); then
            install_system || { fail 'Dependency install stopped. Review the output and retry option 1.'; return 1; }
        fi
        if [[ -z "$compiler" ]]; then
            install_blood || { fail 'Could not install Blood.'; return 1; }
            configure_path || return 1
        fi
        hash -r
        discover || return 1
        if ((${#missing[@]})); then fail "Still missing after install: ${missing[*]}. Stopping after one attempt."; return 1; fi
        if [[ -n "$conflict" ]]; then fail "$conflict"; return 1; fi
        repaired=1
    fi
    use_tools
    if [[ "$mode" == install || "$mode" == build || "$repaired" == 1 || ( ! -x out/blood-doctor && ! -x offline/blood-doctor ) ]]; then
        build_doctor || return 1
    else
        choose_doctor || return 1
        if [[ "$mode" == smoke || "$mode" == shell ]]; then
            "$doctor" check --smoke || return 1
        else
            "$doctor" check || return 1
        fi
    fi
    if [[ "$mode" == shell ]]; then developer_shell; else return 0; fi
}
if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]] || ! getconf GNU_LIBC_VERSION >/dev/null 2>&1; then
    fail 'This release requires x86-64 Linux with glibc.'; exit 1
fi
case "${1:-menu}" in
    install|check|smoke|build|versions|report|shell) action "$1"; exit $? ;;
    verify) check_archive "$root/offline" && digest "$root/offline/blood-doctor" "$cli_hash"; exit $? ;;
    menu) ;;
    *) printf 'Usage: bash Blood-Doctor.sh [install|check|smoke|build|report|versions|shell|verify]\n'; exit 2 ;;
esac
while :; do
    if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
        printf '\n\033[36m  BLOODFOUNDRY    /    BLOOD DOCTOR  0.3.1\033[0m\n'
    else
        printf '\n  BLOODFOUNDRY    /    BLOOD DOCTOR  0.3.1\n'
    fi
    cat <<'MENU'
  -------------------------------------------------
  Linux x64                           Blood 0.0.28
MENU
    show_health
    cat <<'MENU'

   [1]  Install or repair Blood and build Doctor
   [2]  Check the toolchain
   [3]  Compile and run a test program
   [4]  Run unit tests and rebuild Blood Doctor
   [5]  Save a full JSON report with a native test
   [6]  Show versions and paths
   [7]  Show the project folder
   [8]  Open a verified Blood developer shell
   [0]  Exit

MENU
    printf '  Select a number [0-8]  '
    IFS= read -r key || exit 0
    case "$key" in
        1) (action install) ;; 2) (action check) ;; 3) (action smoke) ;;
        4) (action build) ;; 5) (action report) ;; 6) (action versions) ;;
        7) printf '%s\n' "$root" ;; 8) (action shell) ;; 0) exit 0 ;;
        *) printf 'Choose 0 through 8.\n' ;;
    esac
done
