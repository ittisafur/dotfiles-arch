# Personal bash functions

mkcd() {
  mkdir -p "$1" && cd "$1" || return
}

extract() {
  if [ -f "$1" ]; then
    case "$1" in
      *.tar.bz2) tar xjf "$1" ;;
      *.tar.gz) tar xzf "$1" ;;
      *.tar.xz) tar xJf "$1" ;;
      *.bz2) bunzip2 "$1" ;;
      *.gz) gunzip "$1" ;;
      *.tar) tar xf "$1" ;;
      *.tbz2) tar xjf "$1" ;;
      *.tgz) tar xzf "$1" ;;
      *.zip) unzip "$1" ;;
      *.7z) 7z x "$1" ;;
      *) printf "'%s' cannot be extracted\n" "$1" ;;
    esac
  else
    printf "'%s' is not a valid file\n" "$1"
  fi
}

ghpr() {
  gh pr create --title "$1" --base "$2"
}

# OAuth login cannot run while CLOUDFLARE_API_TOKEN is exported (from ~/.tokens).
# Usage: wrangler-login   # same flags as `wrangler login`
wrangler-login() {
  env -u CLOUDFLARE_API_TOKEN -u CLOUDFLARE_API_TOKEN_GENERAL wrangler login "$@"
}
