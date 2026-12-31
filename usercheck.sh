#!/usr/bin/env bash
# usercheck.sh - check usernames across social sites.
# Needs only bash, coreutils, grep and either curl or wget.

VERSION="2.0"
TIMEOUT=10
JOBS=10
FOUND_ONLY=0
OUTFILE=""
CATEGORY=""
PROXY=""
SITES_FILE=""
UA="Mozilla/5.0 (X11; Linux x86_64; rv:128.0) Gecko/20100101 Firefox/128.0"

# Format: name|category|check URL|method|text|profile URL ({} = username)
#   status  : 2xx = found, 404/410 = not found
#   has     : found only if the page contains text
#   missing : not found if the page contains text (or 404)
#   both    : found if text is present, not found if 2nd text is (or 404),
#             otherwise UNKNOWN (login wall, captcha): never guess
SITES='
GitHub|dev|https://github.com/{}|status||
GitLab|dev|https://gitlab.com/api/v4/users?username={}|has|"id":|https://gitlab.com/{}
Codeberg|dev|https://codeberg.org/{}|status||
DockerHub|dev|https://hub.docker.com/v2/users/{}/|status||https://hub.docker.com/u/{}
DEV.to|dev|https://dev.to/api/users/by_username?url={}|status||https://dev.to/{}
HackerNews|dev|https://hacker-news.firebaseio.com/v0/user/{}.json|has|"id"|https://news.ycombinator.com/user?id={}
Keybase|dev|https://keybase.io/{}|status||
Kaggle|dev|https://www.kaggle.com/{}|status||
Reddit|social|https://www.reddit.com/user/{}/about.json|status||https://www.reddit.com/user/{}
Mastodon.social|social|https://mastodon.social/api/v1/accounts/lookup?acct={}|status||https://mastodon.social/@{}
Bluesky|social|https://public.api.bsky.app/xrpc/com.atproto.identity.resolveHandle?handle={}.bsky.social|has|"did"|https://bsky.app/profile/{}.bsky.social
Telegram|social|https://t.me/{}|has|tgme_page_title|
Snapchat|social|https://www.snapchat.com/add/{}|status||
Tumblr|social|https://{}.tumblr.com|status||
About.me|social|https://about.me/{}|status||
YouTube|media|https://www.youtube.com/@{}|status||
Vimeo|media|https://vimeo.com/{}|status||
SoundCloud|media|https://soundcloud.com/{}|status||
Flickr|media|https://www.flickr.com/people/{}|status||
Last.fm|media|https://www.last.fm/user/{}|both|class="header-info"||<h1>404 - Page Not Found</h1>
DeviantArt|media|https://www.deviantart.com/{}|status||
Behance|media|https://www.behance.net/{}|status||
Dribbble|media|https://dribbble.com/{}|status||
Patreon|media|https://www.patreon.com/{}|status||
Steam|gaming|https://steamcommunity.com/id/{}|missing|The specified profile could not be found|
Chess.com|gaming|https://api.chess.com/pub/player/{}|status||https://www.chess.com/member/{}
Lichess|gaming|https://lichess.org/api/user/{}|status||https://lichess.org/@/{}
Instagram|social|https://www.instagram.com/{}/|both|Posts - See Instagram photos and videos from||<title>Instagram</title>
X|social|https://api.x.com/i/users/username_available.json?username={}|both|"reason":"taken"|https://x.com/{}|"reason":"available"
Facebook|social|https://www.facebook.com/{}/|both|__isProfile||<title>Facebook</title>
TikTok|social|https://www.tiktok.com/oembed?url=https://www.tiktok.com/@{}|has|"author_url"|https://www.tiktok.com/@{}
LinkedIn|social|https://www.linkedin.com/in/{}|status||
Pinterest|social|https://www.pinterest.com/oembed.json?url=https://www.pinterest.com/{}/|status||https://www.pinterest.com/{}/
Threads|social|https://www.threads.com/@{}|both|"username":"{}"||<title>Threads • Log in</title>
Twitch|gaming|https://api.ivr.fi/v2/twitch/user?login={}|has|"login"|https://www.twitch.tv/{}
'

