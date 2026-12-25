# AVIL ZSH Theme

zmodload zsh/system 2>/dev/null || :

# region [GIT PROMPT BUILDER]
# Branch name or detached HEAD hash (always fresh).
_avil_git_head_segment() {
    local cTitle='%F{212}'
    local BRANCH="$1"
    if [[ -z $BRANCH ]]; then
        local hash=$(git rev-parse --short=5 HEAD 2>/dev/null)
        local entry origin='' history=$(git reflog -64 --format=%gs HEAD 2>/dev/null)
        # Bound the lookup; old/expired checkout history falls back to the hash.
        for entry in "${(@f)history}"; do
            if [[ $entry == 'checkout: moving from '*' to '* ]]; then
                origin=${entry##* to }
                break
            fi
        done
        BRANCH="${origin:+${origin} }detached ${hash}"
    fi
    print -r -- "${cTitle}${BRANCH//\%/%%}"
}

# (HASH) + MODE + status icons (slow; cached as a whole)
_avil_build_git_status_tail() {
    local REPO_PATH="$1"
    local IS_CACHE_HIT="$2"

    local cTitle='%F{212}'
    local redBG='%F{white}%K{red}'
    local cIndex='%F{green}'
    local cDeleted='%F{red}'
    local cNew='%F{yellow}'
    local cChanged='%F{blue}'
    local cPush='%F{cyan}'
    local cStash='%F{white}'

    local BRANCH="$3"
    local HASH=$(git rev-parse --short=5 HEAD 2>/dev/null)
    local STATUS
    STATUS=$(git status --porcelain=v2 --show-stash -uall) || return 1
    local PROMPT=""
    local MODE=""

    [[ -e "${REPO_PATH}/BISECT_LOG" ]] && MODE="${redBG} BISECT "
    [[ -e "${REPO_PATH}/MERGE_HEAD" ]] && MODE="${redBG} ↝ MERGE "
    [[ -e "${REPO_PATH}/CHERRY_PICK_HEAD" ]] && MODE="${redBG} 🜼 CHERRY "
    [[ -e "${REPO_PATH}/REVERT_HEAD" ]] && MODE="${redBG} ↷ REVERT "
    [[ -e "${REPO_PATH}/rebase" || -e "${REPO_PATH}/rebase-apply" || -e "${REPO_PATH}/rebase-merge" ]] && MODE="${redBG} ↸ REBASE"

    local -i CONFLICT=0 STAGED=0 NEW_STAGED=0 STAGED_DELETED=0
    local -i DELETED=0 MODIFIED=0 UNTRACKED=0 RENAMED=0
    local -i NEED_PUSH=0 NEED_PULL=0 STASHED=0
    if [[ -n $HASH ]]; then
        NEED_PUSH=$(git rev-list --count @ --not --remotes 2>/dev/null) || :
        if [[ -n $BRANCH ]]; then
            NEED_PULL=$(git rev-list --count "@..refs/remotes/origin/$BRANCH" -- 2>/dev/null) || :
        fi
    fi
    local entry xy x y
    for entry in "${(@f)STATUS}"; do
        case "$entry" in
            '# stash '*) STASHED=${entry##* }; continue ;;
            'u '*) (( ++CONFLICT )); continue ;;
            '? '*) (( ++UNTRACKED )); continue ;;
            [12]' '*) xy=${entry[3,4]} ;;
            *) continue ;;
        esac
        x=${xy[1]}
        y=${xy[2]}
        case "$x" in
            M) (( ++STAGED )) ;;
            A) (( ++NEW_STAGED )) ;;
            D) (( ++STAGED_DELETED )) ;;
        esac
        case "$y" in
            M) (( ++MODIFIED )) ;;
            D) (( ++DELETED )) ;;
        esac
        [[ $x == R || $y == R ]] && (( ++RENAMED ))
    done

    [[ $CONFLICT -ne 0 ]] && PROMPT+=" ${cDeleted}⚔${CONFLICT}"
    [[ $NEED_PUSH -ne 0 ]] && PROMPT+=" ${cPush}↑${NEED_PUSH}"
    [[ $NEED_PULL -ne 0 ]] && PROMPT+=" ${cPush}↓${NEED_PULL}"
    [[ $STAGED -ne 0 ]] && PROMPT+=" ${cIndex}●${STAGED}"
    [[ $NEW_STAGED -ne 0 ]] && PROMPT+=" ${cIndex}⊗${NEW_STAGED}"
    [[ $STAGED_DELETED -ne 0 ]] && PROMPT+=" ${cIndex}⊖${STAGED_DELETED}"
    [[ $MODIFIED -ne 0 ]] && PROMPT+=" ${cChanged}+${MODIFIED}"
    [[ $UNTRACKED -ne 0 ]] && PROMPT+=" ${cNew}?${UNTRACKED}"
    [[ $RENAMED -ne 0 ]] && PROMPT+=" ${cNew}↔${RENAMED}"
    [[ $DELETED -ne 0 ]] && PROMPT+=" ${cDeleted}⊝${DELETED}"
    [[ $STASHED -ne 0 ]] && PROMPT+=" ${cStash}≡${STASHED}"
    [[ -f "${REPO_PATH}/commondir" ]] && PROMPT+=" ${cStash}w"

    [[ $IS_CACHE_HIT == 1 ]] && PROMPT+="⏱️"

    local hash_segment=""
    [[ -n $BRANCH && -n $HASH ]] && hash_segment=" (${HASH})"
    [[ -n $MODE ]] && MODE+='%k%f'
    print -r -- "${cTitle}${hash_segment}${MODE}${PROMPT}"
}

