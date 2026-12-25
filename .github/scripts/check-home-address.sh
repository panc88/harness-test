#!/usr/bin/env bash
# check-home-address.sh — refuse a change that adds a public IPv4 address.
#
# It does not know the operator's address and never needs to: it refuses ANY public IPv4 address
# that is not on a committed allowlist. The code below is the operator's check from his other
# repositories; only the comments at the top and the paths in the usage text differ.
#
# Usage:
#   .github/scripts/check-home-address.sh <base-ref> <head-ref>   # what each commit in base..head adds
#   .github/scripts/check-home-address.sh --census <ref>          # every occurrence in the tree at <ref>
#
# Exit: 0 no finding · 1 one or more findings · 3 usage or I/O error (NOTHING was checked).
#
# What a finding is, in change mode — for EVERY commit in base..head, against its parents:
#   * a file in the commit holds MORE occurrences of some public, unlisted IPv4 address than
#     the same file held in the commit's parent (a rename is followed to its old path; a copy
#     counts as new). For a merge: more than it held in ANY parent, so what a merge brings in
#     from the other side is not new, and what the merge itself adds is;
#   * the commit object itself — its message and its header lines — holds one;
#   * the name of a path the commit adds or renames holds one;
#   * an entry the commit changes is not a blob (a submodule link), so it cannot be read.
# A range that holds no commit is exit 3: swapped arguments must not read as a pass.
#
# --- Why this instrument is shaped the way it is ----------------------------------------
#   * EVERY COMMIT, not the net difference. A push uploads each commit. An address added in
#     one commit and taken out in the next never shows in base-to-head's difference, and is
#     on the remote all the same.
#   * COUNTS PER FILE, not "added lines". A register row is one long line; an in-cell append
#     shows the whole line as added, and a line-keyed guard would re-report every address the
#     row already carried. An occurrence is new only when the file's count for it rose.
#   * THE ALLOWLIST IS READ AT <base>, never at <head>. A change that adds an address and its
#     own allowlist line in one go does not authorise itself: the line counts once it is
#     merged, as its own reviewed change. A change that touches the allowlist says so loudly.
#   * THE ADDRESS IS NEVER PRINTED. A finding names the commit, the path and the lines, and
#     tags distinct addresses addr#1, addr#2 … in order of appearance. No hash of it either:
#     the IPv4 space is small enough to search. A PATH is printed masked: any run of digits
#     and dots holding three dots or more reads [masked], because a file's name can hold one.
#   * A ZERO IS NOT A CLEAN BILL. Every run first proves the extractor on built-in probes
#     (one public, one private, one allowlisted, and two above 2^31 that must stay distinct)
#     and stops with exit 3 if any reads wrong; and every run prints how many address-shaped tokens it saw, so "0 findings on
#     0 tokens" does not look like "0 findings on 400".
#   * NO OVERRIDE FLAG. There is no option that names another allowlist or skips a path.
#
# What counts as an address: four groups of one to three digits joined by single dots, each
# group 0-255, standing as a maximal run of digits and dots (a sentence's closing dot is not
# part of it). ONE five-group form is read too: address.port, as tcpdump and BSD netstat
# write it — four such groups and a fifth of 0-65535 count as the first four. A run of six
# groups or more is not an address. Leading zeros are read as decimal. NUL bytes are dropped
# first, so UTF-16 text is read too.
#
# "Public" is every address outside the special-purpose ranges below (the IANA IPv4
# special-purpose registry's private, shared, loopback, link-local, protocol, documentation,
# benchmarking, multicast and reserved blocks).
#
# STATED LIMITS, recorded rather than papered over:
#   * IPv4 dotted form only. IPv6, a dashed or reversed form (as in a provider's host name or
#     a PTR name), a decimal or hex form, and a host name that resolves to the address are
#     not seen.
#   * A four-part version number whose groups are all 0-255 is indistinguishable from an
#     address and is reported. Its remedy is an allowlist line, reviewed like any other.
#   * The address.port rule has a cost. An address glued to more digits and dots is read as
#     the longer run: preceded by "<digits>." it is a five-group run read from the wrong end
#     (special, or another address) — or, when that leading group is over 255 or longer than
#     three digits, as a year is, not read at all; followed by ".<a number above 65535>", or
#     with a group before it AND a port after it, it is not read at all.
#   * Only base..head is read: nothing already in history, no PR body, no ledger outside git.
#   * Bytes as stored. Text inside a compressed file, or a commit message stored in a
#     non-ASCII-compatible encoding, is not read. (A message is read from the raw commit
#     object, so a declared "encoding" header or a local output-encoding setting changes
#     nothing.)
#   * In a clone cut short by --depth, a commit whose parent is not in the clone cannot be
#     compared with it: such a commit inside the range is exit 3, not a guess.
#
# LC_ALL=C is deliberate: every read is byte-wise. `set -e` is deliberately NOT used: findings
# are accumulated and all of them reported; I/O faults call die().
set -uo pipefail
export LC_ALL=C
# Local git state must not change what is read. Replacement objects and a grafts file make git
# answer with objects other than the ones a push uploads, so both are switched off: replacement
# objects here, and grafts once the temporary folder exists, by pointing git at a path inside it
# that does not exist (an existing empty file would make git print a deprecation hint on every
# command). The path-limiting settings are overridden on each command that would honour them
# (--full-tree, --no-relative), so the guard reads the whole tree from any folder of the work tree.
export GIT_NO_REPLACE_OBJECTS=1
if [ -z "${BASH_VERSINFO:-}" ] || [ "${BASH_VERSINFO[0]}" -lt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -lt 4 ]; }; then
  printf 'check-home-address: ERROR: bash 4.4 or later is needed (this is %s)\nRESULT: NOT CHECKED (exit 3)\n' "${BASH_VERSION:-not bash}" >&2
  exit 3
