#!/usr/bin/env bash
# sdk-upgrade-diff.sh - find the SDK changes that a consumer codebase meets when it upgrades an SDK.
#
# It knows nothing about any one API. It compares two versions of an SDK's source, finds the changed files your
# code uses (by name, through the members it reads or sets, and through the operations it calls), and writes
# what changed in them, to read before editing. It assumes the APIMatic C# SDK layout: a folder <Name>/ with
# Core/ and Api/, and enums declared as "public static readonly T Name = new(value)" or "new T(value)" (step 8).
#
# Usage:
#   sdk-upgrade-diff.sh --sdk <source> --new <version> --project <consumer-code-dir>...
#                       [--old <version> | --package <package-id>] [--out <dir>] [--src <path-in-sdk>]
#                       [--exclude <path-in-sdk>]... [--api <path-in-sdk>] [--ext cs] [--nuget-feed <url>]
#                       [--limits-regex <regex>] [--comment-regex <regex>]
#
#   --sdk      Where the SDK's source comes from, in one of these forms:
#                a git checkout, or a git URL (cloned into <out>/sdk-src): --old and --new are tags or commits.
#                  A partial clone (--filter=blob:none) works: the files both versions need come in one request.
#                nuget:<PackageId>: the package of each version, from the local NuGet cache or else --nuget-feed.
#                  Its source is the commit its .nuspec names (<repository url commit>, written by SourceLink),
#                  cloned; or else the .cs files the package carries; or else its assembly decompiled with
#                  ilspycmd (dotnet tool install -g ilspycmd), doc comments taken from the package's XML file.
#                  --package defaults to <PackageId>.
#                a folder (not a git checkout) of bundled source: one entry per version, a folder or a .zip,
#                  .tar.gz, .tgz or .nupkg, named <version>, v<version>, or ending in -<version>, _<version>
#                  or .<version>.
#              --sdk can be left out when --old and --new are paths themselves: each a folder or an archive
#              (.zip, .tar.gz, .tgz, .nupkg) of that version's source.
#   --old      The version you upgrade from: a tag or commit, a version (nuget: or a folder), or a path. Or give
#              --package <id>: the version is read from that package's PackageReference or PackageVersion in
#              the project's .csproj and .props files, and in Directory.Packages.props above the project.
#              A tag "v<version>" is tried too.
#   --new      The version you upgrade to, in the same forms.
#   --project  Folder of the code you upgrade. Repeatable: give the test project too.
#   --src      SDK folder to compare. Default: the one folder that has both a Core/ runtime folder and an Api/
#              folder (under src/ when there are several), or else the one src/<Name>/ with a Core/.
#   --exclude  SDK folder to leave out; repeatable. Default when --src is detected: <src>/Core.
#   --api      SDK folder of the operation classes. Default: <src>/Api.
#   --out      Where the files go. Default: ${TMPDIR:-/tmp}/sdk-upgrade-diff-<new>.
#   --nuget-feed  A NuGet v3 flat-container URL. Default: https://api.nuget.org/v3-flatcontainer.
#
# Writes to --out (the summary it prints says what to do with each file):
#   used-files.txt    the changed files your code uses: those whose type it names, those it reaches through a
#                     member it reads or sets (also through a file that did not change), and the operation,
#                     request and response files of each operation it calls. Every line the script adds has its reason on a '#' line above it. Add files it
#                     missed the same way, then run the same command again: your lines are kept, the rest rebuilt.
#   used-diff.txt     the diff of every file in used-files.txt, 3 lines of context, doc-comment-only hunks left out
#   doc-diff.txt      the hunks with a doc-comment change that used-diff.txt does not show, minus hunks whose
#                     only such change is a link
#   removed-used.txt  every member and type your code uses that the new version removes: its declaration and doc
#                     comment at the old tag, where your code uses it, and the members the same file adds
#   limits-used.txt   every hunk in which a validation attribute changed, in the files of used-files.txt
#   limits-other.txt  the other files with such a hunk: your code neither names nor reaches them (their hunks
#                     are in .work/limits.txt)
#   enum-values.txt   every enum in used-files.txt: the values added or dropped since the old tag, and the full list
#                     at the new tag for an enum that is new, that changed, or that is the new type of a member
#                     whose type changed (an unchanged enum your code already used gets one line)
#   no-code-change.txt  files in used-files.txt with no hunk in used-diff.txt (doc comments only, or no change)
#   added.txt         files the new version adds (a renamed file is listed here under its new name)
#   removed.txt       files the new version removes (and renamed files, under their old name)
#
# Runs on Windows, macOS and Linux. Needs bash 3.2 or later (macOS's own is fine), git 2.30 or later, awk and
# sort; to download a package, curl or wget; to open an archive, unzip, a tar that reads zip files (Windows 10+,
# macOS) or python3. On Windows, run it with Git's bash, not WSL's: from PowerShell or cmd, plain `bash` can start WSL, where
# Windows paths do not exist. One launch line that picks the right bash on every OS (the space after "!" keeps
# interactive bash and zsh from reading "!bash" as a history expansion):
#   git -c "alias.sdk-upgrade-diff=! bash '<path>/sdk-upgrade-diff.sh'" sdk-upgrade-diff --sdk ... --new ... --project ...
# Paths may use / or \ on Windows; paths reach awk through the environment, never "awk -v", which eats backslashes.
# Exit codes: 0 done, 2 bad arguments or tools, 3 git failed.
set -euo pipefail

die() { echo "sdk-upgrade-diff: $*" >&2; exit 2; }

sdk= old= new= out= src= api= package= ext=cs feed=https://api.nuget.org/v3-flatcontainer
projects=()
excludes=()
limits_regex='\[(StringLength|MaxLength|MinLength|Range|RegularExpression|Minimum|Maximum)\b'
comment_regex='^[[:space:]]*///'

while [ $# -gt 0 ]; do
  case "$1" in
    --sdk) sdk=${2:?}; shift 2 ;;
    --old) old=${2:?}; shift 2 ;;
    --new) new=${2:?}; shift 2 ;;
    --project) projects+=("${2:?}"); shift 2 ;;
    --package) package=${2:?}; shift 2 ;;
    --out) out=${2:?}; shift 2 ;;
    --src) src=${2:?}; shift 2 ;;
    --api) api=${2:?}; shift 2 ;;
    --exclude) excludes+=("${2:?}"); shift 2 ;;
    --ext) ext=${2:?}; shift 2 ;;
    --limits-regex) limits_regex=${2:?}; shift 2 ;;
    --comment-regex) comment_regex=${2:?}; shift 2 ;;
    --nuget-feed) feed=${2%/}; shift 2 ;;
    -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

# git diff -I (leave out doc-comment-only hunks) needs git 2.30 or later.
gv=$(git --version | awk '{ split($3, v, "."); print v[1] * 1000 + v[2] }')
[ "${gv:-0}" -ge 2030 ] || die "needs git 2.30 or later; found: $(git --version)"

