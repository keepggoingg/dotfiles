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
#   images, PDFs, videos, SVG, HTML, Office docs -> thumbnails, laid out in rows that fit the window
#                                             (PDF/video: first page/frame; `o` opens the real file)
#   audio -> plays it (any key stops)       text/code/JSON -> bat in a pager   markdown -> rendered with glow
#   anything else -> file info
# Keys: j/l/any key = next, k/h = back, q = quit, o = open in the default app. Images vanish when you leave.
# Images are sent as a file path only (kitty protocol t=f), so it is instant even through tmux.
# `preview -x` deletes images a crashed preview left behind.
_preview_clear() {
  if [[ -n $TMUX ]]; then printf '\ePtmux;\e\e_Ga=d,q=2\e\e\\\e\\'; else printf '\e_Ga=d,q=2\e\\'; fi
}

# Delete only this pane's images (ids in $oldids, visible through dynamic scope), so a second
# preview in another pane keeps its own images.
_preview_clear_own() {
  local id piece pre='' post='' st=$'\e\\'
  [[ -n $TMUX ]] && { pre=$'\ePtmux;\e'; st=$'\e\e\\'; post=$'\e\\'; }
  for id in $oldids; do
    printf -v piece '%s\e_Ga=d,d=I,i=%d,q=2%s%s' "$pre" $id "$st" "$post"; printf '%s' "$piece"
  done
}

# Origin of this pane on the real screen ("row col", 0-based), 0 0 outside tmux. Images are placed
# with absolute screen coordinates, so inside a split tmux window they must be shifted by this.
_preview_origin() {
  [[ -n $TMUX ]] || { print "0 0"; return; }
  local l t sp st
  read -r l t sp st <<<"$(tmux display -p -t "$TMUX_PANE" '#{pane_left} #{pane_top} #{status-position} #{status}')"
  [[ $sp == top ]] && { [[ $st == on ]] && st=1; [[ $st == off ]] && st=0; t=$(( t + st )); }
  print "${t:-0} ${l:-0}"
}

_preview_kind() {
  case "${1:l}" in
    *.png|*.jpg|*.jpeg|*.gif|*.heic|*.webp|*.tif|*.tiff|*.bmp) print image ;;
    *.pdf|*.svg|*.html|*.htm|*.mov|*.mp4|*.m4v|*.mkv|*.webm|*.avi|*.key|*.pptx|*.docx|*.xlsx|*.pages|*.numbers) print ql ;;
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

# One alternate-screen session for the whole run (no flashing between screens): enter once, then clear.
# Images drawn through tmux passthrough belong to Ghostty, not to a tmux window or session, so they
# would stay on screen when you switch. While preview is open, this pane carries @preview_active and
# two global hooks (idempotent, no-ops when no preview is open) run a helper on every window/session
# switch: it deletes all images on the client terminals (written straight to the tty, since a hidden
# pane's own passthrough is dropped) and sends a fake focus-in (CSI I) to each visible preview pane,
# which replays its last frame. Moving between panes of one window leaves the images alone.
_preview_focus_on() {
  printf '\e[?1004h'
  [[ -n $TMUX ]] || return
  local w=${TMPDIR:-/tmp}/preview-sync.sh
  cat > $w <<'SH'
for t in $(tmux list-clients -F '#{client_tty}'); do printf '\033_Ga=d,q=2\033\\' > "$t"; done
for p in $(tmux list-panes -a -f '#{&&:#{@preview_active},#{&&:#{window_active},#{session_attached}}}' -F '#{pane_id}'); do
  tmux send-keys -t "$p" -l "$(printf '\033[I')"
done
SH
  tmux set-option -p -t "$TMUX_PANE" @preview_active 1 \; \
       set-hook -g 'client-session-changed[77]' "run-shell -b 'sh $w'" \; \
       set-hook -g 'session-window-changed[77]' "run-shell -b 'sh $w'" 2>/dev/null
}
_preview_focus_off() {
  printf '\e[?1004l'
  [[ -n $TMUX ]] && tmux set-option -pu -t "$TMUX_PANE" @preview_active 2>/dev/null
}
# Read one key into $key. Focus events become focus_in/focus_out, arrows become l/h/j/k, a lone Esc is q.
_preview_readkey() {
  local c rest
  read -rsk1 c
  if [[ $c == $'\e' ]]; then
    rest=''; read -rsk2 -t 0.05 rest 2>/dev/null
    case $rest in
      '[O') key=focus_out ;; '[I') key=focus_in ;;
      '[C') key=l ;; '[D') key=h ;; '[B') key=j ;; '[A') key=k ;;
      '') key=q ;; *) key=ignored ;;
    esac
  else key=$c; fi
}