fi

readonly ALLOW_PATH='tools/home-address-allowlist.txt'
readonly MIN_PREFIX=8            # an allowlist entry wider than /8 is refused as malformed
readonly MAX_LINES_SHOWN=12

die() { printf 'check-home-address: ERROR: %s\n' "$*" >&2; printf 'RESULT: NOT CHECKED (exit 3)\n' >&2; exit 3; }

usage() {
  cat >&2 <<'EOF'
usage: .github/scripts/check-home-address.sh <base-ref> <head-ref>
       .github/scripts/check-home-address.sh --census <ref>
EOF
  die 'bad arguments'
}

WORK=$(mktemp -d) || { echo 'check-home-address: ERROR: mktemp failed' >&2; exit 3; }
trap 'rm -rf "$WORK"' EXIT
export GIT_GRAFT_FILE="$WORK/no-grafts-file"

# --- the scanner ---------------------------------------------------------------------------
# stdin: text. $1: a file of "lo hi" integer ranges (the allowlist; may be empty).
# stdout: one "A <address-as-integer> <line>" per public, unlisted occurrence, then one
#         "S <lines> <address-shaped tokens> <special> <allowlisted> <public unlisted>".
cat > "$WORK/scan.awk" <<'AWK'
function p2(n,    r) { r = 1; while (n-- > 0) r *= 2; return r }
function cidr(s,    p, q, len, v, size) {
  split(s, p, "/"); split(p[1], q, "."); len = p[2] + 0
  v = q[1] * 16777216 + q[2] * 65536 + q[3] * 256 + q[4]
  size = p2(32 - len)
  slo[++ns] = v; shi[ns] = v + size - 1
}
BEGIN {
  ns = 0
  cidr("0.0.0.0/8");       cidr("10.0.0.0/8");      cidr("100.64.0.0/10")
  cidr("127.0.0.0/8");     cidr("169.254.0.0/16");  cidr("172.16.0.0/12")
  cidr("192.0.0.0/24");    cidr("192.0.2.0/24");    cidr("192.168.0.0/16")
  cidr("198.18.0.0/15");   cidr("198.51.100.0/24"); cidr("203.0.113.0/24")
  cidr("224.0.0.0/4");     cidr("240.0.0.0/4")
  na = 0
  while ((getline l < allowfile) > 0) { split(l, f, " "); alo[++na] = f[1] + 0; ahi[na] = f[2] + 0 }
  close(allowfile)
}
{
  lines++
  line = $0
  gsub(/[^0-9.]+/, " ", line)
  gsub(/\.\.+/, " ", line)
  m = split(line, tok, " ")
  for (i = 1; i <= m; i++) {
    t = tok[i]; sub(/^\./, "", t); sub(/\.$/, "", t)
    n = split(t, q, ".")
    if (n == 5 && q[5] != "" && length(q[5]) <= 5 && q[5] + 0 <= 65535) n = 4     # address.port
    if (n != 4) continue
    ok = 1
    for (j = 1; j <= 4; j++) if (q[j] == "" || length(q[j]) > 3 || q[j] + 0 > 255) ok = 0
    if (!ok) continue
    quads++
    v = q[1] * 16777216 + q[2] * 65536 + q[3] * 256 + q[4]
    hit = 0
    for (k = 1; k <= ns; k++) if (v >= slo[k] && v <= shi[k]) { hit = 1; break }
    if (hit) { special++; continue }
    for (k = 1; k <= na; k++) if (v >= alo[k] && v <= ahi[k]) { hit = 1; break }
    if (hit) { allowed++; continue }
    unlisted++
    printf "A %.0f %d\n", v, NR
  }
}
END { printf "S %d %d %d %d %d\n", lines, quads, special, allowed, unlisted }
AWK

