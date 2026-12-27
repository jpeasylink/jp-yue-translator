// US$ per million tokens [input, output, cache read, cache write 5m]: https://platform.claude.com/docs/en/about-claude/pricing
// Only models listed here can be used through the server.
export const PRICES = {
  "claude-opus-5-6": [4, 20, 0.2, 5],
  "claude-opus-5-5": [4, 20, 0.2, 5],
  "claude-sonnet-5-6": [2, 10, 0.1, 2.5],
  "claude-sonnet-5-5": [2, 10, 0.1, 2.5],
  "claude-haiku-5-5": [0.1, 0.5, 0.01, 0.125],
};
export function usd(model, u) {
  const p = PRICES[model];
  return ((u.input_tokens || 0) * p[0] + (u.output_tokens || 0) * p[1] +
          (u.cache_read_input_tokens || 0) * p[2] + (u.cache_creation_input_tokens || 0) * p[3]) / 1e6;
}
/** What a call is charged up front, before the real numbers are known (and kept if the phone hangs up half way). */
export function reserveUsd(model, prompt) {
  // Japanese/Chinese run to about one token or a bit more per character
  return usd(model, { input_tokens: Math.ceil(prompt.length * 1.2) + 50, output_tokens: 1500 });
}
