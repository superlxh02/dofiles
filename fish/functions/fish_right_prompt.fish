# DeepSeek Abyss Glass — Subtle Right Prompt (exit status + duration + time)

function fish_right_prompt
    set -l last_status $status
    set -l c_err    (set_color --bold FF7B9C)
    set -l c_dur    (set_color 7886A6)
    set -l c_time   (set_color 5C7199)
    set -l c_normal (set_color normal)

    set -l parts

    if test $last_status -ne 0
        set -a parts "$c_err✘ $last_status$c_normal"
    end

    if set -q CMD_DURATION; and test "$CMD_DURATION" -ge 1000
        set -l secs (math --scale=1 "$CMD_DURATION / 1000")
        set -a parts "$c_dur󱎫 "$secs"s$c_normal"
    end

    set -a parts "$c_time"(date "+%H:%M")"$c_normal"

    string join "  " $parts
end
