-- Finds mistakes that compile fine and fail later in authored Luau. Every note is advice for
-- whoever wrote the source: a review never changes, stops or runs a script, and source it
-- cannot read simply gets no notes. A rule belongs here only when what it says is certain
-- from the source alone; anything that may be intended stays silent.
return function(env)
	local caps = env.require("runtime/caps")
	local reader = env.require("runtime/luau_tree")
	local M = { SHOWN = 8 }

	local function set(words)
		local out = {}
		for word in words:gmatch("%S+") do out[word] = true end
		return out
	end
	local LIBRARIES = set("task table string math coroutine os bit32 utf8 buffer Vector3 Vector2 CFrame Color3 UDim2 UDim Instance TweenInfo Ray Region3 Random NumberRange NumberSequence ColorSequence BrickColor DateTime RaycastParams OverlapParams")
	local SERVICES = set("Players ReplicatedStorage ReplicatedFirst RunService UserInputService TweenService HttpService TeleportService Lighting StarterGui StarterPack StarterPlayer CollectionService VirtualInputManager VirtualUser GuiService ContextActionService MarketplaceService PathfindingService SoundService TextChatService CoreGui Debris Stats Teams ProximityPromptService")
	local FOREIGN = { null = "nil", undefined = "nil", None = "nil", Nil = "nil", NULL = "nil", True = "true", False = "false" }
	local INSTEAD = { ["table.contains"] = "table.find(list, value)", ["table.includes"] = "table.find(list, value)", ["table.indexOf"] = "table.find(list, value)",
		["string.contains"] = "string.find(text, part, 1, true)", ["string.includes"] = "string.find(text, part, 1, true)",
		["string.startsWith"] = "text:sub(1, #prefix) == prefix", ["string.startswith"] = "text:sub(1, #prefix) == prefix",
		["string.trim"] = 'text:match("^%s*(.-)%s*$")', ["task.sleep"] = "task.wait(seconds)", ["os.sleep"] = "task.wait(seconds)" }
	local METHODS = set("GetService FindFirstChild FindFirstChildOfClass FindFirstChildWhichIsA FindFirstAncestor FindFirstAncestorOfClass FindFirstAncestorWhichIsA WaitForChild GetChildren GetDescendants IsA IsDescendantOf IsAncestorOf GetAttribute SetAttribute GetAttributes GetPropertyChangedSignal GetAttributeChangedSignal FireServer InvokeServer GetPlayers GetPlayerFromCharacter GetFullName LoadAnimation EquipTool UnequipTools PivotTo GetPivot")
	local FINDERS = set("FindFirstChild FindFirstChildOfClass FindFirstChildWhichIsA FindFirstAncestor FindFirstAncestorOfClass FindFirstAncestorWhichIsA")
	local FRAME = set("Heartbeat RenderStepped Stepped PreRender PreAnimation PreSimulation PostSimulation")
	-- Signals of services and the player, which outlive anything the script itself creates.
	local LASTING = set("Heartbeat RenderStepped Stepped PreRender PreAnimation PreSimulation PostSimulation CharacterAdded CharacterRemoving PlayerAdded PlayerRemoving InputBegan InputChanged InputEnded JumpRequest Idled OnClientEvent ChildAdded ChildRemoved DescendantAdded DescendantRemoving")
	local EVENTS = set("Died HealthChanged Touched TouchEnded Activated Deactivated Equipped Unequipped Triggered AncestryChanged Destroying Changed AttributeChanged StateChanged MouseButton1Click MouseButton1Down MouseButton1Up MouseEnter MouseLeave Completed Stopped Ended")
	for name in pairs(LASTING) do EVENTS[name] = true end
	local ABSTRACT = set("Instance BasePart PVInstance GuiObject GuiButton GuiLabel GuiBase GuiBase2d LayerCollector Light ValueBase Constraint JointInstance LuaSourceContainer BaseScript PostEffect BackpackItem BodyMover UIConstraint UILayout UIComponent UIBase DataModelMesh FaceInstance HandleAdornment PartAdornment Clothing CharacterAppearance TriangleMeshPart FormFactorPart")
	local ENUMS = set("KeyCode UserInputType UserInputState")
	local CONTROLS = set("Toggle Checkbox Slider Input NumberInput Dropdown Segmented Keybind ColorPicker ItemList RangeSlider PlayerDropdown VectorInput SortList CodeInput")
	local PARTS = set("Button Label Paragraph Divider Badge Progress TextView ActionGroup Callout KeyValue Table Chart Log Stats Tree ProfileManager Section Tab")
	for name in pairs(CONTROLS) do PARTS[name] = true end
	local ANSWERS = set("Callback OnCommit OnSubmit OnChanged Toggles")
	local SHOWS = set("SetValue Set SetText SetDescription SetContent SetDetail Append Notify SetItems SetStat SetRows SetCell Push Write SetTitle SetBadge")
	-- Which argument of these is a function that starts on its own.
	local STARTS = { ["task.spawn"] = 1, ["task.defer"] = 1, ["task.delay"] = 2, spawn = 1, delay = 2, ["coroutine.wrap"] = 1, ["coroutine.create"] = 1 }
	-- Methods that keep a function for later instead of calling it now.
	local LATER = set(":Connect :Once :Give :OnDestroy :Delay :Debounce :BindToRenderStep :OnChanged :OnVisibilityChanged :OnTabChanged")
	local WAITS = set("task.wait wait coroutine.yield :Wait :WaitForChild :InvokeServer :HttpGet :HttpGetAsync :GetAsync :PostAsync :RequestAsync :RequestStreamAroundAsync :PreloadAsync :ComputeAsync :MoveToFinished")
	local QUICK = set("print warn type typeof tostring tonumber pairs ipairs next select rawget rawset rawequal rawlen unpack assert error tick time setmetatable getmetatable :GetChildren :GetDescendants :FindFirstChild :FindFirstChildOfClass :FindFirstChildWhichIsA :IsA :GetAttribute :SetAttribute :GetFullName :GetPlayers :IsDescendantOf :FireServer :PivotTo :GetPivot :ChangeState :TakeDamage :Destroy :Clone")
	local CLOCKS = set("os.clock os.time tick time :GetServerTimeNow DateTime.now")
	local HEAVY = { [":GetDescendants"] = "GetDescendants", [":FireServer"] = "FireServer", [":InvokeServer"] = "InvokeServer", [":HttpGet"] = "HttpGet" }
	-- Calls that do something in the game, so losing their failure hides why nothing happens.
	local ACTS = set(":FireServer :InvokeServer :Activate :MoveTo :Move :PivotTo :EquipTool :Teleport :TeleportToPlaceInstance :SendKeyEvent :SendMouseButtonEvent fireclickdetector fireproximityprompt firetouchinterest firesignal mouse1click mouse1press keypress keyclick")
	local BODY = set("root hrp rootpart humanoidrootpart myroot myhrp playerroot charroot characterroot")
	local SOLID = set("root hrp rootpart humanoidrootpart part primarypart torso head handle")
	local COMPARE = set("== ~= < > <= >=")
	local ORDER = set("< > <= >=")

	local function short(name) return #name > 48 and name:sub(1, 45) .. "..." or name end

	-- Source text of a plain expression, so two mentions of the same thing can be matched.
	local function text(node)
		local kind = node and node.k
		if kind == "name" then return node.name
		elseif kind == "paren" then return text(node.inner)
		elseif kind == "string" then return '"' .. node.text .. '"'
		elseif kind == "number" then return node.text
		elseif kind == "index" then
			local object, key = text(node.object), node.key or text(node.keyNode)
			return object and key and object .. "." .. key or nil
		elseif kind == "call" or kind == "method" then
			local object, parts = text(node.object), {}
			if not object then return nil end
			for index, value in ipairs(node.args) do
				parts[index] = text(value)
				if not parts[index] then return nil end
			end
			return object .. (kind == "method" and ":" .. node.name or "") .. "(" .. table.concat(parts, ",") .. ")"
		end
		return nil
	end
	local function plain(node)
		while node and node.k == "paren" do node = node.inner end
		return node
	end
	-- "task.wait" or "pcall": the name of a global or of a library member, also through a
	-- local that only renames it.
	local function global(node)
		node = plain(node)
		if node.k == "index" and node.key and node.object.k == "name" and not node.object.binding then return node.object.name .. "." .. node.key end
		if node.k ~= "name" then return nil end
		if not node.binding then return node.name end
		local value = node.binding.value
		return value and value.k == "index" and value.key and value.object.k == "name" and not value.object.binding and value.object.name .. "." .. value.key or nil
	end
	-- The function a value stands for when the script itself defines it.
	local function given(node)
		node = plain(node)
		if not node then return nil end
		if node.k == "function" then return node end
		if node.k == "call" and node.path == "newcclosure" then return given(node.args[1]) end
		local value = node.k == "name" and node.binding and node.binding.value
		return value and value.k == "function" and value or nil
	end
	local function within(node, outer)
		while node do
			if node == outer then return true end
			node = node.up
		end
		return false
	end
	-- True when the value is certainly an Instance, from how the script got it.
	local function instance(node, depth)
		node, depth = plain(node), (depth or 0) + 1
		if not node or depth > 8 then return false end
		if node.k == "name" then
			local binding = node.binding
			if not binding then return node.name == "game" or node.name == "workspace" or node.name == "script" end
			local list = binding.loop and binding.loop.names[2] == binding and plain(binding.loop.values[1])
			if list and list.k == "call" and (list.path == "ipairs" or list.path == "pairs") then list = plain(list.args[1]) end
			if list then return list.k == "method" and (list.name == "GetChildren" or list.name == "GetDescendants" or list.name == "GetPlayers") end
			return binding.value ~= nil and instance(binding.value, depth)
		end
		if node.k == "index" then return node.key ~= nil and instance(node.object, depth) end
		if node.k == "method" then return FINDERS[node.name] or node.name == "WaitForChild" or node.name == "GetService" or false end
		if node.k == "call" then return node.path == "Instance.new" end
		return node.k == "binary" and node.op == "or" and instance(node.left, depth) and instance(node.right, depth)
	end
	-- True where the script asks whether a value is there at all.
	local function tested(node)
		local child, up = node, node.up
		while up do
			local kind = up.k
			if kind == "binary" then return up.op == "and" or up.op == "or" or up.op == "==" or up.op == "~=" end
			if kind == "unary" then return up.op == "not" end
			if kind == "if" then return true end
			if kind == "while" or kind == "repeat" or kind == "ifelse" then return child == up.condition end
			-- An argument counts when the call asks: type(x), assert(x) or `if alive(x) then`.
			local argument = (kind == "call" or kind == "method") and child ~= up.object
			if argument and (up.path == "type" or up.path == "typeof" or up.path == "assert" or up.path == "pcall") then return true end
			if kind ~= "paren" and not argument then return false end
			child, up = up, up.up
		end
		return false
	end
	-- True where only truth matters: a condition, through any and/or around the node.
	local function condition(node)
		local child, up = node, node.up
		while up do
			if up.k == "if" then return true end
			if up.k == "while" or up.k == "repeat" or up.k == "ifelse" then return child == up.condition end
			if up.k ~= "paren" and not (up.k == "binary" and (up.op == "and" or up.op == "or")) then return false end
			child, up = up, up.up
		end
		return false
	end

	-- What the tree needs before rules can ask about it: which value a name keeps, what each
	-- function and loop calls, and how a loop can end.
	local function prepare(tree)
		local main = { k = "function", line = 1, calls = {}, params = {}, main = true }
		tree.main, tree.defined, tree.assigned = main, {}, {}
		for _, func in ipairs(tree.functions) do func.calls = {} end
		for _, loop in ipairs(tree.loops) do
			loop.calls = {}
			for _, binding in ipairs(loop.names or {}) do binding.loop = loop end
		end
		for _, binding in ipairs(tree.bindings) do
			local writes, value = 0, binding.init
			local values = binding.statement and #binding.statement.values or 0
			binding.empty = binding.kind == "local" and values == 0
			if binding.kind == "param" or binding.kind == "loop" or (values > 0 and not value) then value = false end
			for _, use in ipairs(binding.uses) do
				if use.write then
					local up = use.up
					writes = writes + 1
					if value ~= nil then value = false
					elseif up.k == "functionstat" then value = up.value
					else value = up.k == "assign" and #up.targets == 1 and #up.values == 1 and up.values[1] or false end
				end
			end
			binding.writes, binding.reads, binding.value = writes, #binding.uses - writes, value or nil
		end
		for _, use in ipairs(tree.globals) do
			if use.write then tree.assigned[use.name] = true end
		end
		for _, call in ipairs(tree.calls) do
			call.path = call.k == "method" and ":" .. call.name or global(call.object)
			local owner, up = call.func or main, call.up
			owner.calls[#owner.calls + 1] = call
			while up and up ~= call.func do
				if up.k == "while" or up.k == "repeat" or up.k == "for" then up.calls[#up.calls + 1] = call end
				up = up.up
			end
			if CLOCKS[call.path or ""] then owner.clock = true end
			-- `loadstring(...)()` with nothing kept: whatever it runs may add globals.
			if call.path == "setfenv" or call.k == "call" and call.object.k == "call" and call.up and call.up.k == "callstat" then tree.loads = true end
		end
		for _, jump in ipairs(tree.jumps) do
			local up = jump.up
			while up and up ~= jump.func do
				if up.k == "while" or up.k == "repeat" or up.k == "for" then
					if jump.k ~= "continue" then up.exits = true end
					jump.loop = jump.loop or up
					if jump.k ~= "return" then break end
				end
				up = up.up
			end
			if jump.k == "return" and jump.func and #jump.values > 0 then jump.func.answers = true end
		end
		for _, node in ipairs(tree.binaries) do
			if node.op == "%" then (node.func or main).clock = true end
		end
		-- Names of fields and methods the script makes itself, and of globals it makes.
		local function define(key) if key then tree.defined[key] = true end end
		for _, item in ipairs(tree.tables) do
			for _, entry in ipairs(item.items) do define(entry.key) end
		end
		for _, node in ipairs(tree.indexes) do
			if node.up and node.up.k == "functionstat" then define(node.key) end
		end
		for _, node in ipairs(tree.assigns) do
			for _, target in ipairs(node.targets) do
				local object = target.k == "index" and plain(target.object)
				if object then define(target.key) end
				if object and object.k == "call" and object.path == "getgenv" and target.key then tree.assigned[target.key] = true end
			end
		end
	end

	-- Whether anything in these calls waits: true, false, or nil when it cannot be known.
	local waits
	function waits(calls, seen)
		local unknown = false
		for _, call in ipairs(calls) do
			local path = call.path
			if path and (WAITS[path] or path:find("Async$")) then return true end
			local func = call.k == "call" and given(call.object)
			if func then
				seen = seen or {}
				if not seen[func] then
					seen[func] = true
					local inner = waits(func.calls, seen)
					if inner then return true end
					unknown = unknown or inner == nil
				end
			elseif path == "pcall" or path == "xpcall" then
				local inner = given(call.args[1])
				local wait = inner and waits(inner.calls, seen)
				if wait then return true end
				unknown = unknown or wait == nil
			elseif not path or not (QUICK[path] or LIBRARIES[path:match("^(%w+)%.") or ""]) then unknown = true end
		end
		if unknown then return nil end
		return false
	end
	-- Every function that runs as part of `from`, without what it starts separately.
	local function reach(from)
		local found, list, index = { [from] = true }, { from }, 1
		local function add(node)
			local func = given(node)
			if func and not found[func] then found[func] = true; list[#list + 1] = func end
		end
		while list[index] do
			for _, call in ipairs(list[index].calls) do
				if call.k == "call" then add(call.object) end
				if not STARTS[call.path or ""] and not LATER[call.path or ""] then
					for _, value in ipairs(call.args) do add(value) end
				end
			end
			index = index + 1
		end
		return found, list
	end

	-- Mistakes in names: what is nil because of where it was written.
	local function names(tree, note, exists)
		local asked, sought = {}, {}
		local function ask(name)
			if not sought[name] then sought[name] = true; asked[#asked + 1] = name end
		end
		local known = {} -- Names the script itself tests for before using them.
		for _, use in ipairs(tree.globals) do
			if not use.write and tested(use) then known[use.name] = true end
			ask(use.name)
		end
		for _, node in ipairs(tree.indexes) do
			local object = node.object
			if object.k == "name" and not object.binding and LIBRARIES[object.name] and node.key then
				ask(object.name .. "." .. node.key)
				if tested(node) then known[object.name .. "." .. node.key] = true end
			end
		end
		local found = exists(asked)
		if not found then return end
		local function encloses(outer, inner)
			while inner do
				if inner == outer then return true end
				inner = inner.parent
			end
			return false
		end
		for _, use in ipairs(tree.globals) do
			local name, up = use.name, use.up
			local reads = up and ((up.k == "call" or up.k == "method" or up.k == "index") and up.object == use
				or up.k == "binary" and up.op ~= "and" and up.op ~= "or" and up.op ~= "==" and up.op ~= "~=")
			local missing = not use.write and not tree.assigned[name] and found[name] == false
			if missing and FOREIGN[name] then note(1, use.line, string.format("Luau has no `%s`; that is an unset variable here. Write `%s`.", name, FOREIGN[name]))
			elseif missing then
				local own, later, other
				for _, binding in ipairs(tree.byName[name] or {}) do
					if encloses(binding.scope, use.scope) and binding.kind ~= "param" and binding.kind ~= "loop" then
						if binding.start < use.at and use.at < binding.active then own = binding
						elseif binding.start > use.at then later = later or binding end
					end
					other = other or binding
				end
				name = short(name)
				if own then
					if use.func ~= own.func or reads then
						note(1, use.line, string.format("`%s` is still nil inside the statement that declares it. Put `local %s` on the line before, then assign it.", name, name))
					end
				elseif later then
					note(1, use.line, string.format("`%s` is declared further down, on line %d, so it is nil here. Move that declaration above this function, or put `local %s` at the top and assign it later.", name, later.line, name))
				elseif other then
					if not tested(use) then
						note(1, use.line, string.format("`%s` only exists inside the block or function on line %d; here it is nil. Declare it outside, or pass it in.", name, other.line))
					end
				elseif reads and not known[use.name] and not tree.loads then
					note(1, use.line, SERVICES[use.name] and string.format('`%s` is not defined. Add `local %s = game:GetService("%s")`.', name, name, name)
						or string.format("`%s` is not defined in this source or on this client.", name))
				end
			end
		end
		for _, node in ipairs(tree.indexes) do
			local object = node.object
			local member = object.k == "name" and not object.binding and node.key and object.name .. "." .. node.key
			if member and found[member] == false and found[object.name] and not known[member] and not tree.assigned[object.name] and node.up and node.up.k == "call" and node.up.object == node then
				local instead = INSTEAD[member] or (node.key == "New" and object.name .. ".new") or nil
				note(1, node.line, string.format("`%s` does not exist.%s", short(member), instead and " Use `" .. instead .. "`." or ""))
			end
		end
	end

	-- Mistakes in values: comparisons and calls that can only go one way.
	local function values(tree, note)
		for _, node in ipairs(tree.binaries) do
			local left, right, op = plain(node.left), plain(node.right), node.op
			local function sides(test)
				if test(left, right) then return left, right end
				if test(right, left) then return right, left end
				return nil
			end
			if op == "or" and right.k == "true" then
				if condition(node) then note(1, node.line, "`or true` makes this condition always true.")
				elseif (left.k == "index" or left.k == "name" or left.k == "binary") and node.up and node.up.k ~= "return" then
					note(1, node.line, "`or true` turns a chosen false back into true. Compare instead: `value ~= false`.")
				end
			elseif op == "or" and (right.k == "string" or right.k == "number") and condition(node) then
				note(1, node.line, "The part after `or` is always true here. Repeat the comparison: `x == a or x == b`.")
			elseif op == "and" and right.k == "false" and condition(node) then note(1, node.line, "`and false` makes this condition never true.")
			elseif op == "or" and left.k == "binary" and left.op == "and" and (plain(left.right).k == "false" or plain(left.right).k == "nil") then
				note(1, node.line, "`a and false or b` always gives b. Use `if a then false else b`.")
			elseif (op == "or" or op == "and") and left.k == "binary" and right.k == "binary" and left.op == (op == "or" and "~=" or "==") and right.op == left.op
				and text(left.left) and text(left.left) == text(right.left) and not text(left.left):find("(", 1, true) -- A call may answer differently.
				and (plain(left.right).k == "string" or plain(left.right).k == "number")
				and plain(right.right).k == plain(left.right).k and plain(left.right).text ~= plain(right.right).text then
				note(1, node.line, op == "or" and "`x ~= a or x ~= b` is always true. Use `and`." or "`x == a and x == b` is never true. Use `or`.")
			elseif COMPARE[op] and node.left.k == "unary" and node.left.op == "not" and right.k ~= "true" and right.k ~= "false" and right.k ~= "nil" and right.k ~= "unary" then
				note(1, node.line, "`not a " .. op .. " b` compares `not a` with b. Write `not (a " .. op .. " b)`.")
			elseif COMPARE[op] then
				local enum, word = sides(function(a, b) return a.k == "index" and ENUMS[a.key or ""] and b.k == "string" and a.object.k == "name" and a.object.name:lower():find("input") end)
				if enum then note(1, node.line, string.format("%s is an Enum, so it never equals text. Compare it with `Enum.%s.%s`.", enum.key, enum.key, short(word.text))) end
				local class, name = sides(function(a, b) return a.k == "index" and a.key == "ClassName" and b.k == "string" and ABSTRACT[b.text] and not tree.defined.ClassName end)
				if class then note(1, node.line, string.format('No object has the ClassName `%s`; it is a base class. Use `:IsA("%s")`.', name.text, name.text)) end
				local label = sides(function(a, b) return a.k == "index" and a.key == "Text" and b.k == "number" end)
				if label then note(1, node.line, "Text is a string, so it cannot be compared with a number. Read the number out of it with tonumber first.") end
				if ORDER[op] and sides(function(a) return a.k == "binary" and a.op == "-" and plain(a.left).key == "Position" and plain(a.right).key == "Position" end) then
					note(1, node.line, "This compares a Vector3 with a number. Add `.Magnitude`.")
				end
			elseif (op == "+" or op == "-") and sides(function(a, b)
				local owner = b.k == "number" and a.k == "index" and (a.key == "CFrame" or a.key == "Position") and plain(a.object)
				return owner and (a.key == "CFrame" or SOLID[(owner.name or owner.key or ""):lower()])
			end) then
				note(1, node.line, "A CFrame or Vector3 cannot be added to a plain number. Add a Vector3.")
			end
		end
		for _, node in ipairs(tree.assigns) do
			for index, target in ipairs(node.targets) do
				local value, owner = plain(node.values[index]), target.k == "index" and plain(target.object)
				local own = owner and owner.k == "name" and owner.binding and owner.binding.value -- A table of the script holds anything.
				if node.k == "assign" and owner and value and not (own and own.k == "table") then
					if target.key == "CFrame" and ((value.k == "index" and value.key == "Position") or (value.k == "call" and value.path == "Vector3.new")) then
						note(1, node.line, "CFrame needs a CFrame and this is a Vector3. Write `CFrame.new(position)`.")
					elseif target.key == "Position" and ((value.k == "index" and value.key == "CFrame") or (value.k == "call" and value.path == "CFrame.new")) then
						note(1, node.line, "Position needs a Vector3 and this is a CFrame. Use its `.Position`.")
					end
				end
			end
		end
		for _, node in ipairs(tree.tables) do
			local seen = {}
			for _, item in ipairs(node.items) do
				if item.key and seen[item.key] then note(1, item.line, string.format("`%s` is set twice in this table, so the first one is lost.", short(item.key))) end
				if item.key then seen[item.key] = true end
			end
		end
	end

	-- Mistakes in calls and loops.
	local function flow(tree, note)
		for _, call in ipairs(tree.calls) do
			local object, first, last = call.object, plain(call.args[1]), plain(call.args[#call.args])
			local owner = object.k == "index" and text(object.object)
			-- Without a colon the object itself must come first; a literal or nothing there is not it.
			if call.k == "call" and object.k == "index" and METHODS[object.key or ""] and owner and instance(object.object)
				and (not first or first.k == "string" or first.k == "number" or first.k == "table" or first.k == "function") then
				note(1, call.line, string.format("`%s` needs a colon: `%s:%s(...)`.", object.key, short(owner), object.key))
			elseif call.k == "method" and object.k == "name" and not object.binding and LIBRARIES[object.name] then
				note(1, call.line, string.format("`%s` is called with a dot: `%s.%s(...)`.", object.name, object.name, call.name))
			end
			if call.k == "method" and (call.name == "FindFirstChildOfClass" or call.name == "FindFirstAncestorOfClass") and first and first.k == "string" and ABSTRACT[first.text] then
				note(1, call.line, string.format('%s("%s") never finds anything, because that is a base class. Use %s.', call.name, first.text, (call.name:gsub("OfClass", "WhichIsA"))))
			end
			if (call.path == ":MoveTo" or call.path == ":PivotTo") and first and first.k == "index" and first.key == (call.name == "MoveTo" and "CFrame" or "Position") then
				note(1, call.line, call.name == "MoveTo" and "MoveTo needs a Vector3. Pass `.Position`." or "PivotTo needs a CFrame. Pass `CFrame.new(position)`.")
			end
			local swap = last and last == call.args[#call.args] and (last.k == "method" and last.name == "gsub" or last.k == "call" and last.path == "string.gsub")
			if swap and (call.path == "tonumber" and #call.args == 1 or call.path == "table.insert") then
				note(1, call.line, string.format("gsub returns the text and a count, and %s takes both. Put gsub in its own parentheses.", call.path))
			end
			if call.path == "Color3.new" then
				for _, value in ipairs(call.args) do
					if value.k == "number" and (tonumber(value.text) or 0) > 1 then note(1, call.line, "Color3.new takes 0 to 1. Use Color3.fromRGB for 0 to 255."); break end
				end
			end
			-- A function that returns nothing, used as if it did.
			local func, up = call.k == "call" and object.k == "name" and object.binding and given(object), call.up
			if func and not func.answers and up then
				local name = short(object.name)
				if (up.k == "call" or up.k == "method") and up.object ~= call then
					if STARTS[up.path or ""] or up.path == ":Connect" or up.path == ":Once" or up.path == "pcall" then
						note(1, call.line, string.format("This calls `%s` right away and passes its empty result. Pass `%s` without the parentheses.", name, name))
					end
				elseif up.k == "local" and up.names[1].name ~= "_" or up.k == "assign" or up.k == "if" or up.k == "while" or up.k == "repeat"
					or up.k == "binary" and up.op ~= "and" and up.op ~= "or" or up.k == "index" or up.k == "method" and up.object == call then
					note(1, call.line, string.format("`%s` returns nothing, so its result here is always nil.", name))
				end
			end
		end
		for _, binding in ipairs(tree.bindings) do
			local value, name = binding.value, short(binding.name)
			if binding.empty and binding.writes == 0 and binding.reads > 0 then
				note(1, binding.line, string.format("`%s` is declared but never given a value, so it is always nil.", name))
			end
			local kind = value and value.k
			local connection = kind == "method" and (value.name == "Connect" or value.name == "Once") and value.object.k == "index" and EVENTS[value.object.key or ""] and not tree.defined.Connect
			local created = kind == "call" and value.path == "Instance.new"
			local caught = kind == "call" and (value.path == "pcall" or value.path == "xpcall") and (binding.index or 1) == 1
			local loaded = kind == "call" and (value.path == "loadstring" or value.path == "assert" and value.args[1] and plain(value.args[1]).path == "loadstring")
			local control = kind == "method" and CONTROLS[value.name] and binding.init and binding.writes == 0
			for _, use in ipairs(binding.uses) do
				local up = use.up
				if loaded and up and (up.k == "index" or up.k == "method") and up.object == use then
					note(1, binding.line, string.format("`%s` is the loaded function, not what it returns. Call it: `loadstring(source)()`.", name))
				end
				-- Equal to another control is a real question; equal to a plain value never is.
				local other = control and up and up.k == "binary" and up.op ~= "and" and up.op ~= "or" and plain(up.left == use and up.right or up.left)
				local compared = other and (up.op ~= "==" and up.op ~= "~=" or other.k == "number" or other.k == "string" or other.k == "true" or other.k == "false")
				if control and up and (compared or condition(use) or up.path == "task.wait") then
					note(1, up.line or use.line, string.format("`%s` is the control itself, so this never sees its value. Use `%s:Get()`.", name, name))
				end
				if up and up.k == "index" and up.object == use then
					local key = short(up.key or "")
					local write = up.up and up.up.k == "assign" and up.up.targets[1] == up and plain(up.up.values[1])
					if connection and up.key and up.key ~= "Connected" and up.key ~= "Disconnect" then
						note(1, up.line, string.format("A connection cannot hold a field of your own (`%s`). Keep it in a local or in your state table.", key))
					elseif created and write and (up.key or ""):find("^[%l_]") and (up.key:sub(1, 1) == "_" or write.k == "table" or write.k == "function") then
						note(1, up.line, string.format("An Instance cannot hold a field of your own (`%s`). Keep it in a table keyed by the Instance.", key))
					end
				end
				if caught and up and (up.k == "index" or up.k == "method" or up.k == "call") and up.object == use then
					note(1, up.line, string.format("`%s` is pcall's true or false, not the result. Write `local ok, %s = pcall(...)`.", name, name))
				end
			end
		end
		local cancels = false -- A cancelled task ends its loop from outside.
		for _, call in ipairs(tree.calls) do cancels = cancels or call.path == "task.cancel" or call.path == "coroutine.close" end
		for _, loop in ipairs(tree.loops) do
			-- A condition made only of names that nothing changes.
			local fixed, seen = loop.condition ~= nil, 0
			local function look(node)
				node = plain(node)
				if node.k == "name" and node.binding then
					-- A name declared inside the loop is new on every pass.
					local fresh = node.binding.statement and within(node.binding.statement, loop)
					seen, fixed = seen + 1, fixed and not fresh and node.binding.writes == 0
					loop.fixed = node.name
				elseif node.k == "unary" and node.op == "not" then look(node.operand)
				elseif node.k == "binary" then look(node.left); look(node.right)
				elseif node.k ~= "true" and node.k ~= "false" and node.k ~= "nil" and node.k ~= "number" and node.k ~= "string" then fixed = false end
			end
			if loop.condition then look(loop.condition) end
			local endless = loop.condition and not loop.exits and (fixed or loop.condition.k == "true" and loop.k == "while")
			if endless and seen > 0 and not cancels then
				note(1, loop.line, string.format("Nothing changes `%s` while this loop runs, so it never ends. Read the current value in the condition, such as `control:Get()` or a field of your state.", short(loop.fixed)))
			end
			local waiting = loop.condition and waits(loop.calls)
			if endless and waiting == false then note(1, loop.line, "This loop never waits, so it freezes the game. Give it a task.wait().") end
			local always = loop.k == "while" and not loop.exits and (loop.condition.k == "true" or loop.condition.path == "task.wait" or loop.condition.path == "wait")
			if always and waiting ~= false and loop.up and loop.up[#loop.up] ~= loop then
				note(1, loop.line, "This loop never ends, so nothing written after it runs. Start it with task.spawn or make it a timed job.")
			end
			if loop.numeric and not loop.values[3] and plain(loop.values[1]).k == "unary" and plain(loop.values[1]).op == "#" and plain(loop.values[2]).k == "number" then
				note(1, loop.line, "Counting down needs a step: `for i = #list, 1, -1 do`. Without it this loop does not run.")
			end
			if loop.k == "for" then
				local list = plain(loop.values[1])
				local looped = not loop.numeric and list and (list.k == "call" and (list.path == "ipairs" or list.path == "pairs") and list.args[1] or list)
				if looped and instance(looped) then
					local name = text(looped)
					note(1, loop.line, string.format("This loops over an Instance itself, which is an error. Loop over `%s:GetChildren()`.", name and short(name) or "it"))
				end
				local counted = loop.numeric and plain(loop.values[2])
				local over = loop.numeric and not loop.values[3] and counted.k == "unary" and counted.op == "#" and text(counted.operand)
					or not loop.numeric and (list.k == "call" and (list.path == "ipairs" or list.path == "pairs") and text(list.args[1]) or list.k == "name" and list.name)
				for _, call in ipairs(over and loop.calls or {}) do
					local position = call.path == "table.remove" and plain(call.args[2])
					if position and position.k == "name" and position.binding == loop.names[1] and text(call.args[1]) == over then
						-- Leaving the loop afterwards, or removing the one item that was looked for, is fine.
						local up, fine = call.up, false
						while up and up ~= loop do
							if up.k == "block" then fine = fine or up[#up].k == "break" or up[#up].k == "return" end
							for _, clause in ipairs(up.k == "if" and up.clauses or {}) do
								local test = plain(clause.condition)
								if test.k == "binary" and test.op == "==" and within(call, clause.body) then
									for _, side in ipairs({ plain(test.left), plain(test.right) }) do fine = fine or side.k == "name" and side.binding ~= nil and side.binding == loop.names[2] end
								end
							end
							up = up.up
						end
						if not fine then note(1, call.line, "Removing while counting up skips the next item. Count down: `for i = #list, 1, -1 do`.") end
					end
				end
			end
		end
		-- A metamethod hook runs inside every matching call the game makes.
		for _, call in ipairs(tree.calls) do
			local func = call.path == "hookmetamethod" and given(call.args[3])
			if func then
				local found, list = reach(func)
				for _, item in ipairs(list) do
					for _, inner in ipairs(item.calls) do
						if WAITS[inner.path or ""] then note(1, inner.line, "A hook must not wait: it stops the game's own call. Queue the work and do it from your job.") end
					end
				end
				local up = call.up
				local keep = up and (up.k == "local" and up.names[1] or up.k == "assign" and #up.targets == 1 and up.targets[1].k == "name" and up.targets[1].binding)
				local passes = up and up.k ~= "callstat" and not keep
				for _, use in ipairs(keep and keep.uses or {}) do
					local from = use.func
					while from do
						if found[from] then passes = true end
						from = from.outer
					end
				end
				if not passes then note(1, call.line, "This hook never calls the original, so the game's own calls stop working. Keep what hookmetamethod returns and return `original(self, ...)` for everything you do not change.") end
			end
		end
		for _, jump in ipairs(tree.jumps) do
			local loop = jump.k == "continue" and jump.loop
			if loop and loop.k ~= "for" then
				local before, after = false, false
				for _, call in ipairs(loop.calls) do
					local wait = waits({ call })
					if call.at < jump.at or within(call, loop.condition) then before = before or wait ~= false elseif wait then after = true end
				end
				if after and not before then note(1, jump.line, "`continue` skips the wait further down, so this loop spins without a pause. Wait at the top of the loop.") end
			end
		end
	end

	-- What a script that keeps running gets wrong over time.
	local function lasting(tree, note)
		local window, frames, repeating, again = nil, {}, {}, {}
		local function add(func)
			if func and not again[func] then again[func] = true; repeating[#repeating + 1] = func end
		end
		for _, call in ipairs(tree.calls) do
			local signal = call.k == "method" and (call.name == "Connect" or call.name == "Once") and call.object.k == "index" and call.object.key
			call.signal = signal or nil
			if call.k == "method" and call.name == "CreateWindow" then window = window or call end
			local func
			if signal and FRAME[signal] then func = given(call.args[1]) elseif call.path == ":BindToRenderStep" then func = given(call.args[3]) end
			if func then func.frame = true; frames[#frames + 1] = func; add(func) end
			call.task = given(call.args[STARTS[call.path or ""] or 0])
		end
		for _, call in ipairs(tree.calls) do
			local parts = call.task and reach(call.task)
			for _, loop in ipairs(parts and tree.loops or {}) do
				if parts[loop.func or 0] and loop.k ~= "for" then add(call.task) end
			end
		end
		if not window and #repeating == 0 then return end
		-- A task that something repeating starts is started again and again.
		local index = 1
		while repeating[index] do
			local _, list = reach(repeating[index])
			for _, item in ipairs(list) do
				for _, call in ipairs(item.calls) do
					if call.task and not again[call.task] and waits(call.task.calls) then
						add(call.task)
						-- A flag set right before the start, or cleared inside, keeps it to one at a time.
						local statement, flagged = call, false
						while statement.up and statement.up.k ~= "block" do statement = statement.up end
						local _, inner = reach(call.task)
						for _, node in ipairs(tree.assigns) do
							local value = plain(node.values[1]).k
							flagged = flagged or node.up == statement.up and value == "true"
							for _, part in ipairs(inner) do flagged = flagged or node.func == part and (value == "false" or value == "nil") end
						end
						if not flagged then note(2, call.line, "This starts another copy while the earlier one may still be running. Set a busy flag before it and clear it when it ends.") end
					end
				end
			end
			index = index + 1
		end

		-- Functions whose errors are caught, and functions that only clean up.
		local caught, tidy = {}, {}
		for _, call in ipairs(tree.calls) do
			local list = (call.path == "pcall" or call.path == "xpcall") and caught or (call.path == ":OnDestroy" or call.path == ":Give") and tidy
			local func = list and given(call.args[1])
			if func then list[func] = true end
		end
		for _, binding in ipairs(tree.bindings) do
			local name = binding.value and binding.value.k == "function" and binding.name:lower()
			if name and (name:find("clean") or name:find("destroy") or name:find("stop") or name:find("restore") or name:find("close") or name:find("unload") or name:find("disconnect")) then tidy[binding.value] = true end
		end
		local function under(func, marks)
			while func do
				if marks[func] then return true end
				func = func.outer
			end
			return false
		end

		-- The body the script started with.
		local kept = {}
		local function body(node)
			node = plain(node)
			if not node then return false end
			if node.k == "name" then return node.binding and node.binding.body or false end
			if node.k == "binary" then return body(node.left) or body(node.right) end
			if node.k == "index" then return node.key == "Character" or body(node.object) end
			if node.k == "method" then
				if node.name == "Wait" then return node.object.k == "index" and node.object.key == "CharacterAdded" end
				return (FINDERS[node.name] or node.name == "WaitForChild") and body(node.object)
			end
			return false
		end
		for _, binding in ipairs(tree.bindings) do
			if binding.kind == "local" and not binding.func and binding.writes == 0 and binding.init and body(binding.init) then
				binding.body = true
				for _, use in ipairs(binding.uses) do
					if use.func then kept[#kept + 1] = binding; break end
				end
			end
		end
		if #kept > 0 then
			local list = {}
			for index = 1, math.min(#kept, 4) do list[index] = "`" .. short(kept[index].name) .. "`" end
			note(2, kept[1].line, table.concat(list, ", ") .. " are looked up once and still point at the old body after a respawn. Look them up from player.Character where they are used.")
		end

		for _, func in ipairs(frames) do
			local _, list = reach(func)
			local paced, flagged = false, false
			for _, item in ipairs(list) do paced = paced or item.clock end
			local delta = func.params[1]
			for _, use in ipairs(delta and delta.uses or {}) do paced = paced or use.up and (use.up.k == "binary" or use.up.k == "compound") end
			for _, node in ipairs(tree.assigns) do
				if node.func == func and node.values[1] and node.values[1].k == "true" then flagged = true end
			end
			for _, item in ipairs(paced and {} or list) do
				for _, call in ipairs(item.calls) do
					local name = HEAVY[call.path or ""]
					if name and not flagged then note(2, call.line, string.format("%s runs on every frame here. Run it on an interval.", name)) end
				end
			end
			for _, call in ipairs(flagged and {} or func.calls) do
				if call.path ~= ":HttpGet" and WAITS[call.path or ""] then
					note(2, call.line, "This handler waits, so every frame starts another copy while the earlier ones still wait. Use a busy flag or a timed job.")
				end
			end
		end

		-- Two loops that both place the character.
		local movers, moving, spot = {}, 0, nil
		local function mover(node, func)
			node = plain(node)
			local name = node.k == "name" and node.name or node.k == "index" and node.key
			if name and BODY[name:lower()] then movers[func or tree.main] = true; return true end
			return false
		end
		for _, node in ipairs(tree.assigns) do
			for _, target in ipairs(node.targets) do
				if target.k == "index" and (target.key == "CFrame" or target.key == "Position") and mover(target.object, node.func) then spot = spot or node.line end
			end
		end
		for _, call in ipairs(tree.calls) do
			local name = plain(call.object).name
			if call.path == ":PivotTo" and (body(call.object) or name == "character" or name == "char") then movers[call.func or tree.main] = true; spot = spot or call.line end
		end
		for _, func in ipairs(repeating) do
			local found = reach(func)
			for item in pairs(movers) do
				if found[item] then moving = moving + 1; break end
			end
		end
		if moving > 1 then
			note(2, spot, string.format("%d loops running side by side place the character, so they pull it back and forth. Let one loop choose what to do and one function move it.", moving))
		end

		local looped, owned, unowned = {}, false, nil
		for _, func in ipairs(repeating) do
			for item in pairs((reach(func))) do looped[item] = true end
		end
		for _, call in ipairs(tree.calls) do
			local up, func = call.up, call.func
			local result = up and up.k == "local" and up.names[1]
			local dropped = up and (up.k == "callstat" or result and result.reads == 0 and result.writes == 0)
			if call.signal and dropped then
				local loop = up
				while loop and loop ~= func and loop.k ~= "while" and loop.k ~= "repeat" do loop = loop.up end
				if func and func.frame or loop and loop ~= func then
					note(2, call.line, "This adds another connection on every pass. Connect once, or disconnect the previous one first.")
				elseif window and call.name == "Connect" and LASTING[call.signal] then
					note(2, call.line, "This connection keeps running after the window closes. Wrap it: `window:Give(signal:Connect(...))`.")
				end
			end
			-- A failure nobody will ever see.
			local quiet = (call.path == "pcall" or call.path == "xpcall") and dropped and (not result or #up.names < 2 or up.names[2].reads == 0) and func and not under(func, tidy)
			if quiet then
				local inner, method = given(call.args[1]), plain(call.args[1])
				local acts = method and (method.k == "index" and ACTS[":" .. (method.key or "")] or ACTS[global(method) or ""]) or false
				if inner then
					local parts, list = reach(inner)
					for _, item in ipairs(list) do
						for _, action in ipairs(item.calls) do acts = acts or ACTS[action.path or ""] end
					end
					for _, node in ipairs(tree.assigns) do
						acts = acts or parts[node.func or 0] and node.targets[1].k == "index" and node.targets[1].key == "CFrame"
					end
				end
				if acts then note(2, call.line, "A failure here is thrown away, so nothing shows why it stops working. Keep the message (`local ok, why = pcall(...)`) and show it.") end
			end
			if call.k == "method" and call.name == "WaitForChild" and #call.args == 1 then
				note(3, call.line, "WaitForChild without a timeout waits forever when the name is wrong. Pass 10 and handle nil.")
			end
			if call.path == "wait" or call.path == "spawn" or call.path == "delay" then note(3, call.line, "Use task.wait, task.spawn and task.delay in place of the old globals.") end
			if window and looped[func or 0] and (call.path == "print" or call.path == "warn") then
				note(3, call.line, "print and warn reach nobody once run_luau has returned. Keep the message in state and show it in the window.")
			end
			-- Something has to end the script when the window closes.
			local first = plain(call.args[1])
			local value = first and (first.k == "name" and first.binding and first.binding.value or first)
			if call.path == ":Give" and value and not (value.k == "method" and PARTS[value.name]) then owned = true end
			if call.path == ":OnDestroy" and value and not (value.k == "function" and #value.body == 0) then owned = true end
			if call.signal and call.name == "Connect" and LASTING[call.signal] and not dropped then unowned = unowned or call end
		end
		if window and unowned and not owned then
			note(2, unowned.line, "Closing the window leaves this connection running, because nothing hands it over. Add `window:Give(connection)`.")
		end

		-- Lookups that can come back empty.
		local asked = {}
		for _, call in ipairs(tree.calls) do
			if call.k == "method" and (FINDERS[call.name] or call.name == "WaitForChild") then
				local mention = text(call)
				local child = plain(call.args[1])
				if mention and tested(call) then asked[mention] = true end
				if child and child.k == "string" then asked[(text(call.object) or "?") .. "." .. child.text] = true end
			end
		end
		for _, node in ipairs(tree.indexes) do
			if node.key == "Character" and tested(node) then asked[(text(node) or "?") .. "@" .. tostring(node.func)] = true end
		end
		for _, binding in ipairs(tree.bindings) do
			local value, used = binding.value, nil
			if value and value.k == "method" and FINDERS[value.name] and binding.kind == "local" and binding.func and not under(binding.func, caught) then
				for _, use in ipairs(binding.uses) do
					if tested(use) then used = nil; break end
					if (use.up.k == "index" or use.up.k == "method") and use.up.object == use then used = used or use end
				end
			end
			if used then note(2, used.line, string.format("`%s` can be nil and nothing checks it. Skip this step when it is.", short(binding.name))) end
		end
		local function risky(node)
			local up, object = node.up, plain(node.object)
			if not up or (up.k ~= "index" and up.k ~= "method") or up.object ~= node or not node.func or under(node.func, caught) then return end
			local mention = text(node) or "?"
			if node.k == "method" then
				if FINDERS[node.name] and not asked[mention] then
					note(2, node.line, string.format("%s can return nil and this uses it straight away. Keep the result and check it first.", node.name))
				end
			elseif node.key == "Character" then
				local func, checked = node.func, false
				while func do checked = checked or asked[mention .. "@" .. tostring(func)]; func = func.outer end
				if not checked then note(2, node.line, "Character is nil during a respawn, and this function reads from it without checking.") end
			elseif (node.key == "Humanoid" or node.key == "HumanoidRootPart") and object.k == "name" and object.binding and object.binding.loop and instance(object) and not asked[mention] then
				-- A model straight from the world, which no call has looked at first.
				for _, use in ipairs(object.binding.uses) do
					if tested(use) then return end
				end
				note(2, node.line, string.format("`.%s` raises an error on the first object that has none. Look it up with FindFirstChild and skip nil.", node.key))
			end
		end
		for _, node in ipairs(tree.indexes) do risky(node) end
		for _, call in ipairs(tree.calls) do
			if call.k == "method" then risky(call) end
		end

		if window then
			-- What the script does before it returns: the main part and the tasks it starts.
			local early, starting, position = {}, { tree.main }, 1
			while starting[position] do
				local _, list = reach(starting[position])
				for _, item in ipairs(list) do
					early[item] = true
					for _, call in ipairs(item.calls) do
						if call.task and not early[call.task] then early[call.task] = true; starting[#starting + 1] = call.task end
					end
				end
				position = position + 1
			end
			-- Comparing or waiting for something ends by itself; `true` or a switch does not.
			local function lasts(node)
				node = plain(node)
				if node.k == "binary" then return (node.op == "and" or node.op == "or") and lasts(node.left) and lasts(node.right) end
				return node.k ~= "unary"
			end
			for _, loop in ipairs(tree.loops) do
				if loop.k == "while" and early[loop.func or tree.main] and not loop.exits and #loop.body > 1 and lasts(loop.condition) then
					local paused = false
					for _, call in ipairs(loop.calls) do paused = paused or call.path == "task.wait" or call.path == "wait" end
					if paused then note(2, loop.line, "run_luau ends this loop at its timeout. Drive lasting work from one Heartbeat connection that the window owns.") end
				end
			end
			local shown = #repeating == 0
			for _, call in ipairs(tree.calls) do shown = shown or call.k == "method" and call.func ~= nil and SHOWS[call.name] end
			if not shown then note(2, window.line, "Nothing in the window says what the script is doing or why it stops. Add a KeyValue status and update it from your loop.") end
		end
	end

	-- Parts that were written and never connected.
	local function unused(tree, note)
		local idle = {}
		for _, binding in ipairs(tree.bindings) do
			if binding.kind == "function" and binding.writes == 0 and binding.name:sub(1, 1) ~= "_" then
				local used = false
				for _, use in ipairs(binding.uses) do used = used or not within(use, binding.value) end
				if not used then idle[#idle + 1] = binding end
			end
		end
		for index = 1, math.min(#idle, 4) do
			note(2, idle[index].line, string.format("`%s` is never called. Connect it or take it out.", short(idle[index].name)))
		end
		local read, all = {}, false
		for _, call in ipairs(tree.calls) do
			local first = plain(call.args[1])
			if call.k == "method" and call.name == "Get" and first then
				if first.k == "string" then read[first.text] = true else all = true end
			end
			all = all or call.k == "method" and (call.name == "GetValues" or call.name == "InspectValues")
		end
		-- A control that decides whether another one applies is read by the window itself.
		local function rule(node, depth)
			node = plain(node)
			if node.k == "name" and node.binding and node.binding.value then node = plain(node.binding.value) end
			if depth > 4 then return end
			if node.k == "string" then read[node.text] = true
			elseif node.k ~= "table" then all = true
			else
				for _, item in ipairs(node.items) do
					if item.key == "Id" or not item.key then rule(item.value, depth + 1) end
				end
			end
		end
		for _, node in ipairs(tree.tables) do
			for _, item in ipairs(node.items) do if item.key == "DependsOn" then rule(item.value, 1) end end
		end
		for _, call in ipairs(tree.calls) do
			local options = call.k == "method" and CONTROLS[call.name] and not all and plain(call.args[1])
			if options and options.k == "table" and #call.args == 1 then
				local id, answered
				for _, item in ipairs(options.items) do
					if item.key == "Id" and item.value.k == "string" then id = item.value.text end
					answered = answered or ANSWERS[item.key or ""]
				end
				local up = call.up
				local binding = up and up.k == "local" and up.names[1]
				if id and not answered and not read[id] and up and (up.k == "callstat" or binding and #up.names == 1 and binding.reads == 0) then
					note(2, call.line, string.format("Nothing reads the %s `%s`, so changing it does nothing. Use `:Get()` where the value matters.", call.name, short(id)))
				end
			end
		end
	end

	-- Notes of one source, worst first: { rank, lines, text }. `exists` answers which global
	-- names the client has; without an answer, rules about unknown names stay silent.
	function M.review(source, exists, pause)
		local tree = reader.read(source, pause)
		if not tree then return {} end
		local notes, byText = {}, {}
		local function note(rank, line, message)
			local entry = byText[message]
			if not entry then
				entry = { rank = rank, lines = {}, text = message, order = #notes + 1, seen = {} }
				notes[#notes + 1], byText[message] = entry, entry
			end
			if not entry.seen[line] then entry.seen[line] = true; entry.lines[#entry.lines + 1] = line end
		end
		prepare(tree)
		names(tree, note, exists or function() return nil end)
		for _, rules in ipairs({ values, flow, lasting, unused }) do
			if pause and tree.tokens > 8192 then pause() end -- A long source gets a frame for each part.
			rules(tree, note)
		end
		for _, entry in ipairs(notes) do table.sort(entry.lines) end
		table.sort(notes, function(a, b)
			if a.rank ~= b.rank then return a.rank < b.rank end
			if a.lines[1] ~= b.lines[1] then return a.lines[1] < b.lines[1] end
			return a.order < b.order
		end)
		return notes
	end

	-- Asks the client which of these names it has, with a chunk that only reads them.
	function M.exists(list)
		local compiler = caps.fn.loadstring
		if not compiler then return nil end
		local rows = {}
		for index, name in ipairs(list) do
			local library = name:match("^([%w_]+)%.")
			rows[index] = string.format("[%q]=%s", name, library and "(" .. library .. " and " .. name .. ")~=nil" or name .. "~=nil")
		end
		local ok, found = pcall(function() return compiler("return{" .. table.concat(rows, ",") .. "}", "UAI script review")() end)
		return ok and type(found) == "table" and found or nil
	end

	-- The notes as text for a tool result, and how many there are. `known` holds names the
	-- source receives from whoever runs it. Nothing comes back when the review was stopped.
	function M.text(source, ctx, known)
		local ok, notes = pcall(M.review, source, function(list)
			local found = M.exists(list)
			for name in pairs(found and known or {}) do found[name] = true end
			return found
		end, function()
			task.wait()
			if ctx and ctx.aborted and ctx.aborted() then error("aborted", 0) end
		end)
		if not ok then return nil end
		if #notes == 0 then return "", 0 end
		local rows = { "Worth fixing in this source (advice only, nothing is blocked):" }
		for index = 1, math.min(#notes, M.SHOWN) do
			local item = notes[index]
			local lines = table.concat(item.lines, ", ", 1, math.min(#item.lines, 4))
			if #item.lines > 4 then lines = lines .. " and " .. #item.lines - 4 .. " more" end
			rows[#rows + 1] = "- line" .. (#item.lines > 1 and "s " or " ") .. lines .. ": " .. item.text
		end
		if #notes > M.SHOWN then rows[#rows + 1] = "- " .. #notes - M.SHOWN .. " more; check again after these." end
		return table.concat(rows, "\n"), #notes
	end
	return M
end
