local M = {}

M.replace = [[
operation: replace
Respond with exactly what replaces the selection in the file, and nothing else.]]

M.implement = [[
operation: implement
Carry out the selection by editing the files directly. Respond with nothing, your answer is not inserted anywhere.]]

M.explain = [[
operation: explain
Explain the selection concisely. Only respond with the explanation, don't come up with a plan.]]

return M
