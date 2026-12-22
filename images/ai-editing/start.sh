#!/bin/sh
# Write the provider keys to .dev.vars (how `wrangler dev` reads secrets), create the
# trace table, serve on :8933. The worker refuses every request while one of the first
# three keys is empty; a placeholder fails only the calls to that provider.
set -eu
cd /app

umask 077
printf 'OPENAI_API_KEY=%s\nANTHROPIC_API_KEY=%s\nCEREBRAS_API_KEY=%s\nGOOGLE_GENERATIVE_AI_API_KEY=%s\n' \
	"${OPENAI_API_KEY:-unused}" "${ANTHROPIC_API_KEY:-unused}" \
	"${CEREBRAS_API_KEY:-unused}" "${GOOGLE_GENERATIVE_AI_API_KEY:-}" >.dev.vars

CI=true node_modules/.bin/wrangler d1 migrations apply TRACES_DB --local
exec node_modules/.bin/wrangler dev --local --ip 0.0.0.0 --port 8933
