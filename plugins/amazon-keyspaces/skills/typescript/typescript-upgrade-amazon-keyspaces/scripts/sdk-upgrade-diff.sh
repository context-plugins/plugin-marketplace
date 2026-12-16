#!/usr/bin/env bash
# sdk-upgrade-diff.sh - find the SDK changes that a consumer codebase meets when it upgrades an SDK.
#
# It knows nothing about any one API. It compares two versions of an SDK's source, finds the changed files your
# code uses (by name, through the members it reads or sets, and through the operations it calls), and writes
# what changed in them, to read before editing. It assumes the APIMatic TypeScript SDK layout: src/ with core/
# and resources/, exported declarations ("export type|const|class ... Name"), API groups reached as
# client.<group>.<operation>(), value limits chained as ".check(...)" on a schema, and enums declared as
# "export const T = { Name: value, ... } as const" (step 8).
#
# Usage:
#   sdk-upgrade-diff.sh --sdk <source> --new <version> --project <consumer-code-dir>...
#                       [--old <version> | --package <package-name>] [--out <dir>] [--src <path-in-sdk>]
#                       [--exclude <path-in-sdk>]... [--api <path-in-sdk>] [--registry <url>]
#                       [--limits-regex <regex>] [--comment-regex <regex>]
#
#   --sdk      Where the SDK's source comes from, in one of these forms:
#                a git checkout, or a git URL (cloned into <out>/sdk-src): --old and --new are tags or commits.
#                  A partial clone (--filter=blob:none) works: the files both versions need come in one request.
#                npm:<package>: the tarball of each version from the npm registry (--registry). The package
#                  carries src/ beside dist/, and src/ is what is compared. --package defaults to <package>.
#                a folder (not a git checkout) of bundled source: one entry per version, a folder or a .zip,
#                  .tar.gz or .tgz, named <version>, v<version>, or ending in -<version>, _<version> or
#                  .<version>.
#              --sdk can be left out when --old and --new are paths themselves: each a folder or an archive
#              (.zip, .tar.gz, .tgz) of that version's source.
#   --old      The version you upgrade from: a tag or commit, a version (npm: or a folder), or a path. Or give
#              --package <name>: the version is read from that package's entry in the project's package.json
#              files. A tag "v<version>" is tried too.
#   --new      The version you upgrade to, in the same forms.
#   --project  Folder of the code you upgrade. Repeatable: give the test folder too.
#   --src      SDK folder to compare. Default: the one folder that has both core/ and resources/ (the one named
#              src when there are several), or else the one with core/ and client.ts.
#   --exclude  SDK folder to leave out; repeatable. Default when --src is detected: <src>/core.
#   --api      SDK folder of the API group modules. Default: <src>/resources.
#   --out      Where the files go. Default: ${TMPDIR:-/tmp}/sdk-upgrade-diff-<new>.
#   --registry The npm registry. Default: https://registry.npmjs.org.
#
# Writes to --out (the summary it prints says what to do with each file):
#   used-files.txt    the changed files your code uses: those declaring a name it uses, those it reaches through
#                     a member it reads or sets (also through a file that did not change), and the API group
#                     module and the types in the signature of each operation it calls. Every line the script
#                     adds has its reason on a '#' line above it. Add files it missed the same way, then run the
#                     same command again: your lines are kept, the rest rebuilt.
#   used-diff.txt     the diff of every file in used-files.txt, 3 lines of context, TSDoc-only hunks left out
#   doc-diff.txt      the hunks with a TSDoc or comment change that used-diff.txt does not show, minus hunks
#                     whose only such change is a link
#   removed-used.txt  every member and name your code uses that the new version removes: its declaration and
#                     TSDoc at the old tag, where your code uses it, and the members the same file adds
#   limits-used.txt   every hunk in which a value limit (.check(...)), a default or a wire key changed, in the
#                     files of used-files.txt
#   limits-other.txt  the other files with such a hunk: your code neither names nor reaches them (their hunks
#                     are in .work/limits.txt)
#   enum-values.txt   every enum in used-files.txt: the values added or dropped since the old tag, and the full list
#                     at the new tag for an enum that is new, that changed, or that is the new type of a member
#                     whose type changed (an unchanged enum your code already used gets one line)
#   no-code-change.txt  files in used-files.txt with no hunk in used-diff.txt (TSDoc only, or no change)
#   added.txt         files the new version adds (a renamed file is listed here under its new name)
#   removed.txt       files the new version removes (and renamed files, under their old name)
#
# Runs on Windows, macOS and Linux. Needs bash 3.2 or later (macOS's own is fine), git 2.30 or later, awk and
# sort; to download a package, curl or wget; to open an archive, unzip, a tar that reads zip files (Windows 10+,
# macOS) or python3. On Windows, run it with Git's bash, not WSL's: from PowerShell or cmd, plain `bash` can start
# WSL, where Windows paths do not exist. One launch line that picks the right bash on every OS (the space after "!" keeps
# interactive bash and zsh from reading "!bash" as a history expansion):
#   git -c "alias.sdk-upgrade-diff=! bash '<path>/sdk-upgrade-diff.sh'" sdk-upgrade-diff --sdk ... --new ... --project ...
# Paths may use / or \ on Windows; paths reach awk through the environment, never "awk -v", which eats backslashes.
# Exit codes: 0 done, 2 bad arguments or tools, 3 git failed.
set -euo pipefail

die() { echo "sdk-upgrade-diff: $*" >&2; exit 2; }

sdk= old= new= out= src= api= package= ext=ts registry=https://registry.npmjs.org
projects=()
excludes=()
limits_regex='\.check\(|s\.defaulted\(|s\.fallback\(|_keysMap'
comment_regex='^[[:space:]]*(/\*\*|\*|//)'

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
    --registry) registry=${2%/}; shift 2 ;;
    --limits-regex) limits_regex=${2:?}; shift 2 ;;
    --comment-regex) comment_regex=${2:?}; shift 2 ;;
    -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
done

# git diff -I (leave out TSDoc-only hunks) needs git 2.30 or later.
gv=$(git --version | awk '{ split($3, v, "."); print v[1] * 1000 + v[2] }')
[ "${gv:-0}" -ge 2030 ] || die "needs git 2.30 or later; found: $(git --version)"

