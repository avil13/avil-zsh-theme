#!/bin/zsh
# Run with: zsh -f tests/theme-settings-head.zsh
setopt ERR_EXIT
THEME=${0:A:h:h}/avil.zsh-theme
fail() { print -u2 -- "$*"; exit 1; }

(
    unset LSCOLORS LS_COLORS ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE
    source "$THEME"
    [[ $LSCOLORS == exfxcxdxbxegedabagacad && -n $LS_COLORS && $ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE == fg=8 ]] || fail 'Missing defaults'
)
for value in custom ''; do
    (
        LSCOLORS=$value LS_COLORS=$value ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE=$value
        source "$THEME"
        [[ $LSCOLORS == "$value" && $LS_COLORS == "$value" && $ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE == "$value" ]] || fail 'User settings overwritten'
    )
done

source "$THEME"
SECONDS=100
sandbox=$(mktemp -d)
trap 'rm -rf -- "$sandbox"' EXIT
mkdir "$sandbox/repo"
cd "$sandbox/repo"
git init -q -b main
git config user.name Test
git config user.email test@example.invalid

result=$(_get_git_avil_prompt 2>"$sandbox/errors")
[[ $result == *main* && $result != *'()'* && ! -s "$sandbox/errors" ]] || fail 'Incorrect unborn HEAD'

print initial > tracked
git add tracked
git -c commit.gpgsign=false commit -qm initial
hash=$(git rev-parse --short=5 HEAD)
result=$(_get_git_avil_prompt 2>"$sandbox/errors")
[[ $result == *main* && $result == *"($hash)"* && ! -s "$sandbox/errors" ]] || fail 'Incorrect normal branch'

[[ $result == *↑1* && $result != *↓* ]] || fail 'Missing unpublished commit'
git update-ref refs/remotes/mirror/topic HEAD
result=$(_get_git_avil_prompt)
[[ $result != *↑* && $result != *↓* ]] || fail 'Arrows for synchronized HEAD without upstream'
git -c commit.gpgsign=false commit --allow-empty -qm ahead
git update-ref refs/remotes/origin/feature HEAD
git -c commit.gpgsign=false commit --allow-empty -qm behind
git update-ref refs/remotes/origin/main HEAD
git reset -q --hard HEAD~2
git -c commit.gpgsign=false commit --allow-empty -qm diverged
result=$(_get_git_avil_prompt)
[[ $result == *↑1*↓2* ]] || fail 'Incorrect divergence without upstream'
git checkout -q --detach origin/feature
# Later detached commits must not hide the checkout origin.
print changed >> tracked
git -c commit.gpgsign=false commit -qam changed
hash=$(git rev-parse --short=5 HEAD)
result=$(_get_git_avil_prompt 2>"$sandbox/errors")
[[ $result == *"origin/feature detached $hash"* && $result != *"($hash)"* && ! -s "$sandbox/errors" ]] || fail 'Incorrect detached HEAD'
cache=.git/.avil-git-prompt-cache.tail-v7
# Make a cold render slow, then hold the first refresh across another prompt.
git() {
    if [[ $1 == status ]]; then
        print run >> "$sandbox/status-runs"
        if [[ -f $cache ]]; then
            for i in {1..200}; do [[ -f $sandbox/release ]] && break; sleep 0.02; done
        else
            sleep 0.45
        fi
    fi
    command git "$@"
}
rm -f -- "$cache"
result=$(_get_git_avil_prompt)
[[ -s $cache ]] || fail 'Slow render did not enable cache'
(( SECONDS >= 100 )) || fail 'Prompt reset the shell timer'
result=$(_get_git_avil_prompt)
[[ $result == *"origin/feature detached $hash"* ]] || fail 'Cached tail hid detached origin'
for i in {1..100}; do [[ $(<"$sandbox/status-runs") == *$'\n'* ]] && break; sleep 0.02; done
result=$(_get_git_avil_prompt)
touch "$sandbox/release"
for i in {1..100}; do [[ $(<"$cache") == *⏱️* ]] && break; sleep 0.02; done
[[ $(<"$cache") == *⏱️* && $(<"$sandbox/status-runs") == $'run\nrun' ]] || fail 'Expected one completed background refresh'
# No checkout history: still show the current hash and detached state.
git reflog expire --expire=now --all
result=$(_avil_git_head_segment '')
[[ $result == "%F{212}detached $hash" ]] || fail 'Incorrect detached fallback'
print 'Theme settings and HEAD states: OK'
