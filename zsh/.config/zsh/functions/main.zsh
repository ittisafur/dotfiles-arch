
for file in $ZSH_CONFIG/functions/*; do
  if [ "$file" != "$ZSH_CONFIG/functions/main.zsh" ]; then
    source "$file"
  fi
done