case "$sdk" in npm:*) [ -n "${sdk#npm:}" ] || die "--sdk npm: needs a package name: npm:<name>"
                      package=${package:-${sdk#npm:}} ;; esac
[ -n "$new" ] && [ ${#projects[@]} -gt 0 ] || die "--new and --project are required (see --help)"
[ -n "$old" ] || [ -n "$package" ] || die "give --old <version>, or --package <name> to read it from the project (see --help)"
for p in "${projects[@]}"; do [ -d "$p" ] || die "--project is not a folder: $p"; done

# The old version: read it from the package's entry in the project's package.json files ("name": "^1.2.3"); the
# first version number of the range is taken.
if [ -z "$old" ]; then
  old=$(for p in "${projects[@]}"; do find "$p" \( -name .git -o -name node_modules \) -prune -o -type f -name package.json -print; done \
    | while IFS= read -r f; do
        PKG="$package" awk '{ sub(/\r$/, ""); key = "\"" ENVIRON["PKG"] "\""; i = index($0, key); if (!i) next
            rest = substr($0, i + length(key)); if (rest !~ /^[ \t]*:[ \t]*"/) next
            sub(/^[ \t]*:[ \t]*"/, "", rest); sub(/".*/, "", rest)
            if (match(rest, /[0-9]+\.[0-9]+(\.[0-9A-Za-z.+-]+)?/) && substr(rest, 1, RSTART - 1) ~ /^[ =~^v<>]*$/) print substr(rest, RSTART, RLENGTH) }' "$f"
      done | sort -u)
  [ -n "$old" ] || die "no dependency on $package with a version in the project's package.json files; pass --old"
  [ "$(printf '%s\n' "$old" | grep -c .)" = 1 ] || die "the project depends on more than one version of $package ($(echo $old)); pass --old"
fi
[ "${old#v}" != "${new#v}" ] || die "--old and --new are the same version ($new): when the project already references $new, pass --old <the version you upgrade from>"
[ -n "$sdk" ] || { [ -e "$old" ] && [ -e "$new" ]; } || die "--sdk is required unless --old and --new are both paths (see --help)"

# A name for a version, fit for a tag and a file name: a path's last part without its archive extension.
label() {
  local b=${1//\\//}; b=${b%/}; b=${b##*/}
  case "$b" in *.tar.gz) b=${b%.tar.gz} ;; *.zip|*.tgz|*.tar) b=${b%.*} ;; esac
  printf '%s' "${b:-sdk}" | tr -c 'A-Za-z0-9._-' '_'
}
out=${out:-${TMPDIR:-/tmp}/sdk-upgrade-diff-$(label "$new")}
mkdir -p "$out"
case "$out" in /*|[A-Za-z]:*) ;; *) out="$(pwd)/$out" ;; esac
work="$out/.work"
rm -rf "$work"; mkdir -p "$work"
srcs="$out/.sources"   # downloaded packages, unpacked archives and exported source, rebuilt every run

# --- Each version's source. from_version sets R_KIND to "git" (R_REPO, R_REV) or "tree" (R_TREE, a folder). ---
gitfail() { echo "sdk-upgrade-diff: $*" >&2; exit 3; }
norm_url() { printf '%s' "$1" | tr 'A-Z' 'a-z' | sed -e 's#/*$##' -e 's#\.git$##'; }
fetched=" "
# Clones a git URL into <out>/sdk-src, or fetches into the clone an earlier run made, once a run. Sets R_REPO.
# Returns 1 when git fails.
clone() {
  local url=$1 d="$out/sdk-src"
  if git -C "$d" rev-parse --git-dir >/dev/null 2>&1 \
     && [ "$(norm_url "$(git -C "$d" config --get remote.origin.url || true)")" = "$(norm_url "$url")" ]; then
    case "$fetched" in *" $d "*) ;; *) git -C "$d" fetch --quiet --tags origin || git -C "$d" fetch --quiet --tags origin || return 1 ;; esac
  else
    # One retry: a dropped connection is common on large clones.
    { rm -rf "$d"; git clone --quiet --no-checkout "$url" "$d"; } || { rm -rf "$d"; git clone --quiet --no-checkout "$url" "$d"; } || return 1
  fi
  fetched="$fetched$d "; R_REPO=$d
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
# The one folder an archive holds (an npm package's package/), or else the folder itself.
root_of() {
  local d=$1 e n=0 only=
  for e in "$d"/* "$d"/.[!.]*; do [ -e "$e" ] || continue; n=$((n + 1)); only=$e; done
  if [ "$n" = 1 ] && [ -d "$only" ]; then echo "$only"; else echo "$d"; fi
}
# A path given for a version: a folder, or an archive.
from_path() {
  local p=$1
  if [ -d "$p" ]; then R_KIND=tree; R_TREE=$p; return 0; fi
  [ -f "$p" ] || die "not a folder or an archive: $p"
  unpack "$p" "$srcs/$slot-unpacked"
  R_KIND=tree; R_TREE=$(root_of "$srcs/$slot-unpacked")
}
# A version of a package from the npm registry: the tarball its version document names (dist.tarball), or else
# the registry's usual path to it, <registry>/<name>/-/<base>-<version>.tgz. A package built from this SDK's
# package.json carries src/ beside dist/.
from_npm() {
  local id=$1 v=${2#v} url=
  mkdir -p "$srcs"
  echo "sdk-upgrade-diff: looking up $id $v in $registry" >&2
  # A scoped name's slash is sent as %2f, as the registry takes it. A registry without the document is not an
  # error: the usual path is tried next.
  if fetch_url "$registry/$(printf '%s' "$id" | sed 's#/#%2f#')/$v" "$srcs/$slot-version.json" 2>/dev/null; then
    url=$(tr -d '\r\n' < "$srcs/$slot-version.json" | sed -n 's/.*"tarball"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
  fi
  [ -n "$url" ] || url="$registry/$id/-/${id##*/}-$v.tgz"
  echo "sdk-upgrade-diff: $v: source is $url" >&2
  fetch_url "$url" "$srcs/$slot.tgz" || die "cannot download $id $v from $registry (check the name and version, or pass --registry)"
  from_path "$srcs/$slot.tgz"
}
# One folder or archive in the bundle folder --sdk for a version.
from_bundle() {
  local v=${1#v} e b
  for e in "$sdk"/*; do
    b=${e##*/}
    case "$b" in *.tar.gz) b=${b%.tar.gz} ;; *.zip|*.tgz|*.tar) b=${b%.*} ;; esac
    case "$b" in "$v"|"v$v"|*[-_.]"$v"|*[-_.]"v$v") from_path "$e"; return 0 ;; esac
  done
  die "no folder or archive for version $v in $sdk (entries: $(ls "$sdk" | tr '\n' ' '))"
}
from_version() {
  R_KIND= R_REPO= R_REV= R_TREE=
  if [ -e "$1" ]; then from_path "$1"; return 0; fi
  case "$sdk" in
    npm:*) from_npm "${sdk#npm:}" "$1" ;;
    http://*|https://*|ssh://*|git@*|file://*) clone "$sdk" || gitfail "git clone or fetch of $sdk failed"; git_rev "$1" ;;
    *) if git -C "$sdk" rev-parse --git-dir >/dev/null 2>&1; then R_REPO=$sdk; git_rev "$1"
       elif [ -d "$sdk" ]; then from_bundle "$1"
       else die "--sdk is not a git checkout, a git URL, npm:<name> or a folder: $sdk"; fi ;;
  esac
}

