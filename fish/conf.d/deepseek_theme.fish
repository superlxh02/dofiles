# DeepSeek Abyss Glass — Fish syntax & pager color palette
# Tuned for crisp legibility on frosted translucent ocean-navy terminal glass

set -g fish_color_normal EAF2FF
set -g fish_color_command 67D5FF --bold
set -g fish_color_keyword 4D8BFF --bold
set -g fish_color_quote F6D8AE
set -g fish_color_redirection 9AE6FF --bold
set -g fish_color_end A79BFF
set -g fish_color_error FF7B9C --bold
set -g fish_color_param D6E4FA
set -g fish_color_valid_path 9AE6FF --underline
set -g fish_color_option 74A8FF
set -g fish_color_comment 5C7199 --italics
set -g fish_color_selection F4F8FF --bold --background=234895
set -g fish_color_operator 67D5FF
set -g fish_color_escape C2B8FF
set -g fish_color_autosuggestion 5C7199
set -g fish_color_cwd 4D8BFF --bold
set -g fish_color_cwd_root FF7B9C --bold
set -g fish_color_user 6EE7B7
set -g fish_color_host 93D5FF
set -g fish_color_host_remote F6D8AE
set -g fish_color_status FF7B9C
set -g fish_color_cancel FF7B9C --reverse
set -g fish_color_search_match F4F8FF --background=234895

# Completion pager colors
set -g fish_pager_color_progress F4F8FF --background=2B5EC7
set -g fish_pager_color_prefix 67D5FF --bold --underline
set -g fish_pager_color_completion D6E4FA
set -g fish_pager_color_description 8FA6CC --italics
set -g fish_pager_color_selected_background --background=234895
set -g fish_pager_color_selected_prefix 9AE6FF --bold --underline
set -g fish_pager_color_selected_completion F4F8FF --bold
set -g fish_pager_color_selected_description C2D8F7

# Clean greeting (no verbose default fish banner)
set -g fish_greeting ""
