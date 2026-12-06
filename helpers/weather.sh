#!/usr/bin/env bash

# --- Caching --- serpantinum's caching.sh is absent; cache dir inline (see Caching.qml).
QS_CACHE_WEATHER="${XDG_CACHE_HOME:-$HOME/.cache}/quickshell/weather"
mkdir -p "$QS_CACHE_WEATHER"

# Force standard C locale for number formatting and date parsing (fixes printf and date command issues on varying OS locales)
export LC_ALL=C

# Paths
cache_dir="$QS_CACHE_WEATHER"
json_file="${cache_dir}/weather.json"
view_file="${cache_dir}/view_id"
daily_cache_file="${cache_dir}/daily_weather_cache.json"
next_day_cache_file="${cache_dir}/next_day_precache.json"
ENV_FILE="$(dirname "$0")/.env"

# .env is the fallback; settings.json wins when it has a value.
if [ -f "$ENV_FILE" ]; then
    set -a; . "$ENV_FILE"; set +a
fi

setting() {   # setting <dotted key> <default>
    python3 - "$1" "$2" <<'PY' 2>/dev/null || echo "$2"
import json, os, sys
cur = json.load(open(os.path.expanduser("~/.config/quickshell/settings.json")))
for part in sys.argv[1].split("."):
    cur = cur[part]
print(cur)
PY
}

ID="$(setting weather.cityId "${OPENWEATHER_CITY_ID:-}")"
UNIT="$(setting weather.unit "${OPENWEATHER_UNIT:-metric}")"

KEY="$(setting weather.apiKey "")"
[ -z "$KEY" ] && KEY="${OPENWEATHER_KEY:-}"
KEY="${KEY//[[:space:]]/}"

# Determine temperature symbol based on unit
case "$UNIT" in
    "imperial") UNIT_SYM="°F" ;;
    "standard") UNIT_SYM="K" ;;
    *) UNIT_SYM="°C" ;;
esac

mkdir -p "${cache_dir}"

get_icon() {
    case $1 in
        "50d"|"50n") icon="󰖑"; quote="Mist" ;;
        "01d") icon=""; quote="Sunny" ;;
        "01n") icon=""; quote="Clear" ;;
        "02d"|"02n"|"03d"|"03n"|"04d"|"04n") icon=""; quote="Cloudy" ;;
        "09d"|"09n"|"10d"|"10n") icon="󰖗"; quote="Rainy" ;;
        "11d"|"11n") icon=""; quote="Storm" ;;
        "13d"|"13n") icon=""; quote="Snow" ;;
        *) icon=""; quote="Unknown" ;;
    esac
    echo "$icon|$quote"
}

# A palette role name, resolved against the live theme by the QML. Never a literal:
# these used to be Catppuccin hexes and ignored every theme the shell ships.
get_tone() {
    case $1 in
        "50d"|"50n") echo "blue" ;;
        "01d") echo "yellow" ;;
        "01n") echo "mauve" ;;
        "02d"|"02n"|"03d"|"03n"|"04d"|"04n") echo "subtext1" ;;
        "09d"|"09n"|"10d"|"10n") echo "sapphire" ;;
        "11d"|"11n") echo "yellow" ;;
        "13d"|"13n") echo "text" ;;
        *) echo "text" ;;
    esac
}

write_dummy_data() {
    final_json="["
    for i in {0..4}; do
        future_date=$(date -d "+$i days")
        f_day=$(date -d "$future_date" "+%a")
        f_full_day=$(date -d "$future_date" "+%A")
        f_date_num=$(date -d "$future_date" "+%d %b")
        
        final_json="${final_json} {
            \"id\": \"${i}\",
            \"day\": \"${f_day}\",
            \"day_full\": \"${f_full_day}\",
            \"date\": \"${f_date_num}\",
            \"max\": \"0.0\",
            \"min\": \"0.0\",
            \"feels_like\": \"0.0\",
            \"wind\": \"0\",
            \"humidity\": \"0\",
            \"pop\": \"0\",
            \"icon\": \"\",
            \"tone\": \"text\",
            \"desc\": \"No API Key\",
            \"sunrise\": null,
            \"sunset\": null,
            \"hourly\": [{\"time\": \"00:00\", \"temp\": \"0.0\", \"icon\": \"\", \"tone\": \"text\"}]
        },"
    done
    final_json="${final_json%,}]"
    # offline: without it the faces run Number("--") and print NaN.
    echo "{ \"offline\": true, \"current_temp\": \"--\", \"current_icon\": \"\", \"current_tone\": \"text\", \"forecast\": ${final_json} }" > "${json_file}"
}

