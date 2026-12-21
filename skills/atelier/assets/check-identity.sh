#!/usr/bin/env bash
#
# Rule 26 tripwire: identity lives in commit metadata, never in file contents.
#
# Checks the STAGED ADDED LINES (like the staged secret scan), so it blocks
# a mention entering history without flooding a brownfield tree. `--all` scans
# every tracked text file instead (CI, and the adopt-mode audit).
#
# What it looks for, case-insensitively, as whole words:
#   - the committer's full name, in both orders and as "Last, First" (git config user.name)
#   - the committer's email (git config user.email). Its domain is not derived: a
#     domain is also every link to that company's site, so an employer hostname
#     goes in IDENTITY_DENYLIST by hand
#   - under --all and --history, every author and committer name and email in the history
#   - every entry of IDENTITY_DENYLIST (newline- or comma-separated: employer
#     and client names), at any length from two characters (IBM, SAP). An
#     environment variable, never a tracked file, since a tracked denylist would
#     itself name what the rule forbids; CI passes it from a repository secret.
# A one-word git name is a handle, which rule 26 permits, and is skipped; so is
# a GitHub noreply address (<handle>@users.noreply.github.com). CODEOWNERS and
# .mailmap are exempt: rule 26 names them as the two places a person belongs.
# A lone first name or surname stays a review duty: a one-word match would flag "will"
# and "grace" in prose.
#
# This is a tripwire, not a proof. In a public repository a hit is a hard stop; the
# fix is a neutral handle, never an inline suppression (rule 15).
#
# Public blocks, private warns (2026-10-18). A name in a public repository's files is
# public the moment it is pushed; in a private one it is a debt to clear before the
# repository goes public. So a hit exits 1 in a public repository and in a private
# one prints the same hits as a warning and exits 0. The visibility is CI's
# REPO_VISIBILITY when set (the host's own answer, `private` or `public`, which every
# shipped CI workflow passes from github.event.repository.private), else the committed
# declaration .github/visibility, one line reading `private`. Neither, or any other
# word, is public. A file saying private on a public host exits 1 with or without a
# hit, so a repository made public cannot keep warning.
#
#   bash scripts/check-identity.sh          # staged added lines (the hook)
#   bash scripts/check-identity.sh --all    # every tracked text file (CI, adopt audit)
#   bash scripts/check-identity.sh --history  # every line ever added, on every ref (before going public)

set -euo pipefail

MODE="${1:-staged}"
# An unknown mode is a typo, never the staged default: `--All` passed as an empty staged
# scan until 2026-12-21 (exit 2, the usage error, so CI cannot mistake it for a finding).
case "$MODE" in staged|--all|--history) ;; *) echo "check-identity: unknown mode '$MODE' (expected one of: staged, --all, --history)" >&2; exit 2 ;; esac

# The declaration as git holds it, from the index (what the commit carries; in CI's fresh
# checkout the index is HEAD). An untracked or unstaged worktree file is no declaration
# (until 2026-12-20 the gate read the worktree, so a local file nobody committed turned
# every block into a warning).
declared="$({ git show ":.github/visibility" 2>/dev/null || true; } | head -n 1 | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
# The host's own answer, when gh can give it: the hook then catches a false declaration before
# the push that would publish the names, not after it. Offline or no gh: the declaration stands.
if [ -z "${REPO_VISIBILITY:-}" ] && [ "$declared" = private ] && command -v gh >/dev/null 2>&1; then
  # an internal (enterprise) repository is not public: it maps to private, as CI's .private does
  REPO_VISIBILITY="$({ gh repo view --json visibility -q .visibility 2>/dev/null || true; } | tr '[:upper:]' '[:lower:]' | sed 's/^internal$/private/')"
fi
host="$(printf '%s' "${REPO_VISIBILITY:-}" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
if [ -n "$host" ] && [ "$host" != private ] && [ "$declared" = private ]; then
  echo "check-identity: .github/visibility says private, but the host says this repository is $host (hard rule 26)" >&2
  echo "  fix: delete .github/visibility; a public repository blocks every name (references/workflow.md, Commit identity)" >&2
  exit 1
fi
visibility="${host:-$declared}"
[ "$visibility" = private ] || visibility=public

