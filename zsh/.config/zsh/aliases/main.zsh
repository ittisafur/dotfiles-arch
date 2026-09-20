for alias in $ZSH_CONFIG/aliases/*.zsh; do
  if [[ $alias != $ZSH_CONFIG/aliases/main.zsh ]]; then
    source $alias
  fi
done
