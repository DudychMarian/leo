#!/bin/zsh
# Makes a new invite code, saves it to the leo-backend Vercel project and redeploys.
# Type the code into Leo's sign-in screen on your iPhone. Running this again replaces the code
# (accounts already signed in stay signed in).
set -e
cd "$(dirname "$0")/.."
code=$(LC_ALL=C tr -dc 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789' < /dev/urandom | head -c 16 | sed -E 's/(.{4})/\1-/g; s/-$//')
for env in production preview; do
  print -rn -- "$code" | npx vercel env add LEO_INVITE_CODE "$env" --force >/dev/null 2>&1
done
print "Saved. Redeploying so the server picks it up..."
npx vercel deploy --prod --yes >/dev/null 2>&1
print "\nYour invite code:  $code\n\nType it into Leo on your iPhone. Keep it to yourself."
