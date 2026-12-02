# Fish alias
source ~/.config/fish/alias.fish

# Fish export
source ~/.config/fish/export.fish

# Path
# fish_add_path prepends and skips duplicates. The system directories come from the
# login environment (path_helper), so they are not re-added here.
if test -d /opt/homebrew/bin
    fish_add_path -m /opt/homebrew/bin /opt/homebrew/sbin
end
fish_add_path $HOME/workspace/dotfiles/bin

# Fish syntax highlighting
set -g fish_color_autosuggestion '555'  'brblack'
set -g fish_color_cancel -r
set -g fish_color_command --bold
set -g fish_color_comment red
set -g fish_color_cwd green
set -g fish_color_cwd_root red
set -g fish_color_end brmagenta
set -g fish_color_error brred
set -g fish_color_escape 'bryellow'  '--bold'
set -g fish_color_history_current --bold
set -g fish_color_host normal
set -g fish_color_match --background=brblue
set -g fish_color_normal normal
set -g fish_color_operator bryellow
set -g fish_color_param cyan
set -g fish_color_quote yellow
set -g fish_color_redirection brblue
set -g fish_color_search_match 'bryellow'  '--background=brblack'
set -g fish_color_selection 'white'  '--bold'  '--background=brblack'
set -g fish_color_user brgreen
set -g fish_color_valid_path --underline

# My Starship
if type -q starship
    starship init fish | source
end

# mise puts the managed Java, Go, Node, etc. on PATH
if type -q mise
    mise activate fish | source
end

# Machine-specific settings, see fish-local.example.fish
if test -f ~/.config/fish/local.fish
    source ~/.config/fish/local.fish
end