rm -rf "$srcs"; mkdir -p "$srcs"
keep() { eval "${1}_kind=\$R_KIND ${1}_repo=\$R_REPO ${1}_rev=\$R_REV ${1}_tree=\$R_TREE"; }
slot=old; from_version "$old"; keep o
slot=new; from_version "$new"; keep n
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
  # Build output is not the SDK: the node_modules/ of a copy that was installed would read as files a version
  # adds or removes.
  mkdir -p "$sdk/.git/info" && printf '%s\n' node_modules/ > "$sdk/.git/info/exclude" || gitfail "writing $sdk/.git/info/exclude failed"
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

# The SDK folder to compare: the one folder that has both a core/ runtime folder and a resources/ folder (APIMatic
# TypeScript SDKs: src/), the one named src when there are several (a package's dist/ holds compiled copies); or
# else, for an SDK with no API groups, whose operations are on its client, the one with a core/ folder and a
# client.ts (dist/ holds client.js).
if [ -z "$src" ]; then
  git -C "$sdk" ls-tree -r --name-only "$new" | awk '{ files[$0]; n = split($0, p, "/"); d = "."; dirs[d]
      for (i = 1; i < n; i++) { d = (i == 1) ? p[1] : d "/" p[i]; dirs[d] } }
    END { for (d in dirs) { q = (d == ".") ? "" : d "/"; if (!((q "core") in dirs)) continue
            if ((q "resources") in dirs) print "both\t" d; else if ((q "client.ts") in files) print "client\t" d } }' \
    | sort > "$work/src-cands.tsv" || gitfail "git ls-tree $new failed"
  cands=$(awk -F '\t' '$1 == "both" { print $2 }' "$work/src-cands.tsv")
  [ -n "$cands" ] || cands=$(awk -F '\t' '$1 == "client" { print $2 }' "$work/src-cands.tsv")
  if [ "$(printf '%s\n' "$cands" | grep -c .)" -gt 1 ]; then
    named=$(printf '%s\n' "$cands" | grep -E '(^|/)src$' || true); [ -z "$named" ] || cands=$named
  fi
  [ "$(printf '%s\n' "$cands" | grep -c .)" = 1 ] || die "cannot tell which SDK folder to compare; pass --src (candidates: $(echo ${cands:-none}))"
  src=$cands
  [ "$src" = . ] && pre= || pre="$src/"
  [ ${#excludes[@]} -gt 0 ] || excludes=("${pre}core")
else
  src=${src%/}; [ "$src" = . ] && pre= || pre="$src/"
fi
api=${api:-${pre}resources}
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
# Joins a member whose type the formatter wraps ("name?:" with "| A" and "| B" on the lines below, or a type
# that breaks after an open "<", "(" or "[") into one line, up to the line that ends it with ";" or ",". Reads
# "<prefix>:<line>" lines and keeps the prefix; awk -v key=<n> says how many ':'-separated fields it has.
join_awk='
  function depth(s,   t) { t = s; gsub(/=>/, "", t); return gsub(/[[(<]/, "", t) - gsub(/[])>]/, "", t) }
  function head(l) { return l ~ /^[ \t]+(readonly[ \t]+)?[A-Za-z_$][A-Za-z0-9_$]*\??[ \t]*:/ }
  function opens(l,   r) { r = l; sub(/^[^:]*:[ \t]*/, "", r); return r == "" || (depth(l) > 0 && l !~ /\{[ \t]*$/) }
  function split_key(line,   i, k, r) { r = line; pre = ""
    for (k = 0; k < key; k++) { i = index(r, ":"); pre = pre substr(r, 1, i); r = substr(r, i + 1) }
    return r }
  { sub(/\r$/, ""); l = split_key($0) }
  open && pre == opre { t = l; sub(/^[ \t]+/, "", t); sub(/[ \t]+$/, "", t); acc = acc " " t; d += depth(l)
    if ((d <= 0 && l ~ /[;,][ \t]*$/) || ++n >= 40) { print opre acc; open = 0 }; next }
  open { print opre acc; open = 0 }
  head(l) && opens(l) { open = 1; opre = pre; acc = l; sub(/[ \t]+$/, "", acc); d = depth(l); n = 0; next }
  { print pre l }
  END { if (open) print opre acc }'
# git grep over every project's source files (tracked and untracked, minus what .gitignore ignores, such as
# node_modules/ and dist/); --no-index when a project is not a git checkout. "-n" output starts with the project
# folder.
proj_grep() {
  local p loc=
  case " $* " in *" -n "*) loc=1 ;; esac
  for p in "${projects[@]}"; do
    if git -C "$p" rev-parse --git-dir >/dev/null 2>&1; then
      git -C "$p" grep --untracked "$@" -- '*.ts' '*.tsx' '*.mts' '*.cts' '*.js' '*.jsx' '*.mjs' '*.cjs' ':!*.d.ts' || true
    else
      git -C "$p" grep --no-index --exclude-standard "$@" -- '*.ts' '*.tsx' '*.mts' '*.cts' '*.js' '*.jsx' '*.mjs' '*.cjs' ':!*.d.ts' || true
    fi | P="$p/" awk -v loc="$loc" '{ sub(/\r$/, ""); print (loc ? ENVIRON["P"] : "") $0 }'
  done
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
# Prints "path<TAB>reason" for each name of stdin ("name<TAB>reason") that a file of the list $1 (default: the
# changed files) declares at either tag.
token_files() {
  awk -F '\t' 'FILENAME == ARGV[1] { sub(/\r$/, ""); in_list[$0]; next }
    FILENAME == ARGV[2] { if ($2 in in_list) f[$1] = f[$1] SUBSEP $2; next }
    ($1 in f) { n = split(substr(f[$1], 2), ps, SUBSEP); for (i = 1; i <= n; i++) print ps[i] "\t" $2 }' \
    "${1:-$work/changed.txt}" "$work/decls.tsv" -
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

# The names each module exports at either tag, those of a namespace (an API group's request and error types)
# included, as "name<TAB>path". A module's file name is not its type's name, so names are looked up here.
decl_re='^[[:space:]]*export[[:space:]]+((declare|default|abstract|async)[[:space:]]+)*(type|const|let|var|class|interface|function|enum|namespace)[[:space:]]+[A-Za-z_$]'
decls_at() {
  git -C "$sdk" grep -E "$decl_re" "$1" -- "${spec[@]}" 2>/dev/null | awk -v ext=".$ext" '
    { sub(/\r$/, ""); i = index($0, ":"); r = substr($0, i + 1); j = index(r, ":"); path = substr(r, 1, j - 1); l = substr(r, j + 1)
      if (substr(path, length(path) - length(ext) + 1) != ext) next
      sub(/^[ \t]*export[ \t]+/, "", l); while (sub(/^(declare|default|abstract|async)[ \t]+/, "", l)) {}
      sub(/^(type|const|let|var|class|interface|function|enum|namespace)[ \t]+/, "", l)
      if (!match(l, /^[A-Za-z_$][A-Za-z0-9_$]*/)) next
      print substr(l, 1, RLENGTH) "\t" path }' || true
}
decls_at "$old" | sort -u > "$work/decls-old.tsv"
decls_at "$new" | sort -u > "$work/decls-new.tsv"
sort -u "$work/decls-old.tsv" "$work/decls-new.tsv" > "$work/decls.tsv"

# A member: a property of a type literal or an interface ("name: Type;", "name?: Type;", "readonly name: T;"),
# a key of a schema's shape ("name: s.string(),") or an entry of an enum object ('  Name: "value",'). A key of an
# object literal in a method body is none of these.
member_awk='
  function member(l,   name, type) {
    if (!match(l, /^[ \t]+(readonly[ \t]+)?[A-Za-z_$][A-Za-z0-9_$]*\??[ \t]*:[ \t]*[^ \t]/)) return 0
    name = l; sub(/^[ \t]+/, "", name); sub(/^readonly[ \t]+/, "", name); sub(/\??[ \t]*:.*$/, "", name)
    type = l; sub(/^[^:]*:[ \t]*/, "", type); sub(/[ \t]*[;,][ \t]*$/, "", type)
    if (l !~ /;[ \t]*$/ && type !~ /^s\./ && l !~ /^  [A-Za-z_$][A-Za-z0-9_$]*:[ \t]*("[^"]*"|-?[0-9][0-9.]*),[ \t]*$/) return 0
    mname = name; mtype = type; return 1
  }'

# 1. Every changed file, and the names it exports. --no-renames: a renamed file is listed under its old name and
#    its new one, so code that names the old type still finds it (git's rename pairs are kept in .work/renames.tsv).
g diff --no-renames --name-only --output="$work/changed.txt" "$old" "$new" -- "${spec[@]}"
awk -F '\t' 'FILENAME == ARGV[1] { c[$0]; next } ($2 in c) { print $1 }' "$work/changed.txt" "$work/decls.tsv" \
  | sort -u > "$work/names.txt"

# 2. The names the consumer code uses: whole word, case-sensitive.
if [ -s "$work/names.txt" ]; then
  proj_grep -h -o -w -F -f "$work/names.txt" | sort -u > "$work/used-names.txt"
else
  : > "$work/used-names.txt"
fi

# 3. The changed files your code uses. Lines already in used-files.txt (yours and their '#' notes) are kept.
#    An unchanged file your code uses is not listed, but step 3c still looks inside it (.work/walk.txt): a
#    response that did not change can hold a list of a model that did.
touch "$out/used-files.txt"
: > "$work/walk.txt"
g ls-tree -r --name-only "$new" -- "$src" | awk 'FILENAME == ARGV[1] { if (NF) ex[$0 "/"]; next }
  { for (e in ex) if (index($0, e) == 1) next; print }' <(printf '%s\n' "${excludes[@]+"${excludes[@]}"}") - > "$work/all-files.txt"
sort -u "$work/changed.txt" "$work/all-files.txt" > "$work/index.txt"
awk -F '\t' 'FILENAME == ARGV[1] { c[$0]; next } ($2 in c) { print $1 }' "$work/all-files.txt" "$work/decls.tsv" \
  | sort -u > "$work/all-names.txt"
if [ -s "$work/all-names.txt" ]; then
  proj_grep -h -o -w -F -f "$work/all-names.txt" | sort -u > "$work/used-all-names.txt"
else
  : > "$work/used-all-names.txt"
fi
awk '{ print $0 "\tnamed in your code" }' "$work/used-all-names.txt" | token_files "$work/all-files.txt" | sort -u -t "$(printf '\t')" -k1,1 | route
#    a. Named: a changed file that exports a name your code uses (also a file the new version deletes).
awk '{ print $0 "\tnamed in your code" }' "$work/used-names.txt" | token_files "$work/changed.txt" | sort -u -t "$(printf '\t')" -k1,1 | append_used

#    b. Called: the API group module of each operation the code calls, and the files of the types in that
#       operation's signature at either tag. A call is ".operation(" on any receiver: client.group.operation(...),
#       but also a variable the group was saved in (const group = client.group; group.operation(...)), a field
#       (this.group.operation(...)) or a call on the next line (client.group\n .operation(...)). It counts for
#       each API group module that has an operation of that name and that your code reaches: it names a class the
#       module exports (a type or an import) or a getter of the client of that class (client.group, declared
#       "get <group>(): <Group> {").
sdk_grep 'get[[:space:]]+[A-Za-z_$][A-Za-z0-9_$]*\(\)[[:space:]]*:[[:space:]]*[A-Za-z_$][A-Za-z0-9_$]*[[:space:]]*\{' "${spec[@]}" \
  | API="$api/" awk '{ sub(/\r$/, ""); i = index($0, ":"); r = substr($0, i + 1); j = index(r, ":"); if (index(substr(r, 1, j - 1), ENVIRON["API"]) == 1) next
      l = $0; sub(/^.*get[ \t]+/, "", l); a = l; sub(/\(.*/, "", a); c = l; sub(/^[^)]*\)[ \t]*:[ \t]*/, "", c); sub(/[^A-Za-z0-9_$].*$/, "", c); print c "\t" a }' \
  | sort -u > "$work/accessor-classes.tsv"
API="$api/" awk -F '\t' 'FILENAME == ARGV[1] { if (index($2, ENVIRON["API"]) == 1) f[$1] = f[$1] SUBSEP $2; next }
  ($1 in f) { n = split(substr(f[$1], 2), ps, SUBSEP); for (i = 1; i <= n; i++) print $2 "\t" ps[i] }' \
  "$work/decls.tsv" "$work/accessor-classes.tsv" | sort -u > "$work/accessors.tsv"
# The operations of each API group module at either tag, "path<TAB>operation": the methods of its classes, at
# the class body's indent.
sdk_grep '^(  |'"$(printf '\t')"')(async[[:space:]]+)?[a-z_$][A-Za-z0-9_$]*[[:space:]]*(<[^>]*>)?\(' "$api" \
  | awk -v ext=".$ext" '{ sub(/\r$/, ""); i = index($0, ":"); r = substr($0, i + 1); j = index(r, ":"); path = substr(r, 1, j - 1); l = substr(r, j + 1)
      if (substr(path, length(path) - length(ext) + 1) != ext) next
      sub(/^[ \t]+(async[ \t]+)?/, "", l); sub(/[^A-Za-z0-9_$].*$/, "", l); if (l != "constructor") print path "\t" l }' \
  | sort -u > "$work/api-ops.tsv"
: > "$work/calls.tsv"
if [ -s "$work/api-ops.tsv" ]; then
  # The words that reach a module, "word<TAB>path": the classes it exports and the client getters of their type.
  API="$api/" awk -F '\t' 'index($2, ENVIRON["API"]) == 1 && $1 ~ /^[A-Z]/' "$work/decls.tsv" > "$work/api-words.tsv"
  cat "$work/accessors.tsv" >> "$work/api-words.tsv"
  cut -f1 "$work/api-words.tsv" | sort -u > "$work/api-words.txt"
  proj_grep -h -o -w -F -f "$work/api-words.txt" | sort -u > "$work/used-api-words.txt"
  awk -F '\t' 'FILENAME == ARGV[1] { u[$0]; next } ($1 in u) { print $2 }' "$work/used-api-words.txt" "$work/api-words.tsv" \
    | sort -u > "$work/used-api.txt"
  # The names your code calls with a dot before them, then the operations they are, labelled by the client getter
  # that reaches the module, or else the module's name.
  proj_grep -h -o -E '\.[[:space:]]*[A-Za-z_$][A-Za-z0-9_$]*[[:space:]]*(<[^<>()]*>)?[[:space:]]*\(' \
    | awk '{ s = $0; sub(/^\.[ \t]*/, "", s); sub(/[^A-Za-z0-9_$].*$/, "", s); print s }' | sort -u > "$work/called-names.txt"
  awk -F '\t' -v ext=".$ext" 'FILENAME == ARGV[1] { called[$0]; next } FILENAME == ARGV[2] { reached[$0]; next }
    FILENAME == ARGV[3] { if (!($2 in label)) label[$2] = $1; next }
    ($1 in reached) && ($2 in called) { l = label[$1]; if (l == "") { l = $1; sub(/.*\//, "", l); l = substr(l, 1, length(l) - length(ext)) }
      print $1 "\t" l "." $2 }' "$work/called-names.txt" "$work/used-api.txt" "$work/accessors.tsv" "$work/api-ops.tsv" \
    | sort -u > "$work/calls.tsv"
fi
if [ -s "$work/calls.tsv" ]; then
  awk -F '\t' '{ ops[$1] = ops[$1] ", " $2 } END { for (p in ops) print p "\toperation your code calls: " substr(ops[p], 3) }' \
    "$work/calls.tsv" | awk -F '\t' 'FILENAME == ARGV[1] { ch[$0]; next } ($1 in ch)' "$work/changed.txt" - | sort | append_used
  cut -f1 "$work/calls.tsv" | sort -u | while IFS= read -r p; do
    for t in "$old" "$new"; do
      git -C "$sdk" show "$t:$p" 2>/dev/null | CALLS="$(awk -F '\t' -v p="$p" '$1 == p { print $2 }' "$work/calls.tsv" | paste -sd' ' -)" awk '
        BEGIN { n = split(ENVIRON["CALLS"], cs, " "); for (k = 1; k <= n; k++) { split(cs[k], w, "."); want[w[2]] = cs[k] } }
        { sub(/\r$/, "") }
        !insig && match($0, /^[ \t]+(async[ \t]+)?[A-Za-z_$][A-Za-z0-9_$]*[ \t]*(<[^>]*>)?\(/) {
          op = $0; sub(/^[ \t]+(async[ \t]+)?/, "", op); sub(/[^A-Za-z0-9_$].*$/, "", op)
          if (op in want) { insig = 1; depth = 0; sig = "" } }
        insig { sig = sig " " $0; t = $0; o = gsub(/\(/, "(", t); c = gsub(/\)/, ")", t); depth += o - c
          if (depth <= 0 && $0 ~ /\{[ \t]*$/) { insig = 0; gsub(/[^A-Za-z0-9_$]+/, " ", sig); m = split(sig, tk, " ")
            for (k = 1; k <= m; k++) if (tk[k] ~ /^[A-Z]/) print tk[k] "\trequest or response of " want[op] " (your code calls it)" } }'
    done
  done | token_files "$work/index.txt" | sort -u -t "$(printf '\t')" -k1,1 | route
fi

#    c. Reached: the type of every member your code reads or sets (its name appears in your code) in a file
#       already listed or in .work/walk.txt, at either tag; repeated for the files that adds, up to 4 levels. A
#       changed file is listed and an unchanged one walked through; an unchanged one is listed too when it is
#       the new type of a member whose type changed (a string that became an enum: the enum module can be older
#       than both tags).
: > "$work/visited.txt"
for depth in 1 2 3 4; do
  { list_used; cat "$work/walk.txt"; } \
    | awk 'FILENAME == ARGV[1] { v[$0]; next } NF && !($0 in v) && !s[$0]++' "$work/visited.txt" - > "$work/frontier.txt"
  to_array < "$work/frontier.txt"
  [ ${#used[@]} -gt 0 ] || break
  cat "$work/frontier.txt" >> "$work/visited.txt"
  { git -C "$sdk" grep -E '^' "$old" -- "${used[@]}" || true; git -C "$sdk" grep -E '^' "$new" -- "${used[@]}" || true; } \
    | awk -v key=2 "$join_awk" | awk -v o="$old" "$member_awk"'
    { sub(/\r$/, ""); i = index($0, ":"); tag = (substr($0, 1, i - 1) == o) ? "o" : "n"; r = substr($0, i + 1); j = index(r, ":"); path = substr(r, 1, j - 1); line = substr(r, j + 1)
      if (!member(line)) next
      t = mtype; gsub(/[^A-Za-z0-9_$]+/, " ", t); m = split(t, tk, " ")
      print mname "\t-\t" path "\t" tag
      for (k = 1; k <= m; k++) if (tk[k] ~ /^[A-Z]/) print mname "\t" tk[k] "\t" path "\t" tag }' | sort -u > "$work/members.tsv"
  cut -f1 "$work/members.tsv" | sort -u > "$work/member-names.txt"
  if [ -s "$work/member-names.txt" ]; then proj_grep -h -o -w -F -f "$work/member-names.txt" | sort -u > "$work/used-members.txt"
  else : > "$work/used-members.txt"; fi
  awk -F '\t' 'FILENAME == ARGV[1] { u[$0]; next } FNR == 1 { pass++ }
    pass == 1 && $4 == "o" { had[$3 SUBSEP $1]; was[$3 SUBSEP $1 SUBSEP $2]; next }
    pass == 2 && ($1 in u) && $4 == "n" && $2 != "-" && (($3 SUBSEP $1) in had) && !(($3 SUBSEP $1 SUBSEP $2) in was) {
      print $2 "\tthe type of " $1 " in " $3 " changed to " $2 " (your code uses " $1 ")" }' \
    "$work/used-members.txt" "$work/members.tsv" "$work/members.tsv" | token_files "$work/all-files.txt" | sort -u -t "$(printf '\t')" -k1,1 | append_used
  awk -F '\t' 'FILENAME == ARGV[1] { u[$0]; next } ($1 in u) && $2 != "-" { print $2 "\treached through " $1 " in " $3 " (your code uses " $1 ")" }' \
    "$work/used-members.txt" "$work/members.tsv" | token_files "$work/index.txt" | sort -u -t "$(printf '\t')" -k1,1 | route
done

#    d. Lines that name no file at either tag.
list_used | awk -v o="$old" -v n="$new" '{ print o ":" $0; print n ":" $0 }' | git -C "$sdk" cat-file --batch-check 2>/dev/null \
  | awk '/ missing$/ { s = $0; sub(/ missing$/, "", s); i = index(s, ":"); p = substr(s, i + 1); miss[p]++ } END { for (p in miss) if (miss[p] == 2) print p }' \
  | sort > "$work/missing.txt" || true
to_array < <(list_used)
list_used > "$work/used.txt"

# 4. The diff of every used file. Hunks that change only TSDoc or comments are left out of it; doc-diff.txt has
#    every hunk of the full diff with such a change that used-diff.txt does not show (a TSDoc change a few lines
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
      doc = 1; k = body; gsub(/(https?:\/\/[^ )>`]*|\{@link[^}]*\})/, "", k); gsub(/[[:space:]]+/, " ", k); cnt[k] += (c == "+") ? 1 : -1 }
    END { flush() }' "$out/used-diff.txt" "$work/full-diff.txt" > "$out/doc-diff.txt"
else
  : > "$out/used-diff.txt"; : > "$out/no-code-change.txt"; : > "$out/doc-diff.txt"
fi

# 5. Changed limits, defaults and wire keys anywhere in the compared folder, with the schema and property around
#    them; then split by whether the file is in used-files.txt.
g diff --diff-filter=MR -U2 -I"$comment_regex" -G"$limits_regex" --output="$work/limits.txt" "$old" "$new" -- "${spec[@]}"
: > "$out/limits-other.txt"
OTHER="$out/limits-other.txt" awk 'BEGIN { other = ENVIRON["OTHER"] } FILENAME == ARGV[1] { u[$0]; next }
  /^diff --git / { p = $0; sub(/^.* b\//, "", p); a = $3; sub(/^a\//, "", a); keep = (p in u) || (a in u); if (!keep) print p > other }
  keep' "$work/used.txt" "$work/limits.txt" > "$out/limits-used.txt"

# 6. Files the new version adds and removes.
g diff --no-renames --diff-filter=A --name-only --output="$out/added.txt" "$old" "$new" -- "${spec[@]}"
g diff --no-renames --diff-filter=D --name-only --output="$out/removed.txt" "$old" "$new" -- "${spec[@]}"
g diff -M --diff-filter=R --name-status --output="$work/renames-raw.txt" "$old" "$new" -- "${spec[@]}"
# git pairs small look-alike files by content. Keep a pair only when the names are related: one holds the other,
# or they share a prefix of half the shorter name.
awk -F '\t' -v ext=".$ext" 'function nm(p) { sub(/.*\//, "", p); return substr(p, 1, length(p) - length(ext)) }
  { a = nm($2); b = nm($3); s = (length(a) < length(b)) ? length(a) : length(b)
    for (k = 0; k < s && substr(a, k + 1, 1) == substr(b, k + 1, 1); k++);
    if (index(a, b) || index(b, a) || k * 2 >= s) print $2 "\t" $3 }' "$work/renames-raw.txt" > "$work/renames.tsv"

# 7. What your code uses that the new version removes: names declared in a '-' line of used-diff.txt and in no
#    '+' line of the same file (properties, methods, getters and exports), and used files the new version deletes.
#    A property whose type wraps is read joined, as in step 3c.
awk '/^[-+]/ && !/^(---|\+\+\+) / { print substr($0, 1, 1) ":" substr($0, 2); next } { print " :" $0 }' "$out/used-diff.txt" \
  | awk -v key=1 "$join_awk" | awk '{ s = substr($0, 1, 1); l = substr($0, 3); print (s == " ") ? l : s l }' > "$work/used-diff-joined.txt"
awk "$member_awk"'
  /^diff --git / { p = $0; sub(/^.* b\//, "", p); next }
  /^(---|\+\+\+) / { next }
  /^[-+]/ { s = substr($0, 1, 1); l = substr($0, 2); sub(/\r$/, "", l); n = ""
    if (l ~ /^[ \t]*(\/\*\*|\*|\/\/)/) next
    if (match(l, /^[ \t]*export[ \t]+((declare|default|abstract|async)[ \t]+)*(type|const|let|var|class|interface|function|enum|namespace)[ \t]+[A-Za-z_$]/)) {
      n = l; sub(/^[ \t]*export[ \t]+/, "", n); while (sub(/^(declare|default|abstract|async)[ \t]+/, "", n)) {}
      sub(/^[A-Za-z]+[ \t]+/, "", n); sub(/[^A-Za-z0-9_$].*$/, "", n) }
    else if (match(l, /^[ \t]+((public|static|readonly|async|get|set)[ \t]+)*[A-Za-z_$][A-Za-z0-9_$]*[ \t]*(<[^>]*>)?\(/)) {
      n = l; sub(/^[ \t]+/, "", n); while (sub(/^(public|static|readonly|async|get|set)[ \t]+/, "", n)) {}; sub(/[^A-Za-z0-9_$].*$/, "", n)
      if (n ~ /^(if|for|while|switch|return|catch|function|await|new|super|this|throw|typeof)$/) n = "" }
    else if (member(l)) n = mname
    if (n == "" || n ~ /^#/ || n == "constructor") next
    sub(/^[ \t]+/, "", l); print p "\t" n "\t" s "\t" l }' "$work/used-diff-joined.txt" > "$work/decl-changes.tsv"
awk -F '\t' '$3 == "-" { minus[$1 SUBSEP $2] } $3 == "+" { plus[$1 SUBSEP $2] }
  END { for (k in minus) if (!(k in plus)) { split(k, a, SUBSEP); print a[1] "\t" a[2] } }' "$work/decl-changes.tsv" | sort -u > "$work/removed-members.tsv"
# A used file the new version deletes: renamed (git pairs it with a file of a related name), moved (a name it
# exported is exported by another file at the new tag), or gone.
awk -F '\t' 'FILENAME == ARGV[1] { ren[$1] = $2; next }
  FILENAME == ARGV[2] { now[$1] = $2; next }
  FILENAME == ARGV[3] { had[$2] = had[$2] SUBSEP $1; next }
  FILENAME == ARGV[4] { r[$0]; next }
  ($0 in r) { b = $0; sub(/.*\//, "", b); kind = "module"
    if ($0 in ren) kind = "renamed:" ren[$0]
    else { n = split(substr(had[$0], 2), ns, SUBSEP); for (i = 1; i <= n; i++) if ((ns[i] in now) && now[ns[i]] != $0) { kind = "moved:" now[ns[i]]; break } }
    print $0 "\t" b "\t" kind }' \
  "$work/renames.tsv" "$work/decls-new.tsv" "$work/decls-old.tsv" "$out/removed.txt" "$work/used.txt" > "$work/removed-types.tsv"
cut -f2 "$work/removed-members.tsv" | sort -u > "$work/removed-names.txt"
if [ -s "$work/removed-names.txt" ]; then proj_grep -h -o -w -F -f "$work/removed-names.txt" | sort -u > "$work/removed-used-names.txt"
else : > "$work/removed-used-names.txt"; fi
# Prints the declaration of $3 in $1 at tag $2 with the TSDoc above it, through the line that ends it; for a
# module ($4 = module), its exports.
old_decl() {
  git -C "$sdk" show "$2:$1" 2>/dev/null | NAME="$3" awk -v kind="$4" -v tag="$2" '
    BEGIN { name = ENVIRON["NAME"]; gsub(/\$/, "\\$", name) }
    { sub(/\r$/, "") }
    kind == "module" { if ($0 ~ /^export[ \t]/) { print "  " $0; found = 1 }; next }
    state == 1 { print; t = $0; depth += gsub(/\(/, "(", t) - gsub(/\)/, ")", t); if ((depth <= 0 && $0 ~ /[{;,][ \t]*$/) || ++n >= 60) exit; next }
    /^[ \t]*(\/\*\*|\*)/ { buf = buf $0 "\n"; next }
    $0 ~ ("^[ \t]*export[ \t]+([a-z]+[ \t]+)*" name "([^A-Za-z0-9_$]|$)") || $0 ~ ("^[ \t]+((public|static|readonly|async|get|set)[ \t]+)*" name "[ \t]*(<[^>]*>)?\\(") \
      || $0 ~ ("^[ \t]+(readonly[ \t]+)?" name "\\??[ \t]*:") {
      printf "%s%s\n", buf, $0; found = 1; t = $0; depth = gsub(/\(/, "(", t) - gsub(/\)/, ")", t)
      if (depth <= 0 && $0 ~ /[{;,][ \t]*$/) exit; state = 1; next }
    { buf = "" }
    END { if (!found) print "  (declaration not found at " tag ")" }'
}
: > "$out/removed-used.txt"
{ awk -F '\t' 'FILENAME == ARGV[1] { gone[$1]; next } FILENAME == ARGV[2] { u[$0]; next }
    ($2 in u) && !($1 in gone) { print $1 "\t" $2 "\tmember" }' "$work/removed-types.tsv" "$work/removed-used-names.txt" "$work/removed-members.tsv"
  cat "$work/removed-types.tsv"; } | while IFS="$(printf '\t')" read -r path name kind; do
  {
    case "$kind" in
      moved:*) echo "=== $path: module $name is removed in $new, and $new exports its names from ${kind#moved:}"
               echo "    compare the two: git -C \"$repo\" diff $old:$path $new:${kind#moved:}"; echo; continue ;;
      renamed:*) echo "=== $path: module $name is renamed in $new: git pairs this file with ${kind#renamed:}"
               echo "    compare the two: git -C \"$repo\" diff $old:$path $new:${kind#renamed:}"; echo; continue ;;
    esac
    echo "=== $path: $kind $name is removed in $new"
    if [ "$kind" = module ]; then echo "--- what it exported at $old:"; else echo "--- at $old, with its TSDoc:"; fi
    old_decl "$path" "$old" "$name" "$kind"
    if [ "$kind" = module ]; then
      echo "--- where your code uses its names:"
      awk -F '\t' -v p="$path" '$2 == p { print $1 }' "$work/decls-old.tsv" | sort -u > "$work/module-names.txt"
      if [ -s "$work/module-names.txt" ]; then proj_grep -n -w -F -f "$work/module-names.txt" > "$work/uses.txt"; else : > "$work/uses.txt"; fi
    else
      echo "--- where your code uses '$name':"
      proj_grep -n -w -F -e "$name" > "$work/uses.txt"
    fi
    awk -v n="$(lines "$work/uses.txt")" 'NR <= 8 { print "  " $0 } END { if (n > 8) print "  ... and " n - 8 " more: search for it" ; if (n == 0) print "  (not found by name)" }' "$work/uses.txt"
    if [ "$kind" = member ]; then
      echo "--- names $new adds to the same file (candidates; see also added.txt and the file's operations):"
      awk -F '\t' -v p="$path" '$1 == p && $3 == "-" { m[$2] } $1 == p && $3 == "+" && !($2 in a) { a[$2] = $4 }
        END { for (k in a) if (!(k in m)) { print "  " a[k]; n++ } if (!n) print "  (none)" }' "$work/decl-changes.tsv" | sort
    fi
    echo
  } >> "$out/removed-used.txt"
done

# 8. Enum values: every entry "Name: value," of an "export const T = { ... } as const" object, in a used file. The
#    full list is printed for an enum that is new, that gained or dropped a value, or that is the new type of a
#    member whose type changed (used-files.txt's "the type of" lines): that is where your code maps strings to
#    members. An enum that is none of these gets one line.
awk '/^# the type of /{ t = 1; next } t && NF { print } { t = 0 }' "$out/used-files.txt" | sort -u > "$work/typed-enums.txt"
: > "$work/enums.tsv"
for p in ${used[@]+"${used[@]}"}; do
  for t in "$old" "$new"; do
    git -C "$sdk" show "$t:$p" 2>/dev/null | P="$p" awk -v tag="$t" -v o="$old" '
      { sub(/\r$/, "") }
      /^export[ \t]+const[ \t]+[A-Za-z_$][A-Za-z0-9_$]*[ \t]*=[ \t]*\{[ \t]*$/ { e = $0; sub(/^export[ \t]+const[ \t]+/, "", e); sub(/[^A-Za-z0-9_$].*$/, "", e); n = 0; next }
      e != "" && /^\}[ \t]*as[ \t]+const/ { for (k = 1; k <= n; k++) print buf[k]; e = ""; next }
      e != "" && /^\}/ { e = ""; next }
      e != "" && /^  ([A-Za-z_$][A-Za-z0-9_$]*|"[^"]*")[ \t]*:[ \t]*[^ \t]/ { m = $0; sub(/^[ \t]+/, "", m); v = m; sub(/[ \t]*:.*$/, "", m); sub(/^[^:]*:[ \t]*/, "", v); sub(/,[ \t]*$/, "", v)
        buf[++n] = (tag == o ? "o" : "n") "\t" ENVIRON["P"] "\t" e "\t" m "\t" v }' >> "$work/enums.tsv" || true
  done
done
awk -F '\t' -v o="$old" -v nw="$new" '
  FILENAME == ARGV[1] { sub(/\r$/, ""); typed[$0]; next }
  { key = $2 SUBSEP $3
    if ($1 == "o") { old[key, $4] = $5; hasold[key] = 1; if (!((key, $4) in oseen)) { oseen[key, $4]; oorder[key] = oorder[key] SUBSEP $4 } }
    else if (!((key, $4) in nv)) { if (!(key in types)) { plist[++np] = key; types[key] = $3; paths[key] = $2 }; order[key] = order[key] SUBSEP $4; nv[key, $4] = $5 } }
  END {
    for (q = 1; q <= np; q++) { k = plist[q]; p = paths[k]
      n = split(substr(order[k], 2), ms, SUBSEP); add = ""; line = ""; cnt = 0
      printf "=== %s (%s): %d values at %s%s\n", types[k], p, n, nw, (k in hasold) ? "" : ", none at " o " (new type, or not an enum there)"
      for (i = 1; i <= n; i++) if ((k in hasold) && !((k, ms[i]) in old)) add = add ", " ms[i] " " nv[k, ms[i]]
      drop = ""; d = split(substr(oorder[k], 2), os, SUBSEP); for (i = 1; i <= d; i++) if (!((k, os[i]) in nv)) drop = drop ", " os[i] " " old[k, os[i]]
      if (k in hasold) { print "  added since " o ": " (add == "" ? "none" : substr(add, 3)); print "  dropped since " o ": " (drop == "" ? "none" : substr(drop, 3)) }
      if ((p in typed) || !(k in hasold) || add != "" || drop != "") {
        for (i = 1; i <= n; i++) { line = line (cnt ? ", " : "  ") ms[i] " " nv[k, ms[i]]; if (++cnt == 6) { print line; line = ""; cnt = 0 } }
        if (cnt) print line
      } else print "  values unchanged, and your code already used this type: not listed (git show " nw ":" p ")"
      print ""
    } }' "$work/typed-enums.txt" "$work/enums.tsv" > "$out/enum-values.txt"

named=$(grep -c '^# named in your code$' "$out/used-files.txt" || true)
reached=$(grep -c -E '^# (reached through|the type of|request or response of|operation your code calls)' "$out/used-files.txt" || true)
yours=$(( ${#used[@]} - named - reached ))
[ "$yours" -ge 0 ] || yours=0
removed_n=$(grep -c '^=== ' "$out/removed-used.txt" || true)
enums_n=$(grep -c '^=== ' "$out/enum-values.txt" || true)
cat <<EOF
sdk-upgrade-diff: $old -> $new, compared $src (excluding: $excl_text); files in $out
SDK repository: $repo, with $old and $new as tags or commits. A declaration and its TSDoc at either version:
  git -C "$repo" show $new:<file>

Read each of these to the end, in parts if it is long. Never cut one short with head, tail or a filter:
  1. used-diff.txt      $(lines "$out/used-diff.txt") lines: the code changes in every SDK file your code uses
  2. removed-used.txt   $removed_n things your code uses that $new removes, each with its TSDoc at $old and the
                        names its file adds: replace each one (skill step 7)
  3. limits-used.txt    $(lines "$out/limits-used.txt") lines: value limits, defaults and wire keys that changed in the files your code uses
  4. doc-diff.txt       $(lines "$out/doc-diff.txt") lines: TSDoc that changed in those files and that used-diff.txt does not show
  5. enum-values.txt    $enums_n enums your code meets: the values added or dropped, and every value at $new for an enum
                        that is new, changed, or the new type of a member whose type changed
Check, then act:
  used-files.txt        ${#used[@]} files: $named named in your code, $reached reached by the script, $yours added by you.
                        Add any file your code reaches that is missing, with a '#' reason line above it, and run again
  limits-other.txt      $(lines "$out/limits-other.txt") files with a changed limit that your code neither names nor reaches: none to
                        act on unless your code builds one of those objects
  no-code-change.txt    $(lines "$out/no-code-change.txt") used files whose code did not change: TSDoc only (in doc-diff.txt), or
                        no change at all (such as an older enum that a member now has as its type)
  added.txt             $(lines "$out/added.txt") files $new adds: search them for replacements (skill step 7)
  removed.txt           $(lines "$out/removed.txt") files $new removes (the ones your code uses are in removed-used.txt)
$(lines "$work/changed.txt") SDK files changed; $(lines "$work/used-names.txt") of the $(lines "$work/names.txt") names they export appear in your code
EOF
if [ -s "$work/missing.txt" ]; then
  echo "WARNING: these lines of used-files.txt name no file at $old or $new; fix the path:"
  sed 's/^/  /' "$work/missing.txt"
fi
