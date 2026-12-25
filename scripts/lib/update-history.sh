#!/usr/bin/env bash
# update-history.sh - what git says is new, for the updater, the timer and the shell.
#
# All three read the same clone and the same refs, so the count the notification announces
# and the list the Updates page draws cannot disagree. The record stream printed by
# update_history_records is the contract the shell parses; every line is <TAG>|field... or
# COMMIT/PRCHILD with US separators, and a failure is FAIL|<what the reader is told>.

UPDATE_HISTORY_URL="https://github.com/KhanhNguyen1603/caelestia-kde.git"
UPDATE_HISTORY_TIMEOUT="${UPDATE_HISTORY_TIMEOUT:-30}"
UPDATE_HISTORY_CHANNELS="main dev"

update_history_repo() {
    printf '%s\n' "${CAELESTIA_HISTORY_REPO:-$HOME/.cache/caelestia-kde/upstream.git}"
}

update_history_config_dir() {
    printf '%s\n' "${CAELESTIA_CONFIG_DIR:-$HOME/.config/quickshell/caelestia}"
}

update_history_read_commit() {
    cat "$(update_history_config_dir)/.current_commit" 2>/dev/null || true
}

update_history_live_branches() { # <branch>...
    local heads branch out=""
    heads="$(timeout "$UPDATE_HISTORY_TIMEOUT" git -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=20 \
        ls-remote --heads "$UPDATE_HISTORY_URL" "$@" 2>/dev/null)" || true
    [ -n "$heads" ] || return 1
    for branch in "$@"; do
        if printf '%s\n' "$heads" | grep -q "refs/heads/$branch\$"; then
            out="${out:+$out,}$branch"
        fi
    done
    [ -n "$out" ] || return 1
    printf '%s\n' "$out"
}

update_history_probe_branch() { # <branch>
    timeout "$UPDATE_HISTORY_TIMEOUT" git ls-remote --exit-code --heads "$UPDATE_HISTORY_URL" "$1" >/dev/null 2>&1
}

update_history_sync() { # <branch> [tags]
    local repo branch="$1" tags="${2:-0}"
    repo="$(update_history_repo)"
    if [ ! -d "$repo" ]; then
        mkdir -p "$(dirname "$repo")" 2>/dev/null || true
        if ! timeout "$UPDATE_HISTORY_TIMEOUT" git clone --bare --filter=blob:none "$UPDATE_HISTORY_URL" "$repo" >/dev/null 2>&1; then
            return 1
        fi
    fi
    if ! timeout "$UPDATE_HISTORY_TIMEOUT" git --git-dir="$repo" fetch --force origin "$branch:$branch" >/dev/null 2>&1; then
        return 1
    fi
    if [ "$tags" = "1" ]; then
        git --git-dir="$repo" fetch --tags --force origin >/dev/null 2>&1 || true
    fi
}

update_history_installed_version() {
    local config repo version=""
    config="$(update_history_config_dir)"
    repo="$(update_history_repo)"
    if [ -f "$config/.current_version" ]; then
        version="$(sed -nE 's/^VERSION[[:space:]]*=[[:space:]]*([A-Za-z0-9._-]+).*/\1/p' "$config/.current_version" | head -n 1)"
    fi
    if [ -z "$version" ] && [ -d "$repo" ]; then
        version="$(git --git-dir="$repo" show "$(update_history_read_commit):.github/version.env" 2>/dev/null \
            | sed -nE 's/^VERSION[[:space:]]*=[[:space:]]*([A-Za-z0-9._-]+).*/\1/p' | head -n 1)"
    fi
    if [ -z "$version" ] && [ -d "$repo" ]; then
        version="$(git --git-dir="$repo" describe --tags --abbrev=0 "$(update_history_read_commit)" 2>/dev/null || true)"
    fi
    if [ -z "$version" ]; then
        local libdir="${CAELESTIA_LIB_DIR:-/usr/lib/caelestia}"
        if [ -x "$libdir/version" ]; then
            version="$("$libdir/version" -s 2>/dev/null | awk '{ sub(/,/, "", $2); print $2 }')"
        fi
    fi
    [ -n "$version" ] || version="unknown"
    printf '%s\n' "${version#v}"
}

update_history_pending() { # <local commit> <branch>
    local repo local="$1" branch="$2"
    repo="$(update_history_repo)"
    if [ -z "$local" ] || ! git --git-dir="$repo" merge-base --is-ancestor "$local" "$branch" 2>/dev/null; then
        printf '0\n'
        return 0
    fi
    git --git-dir="$repo" rev-list --count "$local..$branch" 2>/dev/null || printf '0\n'
}

update_history_newest_subject() { # <branch>
    git --git-dir="$(update_history_repo)" log -1 --format='%s' "$1" 2>/dev/null || true
}