get_data() {
    # --- Dummy data fallback (no API key) ---
    if [[ -z "$KEY" || "$KEY" == "Skipped" || "$KEY" == "OPENWEATHER_KEY" ]]; then
        write_dummy_data
        return
    fi

    # --- Standard API fetch ---
    # The URL goes to curl on stdin (-K -), never on argv: /proc/<pid>/cmdline is world-readable.
    raw_api=$(printf 'url = "http://api.openweathermap.org/data/2.5/forecast?APPID=%s&id=%s&units=%s"\n' "$KEY" "$ID" "$UNIT" | curl -sf --connect-timeout 5 --max-time 15 -K -)

    raw_weather=$(printf 'url = "http://api.openweathermap.org/data/2.5/weather?APPID=%s&id=%s&units=%s"\n' "$KEY" "$ID" "$UNIT" | curl -sf --connect-timeout 5 --max-time 15 -K -)
    
    # Check if curl failed OR if OpenWeather returned an error
    api_cod=$(echo "$raw_api" | jq -r '.cod' 2>/dev/null)
    
    if [ -z "$raw_api" ] || [ -z "$raw_weather" ] || [[ "$api_cod" != "200" ]]; then
        # On curl failure keep the working cache; fall back to dummy data only if there is none.
        if [ ! -f "$json_file" ]; then
            write_dummy_data
        fi
        return
    fi

    # Parse LIVE current weather conditions to bypass UTC boundary issues
    c_temp=$(echo "$raw_weather" | jq -r '.main.temp')
    c_city=$(echo "$raw_weather" | jq -r '.name // empty' | sed 's/"/\\"/g')
    c_temp=$(printf "%.1f" "$c_temp")
    c_code=$(echo "$raw_weather" | jq -r '.weather[0].icon')
    c_icon=$(get_icon "$c_code" | cut -d'|' -f1)
    c_tone=$(get_tone "$c_code")

    # Sun times ride the /weather response we already have; no second call, no new key.
    sun_rise_epoch=$(echo "$raw_weather" | jq -r '.sys.sunrise // empty')
    sun_set_epoch=$(echo "$raw_weather" | jq -r '.sys.sunset // empty')

    current_date=$(date +%Y-%m-%d)
    tomorrow_date=$(date -d "tomorrow" +%Y-%m-%d)

    # 1. ROLLOVER CHECK
    if [ -f "$next_day_cache_file" ]; then
        precache_date=$(cat "$next_day_cache_file" | jq -r '.[0].dt_txt' | cut -d' ' -f1)
        if [ "$precache_date" == "$current_date" ]; then
            mv "$next_day_cache_file" "$daily_cache_file"
        fi
    fi

    # 2. PROCESS TODAY
    api_today_items=$(echo "$raw_api" | jq -c ".list[] | select(.dt_txt | startswith(\"$current_date\"))" | jq -s '.')

    if [ -f "$daily_cache_file" ]; then
        cached_date=$(cat "$daily_cache_file" | jq -r '.[0].dt_txt' | cut -d' ' -f1)
        if [ "$cached_date" == "$current_date" ]; then
            merged_today=$(echo "$api_today_items" | jq --slurpfile cache "$daily_cache_file" \
                '($cache[0] + .) | unique_by(.dt) | sort_by(.dt)')
        else
            merged_today="$api_today_items"
        fi
    else
        merged_today="$api_today_items"
    fi

    echo "$merged_today" > "$daily_cache_file"

    # 3. PRE-CACHE TOMORROW
    api_tomorrow_items=$(echo "$raw_api" | jq -c ".list[] | select(.dt_txt | startswith(\"$tomorrow_date\"))" | jq -s '.')
    echo "$api_tomorrow_items" > "$next_day_cache_file"

    # 4. BUILD FINAL JSON
    processed_forecast=$(echo "$raw_api" | jq --argjson today "$merged_today" --arg date "$current_date" \
        '.list = ($today + [.list[] | select(.dt_txt | startswith($date) | not)])')

    if [ ! -z "$processed_forecast" ]; then
        dates=$(echo "$processed_forecast" | jq -r '.list[].dt_txt | split(" ")[0]' | uniq | head -n 5)
        
        final_json="["
        counter=0
        
        for d in $dates; do
            day_data=$(echo "$processed_forecast" | jq "[.list[] | select(.dt_txt | startswith(\"$d\"))]")

            raw_max=$(echo "$day_data" | jq '[.[].main.temp_max] | max')
            f_max_temp=$(printf "%.1f" "$raw_max")

            raw_min=$(echo "$day_data" | jq '[.[].main.temp_min] | min')
            f_min_temp=$(printf "%.1f" "$raw_min")

            raw_feels=$(echo "$day_data" | jq '[.[].main.feels_like] | max')
            f_feels_like=$(printf "%.1f" "$raw_feels")

            f_pop=$(echo "$day_data" | jq '[.[].pop] | max')
            f_pop_pct=$(echo "$f_pop * 100" | bc | cut -d. -f1)
            f_wind=$(echo "$day_data" | jq '[.[].wind.speed] | max | round')
            f_hum=$(echo "$day_data" | jq '[.[].main.humidity] | add / length | round')
            
            f_code=$(echo "$day_data" | jq -r '.[length/2 | floor].weather[0].icon')
            f_desc=$(echo "$day_data" | jq -r '.[length/2 | floor].weather[0].description' | sed -e "s/\b\(.\)/\u\1/g")
            f_icon_data=$(get_icon "$f_code")
            f_icon=$(echo "$f_icon_data" | cut -d'|' -f1)
            f_tone=$(get_tone "$f_code")
            
            f_day=$(date -d "$d" "+%a")
            f_full_day=$(date -d "$d" "+%A")
            f_date_num=$(date -d "$d" "+%d %b")

            # Whole key/value fragment: an empty expansion would emit `"sunrise": ,`.
            # Day 0 only, and by counter: the QML reads forecast[0] whatever date it holds.
            sun_fields="\"sunrise\": null, \"sunset\": null,"
            if [ "$counter" -eq 0 ] && [ -n "$sun_rise_epoch" ] && [ -n "$sun_set_epoch" ]; then
                sun_fields="\"sunrise\": \"$(date -d "@$sun_rise_epoch" +%H:%M)\", \"sunset\": \"$(date -d "@$sun_set_epoch" +%H:%M)\","
            fi

            hourly_json="["
            count_slots=$(echo "$day_data" | jq '. | length')
            count_slots=$((count_slots-1))
            
            for i in $(seq 0 1 $count_slots); do
                slot_item=$(echo "$day_data" | jq ".[$i]")
                
                raw_s_temp=$(echo "$slot_item" | jq ".main.temp")
                s_temp=$(printf "%.1f" "$raw_s_temp")
                
                s_dt=$(echo "$slot_item" | jq ".dt")
                s_time=$(date -d @$s_dt "+%H:%M")
                s_code=$(echo "$slot_item" | jq -r ".weather[0].icon")
                s_tone=$(get_tone "$s_code")
                s_icon=$(get_icon "$s_code" | cut -d'|' -f1)
                
                hourly_json="${hourly_json} {\"time\": \"${s_time}\", \"temp\": \"${s_temp}\", \"icon\": \"${s_icon}\", \"tone\": \"${s_tone}\"},"
            done
            hourly_json="${hourly_json%,}]"

            final_json="${final_json} {
                \"id\": \"${counter}\",
                \"day\": \"${f_day}\",
                \"day_full\": \"${f_full_day}\",
                \"date\": \"${f_date_num}\",
                \"max\": \"${f_max_temp}\",
                \"min\": \"${f_min_temp}\",
                \"feels_like\": \"${f_feels_like}\",
                \"wind\": \"${f_wind}\",
                \"humidity\": \"${f_hum}\",
                \"pop\": \"${f_pop_pct}\",
                \"icon\": \"${f_icon}\",
                \"tone\": \"${f_tone}\",
                \"desc\": \"${f_desc}\",
                ${sun_fields}
                \"hourly\": ${hourly_json}
            },"
            ((counter++))
        done
        final_json="${final_json%,}]"

        echo "{ \"current_temp\": \"${c_temp}\", \"current_icon\": \"${c_icon}\", \"current_tone\": \"${c_tone}\", \"city\": \"${c_city}\", \"forecast\": ${final_json} }" > "${json_file}"
    fi
}

