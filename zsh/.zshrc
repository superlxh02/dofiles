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