update_history_security_marker() { # <local commit> <branch> <newest tag>
    local repo body="" local="$1" branch="$2" tag="$3"
    repo="$(update_history_repo)"
    if [ -n "$tag" ]; then
        body="$(git --git-dir="$repo" log -1 --format=%B "$tag" 2>/dev/null || true)"
    elif [ -n "$local" ]; then
        body="$(git --git-dir="$repo" log --format=%B "$local..$branch" 2>/dev/null || true)"
    fi
    printf '%s' "$body" | grep -qiE 'cve-[0-9]+|security'
}

update_history_commit_records() { # <branch> <skip> <limit>
    local repo branch="$1" skip="$2" limit="$3" merge count files
    repo="$(update_history_repo)"
    git --git-dir="$repo" log --format="COMMIT%x1f%H%x1f%h%x1f%s%x1f%an%x1f%cI%x1f%P%x1f%d" \
        --name-only --skip="$skip" -n "$limit" "$branch" 2>/dev/null \
        | awk '/^COMMIT/ { print; next } NF { print "PATH\t" $0 }'
    git --git-dir="$repo" log --merges --format="%H" --skip="$skip" -n "$limit" "$branch" 2>/dev/null \
        | while IFS= read -r merge; do
            [ -n "$merge" ] || continue
            count="$(git --git-dir="$repo" rev-list --count --no-merges "$merge^1..$merge" 2>/dev/null || echo 0)"
            printf 'PRCOUNT\037%s\037%s\n' "$merge" "$count"
            git --git-dir="$repo" log --no-merges --format="PRCHILD%x1f$merge%x1f%h%x1f%s%x1f%an" -n 6 "$merge^1..$merge" 2>/dev/null
            files="$(git --git-dir="$repo" diff --name-only "$merge^1" "$merge" 2>/dev/null)"
            printf '%s\n' "$files" | head -n 40 | awk -v m="$merge" 'NF { print "MPATH\t" m "\t" $0 }'
            printf 'MFILECOUNT\037%s\037%s\n' "$merge" "$(printf '%s' "$files" | grep -c . || true)"
        done
}

update_history_digest() { # <local commit> <branch>
    local repo
    repo="$(update_history_repo)"
    git --git-dir="$repo" log --no-merges --format='%s' "$1..$2" 2>/dev/null | awk -F'[(:!]' '
        { n++; type = $1; if (type == "feat") f++; else if (type == "fix") x++; else o++ }
        END { printf "DIGEST|%d|%d|%d|%d\n", n + 0, f + 0, x + 0, o + 0 }
    '
}

update_history_release_records() { # <installed version>
    local repo config from latest previous tags tag line
    repo="$(update_history_repo)"
    config="$(update_history_config_dir)"
    from="$1"
    tags="$(git --git-dir="$repo" for-each-ref --sort=-creatordate --format='%(refname:short)|%(creatordate:iso8601-strict)' 'refs/tags/v*' 2>/dev/null || true)"
    latest="$(printf '%s\n' "$tags" | sed -n '1s/|.*//p')"
    previous="$(printf '%s\n' "$tags" | sed -n '2s/|.*//p')"
    [ -n "$latest" ] || latest="$from"
    [ -n "$previous" ] || previous="$latest"
    latest="${latest#v}"
    previous="${previous#v}"
    from="${from#v}"
    printf 'META|%s|%s|%s\n' "$from" "$latest" "$previous"

    if [ "$from" != "$latest" ] && [ "$from" != "unknown" ] && [ -n "$latest" ]; then
        local distance
        distance="$(printf '%s\n' "$tags" | cut -d'|' -f1 | nl -v0 | awk -v local="$from" '
            { tag = $2; sub(/^v/, "", tag) }
            tag == local { print $1; found = 1; exit }
            END { if (!found) print -1 }
        ')"
        if [[ "$distance" =~ ^[0-9]+$ ]] && [ "$distance" -ge 1 ]; then
            printf 'VERSION|%s|%s|%s\n' "$from" "$latest" "$distance"
        fi
    fi

    while IFS='|' read -r tag line; do
        [ -n "$tag" ] || continue
        printf 'RELEASE_TAG|%s|%s\n' "$tag" "$line"
    done <<< "$tags"

    local python
    python="$(command -v python3 || command -v python || true)"
    [ -n "$python" ] || return 0
    FROM_VERSION="$from" REPO="$repo" "$python" - <<'PY'
import json
import os
import re
import subprocess
import urllib.request


def whats_changed(text):
    body = (text or "").replace("\r", "")
    match = re.search(r"^#{2,3}\s*What's Changed\s*$", body, flags=re.IGNORECASE | re.MULTILINE)
    if not match:
        return ""
    rest = body[match.end():]
    next_header = re.search(r"^#{2,3}\s+", rest, flags=re.MULTILINE)
    rest = rest[:next_header.start()] if next_header else rest
    rest = re.sub(r"\n{3,}", "\n\n", rest.strip())
    return re.sub(r"[ \t]+\n", "\n", rest)[:1600]


def releases():
    url = "https://api.github.com/repos/KhanhNguyen1603/caelestia-kde/releases?per_page=100"
    request = urllib.request.Request(url, headers={"User-Agent": "caelestia-update-checker"})
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            return json.loads(response.read().decode("utf-8") or "[]")
    except Exception:
        return []


try:
    raw = subprocess.check_output(
        ["git", "--git-dir", os.environ["REPO"], "for-each-ref", "--sort=-creatordate",
         "--format=%(refname:short)|%(creatordate:iso8601-strict)", "refs/tags/v*"],
        text=True, stderr=subprocess.DEVNULL)
except Exception:
    raise SystemExit(0)

published = {}
for item in releases():
    if item.get("draft") or item.get("prerelease"):
        continue
    name = (item.get("tag_name") or "").strip()
    if name:
        published[name] = (item.get("published_at") or "").strip(), whats_changed(item.get("body") or "")

for line in raw.splitlines():
    if "|" not in line:
        continue
    tag, created = line.split("|", 1)
    tag = tag.strip()
    if not tag:
        continue
    when, body = published.get(tag, ("", ""))
    print("RELEASE_JSON|" + json.dumps(
        {"tag": tag, "published": when or created.strip(), "body": body},
        separators=(",", ":"), ensure_ascii=False))
PY
}