scan() { tr -d '\000' | awk -v allowfile="$1" -f "$WORK/scan.awk"; }

# --- the allowlist parser ------------------------------------------------------------------
# stdin: the allowlist's text. stdout: "lo hi" per entry. Exit 0 well-formed, 1 malformed
# (the reason on stderr). Every entry: <a.b.c.d>[/<len>], then whitespace, then "# reason".
cat > "$WORK/allow.awk" <<'AWK'
function p2(n,    r) { r = 1; while (n-- > 0) r *= 2; return r }
function bad(msg) { printf "allowlist line %d: %s\n", NR, msg > "/dev/stderr"; err = 1 }
/^[ \t]*$/ { next }
/^[ \t]*#/ { next }
{
  entry = $1
  if ($2 != "#" || NF < 3) { bad("an entry needs '# reason' after it"); next }
  n = split(entry, p, "/")
  if (n > 2) { bad("not an address or a CIDR"); next }
  len = 32
  if (n == 2) {
    if (p[2] !~ /^[0-9]+$/ || p[2] + 0 > 32) { bad("bad prefix length"); next }
    len = p[2] + 0
  }
  if (len < minprefix) { bad("wider than /" minprefix " is refused"); next }
  if (split(p[1], q, ".") != 4) { bad("not an address or a CIDR"); next }
  for (j = 1; j <= 4; j++) if (q[j] !~ /^[0-9]+$/ || length(q[j]) > 3 || q[j] + 0 > 255) { bad("bad address"); next }
  v = q[1] * 16777216 + q[2] * 65536 + q[3] * 256 + q[4]
  size = p2(32 - len)
  if (v - int(v / size) * size != 0) { bad("host bits set for its prefix length"); next }
  printf "%.0f %.0f\n", v, v + size - 1
}
END { exit err + 0 }
AWK

# --- self-control: the extractor must read three probes right before anything is trusted ----
self_control() {
  local pub priv out hi1 hi2
  pub=$(printf '%d.%d.%d.%d' 8 8 4 4)      # built at run time: this file holds no public literal
  priv=$(printf '%d.%d.%d.%d' 10 0 0 1)
  : > "$WORK/empty"
  out=$(printf 'x %s y\n' "$pub" | scan "$WORK/empty") || return 1
  [ "$out" = "$(printf 'A 134743044 1\nS 1 1 0 0 1')" ] || return 1
  out=$(printf 'x %s y\n' "$priv" | scan "$WORK/empty") || return 1
  [ "$out" = 'S 1 1 1 0 0' ] || return 1
  printf '134743044 134743044\n' > "$WORK/probe.allow"
  out=$(printf 'x %s y\n' "$pub" | scan "$WORK/probe.allow") || return 1
  [ "$out" = 'S 1 1 0 1 0' ] || return 1
  # two addresses above 2^31: an awk that prints large numbers through a 32-bit integer gives
  # them one identity, and a count kept per address would then hide one behind the other
  hi1=$(( (200 << 24) + (1 << 16) + (2 << 8) + 3 )); hi2=$(( (201 << 24) + (1 << 16) + (2 << 8) + 3 ))
  out=$(printf '%d.%d.%d.%d\n%d.%d.%d.%d\n' 200 1 2 3 201 1 2 3 | scan "$WORK/empty") || return 1
  [ "$out" = "$(printf 'A %s 1\nA %s 2\nS 2 2 0 0 2' "$hi1" "$hi2")" ] || return 1
  return 0
}

