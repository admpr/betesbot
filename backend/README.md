# BetesBot demo service

The iPhone owns the fictional diary, calculates the comparison and asks for confirmation before saving. The server provides two independent paths.

* Interactive chat uses the selected provider's Responses API. Each turn can read the two-day summary, comparison evidence and visit-note facts. The response can point to an existing app screen. The phone builds the destination and checks that the diary is still current.
* [Grok Bot](../docs/grok-bot.md) reviews the comparison when an active watch changes. A webhook starts a routine and the routine calls the two MCP tools. A chat API key alone does not enable this path. [Mazed voice replies](../docs/demo-reply.md) use the separate iPhone confirmation link.

## Local setup

Use Node 24. No package installation is needed. From this directory, create a fresh local file once.

```sh
umask 077
test -e .env.local || printf 'DEMO_TOKEN=%s\nMCP_TOKEN=%s\n' "$(openssl rand -hex 32)" "$(openssl rand -hex 32)" > .env.local
npm test
npm start
```

Add the desired settings to the ignored `.env.local` file before starting. Keep keys out of Git and screenshots. Tests use synthetic inputs and mocked providers.

| Setting | Purpose |
| --- | --- |
| `DEMO_TOKEN` | Required iPhone bearer. Use 32 random bytes encoded as hex. |
| `CHAT_PROVIDER` | Choose `openai`, `grok` or `local`. If omitted, use xAI when configured, then OpenAI, otherwise local. There is no cross-provider retry. |
| `OPENAI_API_KEY`, `OPENAI_MODEL` | OpenAI chat. The model defaults to `gpt-5.4-mini`. |
| `XAI_API_KEY`, `GROK_MODEL` | Grok chat. The model defaults to `grok-4.7`. |
| `MCP_TOKEN` | Separate bearer for the Grok Bot connector. Tool discovery works before the routine is enabled. |
| `GROK_BOT_WEBHOOK_URL`, `GROK_BOT_WEBHOOK_KEY` | HTTPS trigger and raw key supplied by the routine owner. Both and the connector token are needed for automatic review. |

## Connect a phone

In the fictional diary, open **Settings → Demo controls → Connect AI**. Paste the full connection code as text, using `https://<server>#<DEMO_TOKEN>`. Confirm the displayed hostname. Never open this code in a browser. The simulator also accepts `http://127.0.0.1:8080#<DEMO_TOKEN>`. Only the bearer goes into the Authorization header. The app keeps the session in memory. Refresh the connection after changing providers or enabling the Bot.

Ask “Why was today’s breakfast left out?” A cloud answer has its provider label. In the initial diary the meal time needs confirmation. Try “I ate 15 minutes before training” and review the proposed time locally. Disconnecting, switching diaries or quitting ends the cloud session.

## Fly.io

Run one instance. Pending reviews live in one process. A restart clears them. Create a dedicated app and use its name wherever `APP` is set below. Import just the settings above through stdin.

```sh
fly secrets import --stage --app "$APP" < .env.local
fly deploy --app "$APP" --ha=false --remote-only
fly status --app "$APP"
curl -fsS "https://$APP.fly.dev/healthz"
```

The configuration keeps one machine running in Frankfurt. Remove the demo deployment when finished to stop the ongoing machine cost. Revoke dedicated API credentials and remove local pairing files.

## API and limits

| Request | Access and result |
| --- | --- |
| `GET /healthz` | Public liveness only |
| `GET /v1/status` | Phone. Configured chat provider and Bot availability |
| `POST /v1/chat` | Phone. Demo message, optional history and summary. Returns reply, action, provider and tool names |
| `POST /v1/reviews` | Phone. Start one review for an active fictional comparison with a new UUID |
| `GET /v1/reviews/{uuid}` | Phone. Pending or complete with a single decision |
| `DELETE /v1/reviews/{uuid}` | Phone. Forget a snapshot and close its ID |
| `POST /mcp` | Connector. Streamable HTTP JSON-RPC for review lookup and single-use completion |

The phone sends up to 14 fictional mornings, two days of counts, watch state and medians. The optional presentation adds aggregate totals for 30 fictional days, including the number of injection logs. The chat payload excludes injection amounts and the live Libre display. Only the separate [Grok Bot review](../docs/grok-bot.md) can receive a single real measurement after the presenter opts in. Chat includes the new question and up to three prior cloud exchanges from the same connection. Never enter private details into demo text. The server validates allowed fields, uses `store: false` for model calls and does not log prompts or save a transcript. Providers still process the inputs under their own data policies.

Reviews expire after five minutes. The phone polls for about 80 seconds for a webhook or up to 280 seconds for a manual invite and requests deletion on completion or cancellation. The backend accepts up to four concurrent provider requests and 24 starts per minute for the shared phone credential. A missing provider or failed call returns an error so the phone can fall back locally. Use only with a trusted demo team. This shared-token architecture has no per-user isolation.