if [[ -t 1 ]]; then
    G=$'\e[32m' R=$'\e[31m' Y=$'\e[33m' B=$'\e[1m' N=$'\e[0m'
else
    G="" R="" Y="" B="" N=""
fi

usage() {
    cat <<EOF
usercheck.sh $VERSION

Usage: $0 [options] username [username...]
  -f FILE   read usernames from FILE (one per line)
  -c CAT    only one category: dev, social, media, gaming
  -o FILE   save results (.csv, .json or plain text)
  -j NUM    parallel checks (default $JOBS)
  -t SEC    timeout per request (default $TIMEOUT)
  -p URL    HTTP proxy, e.g. http://127.0.0.1:8118
  -s FILE   add custom sites (same format as the built-in list)
  -F        show found accounts only
  -T        self-test: a random name should never be FOUND
  -l        list sites
  -h        help
Run with no arguments for interactive mode.
EOF
}

die() { echo "${R}Error:${N} $*" >&2; exit 1; }

site_list() {
    { echo "$SITES"; [[ -n $SITES_FILE ]] && cat "$SITES_FILE"; } |
        grep -v -e '^[[:space:]]*$' -e '^#'
}

# fetch URL BODYFILE -> prints the HTTP status code (000 = no answer)
fetch() {
    local url=$1 body=$2 code
    if [[ $HTTP == curl ]]; then
        code=$(curl -sL --max-time "$TIMEOUT" --retry 1 -A "$UA" \
            -H "Accept-Language: en-US,en;q=0.9" -H "Sec-Fetch-Mode: navigate" \
            ${PROXY:+-x "$PROXY"} -o "$body" -w '%{http_code}' "$url" 2>/dev/null)
    else
        code=$(env ${PROXY:+http_proxy="$PROXY" https_proxy="$PROXY"} \
            wget -S --content-on-error --timeout="$TIMEOUT" --tries=2 \
            -U "$UA" --header="Accept-Language: en-US,en;q=0.9" \
            --header="Sec-Fetch-Mode: navigate" -O "$body" "$url" 2>&1 |
            grep -oE '^ *HTTP/[0-9.]+ [0-9]{3}' | tail -n1 | grep -oE '[0-9]{3}$')
    fi
    echo "${code:-000}"
}

check_site() {
    local user=$1 idx=$2 name cat url method text profile nottext code state body
    IFS='|' read -r name cat url method text profile nottext <<<"$3"
    text=${text//'{}'/$user}
    profile=${profile:-$url}
    url=${url//'{}'/$user}
    profile=${profile//'{}'/$user}
    body="$TMP/body.$idx"

    code=$(fetch "$url" "$body")
        case $code in
            404|410) state=NOTFOUND ;;
            400) [[ $name == Bluesky ]] && state=NOTFOUND || state=UNKNOWN ;;
            2??)
                state=FOUND
                if [[ $method == has ]]; then
                    grep -qF -- "$text" "$body" || state=NOTFOUND
                elif [[ $method == missing ]]; then
                    grep -qF -- "$text" "$body" && state=NOTFOUND
                elif [[ $method == both ]]; then
                    if grep -qiF -- "$text" "$body"; then state=FOUND
                    elif grep -qF -- "$nottext" "$body"; then state=NOTFOUND
                    else state=UNKNOWN
                    fi
                fi ;;
            *) state=UNKNOWN ;;
        esac
    rm -f "$body"
    printf '%s|%s|%s|%s|%s\n' "$user" "$name" "$state" "$code" "$profile" >"$TMP/res.$idx"
}

show_result() {
    local user name state code url color
    IFS='|' read -r user name state code url <"$1"
    [[ $FOUND_ONLY == 1 && $state != FOUND ]] && return
    case $state in
        FOUND) color=$G ;;
        NOTFOUND) color=$R ;;
        *) color=$Y ;;
    esac
    printf '  %s%-9s%s %-16s %s' "$color" "$state" "$N" "$name" "$url"
    [[ $state == UNKNOWN ]] && printf ' (HTTP %s)' "$code"
    echo
}