# --- helpers -------------------------------------------------------------------------------
declare -A ORD=()
NADDR=0
tag_of() {   # $1: address as integer -> prints its addr#N tag, assigning the next on first sight
  if [ -z "${ORD[$1]+x}" ]; then NADDR=$((NADDR + 1)); ORD[$1]=$NADDR; fi
  TAG="addr#${ORD[$1]}"
}

# aggregate: one or more parent scans (any may be empty), then the commit's scan, last. One
# line per address whose count in the commit is above its count in EVERY parent scan:
# "<address-as-integer> <rise over the highest parent> <count in the commit> <lines, capped>".
cat > "$WORK/agg.awk" <<'AWK'
FILENAME != ARGV[ARGC - 1] { if ($1 == "A") { c[FILENAME, $2]++; if (c[FILENAME, $2] > b[$2]) b[$2] = c[FILENAME, $2] } next }
$1 == "A" {
  h[$2]++
  if (!($2 in o)) { o[$2] = ++k; key[k] = $2 }
  if (h[$2] <= cap) ln[$2] = ln[$2] (ln[$2] == "" ? "" : ", ") $3
}
END {
  for (i = 1; i <= k; i++) {
    v = key[i]; d = h[v] - b[v]
    if (d > 0) { s = ln[v]; if (h[v] > cap) s = s ", … (" h[v] " in all)"; print v, d, h[v], s }
  }
}
AWK
aggregate() {   # writes "$WORK/agg"; a failure here must never read as "no findings"
  awk -v cap="$MAX_LINES_SHOWN" -f "$WORK/agg.awk" "$@" > "$WORK/agg" || die 'the aggregation failed'
}

# mask: a path, made safe to print. Sets SHOWN.
mask() {
  SHOWN=$(printf '%s' "$1" | tr '\n' ' ' | awk '{
    s = $0; out = ""
    while (match(s, /[0-9.]+/)) {
      run = substr(s, RSTART, RLENGTH); t = run; n = gsub(/\./, "", t)
      out = out substr(s, 1, RSTART - 1) ((n >= 3 && t != "") ? "[masked]" (run ~ /\.$/ ? "." : "") : run)
      s = substr(s, RSTART + RLENGTH)
    }
    print out s }') || die 'cannot mask a path'
}

# totals, accumulated from every "S" line
T_FILES=0; T_LINES=0; T_QUADS=0; T_SPECIAL=0; T_ALLOWED=0; T_UNLISTED=0
add_totals() {   # $1: scan output file
  local l q s a u
  read -r _ l q s a u < <(awk '$1 == "S"' "$1")
  [ -n "${u:-}" ] || die "the scanner printed no summary for an input"
  T_LINES=$((T_LINES + l)); T_QUADS=$((T_QUADS + q)); T_SPECIAL=$((T_SPECIAL + s))
  T_ALLOWED=$((T_ALLOWED + a)); T_UNLISTED=$((T_UNLISTED + u))
}

scan_blob() {   # $1: rev, $2: path, $3: output file. Dies on a read fault. Git's own error text is not repeated: it names the path.
  git cat-file blob "$1:$2" > "$WORK/blob" 2> /dev/null || { mask "$2"; die "cannot read ${1:0:12}:$SHOWN"; }
  scan "$ALLOW" < "$WORK/blob" > "$3" || { mask "$2"; die "the scanner failed on ${1:0:12}:$SHOWN"; }
}

load_allowlist() {   # $1: rev. Sets ALLOW (ranges file) and prints the allowlist line.
  ALLOW="$WORK/allow.ranges"; : > "$ALLOW"
  local t
  t=$(git cat-file -t "$1:$ALLOW_PATH" 2>/dev/null) || t=absent
  if [ "$t" = absent ]; then
    printf 'allowlist: none at %s (%s is absent there) — every public address is unlisted\n' "$1" "$ALLOW_PATH"
    return 0
  fi
  [ "$t" = blob ] || die "$1:$ALLOW_PATH is not a file"
  git cat-file blob "$1:$ALLOW_PATH" > "$WORK/allow.txt" || die "cannot read $1:$ALLOW_PATH"
  awk -v minprefix="$MIN_PREFIX" -f "$WORK/allow.awk" "$WORK/allow.txt" > "$ALLOW" 2> "$WORK/allow.err" \
    || die "the allowlist at $1 is malformed: $(cat "$WORK/allow.err" | tr '\n' ';')"
  printf 'allowlist: %s:%s blob=%s entries=%d covering=%s addresses\n' "$1" "$ALLOW_PATH" \
    "$(git rev-parse --short=12 "$1:$ALLOW_PATH")" "$(grep -c . "$ALLOW")" \
    "$(awk '{ n += $2 - $1 + 1 } END { printf "%.0f", n }' "$ALLOW")"
}