# The identity set: one string per line, trimmed. Git names count only with a
# space in them (a one-word name is a handle); emails count unless they are GitHub
# noreply handles; git-derived strings need four characters. Denylist entries
# count from two characters: a person chose each one, and the whole-word match keeps
# IBM off "ibmdb" (until 2026-12-20 the four-character floor dropped them silently).
identities() {
  {
    {
      { git config user.name 2>/dev/null || true; } | awk '/ /'
      git config user.email 2>/dev/null || true
      if [ "$MODE" = "--all" ] || [ "$MODE" = "--history" ]; then
        { git log --all --format='%an%n%cn' 2>/dev/null || true; } | awk '/ /'
        git log --all --format='%ae%n%ce' 2>/dev/null || true
      fi
    } | awk 'length($0) >= 4'
    printf '%s\n' "${IDENTITY_DENYLIST:-}" | tr ',' '\n' | awk 'length($0) >= 2'
  } | sed 's/^[[:space:]]*//; s/[[:space:]]*$//' \
    | { grep -v -i '@users\.noreply\.github\.com$' || true; } \
    | awk 'length($0) >= 2' | sort -u
}

# A multi-word name in every order a file writes it: "First Last", "Last First"
# and the citation form "Last, First". A surname alone stays a review duty, like a
# lone first name: one word flags prose ("Roe" the fish eggs, "Will", "Grace").
patterns() {
  identities | while IFS= read -r id; do
    printf '%s\n' "$id"
    case "$id" in
      *@*) ;;
      *" "*) printf '%s %s\n%s, %s\n' "${id#* }" "${id%% *}" "${id##* }" "${id% *}" ;;
    esac
  done | sort -u
}

# One stream of `path: content` (staged) or `path:N:content` (--all) lines,
# CODEOWNERS and .mailmap dropped, binaries skipped.
lines() {
  if [ "$MODE" = "--history" ]; then
    # every added line on every ref, as `sha:path: content`; the tree a push publishes is
    # its history, and --all reads only today's files (a name removed last week still ships)
    git log --all -p -U0 --no-color --no-renames --format='commit %h' \
      | awk '/^commit /{c=$2; next} /^diff --git /{h=1; next} h && /^\+\+\+ /{f=substr($0,7); next} /^@@/{h=0; next} !h && /^\+/{print c":"f": "substr($0,2)}' \
      | awk -F': ' '$1 !~ /(^|\/)(CODEOWNERS|\.mailmap)$/' || true
  elif [ "$MODE" = "--all" ]; then
    git ls-files -z | xargs -0 grep -I -H -n '' 2>/dev/null \
      | awk -F: '$1 !~ /(^|\/)(CODEOWNERS|\.mailmap)$/' || true
  else
    git diff --cached -U0 --diff-filter=ACMR \
      | awk '/^diff --git /{h=1; next} h && /^\+\+\+ /{f=substr($0,7); next} /^@@/{h=0; next} !h && /^\+/{print f": "substr($0,2)}' \
      | awk -F': ' '$1 !~ /(^|\/)(CODEOWNERS|\.mailmap)$/' || true
  fi
}

# CI with no denylist checks no employer or client at all: say so where the run shows it
if [ "${GITHUB_ACTIONS:-}" = true ] && [ -z "${IDENTITY_DENYLIST:-}" ]; then
  echo "::notice title=rule 26::IDENTITY_DENYLIST is empty, so no employer or client name was checked; set the repository secret"
fi

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
patterns > "$tmp"
if [ ! -s "$tmp" ]; then
  echo "check-identity: no identity to look for (git config user.name/user.email unset and IDENTITY_DENYLIST empty)" >&2
  exit 0
fi

hits="$(lines | grep -F -i -w -f "$tmp" || true)"
if [ -n "$hits" ] && [ "$visibility" = private ]; then
  echo "check-identity: warning: a person, employer, or client is named in file contents (hard rule 26 blocks this in a public repository; this one is private):" >&2
  printf '%s\n' "$hits" | sed 's/^/  /' >&2
  echo "  before the repository goes public: a neutral handle for each, then scrub history (references/workflow.md, Commit identity)" >&2
  if [ "${GITHUB_ACTIONS:-}" = true ]; then
    echo "::warning title=rule 26::a person, employer, or client is named in file contents; this blocks once the repository is public"
  fi
  exit 0
fi
if [ -n "$hits" ]; then
  echo "check-identity: a person, employer, or client is named in file contents (hard rule 26):" >&2
  printf '%s\n' "$hits" | sed 's/^/  /' >&2
  echo "  fix: a neutral handle in file contents; CODEOWNERS and .mailmap are where a person belongs (references/workflow.md, Commit identity)" >&2
  exit 1
fi
echo "check-identity: ok ($MODE)"