check_user() {
    local user=$1 line i=0 n f
    if [[ ! $user =~ ^[A-Za-z0-9_][A-Za-z0-9._-]{0,39}$ ]]; then
        echo "${Y}Skipping invalid username:${N} $user" >&2
        return
    fi
    echo; echo "${B}== $user ==${N}"
    rm -f "$TMP"/res.*
    while IFS= read -r line; do
        [[ -n $CATEGORY && $(cut -d'|' -f2 <<<"$line") != "$CATEGORY" ]] && continue
        i=$((i + 1))
        while (( $(jobs -rp | wc -l) >= JOBS )); do wait -n; done
        check_site "$user" "$i" "$line" &
    done < <(site_list)
    wait
    for ((n = 1; n <= i; n++)); do
        f="$TMP/res.$n"
        [[ -f $f ]] || continue
        show_result "$f"
        cat "$f" >>"$TMP/all"
    done
    echo "  ---"
    for f in FOUND NOTFOUND UNKNOWN; do
        printf '  %s: %s' "$f" "$(cat "$TMP"/res.* 2>/dev/null | grep -c "|$f|")"
    done
    echo
}

save_results() {
    local user name state code url sep=""
    case $OUTFILE in
        *.csv)
            { echo "username,site,status,http_code,url"
              tr '|' ',' <"$TMP/all"; } >"$OUTFILE" ;;
        *.json)
            { echo "["
              while IFS='|' read -r user name state code url; do
                  url=${url//\\/\\\\}; url=${url//\"/\\\"}
                  printf '%s {"username":"%s","site":"%s","status":"%s","http_code":"%s","url":"%s"}' \
                      "$sep" "$user" "$name" "$state" "$code" "$url"
                  sep=$',\n'
              done <"$TMP/all"
              printf '\n]\n'; } >"$OUTFILE" ;;
        *) cp "$TMP/all" "$OUTFILE" ;;
    esac
    echo; echo "Saved to $OUTFILE"
}

users=()
while getopts ':f:c:o:j:t:p:s:FTlh' opt; do
    case $opt in
        f) [[ -r $OPTARG ]] || die "cannot read $OPTARG"
           while IFS= read -r u || [[ -n $u ]]; do
               u=${u//$'\r'/}
               [[ -n $u && $u != \#* ]] && users+=("$u")
           done <"$OPTARG" ;;
        c) CATEGORY=$OPTARG ;;
        o) OUTFILE=$OPTARG ;;
        j) JOBS=$OPTARG ;;
        t) TIMEOUT=$OPTARG ;;
        p) PROXY=$OPTARG ;;
        s) [[ -r $OPTARG ]] || die "cannot read $OPTARG"; SITES_FILE=$OPTARG ;;
        F) FOUND_ONLY=1 ;;
        T) users+=("zq$RANDOM$RANDOM") ;;
        l) site_list | awk -F'|' '{printf "%-16s %-7s %s\n", $1, $2, "auto"}'; exit ;;
        h) usage; exit ;;
        :) die "-$OPTARG needs a value" ;;
        *) usage; exit 1 ;;
    esac
done
shift $((OPTIND - 1))
users+=("$@")

[[ $JOBS =~ ^[1-9][0-9]*$ ]] || die "-j must be a positive number"
[[ $TIMEOUT =~ ^[1-9][0-9]*$ ]] || die "-t must be a positive number"
[[ -z $CATEGORY || $CATEGORY =~ ^(dev|social|media|gaming)$ ]] || die "unknown category"

if command -v curl >/dev/null; then HTTP=curl
elif command -v wget >/dev/null; then HTTP=wget
else die "neither curl nor wget is available"
fi

if (( ${#users[@]} == 0 )); then
    read -rp "Username(s), separated by spaces: " -a users
    (( ${#users[@]} )) || die "no username given"
fi

TMP=$(mktemp -d) || die "cannot create temp directory"
trap 'rm -rf "$TMP"' EXIT
trap 'exit 130' INT TERM
: >"$TMP/all"

for u in "${users[@]}"; do check_user "$u"; done
[[ -n $OUTFILE ]] && save_results
exit 0