FINDINGS=0
finding() { FINDINGS=$((FINDINGS + 1)); printf 'FINDING %s\n' "$*"; }

finish() {
  printf 'scanned: files=%d lines=%d address-shaped=%d special=%d allowlisted=%d public-unlisted=%d\n' \
    "$T_FILES" "$T_LINES" "$T_QUADS" "$T_SPECIAL" "$T_ALLOWED" "$T_UNLISTED"
  printf 'findings=%d distinct-addresses=%d\n' "$FINDINGS" "$NADDR"
  if [ "$FINDINGS" -eq 0 ]; then printf 'RESULT: PASS (exit 0)\n'; exit 0; fi
  printf 'RESULT: FAIL (exit 1) — the address is not printed; open the path at the lines named\n'
  exit 1
}

# --- argument handling -----------------------------------------------------------------------
[ $# -eq 2 ] || usage
git rev-parse --git-dir > /dev/null 2>&1 || die 'not inside a git repository'
self_control || die 'self-control failed: the extractor misread a built-in probe'

# ============================================================================================
# census mode
# ============================================================================================
if [ "$1" = '--census' ]; then
  REF=$(git rev-parse --verify --quiet "$2^{commit}") || { mask "$2"; die "not a commit: $SHOWN"; }
  printf 'mode=census ref=%s\n' "$(git rev-parse --short=12 "$REF")"
  printf 'self-control: ok\n'
  load_allowlist "$REF"
  git ls-tree -r -z --full-tree "$REF" > "$WORK/tree" || die 'git ls-tree failed'
  while IFS= read -r -d '' ent; do
    meta=${ent%%$'\t'*}; path=${ent#*$'\t'}
    read -r _ typ _ <<< "$meta"
    [ "$path" = "$ALLOW_PATH" ] && continue
    mask "$path"
    if [ "$typ" != blob ]; then finding "$SHOWN: not a blob ($typ) — content not read"; continue; fi
    scan_blob "$REF" "$path" "$WORK/h"
    T_FILES=$((T_FILES + 1)); add_totals "$WORK/h"
    aggregate "$WORK/empty" "$WORK/h"
    while read -r v _ n lines; do
      tag_of "$v"
      finding "$TAG $SHOWN: count=$n (lines: $lines)"
    done < "$WORK/agg"
  done < "$WORK/tree"
  finish
fi

# ============================================================================================
# change mode — every commit in base..head, each against its own parents
# ============================================================================================
BASE=$(git rev-parse --verify --quiet "$1^{commit}") || { mask "$1"; die "not a commit: $SHOWN"; }
HEAD=$(git rev-parse --verify --quiet "$2^{commit}") || { mask "$2"; die "not a commit: $SHOWN"; }
printf 'mode=change base=%s head=%s\n' "$(git rev-parse --short=12 "$BASE")" "$(git rev-parse --short=12 "$HEAD")"
printf 'self-control: ok\n'
load_allowlist "$BASE"

git rev-list --reverse --parents "$BASE..$HEAD" > "$WORK/revs" || die 'git rev-list failed'
[ -s "$WORK/revs" ] || die "base..head holds no commit — nothing to check (are the two refs the right way round?)"
SHALLOW=$(git rev-parse --git-path shallow) || die 'cannot name the shallow file'
if [ -s "$SHALLOW" ]; then
  while read -r sha _; do
    grep -qxF "$sha" "$SHALLOW" && die "commit ${sha:0:12} in base..head is a shallow boundary: its parent is not in this clone, so it cannot be compared. Deepen the clone (git fetch --deepen) and run again"
  done < "$WORK/revs"
fi
EMPTY_TREE=$(git hash-object -t tree /dev/null) || die 'cannot name the empty tree'

COMMITS=0; ENTRIES=0; DELETED=0; NOTICED=0
while read -r sha parents; do
  COMMITS=$((COMMITS + 1)); short=${sha:0:12}
  read -r -a PAR <<< "$parents"
  first=${PAR[0]:-$EMPTY_TREE}                       # a root commit is compared with the empty tree

  # the commit object as stored — its message and its header lines. Not `git show --format=%B`:
  # that re-codes the message under an "encoding" header or a local output-encoding setting.
  git cat-file commit "$sha" > "$WORK/msg" || die "cannot read the commit object $short"
  scan "$ALLOW" < "$WORK/msg" > "$WORK/m" || die 'the scanner failed on a commit object'
  aggregate "$WORK/empty" "$WORK/m"
  while read -r v _ n _; do
    tag_of "$v"
    finding "$TAG commit message: $n occurrence(s) of a public IPv4 address not on the allowlist, in the message or a header line — commit $short"
  done < "$WORK/agg"

  git diff --name-status -z -M --ignore-submodules=none --no-relative --no-ext-diff --no-color "$first" "$sha" > "$WORK/names" || die "git diff failed for $short"
  while IFS= read -r -d '' st; do
    case "$st" in
      R*|C*) IFS= read -r -d '' old || die 'short read of a rename entry'
             IFS= read -r -d '' new || die 'short read of a rename entry' ;;
      *)     IFS= read -r -d '' new || die 'short read of a diff entry'; old=$new ;;
    esac
    ENTRIES=$((ENTRIES + 1))
    if { [ "$old" = "$ALLOW_PATH" ] || [ "$new" = "$ALLOW_PATH" ]; } && [ "$NOTICED" -eq 0 ]; then
      printf 'NOTICE: this change touches %s. Its new lines authorise nothing in this change;\n' "$ALLOW_PATH"
      printf '        they count once merged. A reviewer reads every line of that diff.\n'
      NOTICED=1
    fi
    case "$st" in
      D)   DELETED=$((DELETED + 1)); continue ;;
      A|C*) basepath='' ;;
      M|T) basepath=$old ;;
      R*)  basepath=$old ;;
      *)   mask "$new"; die "unexpected diff status '$st' for $SHOWN" ;;
    esac
    mask "$new"; shown=$SHOWN
    [ "$new" = "$ALLOW_PATH" ] && continue
    # a file renamed or copied AWAY from the allowlist is read as new: the allowlist's own
    # content is never scanned, so it is no base to count against
    [ "$old" = "$ALLOW_PATH" ] && basepath=''

    # the path name itself, when it is new at this path
    if [ -z "$basepath" ] || [ "$basepath" != "$new" ]; then
      printf '%s\n' "$new" | scan "$ALLOW" > "$WORK/p" || die 'the scanner failed on a path name'
      aggregate "$WORK/empty" "$WORK/p"
      while read -r v _; do tag_of "$v"; finding "$TAG path name: a new path's name holds a public IPv4 address ($shown) — commit $short"; done < "$WORK/agg"
    fi

    typ=$(git cat-file -t "$sha:$new" 2>/dev/null) || die "cannot stat $short:$shown"
    if [ "$typ" != blob ]; then finding "$shown: not a blob ($typ) — content not read — commit $short"; continue; fi
    scan_blob "$sha" "$new" "$WORK/h"
    T_FILES=$((T_FILES + 1)); add_totals "$WORK/h"

    # the same file in each parent: the first parent at the path it was renamed from, any
    # further parent (a merge) at this path
    PSCANS=("$WORK/b0"); : > "$WORK/b0"
    if [ -n "$basepath" ] && [ "$(git cat-file -t "$first:$basepath" 2>/dev/null)" = blob ]; then scan_blob "$first" "$basepath" "$WORK/b0"; fi
    k=0
    for p in "${PAR[@]:1}"; do
      k=$((k + 1)); : > "$WORK/b$k"
      if [ "$(git cat-file -t "$p:$new" 2>/dev/null)" = blob ]; then scan_blob "$p" "$new" "$WORK/b$k"; fi
      PSCANS+=("$WORK/b$k")
    done

    aggregate "${PSCANS[@]}" "$WORK/h"
    while read -r v d h lines; do
      tag_of "$v"
      finding "$TAG $shown: +$d occurrence(s) of a public IPv4 address not on the allowlist ($h in the file; lines: $lines) — commit $short"
    done < "$WORK/agg"
  done < "$WORK/names"
done < "$WORK/revs"

printf 'change: commits=%d entries=%d deleted=%d\n' "$COMMITS" "$ENTRIES" "$DELETED"
finish
