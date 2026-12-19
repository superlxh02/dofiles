# Path to your oh-my-zsh installation.
export ZSH="$HOME/.oh-my-zsh"

ZSH_THEME="robbyrussell"

# Add wisely, as too many plugins slow down shell startup.
plugins=(
	zsh-autosuggestions
	zsh-syntax-highlighting
)

source $ZSH/oh-my-zsh.sh
export TERM=xterm-256color
export  LDFLAGS="-L/opt/homebrew/opt/llvm/lib"
export  CPPFLAGS="-I/opt/homebrew/opt/llvm/include"
export CMAKE_C_COMPILER="/opt/homebrew/opt/llvm/bin/clang"
export CMAKE_CXX_COMPILER="/opt/homebrew/opt/llvm/bin/clang++"
source /opt/homebrew/Caskroom/miniconda/base/etc/profile.d/conda.sh
conda activate py-base-env

alias ls='lsd'
alias cat='bat'
alias t='tmux'
alias apple-clang='/usr/bin/clang'
alias apple-clang++='/usr/bin/clang++'
alias ninja='/opt/homebrew/bin/ninja'
#export STM32CubeMX_PATH=/Applications/STMicroelectronics/STM32CubeMX.app/Contents/Resources


source /Users/lxh/workspace/cangjie/envsetup.sh 


# Added by Antigravity CLI installer
export PATH="/Users/lxh/.local/bin:$PATH"

# Clash Verge 智能终端代理（仅在 127.0.0.1:7897 监听时自动开启，关掉 Clash 不会断网）
proxy_on() {
    local port="7897"
    local quiet=0
    for arg in "$@"; do
        if [[ "$arg" == "--quiet" || "$arg" == "-q" ]]; then
            quiet=1
        elif [[ "$arg" =~ ^[0-9]+$ ]]; then
            port="$arg"
        fi
    done
    local url="http://127.0.0.1:${port}"
    export http_proxy="$url" https_proxy="$url" all_proxy="$url"
    export HTTP_PROXY="$url" HTTPS_PROXY="$url" ALL_PROXY="$url"
    export no_proxy="127.0.0.1,localhost,::1,192.168.0.0/16,10.0.0.0/8,172.16.0.0/12,*.local"
    export NO_PROXY="$no_proxy"
    [[ $quiet -eq 0 ]] && echo "Clash 终端代理已开启 -> $url"
}

proxy_off() {
    unset http_proxy https_proxy all_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY no_proxy NO_PROXY
    echo "Clash 终端代理已关闭（直连）"
}

proxy_status() {
    if nc -z -w 1 127.0.0.1 7897 >/dev/null 2>&1; then
        echo "Clash 端口 127.0.0.1:7897：运行中"
    else
        echo "Clash 端口 127.0.0.1:7897：未监听"
    fi
    if [[ -n "${http_proxy:-}" ]]; then
        echo "当前终端代理：$http_proxy"
    else
        echo "当前终端代理：未设置（直连）"
    fi
}

if nc -z -w 1 127.0.0.1 7897 >/dev/null 2>&1; then
    proxy_on --quiet
fi

codex() {
    nc -z -w 1 127.0.0.1 7897 >/dev/null 2>&1 && proxy_on --quiet
    [[ -x "$HOME/.config/sketchybar/plugins/clash_smart.sh" ]] && "$HOME/.config/sketchybar/plugins/clash_smart.sh" hint gpt >/dev/null 2>&1
    command codex "$@"
    local st=$?
    [[ -x "$HOME/.config/sketchybar/plugins/clash_smart.sh" ]] && ("$HOME/.config/sketchybar/plugins/clash_smart.sh" apply >/dev/null 2>&1 &)
    return $st
}

agy() {
    nc -z -w 1 127.0.0.1 7897 >/dev/null 2>&1 && proxy_on --quiet
    [[ -x "$HOME/.config/sketchybar/plugins/clash_smart.sh" ]] && "$HOME/.config/sketchybar/plugins/clash_smart.sh" hint ag >/dev/null 2>&1
    command agy "$@"
    local st=$?
    [[ -x "$HOME/.config/sketchybar/plugins/clash_smart.sh" ]] && ("$HOME/.config/sketchybar/plugins/clash_smart.sh" apply >/dev/null 2>&1 &)
    return $st
}
