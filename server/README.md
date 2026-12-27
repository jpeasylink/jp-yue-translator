# App 嘅伺服器（Cloudflare Worker）

App → 呢個伺服器 → Claude / Azure Speech。兩條 key 只存喺 Cloudflare 嘅 Secret（`ANTHROPIC_KEY`、`AZURE_SPEECH_KEY`），唔喺程式、git 或者 App 入面。

- `src/index.js`：轉駁同檢查　`src/ledger.js`：登記咗嘅電話、每日用量　`src/attest.js`：Apple App Attest　`src/prices.js`：Claude 價錢
- 每日上限、准用地區：改 `wrangler.jsonc` 嘅 `vars`，再 `npx wrangler deploy`，唔使出新 build
- 測試（假 key，唔使錢）：`npm install`，再 `npm test`
- 模擬器：喺 `.dev.vars` 寫 `DEV_TOKEN=...`，`npx wrangler dev`，App 用環境變數 `SERVER_URL`、`SERVER_DEV_TOKEN` 開。`DEV_TOKEN` 唔可以放上 Cloudflare。
- App 嗰邊：`ios/JPYue/Server.swift` 嘅 `url` 一日係空，App 都照舊用自己嘅 key。
