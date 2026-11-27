#!/usr/bin/env fish
#
# Re-sort a YouTube playlist by upload date, optionally filter by channel,
# and create a new private playlist from the result.
#
# Needs: yt-dlp, curl, jq
# For creating the playlist: YT_CLIENT_ID and YT_CLIENT_SECRET in the environment
# (OAuth client of type "TVs and Limited Input devices", YouTube Data API v3 enabled).
#
# Usage:
#   ./make_playlist.fish --dry-run                 # just print the sorted list, no login needed
#   ./make_playlist.fish                           # create the playlist (default: Pekora only)
#   ./make_playlist.fish -c 'Pekora|Marine' -t 'My title'
#   ./make_playlist.fish -c ''                     # no channel filter, everything sorted by date

set -l src "https://www.youtube.com/playlist?list=PL7cxS8flPpoGGIYPBAJqqGORWq4RNIGJQ"
set -l pattern "兎田ぺこら|pekora"
set -l title "Pekora (by date)"

argparse 'c/channel=' 't/title=' 's/source=' n/dry-run h/help -- $argv
or exit 1

if set -q _flag_help
    sed -n '2,15p' (status filename) | string replace -r '^# ?' ''
    exit 0
end

set -q _flag_channel; and set pattern "$_flag_channel"
set -q _flag_title; and set title "$_flag_title"
set -q _flag_source; and set src "$_flag_source"

for cmd in yt-dlp curl jq
    if not command -sq $cmd
        echo "missing dependency: $cmd" >&2
        exit 1
    end
end

# ---- 1. fetch metadata with yt-dlp ------------------------------------------
# release_timestamp = actual stream start for livestreams / premieres,
# falls back to timestamp (upload time) for normal videos.
set -l tab (printf '\t')
echo "Fetching metadata (this takes a while, yt-dlp has to visit every video)..." >&2

set -l rows (yt-dlp --skip-download --ignore-errors --no-warnings \
    --print "%(release_timestamp,timestamp)s"$tab"%(id)s"$tab"%(channel)s"$tab"%(title)s" \
    $src)

# ---- 2. sort by date, filter by channel -------------------------------------
set -l ids
set -l dates
for row in (printf '%s\n' $rows | sort -t $tab -k1,1n)
    set -l f (string split -m 3 $tab -- $row)
    test (count $f) -ge 4; or continue
    string match -qr '^\d+$' -- $f[1]; or begin
        echo "skipped (no date): $f[2] $f[4]" >&2
        continue
    end
    string match -riq -- "$pattern" $f[3]; or continue
    contains -- $f[2] $ids; and continue # duplicate in the source playlist

    set -a ids $f[2]
    printf '%s  %-28s  %s\n' (date -d @$f[1] +%F) (string sub -l 28 -- $f[3]) $f[4]
end

set -l total (count $ids)
echo >&2
echo "$total videos matched (channel filter: '$pattern')" >&2

if test $total -eq 0
    exit 1
end
if set -q _flag_dry_run
    exit 0
end

# ---- 3. OAuth device flow ----------------------------------------------------
if not set -q YT_CLIENT_ID YT_CLIENT_SECRET
    echo "Set YT_CLIENT_ID and YT_CLIENT_SECRET first (see header of this script)." >&2
    exit 1
end

read -P "Create a private playlist '$title' with $total videos? [y/N] " ans
string match -qi y -- $ans; or exit 0

set -l dev (curl -s https://oauth2.googleapis.com/device/code \
    -d client_id=$YT_CLIENT_ID \
    -d scope=https://www.googleapis.com/auth/youtube | string collect)
set -l user_code (echo $dev | jq -r '.user_code // empty')
if test -z "$user_code"
    echo $dev >&2
    exit 1
end
set -l verify_url (echo $dev | jq -r .verification_url)
set -l device_code (echo $dev | jq -r .device_code)
set -l interval (echo $dev | jq -r '.interval // 5')

echo "Open $verify_url and enter this code: $user_code"

set -l token
while test -z "$token"
    sleep $interval
    set -l r (curl -s https://oauth2.googleapis.com/token \
        -d client_id=$YT_CLIENT_ID \
        -d client_secret=$YT_CLIENT_SECRET \
        -d device_code=$device_code \
        -d grant_type=urn:ietf:params:oauth:grant-type:device_code | string collect)
    set -l err (echo $r | jq -r '.error // empty')
    switch "$err"
        case ""
            set token (echo $r | jq -r .access_token)
        case authorization_pending slow_down
            continue
        case '*'
            echo "auth failed: $err" >&2
            exit 1
    end
end

# ---- 4. create playlist and add videos in order ------------------------------
set -l api https://www.googleapis.com/youtube/v3
set -l auth "Authorization: Bearer $token"

set -l body (jq -nc --arg t "$title" '{snippet:{title:$t},status:{privacyStatus:"private"}}')
set -l pl (curl -s -X POST "$api/playlists?part=snippet,status" \
    -H $auth -H "Content-Type: application/json" -d $body | string collect)
set -l pid (echo $pl | jq -r '.id // empty')
if test -z "$pid"
    echo $pl >&2
    exit 1
end

set -l i 0
for id in $ids
    set i (math $i + 1)
    set -l b (jq -nc --arg p $pid --arg v $id \
        '{snippet:{playlistId:$p,resourceId:{kind:"youtube#video",videoId:$v}}}')
    set -l r (curl -s -X POST "$api/playlistItems?part=snippet" \
        -H $auth -H "Content-Type: application/json" -d $b | string collect)
    if echo $r | jq -e .error >/dev/null
        echo "[$i/$total] FAILED $id: "(echo $r | jq -r .error.message) >&2
        if test (echo $r | jq -r '.error.errors[0].reason') = quotaExceeded
            echo "Daily API quota used up. Re-run tomorrow (or use the playlist as-is so far)." >&2
            break
        end
    else
        echo "[$i/$total] ok $id"
    end
end

echo
echo "https://www.youtube.com/playlist?list=$pid"
