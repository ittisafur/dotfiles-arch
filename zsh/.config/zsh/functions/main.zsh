
for file in $HOME/.config/zsh/functions/*; do
  if [ "$file" != "$HOME/.config/zsh/functions/main.zsh" ]; then
    source "$file"
  fi
done