case "$sdk" in nuget:*) [ -n "${sdk#nuget:}" ] || die "--sdk nuget: needs a package id: nuget:<PackageId>"
                        package=${package:-${sdk#nuget:}} ;; esac
[ -n "$new" ] && [ ${#projects[@]} -gt 0 ] || die "--new and --project are required (see --help)"
[ -n "$old" ] || [ -n "$package" ] || die "give --old <version>, or --package <id> to read it from the project (see --help)"
for p in "${projects[@]}"; do [ -d "$p" ] || die "--project is not a folder: $p"; done

# The old version: read it from the package reference when --old is not given: a PackageReference or a
# PackageVersion (central package management) in the project's .csproj and .props files, or in a
# Directory.Packages.props in a folder above a project.
if [ -z "$old" ]; then
  old=$(for p in "${projects[@]}"; do
          find "$p" -type f \( -name '*.csproj' -o -name '*.props' \)
          d=$(cd "$p" && pwd); while [ -n "$d" ] && [ "$d" != / ]; do
            [ -f "$d/Directory.Packages.props" ] && echo "$d/Directory.Packages.props"; d=${d%/*}; done
        done | sort -u | while IFS= read -r f; do
          awk -v pkg="$package" '{ sub(/\r$/, ""); l = tolower($0) }
            index(l, "include=\"" tolower(pkg) "\"") && match($0, /Version="[^"]*"/) { print substr($0, RSTART + 9, RLENGTH - 10) }' "$f"
        done | sort -u)
  [ -n "$old" ] || die "no PackageReference or PackageVersion to $package with a Version in the project's .csproj or .props files; pass --old"
  [ "$(printf '%s\n' "$old" | grep -c .)" = 1 ] || die "the project references more than one version of $package ($(echo $old)); pass --old"
fi
[ "${old#v}" != "${new#v}" ] || die "--old and --new are the same version ($new): when the project already references $new, pass --old <the version you upgrade from>"
[ -n "$sdk" ] || { [ -e "$old" ] && [ -e "$new" ]; } || die "--sdk is required unless --old and --new are both paths (see --help)"

# A name for a version, fit for a tag and a file name: a path's last part without its archive extension.
label() {
  local b=${1//\\//}; b=${b%/}; b=${b##*/}
  case "$b" in *.tar.gz) b=${b%.tar.gz} ;; *.nupkg|*.zip|*.tgz|*.tar) b=${b%.*} ;; esac
  printf '%s' "${b:-sdk}" | tr -c 'A-Za-z0-9._-' '_'
}
out=${out:-${TMPDIR:-/tmp}/sdk-upgrade-diff-$(label "$new")}
mkdir -p "$out"
case "$out" in /*|[A-Za-z]:*) ;; *) out="$(pwd)/$out" ;; esac
work="$out/.work"
rm -rf "$work"; mkdir -p "$work"
srcs="$out/.sources"   # unpacked archives and packages, exported and decompiled source, rebuilt every run

# --- Each version's source. from_version sets R_KIND to "git" (R_REPO, R_REV) or "tree" (R_TREE, a folder);
#     R_ORIGIN to "decompiled" or "source"; and R_PKG to the package folder it came from, if any. ---
gitfail() { echo "sdk-upgrade-diff: $*" >&2; exit 3; }
norm_url() { printf '%s' "$1" | tr 'A-Z' 'a-z' | sed -e 's#/*$##' -e 's#\.git$##'; }
fetched=" "
# Clones a git URL into <out>/sdk-src (a second URL into <out>/sdk-src-2), or fetches into the clone an earlier
# run made, once a run. Sets R_REPO. Returns 1 when git fails.
clone() {
  local url=$1 d
  for d in "$out/sdk-src" "$out/sdk-src-2"; do
    if git -C "$d" rev-parse --git-dir >/dev/null 2>&1; then
      [ "$(norm_url "$(git -C "$d" config --get remote.origin.url || true)")" = "$(norm_url "$url")" ] || continue
      case "$fetched" in *" $d "*) ;; *) git -C "$d" fetch --quiet --tags origin || git -C "$d" fetch --quiet --tags origin || return 1 ;; esac
    else
      # One retry: a dropped connection is common on large clones.
      { rm -rf "$d"; git clone --quiet --no-checkout "$url" "$d"; } || { rm -rf "$d"; git clone --quiet --no-checkout "$url" "$d"; } || return 1
    fi
    fetched="$fetched$d "; R_REPO=$d; return 0
  done
  die "more than two git URLs in $out; pass a new --out"
}
# A tag or commit in R_REPO, or the tag with a "v" added or taken off.
git_rev() {
  local c
  for c in "$1" "v$1" "${1#v}"; do
    if git -C "$R_REPO" rev-parse --verify --quiet "$c^{commit}" >/dev/null; then R_KIND=git; R_REV=$c; return 0; fi
  done
  die "no tag or commit '$1' in $R_REPO (tags: $(git -C "$R_REPO" tag --list | tr '\n' ' '))"
}
# Fails when nothing was saved: some curl versions (8.14) exit 0 on an HTTP error when --retry is given.
fetch_url() {
  rm -f "$2"
  if command -v curl >/dev/null 2>&1; then curl -fsSL --retry 2 -o "$2" "$1" || return 1
  elif command -v wget >/dev/null 2>&1; then wget -q -O "$2" "$1" || return 1
  else die "needs curl or wget to download $1"; fi
  [ -s "$2" ]
}
# A path as Windows programs and shells read it (C:/...), under Git's bash; unchanged elsewhere. A path bash
# prints from pwd (/tmp/..., /c/...) exists only in Git's bash, so a command the caller runs from PowerShell or
# cmd must name this one.
native() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
# tar reading an archive file. GNU tar reads "C:/..." as host "C" unless given --force-local, which bsdtar
# (macOS, Windows' own tar) does not take.
tar_x() {
  if tar --version 2>/dev/null | grep -q 'GNU tar'; then tar --force-local "$@"; else tar "$@"; fi
}
unpack() {
  rm -rf "$2"; mkdir -p "$2"
  case "$1" in
    *.tar.gz|*.tgz) tar_x -xzf "$1" -C "$2" || die "cannot unpack $1" ;;
    *.tar) tar_x -xf "$1" -C "$2" || die "cannot unpack $1" ;;
    *) if command -v unzip >/dev/null 2>&1; then unzip -q -o "$1" -d "$2" || die "cannot unpack $1"
       elif tar_x -xf "$1" -C "$2" 2>/dev/null; then :
       elif command -v python3 >/dev/null 2>&1; then
         python3 -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$1" "$2" || die "cannot unpack $1"
       else die "cannot unpack $1: needs unzip, a tar that reads zip files, or python3"; fi ;;
  esac
}
# The one folder an archive holds, or else the folder itself.
root_of() {
  local d=$1 e n=0 only=
  for e in "$d"/* "$d"/.[!.]*; do [ -e "$e" ] || continue; n=$((n + 1)); only=$e; done
  if [ "$n" = 1 ] && [ -d "$only" ]; then echo "$only"; else echo "$d"; fi
}
# A package folder (an unpacked .nupkg, or a version folder of the NuGet cache): the commit its .nuspec names,
# or else the .cs files it carries, or else its assembly decompiled. With $3 "decompile", decompiled at once.
from_package() {
  local d=$1 v=$2 ns rep url commit id dll tool c
  R_PKG=$d R_VER=$v
  ns=$(ls "$d"/*.nuspec 2>/dev/null | head -n 1 || true)
  [ -n "$ns" ] || die "no .nuspec in the package folder $d"
  if [ "${3:-}" != decompile ]; then
  rep=$(tr '\r\n' '  ' < "$ns" | sed -n 's/.*<repository\([^>]*\)>.*/\1/p')
  url=$(printf '%s' "$rep" | sed -n 's/.*[[:space:]]url="\([^"]*\)".*/\1/p')
  commit=$(printf '%s' "$rep" | sed -n 's/.*[[:space:]]commit="\([^"]*\)".*/\1/p')
  if [ -n "$url" ] && [ -n "$commit" ]; then
    if clone "$url" && { git -C "$R_REPO" cat-file -e "$commit^{commit}" 2>/dev/null \
                         || git -C "$R_REPO" fetch --quiet origin "$commit"; }; then
      git -C "$R_REPO" tag -f "nuget/$v" "$commit" >/dev/null
      R_KIND=git; R_REV="nuget/$v"
      echo "sdk-upgrade-diff: $v: source is commit $commit of $url (from the package's .nuspec)" >&2
      return 0
    fi
    echo "sdk-upgrade-diff: $v: the package names commit $commit of $url, but git could not fetch it; using the package itself" >&2
  fi
  if [ -n "$(find "$d" -type f -name "*.$ext" | head -n 1)" ]; then
    R_KIND=tree; R_TREE=$d
    echo "sdk-upgrade-diff: $v: source is the .$ext files the package carries" >&2
    return 0
  fi
  fi
  id=$(sed -n 's/.*<id>\([^<]*\)<\/id>.*/\1/p' "$ns" | head -n 1)
  dll=$(find "$d/lib" -type f -iname "$id.dll" 2>/dev/null | sort | head -n 1 || true)
  [ -n "$dll" ] || dll=$(find "$d/lib" -type f -name '*.dll' 2>/dev/null | sort | head -n 1 || true)
  [ -n "$dll" ] || die "$v: the package has no repository commit, no .$ext files and no assembly under lib/"
  tool=
  for c in ilspycmd ilspycmd.exe ilspycmd.cmd "$HOME/.dotnet/tools/ilspycmd" "$HOME/.dotnet/tools/ilspycmd.exe" "$HOME/.dotnet/tools/ilspycmd.cmd"; do
    if command -v "$c" >/dev/null 2>&1; then tool=$c; break; fi
  done
  [ -n "$tool" ] || die "$v: the package names no source commit and carries no source; install ilspycmd to decompile it (dotnet tool install -g ilspycmd), or pass the source as --old/--new paths"
  echo "sdk-upgrade-diff: $v: decompiling $(basename "$dll") with ilspycmd (no source in the package; doc comments come from its XML file)" >&2
  rm -rf "$srcs/$slot-decompiled"; mkdir -p "$srcs/$slot-decompiled"
  "$tool" -p --nested-directories -o "$(native "$srcs/$slot-decompiled")" "$(native "$dll")" >/dev/null 2>&1 \
    || die "$v: ilspycmd failed on $dll (it needs --nested-directories: update it with dotnet tool update -g ilspycmd)"
  R_KIND=tree; R_TREE="$srcs/$slot-decompiled"; R_ORIGIN=decompiled
}
# A path given for a version: a folder (a package folder if it holds a .nuspec), or an archive.
from_path() {
  local p=$1 v=$2
  if [ -d "$p" ]; then
    if ls "$p"/*.nuspec >/dev/null 2>&1; then from_package "$p" "$v"; else R_KIND=tree; R_TREE=$p; fi
    return 0
  fi
  [ -f "$p" ] || die "not a folder or an archive: $p"
  unpack "$p" "$srcs/$slot-unpacked"
  case "$p" in *.nupkg) from_package "$srcs/$slot-unpacked" "$v" ;; *) R_KIND=tree; R_TREE=$(root_of "$srcs/$slot-unpacked") ;; esac
}
from_nuget() {
  local id=$1 v=${2#v} lid lv d
  lid=$(printf '%s' "$id" | tr 'A-Z' 'a-z'); lv=$(printf '%s' "$v" | tr 'A-Z' 'a-z')
  d="${NUGET_PACKAGES:-$HOME/.nuget/packages}/$lid/$lv"
  if ls "$d"/*.nuspec >/dev/null 2>&1; then from_package "$d" "$v"; return 0; fi
  mkdir -p "$srcs"
  echo "sdk-upgrade-diff: downloading $id $v from $feed" >&2
  fetch_url "$feed/$lid/$lv/$lid.$lv.nupkg" "$srcs/$slot.nupkg" || die "cannot download $id $v from $feed (check the id and version, or pass --nuget-feed)"
  unpack "$srcs/$slot.nupkg" "$srcs/$slot-unpacked"
  from_package "$srcs/$slot-unpacked" "$v"
}
# One folder or archive in the bundle folder --sdk for a version.
from_bundle() {
  local v=${1#v} e b
  for e in "$sdk"/*; do
    b=${e##*/}; case "$b" in *.tar.gz) b=${b%.tar.gz} ;; *.nupkg|*.zip|*.tgz|*.tar) b=${b%.*} ;; esac
    case "$b" in "$v"|"v$v"|*[-_.]"$v"|*[-_.]"v$v") from_path "$e" "$v"; return 0 ;; esac
  done
  die "no folder or archive for version $v in $sdk (entries: $(ls "$sdk" | tr '\n' ' '))"
}
from_version() {
  R_KIND= R_REPO= R_REV= R_TREE= R_ORIGIN=source R_PKG= R_VER=
  if [ -e "$1" ]; then from_path "$1" "$(label "$1")"; return 0; fi
  case "$sdk" in
    nuget:*) from_nuget "${sdk#nuget:}" "$1" ;;
    http://*|https://*|ssh://*|git@*|file://*) clone "$sdk" || gitfail "git clone or fetch of $sdk failed"; git_rev "$1" ;;
    *) if git -C "$sdk" rev-parse --git-dir >/dev/null 2>&1; then R_REPO=$sdk; git_rev "$1"
       elif [ -d "$sdk" ]; then from_bundle "$1"
       else die "--sdk is not a git checkout, a git URL, nuget:<id> or a folder: $sdk"; fi ;;
  esac
}

