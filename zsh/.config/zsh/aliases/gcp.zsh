# GCP Configuration Aliases

# HRH Support (Production)
# Configuration for letters-app-445622 APIs with support account
alias gcloud-hrh-support="source ~/.local/bin/gcp/gcloud-hrh-support.sh"

# HRH (Staging)
# Configuration for focal-slice-442417-n1 cluster with HRH account
alias gcloud-hrh="source ~/.local/bin/gcp/gcloud-hrh.sh"

# Research & Development
# Configuration for research-n-develop504720-f5 with Vertex AI / Agent platform ADC
alias gcloud-rnd="source ~/.local/bin/gcp/gcloud-rnd.sh"

# Personal
# Configuration for personal project with personal account
alias gcloud-personal="gcloud config configurations activate personal"
