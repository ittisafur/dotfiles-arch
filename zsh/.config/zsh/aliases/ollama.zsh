# Model aliases - CORRECT VERSION
alias code-13b='ollama run codellama:13b'
alias code-detailed='ollama run codellama-detailed'
alias qwen-14b='ollama run qwen2.5-coder:14b'
alias qwen-detailed='ollama run qwen-detailed'
alias deepseek='ollama run deepseek-coder-v2:16b'
alias deepseek-detailed='ollama run deepseek-detailed'
alias llama-8b='ollama run llama3.1:8b'

# Quick quality modes (use modelfiles)
alias ollama-fast='ollama run'
alias ollama-detailed='ollama run qwen-detailed'
alias ollama-stress='ollama run deepseek-detailed'

# Research stress testing
alias ors='ollama-research-stress'      # Run stress test
alias orv='ollama-view-research'        # View results
alias ora='cd ~/.ai_research'           # Go to research dir
alias orb='ollama-browse-session'
alias orl='ollama-view-research --latest'
alias ort='tree ~/.ai_research'