rm -rf "$srcs"; mkdir -p "$srcs"
keep() { eval "${1}_kind=\$R_KIND ${1}_repo=\$R_REPO ${1}_rev=\$R_REV ${1}_tree=\$R_TREE ${1}_origin=\$R_ORIGIN ${1}_pkg=\$R_PKG ${1}_ver=\$R_VER"; }
slot=old; from_version "$old"; keep o
slot=new; from_version "$new"; keep n
# Decompiled code against written source would differ on every line. When one version had to be decompiled,
# decompile the other one's package too.
if [ "$o_origin" != "$n_origin" ]; then
  for s in o n; do
    eval "org=\$${s}_origin pkg=\$${s}_pkg ver=\$${s}_ver"
    [ "$org" = source ] || continue
    [ -n "$pkg" ] || die "one version is decompiled from its package and the other is source; comparing them would show every line changed. Give both versions the same way: both as packages, or both as source"
    echo "sdk-upgrade-diff: $ver: decompiling its package too, so that both versions read the same way" >&2
    if [ "$s" = o ]; then slot=old; else slot=new; fi
    from_package "$pkg" "$ver" decompile; keep "$s"
  done
fi
if [ "$o_kind$n_kind" = gitgit ] && [ "$o_repo" = "$n_repo" ]; then
  sdk=$o_repo; old=$o_rev; new=$n_rev
else
  # Not two commits of one repository: commit both trees to a repository of their own, one tag each, so that
  # every step below reads them the same way. A version that is a commit is exported first.
  for s in o n; do
    eval "k=\$${s}_kind r=\$${s}_repo v=\$${s}_rev"
    if [ "$k" = git ]; then
      d="$srcs/$s-export"; mkdir -p "$d"
      git -C "$r" archive --format=tar "$v" | tar -xf - -C "$d" || gitfail "git archive $v failed in $r"
      eval "${s}_tree=\$d"
    fi
  done
  lo=$(label "$old"); ln=$(label "$new")
  [ "$lo" != "$ln" ] || { lo="$lo-old"; ln="$ln-new"; }
  git check-ref-format "refs/tags/$lo" || lo=old
  git check-ref-format "refs/tags/$ln" || ln=new
  sdk="$out/sdk-trees"; rm -rf "$sdk"; git init --quiet "$sdk" || gitfail "git init $sdk failed"
  # Build output is not the SDK: the bin/ and obj/ of a copy that was built would read as files a version adds
  # or removes.
  mkdir -p "$sdk/.git/info" && printf '%s\n' bin/ obj/ > "$sdk/.git/info/exclude" || gitfail "writing $sdk/.git/info/exclude failed"
  # core.fileMode=false: the two trees can come from sources that set the executable bit differently (a zip,
  # a folder copied from Windows); a mode change alone would mark every file changed.
  gt() { git --git-dir="$sdk/.git" -c core.autocrlf=input -c core.safecrlf=false -c core.fileMode=false -c user.name=sdk-upgrade-diff \
           -c user.email=sdk-upgrade-diff@localhost -c commit.gpgsign=false -c tag.gpgsign=false "$@"; }
  for s in o n; do
    eval "t=\$${s}_tree"; [ "$s" = o ] && l=$lo || l=$ln
    ( cd "$t" && gt --work-tree=. add -A . ) || gitfail "git add of $t failed"
    gt commit --quiet --no-verify --allow-empty -m "$l" || gitfail "git commit failed in $sdk"
    gt tag -f "$l" >/dev/null || gitfail "git tag failed in $sdk"
  done
  old=$lo; new=$ln
