local prompt = require("ai.prompt")

local M = {}

M.replace = prompt.clause(
	"system_message",
	"Replace the above text. Respond with exactly what replaces it in the file, and nothing else. Infer the user's intent: e.g. code with a bug or pseudocode should be replaced with correct code."
)

M.explain = prompt.clause(
	"system_message",
	"Explain the above text extremely concisely. Omit details the user probably doesn't care about. Only respond with the explanation, don't come up with a plan."
)

return M
