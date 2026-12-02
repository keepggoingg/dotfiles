# Nerd Font icons only where the terminal has the font (Ghostty/kitty, also inside tmux);
# terminals like the Claude desktop panel or VS Code would show empty boxes.
case "$TERM_PROGRAM" in
  claude-desktop|vscode|Apple_Terminal) export EZA_ICONS=never ;;
  *)                                    export EZA_ICONS=auto ;;
esac
alias ls='eza --hyperlink=auto --group-directories-first --icons=$EZA_ICONS'
alias ll='eza --hyperlink=auto -l --git --group-directories-first --icons=$EZA_ICONS'
alias la='eza --hyperlink=auto -la --git --group-directories-first --icons=$EZA_ICONS'
alias lt='eza --hyperlink=auto --tree --level=2 --icons=$EZA_ICONS'
alias cat='bat --paging=never --style=plain'
alias v='nvim'
alias lg='lazygit'
alias clear='pyroclear'
alias reload='exec zsh'

# Extract any archive: x file.tar.gz
x() {
  case "$1" in
    *.tar.gz|*.tgz)   tar xzf "$1" ;;
    *.tar.bz2|*.tbz2) tar xjf "$1" ;;
    *.tar.xz)         tar xJf "$1" ;;
    *.tar)            tar xf "$1" ;;
    *.zip|*.jar|*.apk|*.aar) unzip "$1" ;;
    *.gz)             gunzip "$1" ;;
    *.7z)             7z x "$1" ;;
    *) echo "x: don't know how to extract '$1'" >&2; return 1 ;;
  esac
}
alias t='tmux-sessionizer'

# Claude Code on the personal account (own login, memory, settings); plain `claude` stays on work.
alias claude-personal='CLAUDE_CONFIG_DIR=$HOME/.claude-personal claude'

# preview [-r ROWS] [-x] [path...]  — look at anything from the terminal (Ghostty, also inside tmux).
#   dirs are walked recursively (dotfiles, node_modules, build skipped); files are shown in order:
#   images, PDFs, videos, SVG, Office docs -> thumbnails, laid out in rows that fit the window
#                                             (PDF/video: first page/frame; `o` opens the real file)
#   audio -> plays it (any key stops)       text/code/JSON/markdown -> bat in a pager
#   anything else -> file info
# Keys: any key = next, q = quit, o = open in the default app. Images vanish when you leave.
# Images are sent as a file path only (kitty protocol t=f), so it is instant even through tmux.
# `preview -x` deletes images a crashed preview left behind.
_preview_clear() {
  if [[ -n $TMUX ]]; then printf '\ePtmux;\e\e_Ga=d,q=2\e\e\\\e\\'; else printf '\e_Ga=d,q=2\e\\'; fi
}

_preview_kind() {
  case "${1:l}" in
    *.png|*.jpg|*.jpeg|*.gif|*.heic|*.webp|*.tif|*.tiff|*.bmp) print image ;;
    *.pdf|*.svg|*.mov|*.mp4|*.m4v|*.mkv|*.webm|*.avi|*.key|*.pptx|*.docx|*.xlsx|*.pages|*.numbers) print ql ;;
    *.mp3|*.wav|*.m4a|*.aac|*.flac|*.aiff|*.ogg) print audio ;;
    *) [[ $(command file -b --mime-encoding -- "$1" 2>/dev/null) == binary ]] && print binary || print text ;;
  esac
}

# Print the path of a PNG for the file (cached), or fail.
_preview_png() {
  local f=${1:A} kind=$2 cache=${TMPDIR:-/tmp}/preview-cache out tmp key
  mkdir -p "$cache"
  [[ $kind == image && ${f:l} == *.png ]] && { print -r -- "$f"; return; }
  key=$(print -rn -- "$f:$(stat -f %m "$f")" | shasum | cut -c1-16)
  out=$cache/$key.png
  [[ -s $out ]] && { print -r -- "$out"; return; }
  if [[ $kind == image ]]; then
    sips -s format png "$f" --out "$out" >/dev/null 2>&1
  else
    tmp=$(mktemp -d) && qlmanage -t -s 1600 -o "$tmp" "$f" >/dev/null 2>&1
    [[ -s $tmp/${f:t}.png ]] && mv "$tmp/${f:t}.png" "$out"
    rm -rf "$tmp"
  fi
  [[ -s $out ]] && print -r -- "$out"
}