# --- Staleness-triggered refresh --- every read mode calls this, in the FOREGROUND so
# the cat that follows is fresh. An attempt marker rate-limits API hits to once a minute.
ensure_fresh() {
    local CACHE_LIMIT=900          # 15 min for a valid working key
    local PENDING_RETRY_LIMIT=3600 # 1 h  for an invalid/activating key
    local ATTEMPT_LIMIT=60         # never re-hit the API more than once a minute
    local attempt_file="${cache_dir}/last_attempt"

    if [ ! -f "$json_file" ]; then
        get_data
        return
    fi

    local limit=$CACHE_LIMIT
    if grep -q '"desc": "No API Key"' "$json_file"; then
        # A key has appeared since that was written: refetch now, not in an hour.
        [ -n "$KEY" ] && limit=0 || limit=$PENDING_RETRY_LIMIT
    fi

    local now data_age attempt_age=$ATTEMPT_LIMIT
    now=$(date +%s)
    data_age=$(( now - $(stat -c %Y "$json_file") ))
    [ -f "$attempt_file" ] && attempt_age=$(( now - $(stat -c %Y "$attempt_file") ))

    if [ "$data_age" -ge "$limit" ] && [ "$attempt_age" -ge "$ATTEMPT_LIMIT" ]; then
        touch "$attempt_file"
        get_data
    fi
}