# Wrap head + tail in ⟬ ⟭ (shared by cache hit / miss)
_avil_git_prompt_box_line() {
    local off='%f%k' cOrange='%F{202}'
    print -r -- "${cOrange}⟬${off}${1}${2}${cOrange}⟭${off}"
}
# endregion

# region [GIT PROMPT]
_get_git_avil_prompt() {
    local REPO_PATH=$(git rev-parse --git-dir 2>/dev/null)

    if [[ -e "$REPO_PATH" ]]; then
        # The head segment is always live; the tail may be cached.
        local CACHE_FILE="${REPO_PATH}/.avil-git-prompt-cache.tail-v7" lock_fd
        local BRANCH=$(git symbolic-ref --quiet --short HEAD 2>/dev/null)

        # Cache hit: branch fresh; hash + status from cache; refresh tail in background
        if (( $+builtins[zsystem] )) && [[ -f "$CACHE_FILE" ]]; then
            local _avil_head _avil_tail
            _avil_head=$(_avil_git_head_segment "$BRANCH")
            _avil_tail=$(<"$CACHE_FILE")
            _avil_git_prompt_box_line "$_avil_head" "$_avil_tail"
            {
                zsystem flock -t 0 -f lock_fd "${CACHE_FILE}.lock" &&
                    _avil_build_git_status_tail "$REPO_PATH" 1 "$BRANCH" > "${CACHE_FILE}.tmp" &&
                    command mv -f "${CACHE_FILE}.tmp" "$CACHE_FILE" 2>/dev/null
            } >/dev/null 2>&1 &!
            return
        fi

        # Cache miss: compute synchronously, enable cache if slow (>400ms)
        local -F SECONDS=0
        local _avil_head _avil_tail _avil_result
        _avil_head=$(_avil_git_head_segment "$BRANCH")
        _avil_tail=$(_avil_build_git_status_tail "$REPO_PATH" "" "$BRANCH") || { _avil_git_prompt_box_line "$_avil_head" ''; return; }
        _avil_result=$(_avil_git_prompt_box_line "$_avil_head" "$_avil_tail")
        printf '%s\n' "$_avil_result"
        if (( SECONDS > 0.4 && $+builtins[zsystem] )); then
            (
                : >> "${CACHE_FILE}.lock" && zsystem flock -t 0 -f lock_fd "${CACHE_FILE}.lock" &&
                    [[ ! -f $CACHE_FILE ]] && printf '%s' "$_avil_tail" > "${CACHE_FILE}.tmp" &&
                    command mv -f "${CACHE_FILE}.tmp" "$CACHE_FILE"
            ) 2>/dev/null || :
        fi
    fi
}
# endregion

# settings
if [[ $UID == 0 || $EUID == 0 ]]; then
    typeset +H _PS_ICON="%{$fg_bold[red]%}#%f"
else
    typeset +H _PS_ICON='%F{blue}❯%f'
fi

setopt PROMPT_SUBST

PROMPT='
$(_get_git_avil_prompt)%(?..%F{red}%K{red}%F{white}%?%k%F{red}%f)%F{cyan}%~%f
${_PS_ICON} '
PROMPT2='%{%(!.%F{red}.%F{white})%}◀%f'
MODE_INDICATOR="%{$fg_bold[yellow]%}❮%f%{$fg[yellow]%}❮❮%f"

# LS colors, made with https://geoff.greer.fm/lscolors/
export LSCOLORS="${LSCOLORS-exfxcxdxbxegedabagacad}"
export LS_COLORS="${LS_COLORS-di=34;40:ln=35;40:so=32;40:pi=33;40:ex=31;40:bd=34;46:cd=34;43:su=0;41:sg=0;46:tw=0;42:ow=0;43:}"

export ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE="${ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE-fg=8}"