fi

# The SDK folder to compare: the one folder that has both a Core/ runtime folder and an Api/ folder (APIMatic C#
# SDKs: src/<Name>/), the one under src/ when there are several; or else the one src/<Name>/ with a Core/.
if [ -z "$src" ]; then
  git -C "$sdk" ls-tree -r --name-only "$new" | awk '{ n = split($0, p, "/"); d = "."; dirs[d]
      for (i = 1; i < n; i++) { d = (i == 1) ? p[1] : d "/" p[i]; dirs[d] } }
    END { for (d in dirs) { q = (d == ".") ? "" : d "/"; if ((q "Core") in dirs) print ((q "Api") in dirs ? "both" : "core") "\t" d } }' \
    | sort > "$work/src-cands.tsv" || gitfail "git ls-tree $new failed"
  cands=$(awk -F '\t' '$1 == "both" { print $2 }' "$work/src-cands.tsv")
  [ "$(printf '%s\n' "$cands" | grep -c .)" -le 1 ] || cands=$(printf '%s\n' "$cands" | grep '^src/' || true)
  [ -n "$cands" ] || cands=$(awk -F '\t' '$1 == "core" && $2 ~ /^src\/[^\/]+$/ { print $2 }' "$work/src-cands.tsv")
  [ "$(printf '%s\n' "$cands" | grep -c .)" = 1 ] || die "cannot tell which SDK folder to compare; pass --src (candidates: $(echo ${cands:-none}))"
  src=$cands
  [ "$src" = . ] && pre= || pre="$src/"
  [ ${#excludes[@]} -gt 0 ] || excludes=("${pre}Core")
else
  src=${src%/}; [ "$src" = . ] && pre= || pre="$src/"
fi
api=${api:-${pre}Api}
spec=("$src")
excl_text=nothing
if [ ${#excludes[@]} -gt 0 ]; then
  excl_text="${excludes[*]}"
  for e in "${excludes[@]}"; do spec+=(":(exclude)$e"); done
fi

# The SDK repository as the git lines this script prints name it, so they run from any shell.
repo=$(native "$(cd "$sdk" && pwd)")
g() { git -C "$sdk" "$@" || { echo "sdk-upgrade-diff: git $* failed" >&2; exit 3; }; }
# git grep over the SDK at both tags; no match is not an error.
sdk_grep() { local re=$1; shift; git -C "$sdk" grep -E "$re" "$old" -- "$@" || true; git -C "$sdk" grep -E "$re" "$new" -- "$@" || true; }
# git grep over every project's source files (tracked and untracked, minus what .gitignore ignores, such as
# bin/ and obj/); --no-index when a project is not a git checkout. "-n" output starts with the project folder.
proj_grep() {
  local p loc=
  case " $* " in *" -n "*) loc=1 ;; esac
  for p in "${projects[@]}"; do
    if git -C "$p" rev-parse --git-dir >/dev/null 2>&1; then git -C "$p" grep --untracked "$@" -- "*.$ext" || true
    else git -C "$p" grep --no-index --exclude-standard "$@" -- "*.$ext" || true; fi | P="$p/" awk -v loc="$loc" '
      { sub(/\r$/, ""); print (loc ? ENVIRON["P"] : "") $0 }'
  done
}
# Prints "tag:path:declaration" for every line of the SDK files $2... at both tags that matches the ERE $1, with
# the lines that continue it joined on, up to the line where its parentheses close: a signature that runs over
# several lines comes out whole. Anything from "=>" or "{" on (the body) is cut off.
sdk_decls() {
  local re=$1; shift
  { git -C "$sdk" grep -E '^' "$old" -- "$@" || true; git -C "$sdk" grep -E '^' "$new" -- "$@" || true; } | RE="$re" awk '
    BEGIN { re = ENVIRON["RE"] }
    function emit() { sub(/[ \t]*(=>|\{).*$/, "", acc); print key ":" acc; acc = "" }
    { sub(/\r$/, ""); i = index($0, ":"); r = substr($0, i + 1); j = index(r, ":"); k = substr($0, 1, i + j - 1); l = substr(r, j + 1)
      if (k != key) { if (acc != "") emit(); key = k }
      if (acc == "") { if (l !~ re) next; acc = l; depth = 0; n = 0 } else { sub(/^[ \t]+/, "", l); acc = acc " " l }
      t = l; o = gsub(/\(/, "", t); t = l; c = gsub(/\)/, "", t); depth += o - c
      if (depth <= 0 || l ~ /;|=>|\{/ || ++n >= 30) emit() }
    END { if (acc != "") emit() }'
}
lines() { awk 'END { print NR }' "$1"; }
list_used() { awk '{ sub(/\r$/, "") } NF && !/^#/ && !seen[$0]++' "$out/used-files.txt"; }
to_array() { used=(); while IFS= read -r l; do if [ -n "$l" ]; then used+=("$l"); fi; done; }
# Appends "path<TAB>reason" lines from stdin to used-files.txt, each path not there yet under its reason.
append_used() {
  awk -F '\t' 'FILENAME == ARGV[1] { sub(/\r$/, ""); have[$0]; next }
    NF && !($1 in have) { have[$1]; print "# " $2; print $1; n++ } END { exit n == 0 }' "$out/used-files.txt" - \
    >> "$out/used-files.txt" || true
}
# Prints "path<TAB>reason" for each type token of stdin ("token<TAB>reason") that names a file of the list $1
# (default: the changed files).
token_files() {
  awk -F '\t' -v ext=".$ext" 'FILENAME == ARGV[1] { b = $0; sub(/\r$/, "", b); sub(/.*\//, "", b)
      if (substr(b, length(b) - length(ext) + 1) == ext) { b = substr(b, 1, length(b) - length(ext)); f[b] = f[b] SUBSEP $0 }; next }
    ($1 in f) { n = split(substr(f[$1], 2), ps, SUBSEP); for (i = 1; i <= n; i++) print ps[i] "\t" $2 }' "${1:-$work/changed.txt}" -
}

# Splits "path<TAB>reason" lines: a changed file is listed in used-files.txt; an unchanged one goes only to
# .work/walk.txt, so that step 3c looks inside it for members that lead to changed files, without listing it.
route() {
  cat > "$work/route.tsv"
  awk -F '\t' 'FILENAME == ARGV[1] { c[$0]; next } NF && ($1 in c)' "$work/changed.txt" "$work/route.tsv" | append_used
  awk -F '\t' 'FILENAME == ARGV[1] { c[$0]; next } NF && !($1 in c) { print $1 }' "$work/changed.txt" "$work/route.tsv" >> "$work/walk.txt"
}

# A partial clone (git clone --filter=blob:none) has the history but not the file contents, and git would fetch
# each file the steps below read from the remote in a request of its own: minutes for a whole SDK. Fetch every
# file the two tags hold under --src that is not there yet, in one request.
# The remote it fetches from: extensions.partialclone (older git), or the remote marked promisor (git 2.4x+).
promisor=$(git -C "$sdk" config --get extensions.partialclone 2>/dev/null \
  || git -C "$sdk" config --get-regexp '^remote\..*\.promisor$' 2>/dev/null \
     | awk 'tolower($2) == "true" { r = $1; sub(/^remote\./, "", r); sub(/\.promisor$/, "", r); print r; exit }' || true)
if [ -n "$promisor" ]; then
  { git -C "$sdk" ls-tree -r "$old" -- "$src"; git -C "$sdk" ls-tree -r "$new" -- "$src"; } 2>/dev/null \
    | awk '$2 == "blob" { print $3 }' | sort -u > "$work/blobs.txt"
  git -C "$sdk" rev-list --objects --no-walk --missing=print "$old" "$new" 2>/dev/null | sed -n 's/^?//p' \
    | awk 'FILENAME == ARGV[1] { b[$0]; next } ($0 in b) && !s[$0]++' "$work/blobs.txt" - > "$work/fetch-blobs.txt" || true
  if [ -s "$work/fetch-blobs.txt" ]; then
    echo "sdk-upgrade-diff: $sdk is a partial clone; fetching the $(lines "$work/fetch-blobs.txt") files the two tags need in one request" >&2
    git -C "$sdk" -c fetch.negotiationAlgorithm=noop fetch --quiet --no-tags --no-write-fetch-head --recurse-submodules=no \
      --filter=blob:none --stdin "$promisor" < "$work/fetch-blobs.txt" \
      || echo "sdk-upgrade-diff: that fetch failed; git fetches each file when it is read instead, which is slow" >&2
  fi
fi

# 1. Every changed file, and its type name. --no-renames: a renamed file is listed under its old name and its new
#    one, so code that names the old type still finds it (git's rename pairs are kept in .work/renames.tsv).
g diff --no-renames --name-only --output="$work/changed.txt" "$old" "$new" -- "${spec[@]}"
awk -F/ -v ext=".$ext" '{ b=$NF; if (substr(b, length(b)-length(ext)+1) == ext) print substr(b, 1, length(b)-length(ext)) }' \
  "$work/changed.txt" | sort -u > "$work/names.txt"

# 2. The names the consumer code uses: whole word, case-sensitive.
if [ -s "$work/names.txt" ]; then
  proj_grep -h -o -w -F -f "$work/names.txt" | sort -u > "$work/used-names.txt"
else
  : > "$work/used-names.txt"
fi

# 3. The changed files your code uses. Lines already in used-files.txt (yours and their '#' notes) are kept.
#    An unchanged file your code uses is not listed, but step 3c still looks inside it (.work/walk.txt): a
#    response that did not change can hold a list of a record that did.
touch "$out/used-files.txt"
: > "$work/walk.txt"
g ls-tree -r --name-only "$new" -- "$src" | awk 'FILENAME == ARGV[1] { if (NF) ex[$0 "/"]; next }
  { for (e in ex) if (index($0, e) == 1) next; print }' <(printf '%s\n' "${excludes[@]+"${excludes[@]}"}") - > "$work/all-files.txt"
sort -u "$work/changed.txt" "$work/all-files.txt" > "$work/index.txt"
awk -F/ -v ext=".$ext" '{ b=$NF; if (substr(b, length(b)-length(ext)+1) == ext) print substr(b, 1, length(b)-length(ext)) }' \
  "$work/all-files.txt" | sort -u > "$work/all-names.txt"
if [ -s "$work/all-names.txt" ]; then
  proj_grep -h -o -w -F -f "$work/all-names.txt" | sort -u > "$work/used-all-names.txt"
else
  : > "$work/used-all-names.txt"
fi
awk -F/ -v ext=".$ext" 'FILENAME == ARGV[1] { u[$0]; next }
  { b=$NF; if (substr(b, length(b)-length(ext)+1) == ext && substr(b, 1, length(b)-length(ext)) in u) print $0 "\tnamed in your code" }' \
  "$work/used-all-names.txt" "$work/all-files.txt" | route
#    a. Named: the type name is the file name (folders never match).
awk -F/ -v ext=".$ext" 'FILENAME == ARGV[1] { u[$0]; next }
  { b=$NF; if (substr(b, length(b)-length(ext)+1) == ext && substr(b, 1, length(b)-length(ext)) in u) print $0 "\tnamed in your code" }' \
  "$work/used-names.txt" "$work/changed.txt" | append_used

#    b. Called: the operation file of each operation the code calls, and the files of the types in that
#       operation's signature at either tag, read whole however many lines it runs over. A call is ".Op(" on any
#       receiver: client.Group.Op(...), but also a variable the group was saved in (var g = client.Group;
#       g.Op(...)), an injected field (_group.Op(...)) or a call on the next line (client.Group\n .Op(...)). It
#       counts for each operation class that has an operation of that name and that your code reaches: it names
#       the class (a declared or injected type) or a client property of that type (client.Group).
{ g ls-tree --name-only "$old" "$api/"; g ls-tree --name-only "$new" "$api/"; } 2>/dev/null \
  | awk -F/ -v ext=".$ext" '{ b=$NF; if (substr(b, length(b)-length(ext)+1) == ext) print substr(b, 1, length(b)-length(ext)) }' \
  | sort -u > "$work/api-names.txt"
: > "$work/calls.txt"
if [ -s "$work/api-names.txt" ]; then
  # Every public method of the operation classes at either tag, its whole declaration on one line, and from it
  # "Class<TAB>Operation".
  sdk_decls 'public[^(=]*[[:space:]][A-Za-z_][A-Za-z0-9_]*[[:space:]]*(<[^>]*>)?[[:space:]]*\(' "$api" > "$work/api-decls.txt"
  awk -v ext=".$ext" '{ i = index($0, ":"); r = substr($0, i + 1); j = index(r, ":"); path = substr(r, 1, j - 1); line = substr(r, j + 1)
      c = path; sub(/.*\//, "", c); c = substr(c, 1, length(c) - length(ext))
      sig = line; sub(/\(.*/, "", sig); sub(/[ \t]*<[^<>]*>[ \t]*$/, "", sig); sub(/[ \t]+$/, "", sig)
      n = split(sig, w, /[^A-Za-z0-9_]+/); print c "\t" w[n] }' "$work/api-decls.txt" | sort -u > "$work/api-ops.tsv"
  # The client properties of an operation class's type, at either tag: "Property<TAB>Class".
  api_alt=$(paste -sd'|' "$work/api-names.txt")
  sdk_grep "public[[:space:]]+([A-Za-z_][A-Za-z0-9_.]*\.)?($api_alt)[?]?[[:space:]]+[A-Za-z_][A-Za-z0-9_]*[[:space:]]*(\{|=>|=|;|$)" "${spec[@]}" \
    | AN="$work/api-names.txt" awk 'BEGIN { while ((getline a < ENVIRON["AN"]) > 0) api[a] }
      { sub(/\r$/, ""); i = index($0, ":"); r = substr($0, i + 1); j = index(r, ":"); l = substr(r, j + 1)
        sub(/^.*public[ \t]+/, "", l); n = split(l, w, /[ \t]+/); t = w[1]; sub(/\?$/, "", t); sub(/^.*\./, "", t)
        p = w[2]; sub(/[^A-Za-z0-9_].*$/, "", p); if ((t in api) && p != "") print p "\t" t }' | sort -u > "$work/api-props.tsv"
  # The operation classes your code reaches, by class name or by property name.
  { cat "$work/api-names.txt"; cut -f1 "$work/api-props.tsv"; } | sort -u > "$work/api-words.txt"
  proj_grep -h -o -w -F -f "$work/api-words.txt" | sort -u > "$work/used-api-words.txt"
  awk -F '\t' 'FILENAME == ARGV[1] { u[$0]; next } FILENAME == ARGV[2] { if ($1 in u) print $2; next } ($0 in u)' \
    "$work/used-api-words.txt" "$work/api-props.tsv" "$work/api-names.txt" | sort -u > "$work/used-api.txt"
  # The names your code calls with a dot before them, then the operations they are.
  proj_grep -h -o -E '\.[[:space:]]*[A-Z][A-Za-z0-9_]*[[:space:]]*(<[^<>()]*>)?[[:space:]]*\(' \
    | awk '{ s = $0; sub(/^\.[ \t]*/, "", s); sub(/[^A-Za-z0-9_].*$/, "", s); print s }' | sort -u > "$work/called-names.txt"
  awk -F '\t' 'FILENAME == ARGV[1] { called[$0]; next } FILENAME == ARGV[2] { reached[$0]; next }
    ($1 in reached) && ($2 in called) { print $1 "." $2 }' "$work/called-names.txt" "$work/used-api.txt" "$work/api-ops.tsv" \
    | sort -u > "$work/calls.txt"
fi
if [ -s "$work/calls.txt" ]; then
  API="$api" awk -F. -v ext=".$ext" '{ ops[$1] = ops[$1] ", " $0 } END { for (c in ops) print ENVIRON["API"] "/" c ext "\toperation your code calls: " substr(ops[c], 3) }' \
    "$work/calls.txt" | awk -F '\t' 'FILENAME == ARGV[1] { ch[$0]; next } ($1 in ch)' "$work/changed.txt" - | sort | append_used
  awk -v ext=".$ext" 'FILENAME == ARGV[1] { call[$0]; next }
      { i = index($0, ":"); r = substr($0, i + 1); j = index(r, ":"); path = substr(r, 1, j - 1); line = substr(r, j + 1)
        c = path; sub(/.*\//, "", c); c = substr(c, 1, length(c) - length(ext))
        sig = line; sub(/\(.*/, "", sig); sub(/[ \t]*<[^<>]*>[ \t]*$/, "", sig); sub(/[ \t]+$/, "", sig)
        n = split(sig, w, /[^A-Za-z0-9_]+/); op = w[n]; if (!((c "." op) in call)) next
        t = line; gsub(/[^A-Za-z0-9_]+/, " ", t); m = split(t, tk, " ")
        for (k = 1; k <= m; k++) if (tk[k] ~ /^[A-Z]/ && tk[k] != op && tk[k] != "Task" && tk[k] != "ValueTask") print tk[k] "\trequest or response of " c "." op " (your code calls it)" }' \
    "$work/calls.txt" "$work/api-decls.txt" | token_files "$work/index.txt" | sort -u -t "$(printf '\t')" -k1,1 | route
fi

#    c. Reached: the type of every member your code reads or sets (its name appears in your code) on a file
#       already listed or in .work/walk.txt, at either tag; repeated for the files that adds, up to 4 levels. A
#       changed file is listed and an unchanged one walked through; an unchanged one is listed too when it is
#       the new type of a member whose type changed (a string that became an enum: the enum file can be older
#       than both tags). A property is "public <type> <Name> { get" on one line, or "public <type> <Name>" alone
#       on its line with the brace on the next (as a required reference property is generated).
prop_re='public[[:space:]][^(=]*[[:space:]][A-Za-z_][A-Za-z0-9_]*[[:space:]]*\{[[:space:]]*get|^[[:space:]]*public[[:space:]][^{;(=]*[[:space:]][A-Za-z_][A-Za-z0-9_]*[[:space:]]*$'
: > "$work/visited.txt"
for depth in 1 2 3 4; do
  { list_used; cat "$work/walk.txt"; } \
    | awk 'FILENAME == ARGV[1] { v[$0]; next } NF && !($0 in v) && !s[$0]++' "$work/visited.txt" - > "$work/frontier.txt"
  to_array < "$work/frontier.txt"
  [ ${#used[@]} -gt 0 ] || break
  cat "$work/frontier.txt" >> "$work/visited.txt"
  sdk_grep "$prop_re" "${used[@]}" | awk -v ext=".$ext" -v o="$old" '
    { sub(/\r$/, ""); i = index($0, ":"); tag = (substr($0, 1, i - 1) == o) ? "o" : "n"; r = substr($0, i + 1); j = index(r, ":"); path = substr(r, 1, j - 1); line = substr(r, j + 1)
      if (match(line, /public[ \t][^(=]*[ \t][A-Za-z_][A-Za-z0-9_]*[ \t]*\{[ \t]*get/)) { d = substr(line, RSTART, RLENGTH); sub(/[ \t]*\{[ \t]*get$/, "", d) }
      else if (line ~ /^[ \t]*public[ \t][^{;(=]*[ \t][A-Za-z_][A-Za-z0-9_]*[ \t]*$/ && line !~ /[ \t](class|record|struct|interface|enum|delegate|event)[ \t]/) { d = line; sub(/^[ \t]+/, "", d); sub(/[ \t]+$/, "", d) }
      else next
      n = split(d, w, /[ \t]+/); name = w[n]
      type = d; sub(/[ \t]+[A-Za-z_][A-Za-z0-9_]*$/, "", type); sub(/^public[ \t]+/, "", type)
      owner = path; sub(/.*\//, "", owner); owner = substr(owner, 1, length(owner) - length(ext))
      gsub(/[^A-Za-z0-9_]+/, " ", type); m = split(type, tk, " ")
      print name "\t-\t" owner "\t" tag
      for (k = 1; k <= m; k++) if (tk[k] ~ /^[A-Z]/ && tk[k] != owner) print name "\t" tk[k] "\t" owner "\t" tag }' | sort -u > "$work/members.tsv"
  cut -f1 "$work/members.tsv" | sort -u > "$work/member-names.txt"
  if [ -s "$work/member-names.txt" ]; then proj_grep -h -o -w -F -f "$work/member-names.txt" | sort -u > "$work/used-members.txt"
  else : > "$work/used-members.txt"; fi
  awk -F '\t' 'FILENAME == ARGV[1] { u[$0]; next } FNR == 1 { pass++ }
    pass == 1 && $4 == "o" { had[$3 SUBSEP $1]; was[$3 SUBSEP $1 SUBSEP $2]; next }
    pass == 2 && ($1 in u) && $4 == "n" && (($3 SUBSEP $1) in had) && !(($3 SUBSEP $1 SUBSEP $2) in was) {
      print $2 "\tthe type of " $3 "." $1 " changed to " $2 " (your code uses " $1 ")" }' \
    "$work/used-members.txt" "$work/members.tsv" "$work/members.tsv" | token_files "$work/all-files.txt" | sort -u -t "$(printf '\t')" -k1,1 | append_used
  awk -F '\t' 'FILENAME == ARGV[1] { u[$0]; next } ($1 in u) { print $2 "\treached through " $3 "." $1 " (your code uses " $1 ")" }' \
    "$work/used-members.txt" "$work/members.tsv" | token_files "$work/index.txt" | sort -u -t "$(printf '\t')" -k1,1 | route
done

#    d. Lines that name no file at either tag.
list_used | awk -v o="$old" -v n="$new" '{ print o ":" $0; print n ":" $0 }' | git -C "$sdk" cat-file --batch-check 2>/dev/null \
  | awk '/ missing$/ { s = $0; sub(/ missing$/, "", s); i = index(s, ":"); p = substr(s, i + 1); miss[p]++ } END { for (p in miss) if (miss[p] == 2) print p }' \
  | sort > "$work/missing.txt" || true
to_array < <(list_used)
list_used > "$work/used.txt"

# 4. The diff of every used file. Hunks that change only doc comments are left out of it; doc-diff.txt has every
#    hunk of the full diff with a doc-comment change that used-diff.txt does not show (a doc change a few lines
#    from a code change falls in neither otherwise), minus hunks whose only such change is a link target.
#    no-code-change.txt names the used files with no hunk in used-diff.txt.
if [ ${#used[@]} -gt 0 ]; then
  g diff -U3 -I"$comment_regex" --output="$out/used-diff.txt" "$old" "$new" -- "${used[@]}"
  awk '/^diff --git / { sub(/^.* b\//, ""); shown[$0]; next } FILENAME == ARGV[1] { next }
       { sub(/\r$/, "") } NF && $0 !~ /^#/ && !($0 in shown) && !seen[$0]++' \
    "$out/used-diff.txt" "$out/used-files.txt" > "$out/no-code-change.txt"
  g diff -U3 --output="$work/full-diff.txt" "$old" "$new" -- "${used[@]}"
  CRE="$comment_regex" awk '
    function flush(   k, linkonly) {
      if (hb != "" && doc) {
        linkonly = 1; for (k in cnt) if (cnt[k] != 0) linkonly = 0
        if (!linkonly) { if (!shown) { printf "%s", hdr; shown = 1 }; printf "%s", hb }
      }
      hb = ""; doc = 0; split("", cnt)
    }
    function path(l) { sub(/^.* b\//, "", l); return l }
    BEGIN { re = ENVIRON["CRE"] }
    { sub(/\r$/, "") }
    FILENAME == ARGV[1] { if (/^diff --git /) { f = path($0); h = 1 } else if (/^@@/) h = 0; else if (!h && /^[-+]/) seen[f SUBSEP $0]++
      next }
    /^diff --git / { flush(); hdr = $0 "\n"; f = path($0); shown = 0; inhdr = 1; next }
    inhdr && !/^@@/ { hdr = hdr $0 "\n"; next }
    /^@@/ { flush(); inhdr = 0; hb = $0 "\n"; next }
    hb != "" { hb = hb $0 "\n"; c = substr($0, 1, 1)
      if (c != "+" && c != "-") next
      if (seen[f SUBSEP $0] > 0) { seen[f SUBSEP $0]--; next }
      body = substr($0, 2); if (body !~ re) next
      doc = 1; k = body; gsub(/href="[^"]*"/, "", k); gsub(/[[:space:]]+/, " ", k); cnt[k] += (c == "+") ? 1 : -1 }
    END { flush() }' "$out/used-diff.txt" "$work/full-diff.txt" > "$out/doc-diff.txt"
else
  : > "$out/used-diff.txt"; : > "$out/no-code-change.txt"; : > "$out/doc-diff.txt"
fi

# 5. Changed limits anywhere in the compared folder, with the record and member around them; then split by
#    whether the file is in used-files.txt.
g diff --diff-filter=MR -U2 -I"$comment_regex" -G"$limits_regex" --output="$work/limits.txt" "$old" "$new" -- "${spec[@]}"
: > "$out/limits-other.txt"
OTHER="$out/limits-other.txt" awk 'BEGIN { other = ENVIRON["OTHER"] } FILENAME == ARGV[1] { u[$0]; next }
  /^diff --git / { p = $0; sub(/^.* b\//, "", p); a = $3; sub(/^a\//, "", a); keep = (p in u) || (a in u); if (!keep) print p > other }
  keep' "$work/used.txt" "$work/limits.txt" > "$out/limits-used.txt"

# 6. Files the new version adds and removes.
g diff --no-renames --diff-filter=A --name-only --output="$out/added.txt" "$old" "$new" -- "${spec[@]}"
g diff --no-renames --diff-filter=D --name-only --output="$out/removed.txt" "$old" "$new" -- "${spec[@]}"
g diff -M --diff-filter=R --name-status --output="$work/renames-raw.txt" "$old" "$new" -- "${spec[@]}"
# git pairs small look-alike files by content (CaptureTransactionResponse with EnableEventsResponse). Keep a pair
# only when the names are related: one holds the other, or they share a prefix of half the shorter name.
awk -F '\t' -v ext=".$ext" 'function nm(p) { sub(/.*\//, "", p); return substr(p, 1, length(p) - length(ext)) }
  { a = nm($2); b = nm($3); s = (length(a) < length(b)) ? length(a) : length(b)
    for (k = 0; k < s && substr(a, k + 1, 1) == substr(b, k + 1, 1); k++);
    if (index(a, b) || index(b, a) || k * 2 >= s) print $2 "\t" $3 }' "$work/renames-raw.txt" > "$work/renames.tsv"

# 7. What your code uses that the new version removes: members declared in a '-' line of used-diff.txt and in
#    no '+' line of the same file, and used files the new version deletes. A declaration is a line with
#    "<Name> { get" or "<Name>(", or a property line "public <type> <Name>" whose brace is on the next line.
awk -v ext=".$ext" '
  /^diff --git / { p = $0; sub(/^.* b\//, "", p); next }
  /^(---|\+\+\+) / { next }
  /^[-+]/ { s = substr($0, 1, 1); l = substr($0, 2); sub(/\r$/, "", l)
    if (l !~ /^[ \t]*public[ \t]/) next
    if (match(l, /[A-Za-z_][A-Za-z0-9_]*[ \t]*(\{[ \t]*get|\()/)) { n = substr(l, RSTART, RLENGTH); sub(/[ \t]*(\{.*|\()$/, "", n) }
    else if (l !~ /[{;(=]/ && l !~ /[ \t](class|record|struct|interface|enum|delegate|event)[ \t]/ && match(l, /[ \t][A-Za-z_][A-Za-z0-9_]*[ \t]*$/)) {
      n = substr(l, RSTART + 1, RLENGTH - 1); sub(/[ \t]+$/, "", n) }
    else next
    if (n == "if" || n == "new" || n == "base" || n == "this") next
    sub(/^[ \t]+/, "", l); print p "\t" n "\t" s "\t" l }' "$out/used-diff.txt" > "$work/decl-changes.tsv"
awk -F '\t' '$3 == "-" { minus[$1 SUBSEP $2] } $3 == "+" { plus[$1 SUBSEP $2] }
  END { for (k in minus) if (!(k in plus)) { split(k, a, SUBSEP); print a[1] "\t" a[2] } }' "$work/decl-changes.tsv" | sort -u > "$work/removed-members.tsv"
awk -F/ -v ext=".$ext" 'FILENAME == ARGV[1] { split($0, rn, "\t"); ren[rn[1]] = rn[2]; next }
  FILENAME == ARGV[2] { b = $NF; if (substr(b, length(b) - length(ext) + 1) == ext) now[substr(b, 1, length(b) - length(ext))] = $0; next }
  FILENAME == ARGV[3] { r[$0]; next }
  ($0 in r) { b = $NF; b = substr(b, 1, length(b) - length(ext))
    print $0 "\t" b "\t" (($0 in ren) ? "renamed:" ren[$0] : (b in now) ? "moved:" now[b] : "type") }' \
  "$work/renames.tsv" "$work/all-files.txt" "$out/removed.txt" "$work/used.txt" > "$work/removed-types.tsv"
cut -f2 "$work/removed-members.tsv" | sort -u > "$work/removed-names.txt"
if [ -s "$work/removed-names.txt" ]; then proj_grep -h -o -w -F -f "$work/removed-names.txt" | sort -u > "$work/removed-used-names.txt"
else : > "$work/removed-used-names.txt"; fi
# Prints the declaration of $3 in $1 at tag $2 with the doc comment and attributes above it, and the lines that
# continue it: up to where its parentheses close, or for a property whose brace is on the next line, its body.
old_decl() {
  git -C "$sdk" show "$2:$1" 2>/dev/null | awk -v name="$3" -v kind="$4" -v tag="$2" '
    { sub(/\r$/, "") }
    depth > 0 { print; t = $0; o = gsub(/\(/, "", t); t = $0; c = gsub(/\)/, "", t); depth += o - c
      if ($0 ~ /;|=>|\{/ || ++n >= 30) depth = 0; next }
    body { print; t = $0; o = gsub(/\{/, "", t); t = $0; c = gsub(/\}/, "", t); br += o - c; if (o) opened = 1
      if ((opened && br <= 0) || (!opened && $0 ~ /;/) || ++n >= 30) body = 0; next }
    /^[ \t]*(\/\/\/|\[)/ { buf = buf $0 "\n"; next }
    { hit = (kind == "type") ? match($0, "(class|record|struct|interface|enum)[ \t]+" name "([^A-Za-z0-9_]|$)") \
                             : ($0 ~ /public[ \t]/ && match($0, "[ \t]" name "[ \t]*(\\{|\\(|$)"))
      if (hit) { printf "%s%s\n", buf, $0; found = 1
        if (kind != "type" && $0 !~ /;|=>|\{/) { t = $0; o = gsub(/\(/, "", t); t = $0; c = gsub(/\)/, "", t); depth = o - c; n = 0
          if (depth == 0 && $0 !~ /\(/) { body = 1; br = 0; opened = 0 } } }
      buf = "" }
    END { if (!found) print "  (declaration not found at " tag ")" }'
}
: > "$out/removed-used.txt"
{ awk -F '\t' 'FILENAME == ARGV[1] { gone[$1]; next } FILENAME == ARGV[2] { u[$0]; next }
    ($2 in u) && !($1 in gone) { print $1 "\t" $2 "\tmember" }' "$work/removed-types.tsv" "$work/removed-used-names.txt" "$work/removed-members.tsv"
  cat "$work/removed-types.tsv"; } | while IFS="$(printf '\t')" read -r path name kind; do
  {
    case "$kind" in
      moved:*) echo "=== $path: type $name is removed in $new, which has a type of the same name at ${kind#moved:}"
               echo "    compare the two: git -C \"$repo\" diff $old:$path $new:${kind#moved:}"; echo; continue ;;
      renamed:*) echo "=== $path: type $name is renamed in $new: git pairs this file with ${kind#renamed:}"
               echo "    compare the two: git -C \"$repo\" diff $old:$path $new:${kind#renamed:}"; echo; continue ;;
    esac
    echo "=== $path: $kind $name is removed in $new"
    echo "--- at $old, with its doc comment:"
    old_decl "$path" "$old" "$name" "$kind"
    echo "--- where your code uses '$name':"
    proj_grep -n -w -F -e "$name" > "$work/uses.txt"
    awk -v n="$(lines "$work/uses.txt")" 'NR <= 8 { print "  " $0 } END { if (n > 8) print "  ... and " n - 8 " more: search for it" ; if (n == 0) print "  (not found by name)" }' "$work/uses.txt"
    if [ "$kind" = member ]; then
      echo "--- members $new adds to the same file (candidates; see also added.txt and the file's operations):"
      awk -F '\t' -v p="$path" '$1 == p && $3 == "-" { m[$2] } $1 == p && $3 == "+" { a[$2] = $4 }
        END { for (k in a) if (!(k in m)) { print "  " a[k]; n++ } if (!n) print "  (none)" }' "$work/decl-changes.tsv" | sort
    fi
    echo
  } >> "$out/removed-used.txt"
done

# 8. Enum values: every "public static readonly T Name = new(value)" (or "new T(value)", as decompiled source
#    has it) of type T in a used file named T. The full list is printed for an enum that is new, that gained or dropped a value, or that is the new type of a member
#    whose type changed (used-files.txt's "the type of" lines): that is where your code maps strings to members.
#    An enum that is none of these gets one line.
awk '/^# the type of /{ t = 1; next } t && NF { print } { t = 0 }' "$out/used-files.txt" | sort -u > "$work/typed-enums.txt"
if [ ${#used[@]} -gt 0 ]; then
  sdk_grep 'public[[:space:]]+static[[:space:]]+readonly[[:space:]]+[A-Za-z_][A-Za-z0-9_]*[[:space:]]+[A-Za-z_][A-Za-z0-9_]*[[:space:]]*=[[:space:]]*new([[:space:]]+[A-Za-z_][A-Za-z0-9_.]*)?[[:space:]]*\(' "${used[@]}" \
    | sort -s -t: -k2,2 | awk -v o="$old" -v nw="$new" -v ext=".$ext" '
      FILENAME == ARGV[1] { sub(/\r$/, ""); typed[$0]; next }
      { sub(/\r$/, ""); i = index($0, ":"); tag = substr($0, 1, i - 1); r = substr($0, i + 1); j = index(r, ":"); path = substr(r, 1, j - 1); l = substr(r, j + 1)
        t = path; sub(/.*\//, "", t); t = substr(t, 1, length(t) - length(ext))
        s = l; sub(/^.*readonly[ \t]+/, "", s); split(s, w, /[ \t=]+/); if (w[1] != t) next
        v = l; sub(/^.*=[ \t]*new[^(]*\(/, "", v); sub(/\).*$/, "", v)
        if (tag == o) { if (!((path, w[2]) in old)) oorder[path] = oorder[path] SUBSEP w[2]; old[path, w[2]] = v; hasold[path] = 1 } else { if (!((path, w[2]) in nv)) { if (!(path in types)) plist[++np] = path; order[path] = order[path] SUBSEP w[2]; nv[path, w[2]] = v; types[path] = t } } }
      END {
        for (q = 1; q <= np; q++) { p = plist[q]
          n = split(substr(order[p], 2), ms, SUBSEP); add = ""; line = ""; cnt = 0
          printf "=== %s (%s): %d values at %s%s\n", types[p], p, n, nw, (p in hasold) ? "" : ", none at " o " (new type, or not an enum there)"
          for (k = 1; k <= n; k++) if ((p in hasold) && !((p, ms[k]) in old)) add = add ", " ms[k] " " nv[p, ms[k]]
          drop = ""; no = split(substr(oorder[p], 2), os, SUBSEP); for (k = 1; k <= no; k++) if (!((p, os[k]) in nv)) drop = drop ", " os[k] " " old[p, os[k]]
          if (p in hasold) { print "  added since " o ": " (add == "" ? "none" : substr(add, 3)); print "  dropped since " o ": " (drop == "" ? "none" : substr(drop, 3)) }
          if ((p in typed) || !(p in hasold) || add != "" || drop != "") {
            for (k = 1; k <= n; k++) { line = line (cnt ? ", " : "  ") ms[k] " " nv[p, ms[k]]; if (++cnt == 6) { print line; line = ""; cnt = 0 } }
            if (cnt) print line
          } else print "  values unchanged, and your code already used this type: not listed (git show " nw ":" p ")"
          print ""
        } }' "$work/typed-enums.txt" - > "$out/enum-values.txt"
else
  : > "$out/enum-values.txt"
fi

named=$(grep -c '^# named in your code$' "$out/used-files.txt" || true)
reached=$(grep -c -E '^# (reached through|the type of|request or response of|operation your code calls)' "$out/used-files.txt" || true)
yours=$(( ${#used[@]} - named - reached ))
[ "$yours" -ge 0 ] || yours=0
removed_n=$(grep -c '^=== ' "$out/removed-used.txt" || true)
enums_n=$(grep -c '^=== ' "$out/enum-values.txt" || true)
cat <<EOF
sdk-upgrade-diff: $old -> $new, compared $src (excluding: $excl_text); files in $out
SDK repository: $repo, with $old and $new as tags or commits. A declaration and its doc comment at either version:
  git -C "$repo" show $new:<file>

Read each of these to the end, in parts if it is long. Never cut one short with head, tail or a filter:
  1. used-diff.txt      $(lines "$out/used-diff.txt") lines: the code changes in every SDK file your code uses
  2. removed-used.txt   $removed_n things your code uses that $new removes, each with its doc comment at $old and the
                        members its file adds: replace each one (skill step 7)
  3. limits-used.txt    $(lines "$out/limits-used.txt") lines: validation limits that changed on the files your code uses
  4. doc-diff.txt       $(lines "$out/doc-diff.txt") lines: doc comments that changed in those files and that used-diff.txt does not show
  5. enum-values.txt    $enums_n enums your code meets: the values added or dropped, and every value at $new for an enum
                        that is new, changed, or the new type of a member whose type changed
Check, then act:
  used-files.txt        ${#used[@]} files: $named named in your code, $reached reached by the script, $yours added by you.
                        Add any file your code reaches that is missing, with a '#' reason line above it, and run again
  limits-other.txt      $(lines "$out/limits-other.txt") files with a changed limit that your code neither names nor reaches: none to
                        act on unless your code builds one of those records
  no-code-change.txt    $(lines "$out/no-code-change.txt") used files whose code did not change: doc comments only (in doc-diff.txt), or
                        no change at all (such as an older enum that a member now has as its type)
  added.txt             $(lines "$out/added.txt") files $new adds: search them for replacements (skill step 7)
  removed.txt           $(lines "$out/removed.txt") files $new removes (the ones your code uses are in removed-used.txt)
$(lines "$work/changed.txt") SDK files changed; $(lines "$work/used-names.txt") of their $(lines "$work/names.txt") type names appear in your code
EOF
if [ -s "$work/missing.txt" ]; then
  echo "WARNING: these lines of used-files.txt name no file at $old or $new; fix the path:"
  sed 's/^/  /' "$work/missing.txt"
fi