# --- MODE HANDLING ---
if [[ "$1" == "--getdata" ]]; then
    get_data

elif [[ "$1" == "--json" ]]; then
    ensure_fresh
    cat "$json_file"

elif [[ "$1" == "--view-listener" ]]; then
    if [ ! -f "$view_file" ]; then echo "0" > "$view_file"; fi
    tail -F "$view_file"

elif [[ "$1" == "--nav" ]]; then
    if [ ! -f "$view_file" ]; then echo "0" > "$view_file"; fi
    current=$(cat "$view_file")
    direction=$2
    max_idx=4
    if [[ "$direction" == "next" ]]; then
        if [ "$current" -lt "$max_idx" ]; then
            new=$((current + 1))
            echo "$new" > "$view_file"
        fi
    elif [[ "$direction" == "prev" ]]; then
        if [ "$current" -gt 0 ]; then
            new=$((current - 1))
            echo "$new" > "$view_file"
        fi
    fi

elif [[ "$1" == "--icon" ]]; then
    ensure_fresh
    cat "$json_file" | jq -r '.forecast[0].icon'

elif [[ "$1" == "--temp" ]]; then
    ensure_fresh
    t=$(cat "$json_file" | jq -r '.forecast[0].max')
    echo "${t}${UNIT_SYM}"

elif [[ "$1" == "--tone" ]]; then
    ensure_fresh
    cat "$json_file" | jq -r '.forecast[0].tone'

elif [[ "$1" == "--current-icon" ]]; then
    ensure_fresh
    icon=$(cat "$json_file" | jq -r '.current_icon // empty')
    if [[ -z "$icon" || "$icon" == "null" ]]; then 
        get_data
        icon=$(cat "$json_file" | jq -r '.current_icon')
    fi
    echo "$icon"

elif [[ "$1" == "--current-temp" ]]; then
    ensure_fresh
    t=$(cat "$json_file" | jq -r '.current_temp // empty')
    if [[ -z "$t" || "$t" == "null" ]]; then
        get_data
        t=$(cat "$json_file" | jq -r '.current_temp')
    fi
    echo "${t}${UNIT_SYM}"

elif [[ "$1" == "--current-tone" ]]; then
    ensure_fresh
    tone=$(cat "$json_file" | jq -r '.current_tone // empty')
    if [[ -z "$tone" || "$tone" == "null" ]]; then
        get_data
        tone=$(cat "$json_file" | jq -r '.current_tone')
    fi
    echo "$tone"
fi