update_history_records() { # <branch> <skip> <limit> <persist> <full>
    local branch="${1:-main}" skip="${2:-0}" limit="${3:-10}" persist="${4:-0}" full="${5:-1}"
    local config live local_commit ahead total since full_hash

    config="$(update_history_config_dir)"
    local_commit="$(update_history_read_commit)"
    live="$(update_history_live_branches $UPDATE_HISTORY_CHANNELS)" || {
        printf 'FAIL|None of the update channels exist upstream\n'
        return 1
    }
    printf 'BRANCHES|%s\n' "$live"
    case ",$live," in
        *",$branch,"*) ;;
        *) branch="main" ;;
    esac
    if [ "$persist" = "1" ] && command -v update_state_set_branch >/dev/null 2>&1; then
        update_state_set_branch "$config" "$branch" || true
    fi

    if ! update_history_sync "$branch" "$([ "$branch" = "main" ] && echo 1 || echo 0)"; then
        printf 'FAIL|Couldn'"'"'t reach the update repository\n'
        return 1
    fi
    printf 'LOCAL|%s\n' "$local_commit"

    if [ "$branch" = "main" ]; then
        update_history_release_records "$(update_history_installed_version)"
        return 0
    fi

    update_history_commit_records "$branch" "$skip" "$limit"

    total="$(git --git-dir="$(update_history_repo)" rev-list --count "$branch" 2>/dev/null || echo 0)"
    if [ "$total" -gt "$((skip + limit))" ]; then printf 'MORE|1\n'; else printf 'MORE|0\n'; fi

    [ "$full" = "1" ] || return 0

    ahead="$(update_history_pending "$local_commit" "$branch")"
    printf 'AHEAD|%s\n' "$ahead"
    if [ "$ahead" -gt 0 ] && [ -n "$local_commit" ]; then
        update_history_digest "$local_commit" "$branch"
    fi
    since="$(git --git-dir="$(update_history_repo)" describe --tags --abbrev=0 "$branch" 2>/dev/null || true)"
    if [ -n "$since" ]; then
        printf 'SINCE|%s|%s\n' "$since" \
            "$(git --git-dir="$(update_history_repo)" rev-list --count "$since..$branch" 2>/dev/null || echo 0)"
    fi
    full_hash="$(git --git-dir="$(update_history_repo)" rev-parse --verify --quiet "$local_commit^{commit}" 2>/dev/null || true)"
    if [ -n "$full_hash" ] && git --git-dir="$(update_history_repo)" merge-base --is-ancestor "$full_hash" "$branch" 2>/dev/null; then
        if ! git --git-dir="$(update_history_repo)" rev-list -n "$limit" "$branch" 2>/dev/null | grep -qx "$full_hash"; then
            git --git-dir="$(update_history_repo)" log -1 \
                --format="LOCAL_COMMIT%x1f%H%x1f%h%x1f%s%x1f%an%x1f%cI%x1f%P%x1f%d" "$full_hash" 2>/dev/null || true
        fi
    fi
}
