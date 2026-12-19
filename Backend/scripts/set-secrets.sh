#!/bin/zsh
# Asks for each secret (input hidden) and saves it to the leo-backend Vercel project.
# Press Return on an empty prompt to skip that one.
set -e
cd "$(dirname "$0")/.."

ask() {
  local name=$1 label=$2 value
  print -n "$label: "
  read -rs value; print
  [[ -z $value ]] && { print "  skipped $name"; return; }
  for env in production preview; do
    print -rn -- "$value" | npx vercel env add "$name" "$env" --force >/dev/null 2>&1
  done
  print "  saved $name"
}

ask DATABASE_URL   "Neon connection string (postgresql://...)"
ask GEMINI_API_KEY "Google AI Studio API key"
ask OPENROUTER_API_KEY "OpenRouter API key (NVIDIA free model, optional)"
ask USDA_API_KEY   "USDA FoodData Central API key"
ask TAVILY_API_KEY "Tavily API key (web search, optional)"

# A fresh signing key for sign-in sessions. Replacing it signs everyone out, so only on request.
if [[ $1 == --new-session-secret ]]; then
  secret=$(openssl rand -hex 32)
  for env in production preview; do
    print -rn -- "$secret" | npx vercel env add LEO_JWT_SECRET "$env" --force >/dev/null 2>&1
  done
  print "  saved LEO_JWT_SECRET (generated; everyone must sign in again)"
fi

print "Redeploying so the server picks up the changes..."
npx vercel deploy --prod --yes >/dev/null 2>&1

print "\nDone. Settings now in Vercel:"
npx vercel env ls 2>/dev/null | awk 'NR>2 {print "  " $1, $5}' | sort -u