preview() {
  zmodload zsh/mathfunc 2>/dev/null
  setopt local_options local_traps
  local rows=24 opt key a f k p n i j start col used d w h
  local gap=2 pre='' post='' st=$'\e\\'
  while getopts "r:x" opt; do
    case $opt in r) rows=$OPTARG ;; x) _preview_clear; return ;; *) return 1 ;; esac
  done
  shift $((OPTIND-1))
  local lines=${LINES:-$(tput lines)} cols=${COLUMNS:-$(tput cols)}
  (( rows > lines - 3 )) && rows=$(( lines - 3 ))   # leave room for the caption
  [[ -n $TMUX ]] && { pre=$'\ePtmux;\e'; st=$'\e\e\\'; post=$'\e\\'; }

  local -a files
  for a in "${@:-.}"; do
    if [[ -d $a ]]; then
      files+=("${(@f)$(find "$a" \( -name '.*' -o -name node_modules -o -name build \) -not -path "$a" -prune -o -type f -print | sort)}")
    else
      files+=("$a")
    fi
  done
  files=(${files:#})
  (( ${#files} )) || { echo "preview: nothing to show" >&2; return 1; }
  n=${#files}

  # real cell height/width from the terminal's pixel size (fallback 2.2)
  local ratio=$(python3 -I -c 'import fcntl,termios,struct
r,c,x,y=struct.unpack("HHHH",fcntl.ioctl(open("/dev/tty"),termios.TIOCGWINSZ,b"\0"*8))
print(round((y/r)/(x/c),3) if x and y else 2.2)' 2>/dev/null)
  [[ $ratio == <->.<-> ]] || ratio=2.2

  trap '_preview_clear; printf "\e[?1049l"; return 130' INT
  local -a pngs names kinds ws paths txt
  i=1
  while (( i <= n )); do
    f=${files[i]}; k=$(_preview_kind "$f")
    pngs=() names=() kinds=() ws=() paths=() txt=(); used=0

    if [[ $k == image || $k == ql ]]; then
      # gather consecutive visual files that fit in one terminal row
      while (( i <= n )); do
        f=${files[i]}; k=$(_preview_kind "$f")
        [[ $k == image || $k == ql ]] || break
        p=$(_preview_png "$f" $k) || { (( ${#pngs} )) && break; k=binary; break; }
        d=($(sips -g pixelWidth -g pixelHeight "$p" 2>/dev/null | awk '/pixel/{print $2}'))
        w=$(( int(rows * ratio * ${d[1]:-1} / ${d[2]:-1} + 0.5) ))
        (( ${#pngs} && used + w + gap > cols )) && break
        pngs+=("$p") names+=("${f:t}") kinds+=($k) ws+=($w) paths+=("$f")
        used=$(( used + w + gap )); (( i++ ))
      done
    fi

    if (( ${#pngs} )); then
      printf '\e[?1049h\e[2J\e[H'   # alternate screen: nothing is left behind
      col=1
      for ((j=1; j<=${#pngs}; j++)); do
        printf '\e[1;%dH' $col
        printf '%s\e_Ga=T,f=100,t=f,c=%d,r=%d,C=1,q=2;%s%s%s' "$pre" ${ws[j]} $rows "$(print -rn -- ${pngs[j]} | base64)" "$st" "$post"
        col=$(( col + ws[j] + gap ))
      done
      printf '\e[%d;1H\e[2m[%d/%d] %s  (any key: next, o: open, q: quit)\e[0m' $(( rows + 2 )) $i $n "${(j: :)names}"
      while true; do
        read -rsk1 key
        [[ $key == o ]] && { open "${paths[1]}"; continue; }
        break
      done
      _preview_clear
      printf '\e[?1049l'
    elif [[ $k == audio ]]; then
      printf '\e[?1049h\e[2J\e[H'
      printf '♪  %s\n\n%s\n\n[%d/%d] playing (any key: next, q: quit)' "${f:t}" "$(afinfo "$f" 2>/dev/null | grep -E 'estimated duration|Data format' | head -2)" $(( i )) $n
      afplay "$f" &!
      local apid=$!
      read -rsk1 key
      kill $apid 2>/dev/null
      printf '\e[?1049l'
      (( i++ ))
    elif [[ $k == text ]]; then
      # all consecutive text files go into one pager session
      while (( i <= n )) && [[ $(_preview_kind "${files[i]}") == text ]]; do txt+=("${files[i]}"); (( i++ )); done
      command bat --paging=always --color=always --style=header,numbers "${txt[@]}"
      key=''
    else
      printf '\e[?1049h\e[2J\e[H'
      command file -- "$f"; command ls -lh -- "$f" | awk '{print $5}'
      printf '\n[%d/%d] binary file (any key: next, o: open, q: quit)' $i $n
      while true; do
        read -rsk1 key
        [[ $key == o ]] && { open "$f"; continue; }
        break
      done
      printf '\e[?1049l'
      (( i++ ))
    fi
    [[ $key == q ]] && break
  done
}
