#!/bin/bash
# gcloud-use.sh NAME: switch gcloud to the named configuration. Sourced into the interactive shell (bash, or the legacy
# zsh layer) by the alias `gcloud-use NAME` and by one `gcloud-<NAME>` alias per configuration, so it never uses set -e
# or exit, and restores errexit if the shell had it.
#
# Configurations are rows of two tab-separated tables (later rows win):
#   ${DOTFILES_DIR:-~/dotfiles}/install/gcloud-accounts.tsv                tracked (personal account)
#   ${XDG_CONFIG_HOME:-~/.config}/dotfiles/private/gcloud-accounts.tsv     private overlay (work accounts; not in git)
# Columns: config account project region zone cluster options ('-' = empty; options: adc).
# install/67-gcloud.sh creates the configurations from the same rows. Here, for the row of NAME:
#   project / region / zone are re-applied;
#   cluster: the access token is probed with its stderr visible (reauth prompts are not hidden), `gcloud auth login
#            <account>` runs when the probe fails, then kubectl credentials are fetched (--zone, else --region);
#   adc:     the ADC quota project is set to the project and GOOGLE_CLOUD_PROJECT / GOOGLE_APPLICATION_CREDENTIALS exported.
# A NAME without a row is only activated.

# Not on GCE: skip the metadata.google.internal probe (hangs ~2 min on some DNS/hotspots).
export CLOUDSDK_CORE_CHECK_GCE_METADATA=false

_gcloud_use_rows() {
  local f
  for f in "${DOTFILES_DIR:-$HOME/dotfiles}/install/gcloud-accounts.tsv" \
           "${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/private/gcloud-accounts.tsv"; do
    [ -r "$f" ] && grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$f"
  done
  return 0
}

_gcloud_use() {
  local name=${1:-} row c a p r z k o
  if [ -z "$name" ]; then
    echo "usage: gcloud-use NAME    configurations: $(_gcloud_use_rows | cut -f1 | tr '\n' ' ')"
    return 2
  fi
  row=$(_gcloud_use_rows | awk -F'\t' -v n="$name" '$1 == n { r = $0 } END { print r }')
  # '-' marks an empty column: tab is IFS white space, so a truly empty field would shift the ones after it.
  IFS=$'\t' read -r c a p r z k o <<<"$row"
  [ "$a" = - ] && a=; [ "$p" = - ] && p=; [ "$r" = - ] && r=; [ "$z" = - ] && z=; [ "$k" = - ] && k=; [ "$o" = - ] && o=

  echo "Switching to gcloud configuration: $name"
  gcloud config configurations activate "$name" || { echo "Failed to activate configuration $name"; return 1; }
  [ -z "$p" ] || gcloud config set project "$p"
  [ -z "$r" ] || gcloud config set compute/region "$r"
  [ -z "$z" ] || gcloud config set compute/zone "$z"

  if [ -n "$k" ]; then
    # Keep stderr visible so reauth password / browser prompts are not hidden.
    if ! gcloud auth print-access-token >/dev/null; then
      echo "gcloud auth for ${a:-the active account} is expired or needs reauth; opening login"
      gcloud auth login ${a:+"$a"}
      gcloud auth print-access-token >/dev/null || { echo "Still not authenticated. Fix auth, then retry: gcloud-use $name"; return 1; }
    fi
    echo "Getting kubectl credentials for cluster: $k"
    if [ -n "$z" ]; then gcloud container clusters get-credentials "$k" --zone="$z"
    elif [ -n "$r" ]; then gcloud container clusters get-credentials "$k" --region="$r"
    else gcloud container clusters get-credentials "$k"
    fi || { echo "get-credentials failed. Try: gcloud auth login ${a:-<account>} && gcloud-use $name"; return 1; }
    echo "kubectl context: $(kubectl config current-context 2>/dev/null)"
    echo "Tip: pods may not be in the default namespace: kubectl get pods -A"
  fi

  case ",$o," in
    *,adc,*)
      if [ -n "$p" ]; then
        echo "Syncing the ADC quota project: $p"
        gcloud auth application-default set-quota-project "$p"
        export GOOGLE_CLOUD_PROJECT="$p"
      fi
      export GOOGLE_APPLICATION_CREDENTIALS="$HOME/.config/gcloud/application_default_credentials.json" ;;
  esac

  echo "Active account / project: $(gcloud config list --format='value(core.account,core.project)' 2>/dev/null)"
}

_gcloud_use_main() {
  local errexit=0 rc
  case $- in *e*) errexit=1; set +e ;; esac
  _gcloud_use "$@"; rc=$?
  [ "$errexit" -eq 0 ] || set -e
  return "$rc"
}

_gcloud_use_main "$@"