_preview_alt_on() { _preview_clear_own; oldids=(); lastvis=0; (( inalt )) || { printf '\e[?1049h'; inalt=1; _preview_focus_on; }; printf '\e[2J\e[H'; }
_preview_alt_off() { (( inalt )) && { _preview_focus_off; printf '\e[?1049l'; inalt=0; }; }

preview() {
  zmodload zsh/mathfunc 2>/dev/null
  setopt local_options local_traps
  local inalt=0 imgseq=$(( ${TMUX_PANE#%} * 1000 )) org orow ocol lastvis=0 frame piece id imgs redrawframe rows=24 opt key a f k p n i j cur col used d w h first last dir label samedir
  local gap=2 pre='' post='' e2='' st=$'\e\\'
  while getopts "r:x" opt; do
    case $opt in r) rows=$OPTARG ;; x) _preview_clear; return ;; *) return 1 ;; esac
  done
  shift $((OPTIND-1))
  local lines=${LINES:-$(tput lines)} cols=${COLUMNS:-$(tput cols)}
  (( rows > lines - 3 )) && rows=$(( lines - 3 ))   # leave room for the caption
  [[ -n $TMUX ]] && { pre=$'\ePtmux;\e'; e2=$'\e'; st=$'\e\e\\'; post=$'\e\\'; }

  local -a files args
  for a in "${@:-.}"; do   # a quoted wildcard that matched nothing as a file is expanded here
    if [[ ! -e $a && $a == *[\*\?\[]* ]]; then args+=(${~a}(N)); else args+=("$a"); fi
  done
  for a in "${args[@]}"; do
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

  trap '_preview_clear_own; _preview_alt_off; return 130' INT
  local -a pngs names kinds ws paths txt hist oldids newids
  i=1
  while (( i <= n )); do
    cur=$i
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
      # Build the whole frame first, draw the new images, and only then delete the old ones,
      # all in one synchronized update: the screen never goes blank between images.
      samedir=1; dir=${paths[1]:h:t}
      for f in "${paths[@]}"; do [[ ${f:h:t} == $dir ]] || samedir=0; done
      if (( samedir )); then label="$dir/  ${(j: :)names}"; else label=""; for f in "${paths[@]}"; do label+="${f:h:t}/${f:t}  "; done; fi
      first=$cur; last=$(( i - 1 ))
      frame=$'\e[?2026h'; imgs=''; newids=()
      (( inalt )) || { printf '\e[?1049h'; inalt=1; _preview_focus_on; }
      (( lastvis )) || frame+=$'\e[2J'
      col=1; org=($(_preview_origin)); orow=${org[1]}; ocol=${org[2]}
      # the cursor move rides inside the same passthrough as the image: tmux forwards images to
      # Ghostty immediately but moves the real cursor lazily, so a plain CSI would land too late
      for ((j=1; j<=${#pngs}; j++)); do
        id=$(( ++imgseq )); newids+=($id)
        printf -v piece '%s\e[%d;%dH%s\e_Ga=T,i=%d,f=100,t=f,c=%d,r=%d,C=1,q=2;%s%s%s' "$pre" $(( orow + 1 )) $(( ocol + col )) "$e2" $id ${ws[j]} $rows "$(print -rn -- ${pngs[j]} | base64)" "$st" "$post"
        frame+=$piece
        # replay piece: place the already-transmitted image by id (no payload, no PNG decode)
        printf -v piece '%s\e[%d;%dH%s\e_Ga=p,i=%d,c=%d,r=%d,C=1,q=2%s%s' "$pre" $(( orow + 1 )) $(( ocol + col )) "$e2" $id ${ws[j]} $rows "$st" "$post"
        imgs+=$piece
        col=$(( col + ws[j] + gap ))
      done
      for id in $oldids; do
        printf -v piece '%s\e_Ga=d,d=I,i=%d,q=2%s%s' "$pre" $id "$st" "$post"; frame+=$piece
      done
      printf -v piece '\e[%d;1H\e[2K\e[2m%s of %d  %s\e[0m\e[%d;1H\e[2K\e[2m(j/l/any: next, k/h: back, o: open, q: quit)\e[0m' \
        $(( rows + 2 )) "$([[ $first == $last ]] && print $first || print $first-$last)" $n "$label" $(( rows + 3 ))
      frame+=$piece$'\e[?2026l'
      redrawframe=$'\e[?2026h'$imgs$piece$'\e[?2026l'   # replayed when focus comes back: only re-places the images Ghostty already holds
      printf '%s' "$frame"
      oldids=($newids); lastvis=1
      while true; do
        _preview_readkey
        case $key in
          o) open "${paths[1]}"; continue ;;
          focus_out) continue ;;
          focus_in) org=($(_preview_origin))
                    if [[ ${org[1]} != $orow || ${org[2]} != $ocol ]]; then key=redraw; break; fi   # layout changed
                    printf '%s' "$redrawframe"; continue ;;   # instant: same frame, same image ids

          ignored) continue ;;
        esac
        break
      done
    elif [[ $k == audio ]]; then
      _preview_alt_on
      printf '♪  %s\n\n%s\n\n%d of %d  playing (j/l/any: next, k/h: back, q: quit)' "${f:t}" "$(afinfo "$f" 2>/dev/null | grep -E 'estimated duration|Data format' | head -2)" $cur $n
      afplay "$f" &!
      local apid=$!
      while true; do _preview_readkey; [[ $key == focus_* || $key == ignored ]] || break; done
      kill $apid 2>/dev/null
      (( i++ ))
    elif [[ $k == text ]]; then
      # all consecutive text files go into one pager session
      # (markdown files are rendered with glow, one at a time; other text goes to bat)
      if [[ ${f:l} == *.md || ${f:l} == *.markdown ]] && (( $+commands[glow] )); then
        txt=("$f"); (( i++ ))
        _preview_clear_own; oldids=(); lastvis=0; _preview_alt_off
        command glow -p -w ${COLUMNS:-100} "$f"
      else
        while (( i <= n )) && [[ $(_preview_kind "${files[i]}") == text ]] && ! [[ ${files[i]:l} == *.md || ${files[i]:l} == *.markdown ]]; do txt+=("${files[i]}"); (( i++ )); done
        (( ${#txt} )) || { txt=("$f"); (( i++ )); }
        _preview_clear_own; oldids=(); lastvis=0; _preview_alt_off
        command bat --paging=always --color=always --style=header,numbers "${txt[@]}"
      fi
      key=''
    else
      _preview_alt_on
      command file -- "$f"; command ls -lh -- "$f" | awk '{print $5}'
      printf '\n%d of %d  binary file (j/l/any: next, k/h: back, o: open, q: quit)' $cur $n
      while true; do
        _preview_readkey
        case $key in o) open "$f"; continue ;; focus_*|ignored) continue ;; esac
        break
      done
      (( i++ ))
    fi
    case $key in
      q) break ;;
      redraw) i=$cur ;;   # focus came back: draw the same screen again
      k|h) if (( ${#hist} )); then i=${hist[-1]}; hist[-1]=(); else i=$cur; fi ;;   # back
      j|l) if (( i > n )); then i=$cur; else hist+=($cur); fi ;;   # last screen: stay
      *) hist+=($cur) ;;   # any other key: next, or close after the last one
    esac
  done
  _preview_clear_own; _preview_alt_off
}
