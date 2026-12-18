# DeepSeek Abyss Glass — Custom Fish Prompt
# Matches the DeepSeek anime maid wallpaper (ocean navy, sapphire glow, ice blue, pearl white)

function fish_prompt
    set -l last_status $status

    set -l c_border (set_color 5C7199)
    set -l c_star   (set_color 7CC4FF)
    set -l c_cwd    (set_color --bold 74A8FF)
    set -l c_git_ok (set_color 6EE7B7)
    set -l c_git_di (set_color F6D8AE)
    set -l c_venv   (set_color --bold 0C172B --background 67D5FF)
    set -l c_ok     (set_color --bold 67D5FF)
    set -l c_err    (set_color --bold FF7B9C)
    set -l c_normal (set_color normal)

    set -l cwd (string replace -r "^$HOME" "~" -- (pwd))

    echo ""
    echo -n -s $c_border "╭─ " $c_normal

    if set -q VIRTUAL_ENV
        echo -n -s $c_venv " " (basename "$VIRTUAL_ENV") " " $c_normal " "
    else if set -q CONDA_DEFAULT_ENV
        echo -n -s $c_venv " " "$CONDA_DEFAULT_ENV" " " $c_normal " "
    end

    echo -n -s $c_star "✦ " $c_cwd $cwd $c_normal

    set -l git_branch (command git symbolic-ref --short HEAD 2>/dev/null; or command git rev-parse --short HEAD 2>/dev/null)
    if test -n "$git_branch"
        set -l git_dirty (command git status --porcelain --ignore-submodules=dirty 2>/dev/null | head -n 1)
        if test -n "$git_dirty"
            echo -n -s $c_border " · " $c_git_di " " $git_branch "±" $c_normal
        else
            echo -n -s $c_border " · " $c_git_ok " " $git_branch $c_normal
        end
    end

    echo ""
    if test $last_status -eq 0
        echo -n -s $c_border "╰─" $c_ok "❯ " $c_normal
    else
        echo -n -s $c_border "╰─" $c_err "❯ " $c_normal
    end
end
