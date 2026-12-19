# Terminal programs that request an external editor (for example Fish's
# edit-command-buffer binding) should consistently open Neovim.
set -gx EDITOR nvim
set -gx VISUAL nvim

if status is-interactive
    # Homebrew 工具链（兼容 Apple Silicon 和 Intel Mac）。
    if command -q brew
        set -l brew_prefix (brew --prefix)
        fish_add_path -g "$brew_prefix/opt/llvm/bin"
        fish_add_path -g "$brew_prefix/opt/rustup/bin"
        fish_add_path -g "$brew_prefix/opt/openjdk@21/bin"
        fish_add_path -g "$HOME/.local/clice/bin"
        fish_add_path -g "$HOME/.cargo/bin"
        set -gx JAVA_HOME "$brew_prefix/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home"

        # Conda：由 Homebrew Cask 提供时自动加载已有的基础开发环境。
        #  set -l conda_base "$brew_prefix/Caskroom/miniconda/base"
        #if test -f "$conda_base/etc/fish/conf.d/conda.fish"
        #    source "$conda_base/etc/fish/conf.d/conda.fish"
        #    if test -d "$conda_base/envs/py-base-env"
        #        conda activate py-base-env
        #    end
        #end
    end
    # 常用别名
    alias t tmux
    alias ls lsd
    alias cat bat
    alias apple-clang '/usr/bin/clang'
    alias apple-clang++ '/usr/bin/clang++'
    alias apple-clangd '/usr/bin/clangd'

    # 构建环境
    set -gx TERM xterm-256color
    set -x CMAKE_GENERATOR Ninja

    # fzf 透明背景 + DeepSeek Abyss 配色（自动透出 Kitty 毛玻璃）
    set -gx FZF_DEFAULT_OPTS "--border=rounded --color=bg:-1,bg+:#1f3c70,fg:#eaf2ff,fg+:#f4f8ff,hl:#67d5ff,hl+:#9ae6ff,info:#8da6ce,prompt:#7cc4ff,pointer:#67d5ff,marker:#6ee7b7,spinner:#7cc4ff,header:#8da6ce,border:#4d8bff"

    # Clash Verge 智能终端代理（仅在 127.0.0.1:7897 监听时自动开启，关掉 Clash 不会断网）
    function proxy_on --description "Enable terminal Clash proxy (default 127.0.0.1:7897)"
        set -l port 7897
        set -l quiet 0
        for arg in $argv
            if test "$arg" = "--quiet" -o "$arg" = "-q"
                set quiet 1
            else if string match -qr '^[0-9]+$' -- "$arg"
                set port "$arg"
            end
        end
        set -l url "http://127.0.0.1:$port"
        set -gx http_proxy "$url"
        set -gx https_proxy "$url"
        set -gx all_proxy "$url"
        set -gx HTTP_PROXY "$url"
        set -gx HTTPS_PROXY "$url"
        set -gx ALL_PROXY "$url"
        set -gx no_proxy "127.0.0.1,localhost,::1,192.168.0.0/16,10.0.0.0/8,172.16.0.0/12,*.local"
        set -gx NO_PROXY "$no_proxy"
        if test $quiet -eq 0
            echo "Clash 终端代理已开启 -> $url"
        end
    end

    function proxy_off --description "Disable terminal Clash proxy"
        set -e http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY no_proxy NO_PROXY
        echo "Clash 终端代理已关闭（直连）"
    end

    function proxy_status --description "Show terminal Clash proxy status"
        if nc -z -w 1 127.0.0.1 7897 >/dev/null 2>&1
            echo "Clash 端口 127.0.0.1:7897：运行中"
        else
            echo "Clash 端口 127.0.0.1:7897：未监听"
        end
        if set -q http_proxy
            echo "当前终端代理：$http_proxy"
        else
            echo "当前终端代理：未设置（直连）"
        end
    end

    # 启动时自动检测 Clash 端口：开着就自动走规则代理，没开就不设环境变量
    if nc -z -w 1 127.0.0.1 7897 >/dev/null 2>&1
        proxy_on --quiet
    end

    # Codex / Antigravity CLI 零延迟智能联动：启动前即刻通知 Clash 切 TUN + 对应节点，退出后自动恢复
    function codex --wraps codex --description "Run Codex CLI with instant Clash AI routing"
        if nc -z -w 1 127.0.0.1 7897 >/dev/null 2>&1
            proxy_on --quiet
        end
        if test -x "$HOME/.config/sketchybar/plugins/clash_smart.sh"
            "$HOME/.config/sketchybar/plugins/clash_smart.sh" hint gpt >/dev/null 2>&1
        end
        command codex $argv
        set -l st $status
        if test -x "$HOME/.config/sketchybar/plugins/clash_smart.sh"
            "$HOME/.config/sketchybar/plugins/clash_smart.sh" apply >/dev/null 2>&1 &
        end
        return $st
    end

    function agy --wraps agy --description "Run Antigravity CLI with instant Clash AI routing"
        if nc -z -w 1 127.0.0.1 7897 >/dev/null 2>&1
            proxy_on --quiet
        end
        if test -x "$HOME/.config/sketchybar/plugins/clash_smart.sh"
            "$HOME/.config/sketchybar/plugins/clash_smart.sh" hint ag >/dev/null 2>&1
        end
        command agy $argv
        set -l st $status
        if test -x "$HOME/.config/sketchybar/plugins/clash_smart.sh"
            "$HOME/.config/sketchybar/plugins/clash_smart.sh" apply >/dev/null 2>&1 &
        end
        return $st
    end
end

if test -f ~/.orbstack/shell/init2.fish
    source ~/.orbstack/shell/init2.fish
end


# Added by Antigravity CLI installer
set -gx PATH "/Users/lxh/.local/bin" $PATH
