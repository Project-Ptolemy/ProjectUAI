-- A small reader for authored Luau: its statements, its expressions and which local each
-- name means. The host compiler answers only "does it compile", and the script review
-- needs more. Syntax this reader does not know ends the reading, so a caller then has no
-- tree and no opinion; it never reports a syntax error of its own.
return function()
	local M = { MAX_BYTES = 262144, MAX_TOKENS = 60000 }
	local KEYWORDS, OPERATORS = {}, { {}, {}, {} }
	for word in ("and break do else elseif end false for function if in local nil not or repeat return then true until while"):gmatch("%a+") do KEYWORDS[word] = true end
	for word in ("... ..= //= == ~= <= >= .. // :: -> += -= *= /= %= ^= + - * / % ^ # < > = ( ) { } [ ] ; : , . | & ? @"):gmatch("%S+") do OPERATORS[#word][word] = true end
	local BLOCK_ENDS = { ["end"] = true, ["else"] = true, ["elseif"] = true, ["until"] = true, eof = true }
	local COMPOUND = { ["+="] = true, ["-="] = true, ["*="] = true, ["/="] = true, ["//="] = true, ["%="] = true, ["^="] = true, ["..="] = true }
	-- Left and right binding strength. The right side is weaker for operators that group rightwards.
	local BINARY = { ["or"] = { 1, 1 }, ["and"] = { 2, 2 }, ["<"] = { 3, 3 }, [">"] = { 3, 3 }, ["<="] = { 3, 3 }, [">="] = { 3, 3 },
		["=="] = { 3, 3 }, ["~="] = { 3, 3 }, [".."] = { 5, 4 }, ["+"] = { 6, 6 }, ["-"] = { 6, 6 }, ["*"] = { 7, 7 }, ["/"] = { 7, 7 },
		["//"] = { 7, 7 }, ["%"] = { 7, 7 }, ["^"] = { 10, 9 } }
	local UNARY = 8
	local STOP = {}

	local function lex(source, pause)
		local kinds, texts, lines, count = {}, {}, {}, 0
		local at, line, size = 1, 1, #source
		local braces = {} -- Braces open inside each interpolated expression being read.
		local function push(kind, text)
			count = count + 1
			if count > M.MAX_TOKENS then error(STOP, 0) end
			if count % 4096 == 0 and pause then pause() end
			kinds[count], texts[count], lines[count] = kind, text, line
		end
		local function skipTo(last)
			local found = source:find("\n", at, true)
			while found and found <= last do line = line + 1; found = source:find("\n", found + 1, true) end
			at = last + 1
		end
		local function longText(from)
			local equals = source:match("^%[(=*)%[", from)
			if not equals then return nil end
			local _, last = source:find("]" .. equals .. "]", from + #equals + 2, true)
			if not last then error(STOP, 0) end
			return last, #equals + 2
		end
		-- Text of an interpolated string, up to its end or its next expression.
		local function interpolated()
			while at <= size do
				local stop = source:find("[\\`{]", at)
				if not stop then skipTo(size); error(STOP, 0) end
				local char = source:sub(stop, stop)
				if char == "\\" then skipTo(source:sub(stop + 1, stop + 2) == "u{" and source:find("}", stop, true) or math.min(stop + 1, size))
				elseif char == "{" then skipTo(stop); braces[#braces + 1] = 0; return
				else skipTo(stop); push("interp_end", ""); return end
			end
			error(STOP, 0)
		end
		if source:sub(1, 3) == "\239\187\191" then at = 4 end
		if source:sub(at, at + 1) == "#!" then at = source:find("\n", at, true) or size + 1 end
		while at <= size do
			local char = source:sub(at, at)
			if char:find("%s") then skipTo((source:find("%S", at) or size + 1) - 1)
			elseif char:find("[%a_]") then
				local word = source:match("^[%w_]+", at)
				push(KEYWORDS[word] and word or "name", word)
				at = at + #word
			elseif char:find("%d") or (char == "." and source:find("^%d", at + 1)) then
				local number = source:match("^0[xX][%x_]+", at) or source:match("^0[bB][01_]+", at)
				if not number then
					number = source:match("^%d[%d_]*", at) or ""
					if source:sub(at + #number, at + #number + 1) ~= ".." then number = number .. (source:match("^%.[%d_]*", at + #number) or "") end
					number = number .. (source:match("^[eE][%+%-]?[%d_]+", at + #number) or "")
				end
				push("number", number)
				at = at + #number
			elseif char == '"' or char == "'" then
				local last = at + 1
				while true do
					last = source:find("[\\" .. char .. "]", last)
					if not last then error(STOP, 0) end
					if source:sub(last, last) ~= "\\" then break end
					last = last + 2
				end
				push("string", source:sub(at + 1, last - 1))
				skipTo(last)
			elseif source:sub(at, at + 1) == "--" then
				skipTo(longText(at + 2) or (source:find("\n", at, true) or size + 1) - 1)
			elseif char == "[" and longText(at) then
				local last, width = longText(at)
				push("string", source:sub(at + width, last - width))
				skipTo(last)
			elseif char == "`" then
				push("interp", "")
				at = at + 1
				interpolated()
			elseif char == "}" and braces[#braces] == 0 then
				braces[#braces] = nil
				push("interp_mid", "")
				at = at + 1
				interpolated()
			else
				local word = source:sub(at, at + 2)
				if not OPERATORS[3][word] then word = word:sub(1, 2) end
				if #word == 2 and not OPERATORS[2][word] then word = char end
				if #word == 1 and not OPERATORS[1][word] then error(STOP, 0) end
				if #braces > 0 then
					if word == "{" then braces[#braces] = braces[#braces] + 1 elseif word == "}" then braces[#braces] = braces[#braces] - 1 end
				end
				push(word, word)
				at = at + #word
			end
		end
		push("eof", "")
		return kinds, texts, lines
	end

	-- Every node names its kind in `k`, its first line and, in `up`, what contains it.
	local function read(source, pause)
		local kinds, texts, lines = lex(source, pause)
		local tree = { functions = {}, bindings = {}, byName = {}, globals = {}, calls = {}, indexes = {}, tables = {}, loops = {}, binaries = {}, assigns = {}, jumps = {} }
		local at, scope, func = 1, nil, nil
		local expression, block, skipType, statement
		local function fail() error(STOP, 0) end
		local function take(kind)
			if kinds[at] ~= kind then fail() end
			at = at + 1
			return texts[at - 1]
		end
		local function accept(kind)
			if kinds[at] ~= kind then return false end
			at = at + 1
			return true
		end
		local function keep(list, value) list[#list + 1] = value; return value end
		local function open() scope = { parent = scope, func = func, vars = {} } end
		local function close() scope = scope.parent end
		-- `start` is the first token of the declaring statement and `active` the first token
		-- that can see the name.
		local function declare(name, line, kind, start, init)
			local binding = { name = name, line = line, kind = kind, start = start, active = at, init = init, scope = scope, func = func, uses = {} }
			scope.vars[name] = binding
			tree.byName[name] = tree.byName[name] or {}
			keep(tree.byName[name], binding)
			return keep(tree.bindings, binding)
		end
		local function nameNode()
			local node = { k = "name", name = take("name"), line = lines[at - 1], at = at - 1, scope = scope, func = func }
			local from = scope
			while from and not from.vars[node.name] do from = from.parent end
			node.binding = from and from.vars[node.name]
			keep(node.binding and node.binding.uses or tree.globals, node)
			return node
		end

		-- Types carry no behavior: step over them.
		local function typeList(last)
			while kinds[at] ~= last do
				accept("...")
				if kinds[at] == "name" and kinds[at + 1] == ":" then at = at + 2 end
				skipType()
				accept("...")
				if accept("=") then skipType() end
				if not accept(",") then break end
			end
			take(last)
		end
		local function skipSimpleType()
			local kind = kinds[at]
			if kind == "nil" or kind == "true" or kind == "false" or kind == "string" or kind == "..." then
				at = at + 1
				if kind == "..." then skipType() end
			elseif kind == "name" then
				local word = take("name")
				if word == "typeof" and accept("(") then expression(); take(")"); return end
				if accept(".") then take("name") end
				if accept("<") then typeList(">") end
			elseif kind == "{" then
				at = at + 1
				while kinds[at] ~= "}" do
					if kinds[at] == "name" and (texts[at] == "read" or texts[at] == "write") and (kinds[at + 1] == "name" or kinds[at + 1] == "[") then at = at + 1 end
					if kinds[at] == "[" then at = at + 1; skipType(); take("]"); take(":")
					elseif kinds[at] == "name" and kinds[at + 1] == ":" then at = at + 2 end
					skipType()
					if not accept(",") and not accept(";") then break end
				end
				take("}")
			elseif kind == "(" or kind == "<" then
				if accept("<") then typeList(">") end
				take("(")
				typeList(")")
				if accept("->") then skipType() end
			else fail() end
		end
		function skipType()
			if not accept("|") then accept("&") end
			repeat
				skipSimpleType()
				while accept("?") do end
			until not accept("|") and not accept("&")
		end

		local function functionBody(line, method)
			local node = keep(tree.functions, { k = "function", line = line, params = {}, outer = func, at = at })
			local before = func
			func = node
			open()
			if method then declare("self", line, "param", at) end
			if accept("<") then typeList(">") end
			take("(")
			while kinds[at] ~= ")" do
				if accept("...") then
					node.vararg = true
					if accept(":") then skipType() end
				else
					local name = take("name")
					if accept(":") then skipType() end
					keep(node.params, declare(name, line, "param", at))
				end
				if not accept(",") then break end
			end
			take(")")
			if accept(":") then skipType() end
			node.body = block()
			node.body.up = node
			node.lastLine = lines[at]
			take("end")
			close()
			func = before
			return node
		end
		local function attributes()
			while accept("@") do
				if accept("[") then
					while kinds[at] ~= "]" do if kinds[at] == "eof" then fail() end; at = at + 1 end
					at = at + 1
				else take("name") end
			end
		end
		local function tableNode()
			local node = keep(tree.tables, { k = "table", line = lines[at], items = {}, func = func })
			take("{")
			while kinds[at] ~= "}" do
				local item = { line = lines[at] }
				if accept("[") then
					item.keyNode = expression()
					item.keyNode.up = node
					if item.keyNode.k == "string" then item.key = item.keyNode.text end
					take("]")
					take("=")
				elseif kinds[at] == "name" and kinds[at + 1] == "=" then
					item.key = texts[at]
					at = at + 2
				end
				item.value = expression()
				item.value.up, item.value.item = node, item
				keep(node.items, item)
				if not accept(",") and not accept(";") then break end
			end
			take("}")
			return node
		end
		local function arguments(node)
			node.args, node.at = {}, at
			if kinds[at] == "string" then keep(node.args, { k = "string", line = lines[at], text = texts[at] }); at = at + 1
			elseif kinds[at] == "{" then keep(node.args, tableNode())
			else
				take("(")
				if kinds[at] ~= ")" then
					repeat keep(node.args, (expression())) until not accept(",")
				end
				take(")")
			end
			for _, value in ipairs(node.args) do value.up = node end
			node.func = func
			return keep(tree.calls, node)
		end
		-- Types given to a call by hand, as in `make<<number>>(1)`.
		local function instantiation()
			if kinds[at] ~= "<" or kinds[at + 1] ~= "<" then return false end
			at = at + 2
			typeList(">")
			take(">")
			return true
		end
		local function prefix()
			local node
			if accept("(") then
				node = { k = "paren", line = lines[at - 1], inner = expression() }
				node.inner.up = node
				take(")")
			else node = nameNode() end
			while true do
				local kind, line, grown = kinds[at], lines[at], nil
				if kind == "." then
					at = at + 1
					grown = keep(tree.indexes, { k = "index", line = line, object = node, key = take("name"), func = func })
				elseif kind == "[" then
					at = at + 1
					grown = keep(tree.indexes, { k = "index", line = line, object = node, keyNode = expression(), func = func })
					grown.keyNode.up = grown
					if grown.keyNode.k == "string" then grown.key = grown.keyNode.text end
					take("]")
				elseif kind == ":" then
					at = at + 1
					grown = { k = "method", line = line, object = node, name = take("name") }
					instantiation()
					arguments(grown)
				elseif kind == "(" or kind == "string" or kind == "{" or instantiation() then
					grown = { k = "call", line = line, object = node }
					arguments(grown)
				else return node end
				node.up, node = grown, grown
			end
		end
		local function simple()
			local kind, line = kinds[at], lines[at]
			if kind == "number" or kind == "string" then
				at = at + 1
				return { k = kind, line = line, text = texts[at - 1] }
			elseif kind == "nil" or kind == "true" or kind == "false" or kind == "..." then
				at = at + 1
				return { k = kind, line = line }
			elseif kind == "{" then return tableNode()
			elseif kind == "function" or kind == "@" then
				attributes()
				take("function")
				return functionBody(line)
			elseif kind == "if" then
				at = at + 1
				local node = { k = "ifelse", line = line, condition = expression() }
				take("then")
				node.yes = expression()
				if kinds[at] == "elseif" then
					kinds[at] = "if" -- The rest reads as an if expression of its own.
					node.no = simple()
				else take("else"); node.no = expression() end
				node.condition.up, node.yes.up, node.no.up = node, node, node
				return node
			elseif kind == "interp" then
				at = at + 1
				local node = { k = "interp", line = line, parts = {} }
				while not accept("interp_end") do
					local part = keep(node.parts, (expression()))
					part.up = node
					take("interp_mid")
				end
				return node
			end
			return prefix()
		end
		function expression(limit)
			limit = limit or 0
			local kind, line, node = kinds[at], lines[at], nil
			if kind == "not" or kind == "-" or kind == "#" then
				at = at + 1
				node = { k = "unary", line = line, op = kind, operand = expression(UNARY) }
				node.operand.up = node
			else
				node = simple()
				while accept("::") do skipType() end
			end
			while true do
				local strength = BINARY[kinds[at]]
				if not strength or strength[1] <= limit then return node end
				local grown = { k = "binary", line = lines[at], op = kinds[at], left = node, func = func }
				at = at + 1
				grown.right = expression(strength[2])
				grown.left.up, grown.right.up = grown, grown
				node = keep(tree.binaries, grown)
			end
		end
		local function expressions(parent)
			local list = {}
			repeat keep(list, (expression())).up = parent until not accept(",")
			return list
		end

		-- A name that is assigned was read as a use first; `write` tells the two apart.
		local function assigned(target)
			if target.k == "name" then target.write = true end
		end
		local function scoped(node)
			open()
			node.body = block()
			node.body.up = node
			close()
			return node
		end
		local readers = {}
		readers["do"] = function(line)
			local node = scoped({ k = "do", line = line })
			take("end")
			return node
		end
		readers["while"] = function(line)
			local node = keep(tree.loops, { k = "while", line = line, func = func, condition = expression() })
			node.condition.up = node
			take("do")
			scoped(node)
			take("end")
			return node
		end
		readers["repeat"] = function(line)
			local node = keep(tree.loops, { k = "repeat", line = line, func = func })
			open()
			node.body = block()
			node.body.up = node
			take("until")
			node.condition = expression() -- Sees the locals of the body.
			node.condition.up = node
			close()
			return node
		end
		readers["if"] = function(line)
			local node = { k = "if", line = line, clauses = {} }
			repeat
				local clause = keep(node.clauses, { condition = expression() })
				clause.condition.up = node
				take("then")
				open()
				clause.body = block()
				clause.body.up = node
				close()
			until not accept("elseif")
			if accept("else") then
				open()
				node.otherwise = block()
				node.otherwise.up = node
				close()
			end
			take("end")
			return node
		end
		readers["for"] = function(line)
			local start, node, names = at - 1, { k = "for", line = line, func = func }, {}
			repeat
				keep(names, take("name"))
				if accept(":") then skipType() end
			until not accept(",")
			node.numeric = accept("=")
			if not node.numeric then take("in") end
			node.values = expressions(node)
			-- A counting loop has one name, a start, an end and maybe a step.
			if node.numeric and (#names > 1 or #node.values < 2 or #node.values > 3) then fail() end
			take("do")
			open()
			node.names = {}
			for _, name in ipairs(names) do keep(node.names, declare(name, line, "loop", start)) end
			node.body = block()
			node.body.up = node
			close()
			take("end")
			return keep(tree.loops, node)
		end
		readers["function"] = function(line)
			local target, method = nameNode(), false
			while kinds[at] == "." or kinds[at] == ":" do
				method = kinds[at] == ":"
				at = at + 1
				local grown = { k = "index", line = line, object = target, key = take("name") }
				target.up, target = grown, grown
			end
			assigned(target)
			local node = { k = "functionstat", line = line, target = target, value = functionBody(line, method) }
			target.up, node.value.up = node, node
			return node
		end
		readers["local"] = function(line)
			local start = at - 1
			attributes()
			if accept("function") then
				local node = { k = "localfunction", line = line, start = start }
				local name = take("name")
				node.binding = declare(name, line, "function", start)
				node.value = functionBody(line)
				node.value.up, node.binding.init = node, node.value
				return node
			end
			local node, names = { k = "local", line = line, names = {}, values = {} }, {}
			repeat
				keep(names, take("name"))
				if accept("<") then take("name"); take(">") end
				if accept(":") then skipType() end
			until not accept(",")
			if accept("=") then node.values = expressions(node) end
			for index, name in ipairs(names) do
				local binding = keep(node.names, declare(name, line, "local", start, node.values[index]))
				binding.statement, binding.index = node, index
			end
			return node
		end
		readers["return"] = function(line)
			local node = keep(tree.jumps, { k = "return", line = line, func = func, values = {}, at = at })
			if not BLOCK_ENDS[kinds[at]] and kinds[at] ~= ";" then node.values = expressions(node) end
			return node
		end
		readers["break"] = function(line) return keep(tree.jumps, { k = "break", line = line, func = func, at = at }) end
		-- A type function runs while types are checked, so nothing in it belongs to the script.
		local function typeFunction(line)
			local kept = {}
			for key, list in pairs(tree) do if key ~= "scope" then kept[key] = list; tree[key] = {} end end
			take("name")
			functionBody(line)
			for key, list in pairs(kept) do tree[key] = list end
			return { k = "type", line = line }
		end
		local count = 0
		function statement()
			count = count + 1
			if count % 1024 == 0 and pause then pause() end
			local kind, line = kinds[at], lines[at]
			if kind == "@" then attributes(); kind = kinds[at] end
			if readers[kind] then
				at = at + 1
				return readers[kind](line)
			end
			if kind == "name" then
				local word, following = texts[at], kinds[at + 1]
				if word == "continue" and (BLOCK_ENDS[following] or following == ";" or following == "name" or KEYWORDS[following]) then
					at = at + 1
					return keep(tree.jumps, { k = "continue", line = line, func = func, at = at })
				end
				if word == "export" and following == "name" and texts[at + 1] == "type" then at = at + 1; word, following = "type", kinds[at + 1] end
				if word == "const" and (following == "name" or following == "function") then
					at = at + 1
					return readers["local"](line)
				end
				if word == "type" and following == "function" then at = at + 2; return typeFunction(line) end
				if word == "type" and following == "name" then
					at = at + 2
					if accept("<") then typeList(">") end
					take("=")
					skipType()
					return { k = "type", line = line }
				end
			end
			local target = prefix()
			if COMPOUND[kinds[at]] then
				local node = keep(tree.assigns, { k = "compound", line = line, op = kinds[at], targets = { target }, func = func })
				at = at + 1
				assigned(target)
				node.values = { expression() }
				target.up, node.values[1].up = node, node
				return node
			end
			if kinds[at] == "=" or kinds[at] == "," then
				local node = { k = "assign", line = line, targets = { target }, func = func }
				while accept(",") do keep(node.targets, prefix()) end
				take("=")
				node.values = expressions(node)
				for _, item in ipairs(node.targets) do
					if item.k ~= "name" and item.k ~= "index" then fail() end
					item.up = node
					assigned(item)
				end
				return keep(tree.assigns, node)
			end
			if target.k ~= "call" and target.k ~= "method" then fail() end
			local node = { k = "callstat", line = line, call = target }
			target.up = node
			return node
		end
		function block()
			local body = { k = "block", line = lines[at] }
			while not BLOCK_ENDS[kinds[at]] do
				local item = statement()
				item.up, item.index = body, #body + 1
				body[#body + 1] = item
				while accept(";") do end
				if item.k == "return" or item.k == "break" or item.k == "continue" then break end
			end
			return body
		end
		open()
		tree.scope = scope
		tree.body = block()
		if kinds[at] ~= "eof" then fail() end
		tree.tokens = at
		return tree
	end

	-- Returns the tree, or nil when the source is too long or uses syntax this reader lacks.
	-- `pause` is called now and then, so a long source does not hold up a frame. An error it
	-- raises ends the reading and reaches the caller.
	function M.read(source, pause)
		if type(source) ~= "string" or #source > M.MAX_BYTES then return nil end
		local ok, tree = pcall(read, source, pause)
		if not ok and tree ~= STOP then error(tree, 0) end
		return ok and tree or nil
	end
	return M
end
