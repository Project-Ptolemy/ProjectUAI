-- DependsOn: a control or section that applies only while other controls hold
-- certain values. Sources are declared first, so rules can never form a loop.
return function(env)
	local C = env.require("core")
	local M = {}
	local fields = { Id = true, Value = true, Not = true, Check = true }
	local function rule(window, spec)
		if type(spec) == "string" then spec = { Id = spec } end
		assert(type(spec) == "table" and type(spec.Id) == "string", "DependsOn expects a control Id, a rule with an Id, or a list of rules")
		for key in pairs(spec) do assert(fields[key], "Unknown DependsOn field: " .. tostring(key)) end
		assert(window.Controls[spec.Id], "DependsOn needs a control declared earlier: " .. spec.Id)
		assert(spec.Check == nil or type(spec.Check) == "function", "DependsOn Check must be a function")
		return { Id = spec.Id, Value = C.copy(spec.Value), Not = C.copy(spec.Not), Check = spec.Check }
	end
	function M.parse(window, options)
		local spec, mode = options.DependsOn, options.DependsMode or "Hide"
		if spec == nil then return nil end
		assert(mode == "Hide" or mode == "Disable", "DependsMode must be Hide or Disable")
		if type(spec) == "string" or (type(spec) == "table" and spec.Id ~= nil) then return { rule(window, spec) }, mode end
		assert(type(spec) == "table" and #spec > 0, "DependsOn expects a control Id, a rule with an Id, or a list of rules")
		local rules = {}
		for index, item in ipairs(spec) do rules[index] = rule(window, item) end
		return rules, mode
	end
	-- Without a Value, "on" means anything but off, empty, zero or no selection.
	local function on(value)
		if typeof(value) == "table" then return next(value) ~= nil end
		return value ~= nil and value ~= false and value ~= "" and value ~= 0
	end
	local function holds(value, wanted)
		if C.equal(value, wanted) then return true end
		-- A multi-select holds a value when it is one of the chosen ones.
		if typeof(value) == "table" then
			for _, item in ipairs(value) do if C.equal(item, wanted) then return true end end
		end
		return false
	end
	local function met(item, source)
		if M.blocked(source) then return false end
		if item.Check then
			local ok, result = pcall(item.Check, source:Get())
			if not ok then warn("UI LIB DependsOn: " .. tostring(result)) end
			return ok and result == true
		end
		if item.Value ~= nil then return holds(source._value, item.Value) end
		if item.Not ~= nil then return not holds(source._value, item.Not) end
		return on(source._value)
	end
	-- A control that does not apply cannot make another one apply.
	function M.blocked(control)
		return control._unmet == true or control._section._unmet == true
	end
	local function evaluate(target)
		if not target.Alive then return end
		local window, unmet = target._window, false
		for _, item in ipairs(target._rules) do
			local source = window.Controls[item.Id]
			-- A removed source leaves its dependents as they were.
			if not source then return end
			if not met(item, source) then unmet = true; break end
		end
		if unmet == (target._unmet == true) then return end
		target._unmet = unmet
		if target.Controls then
			target:_ApplyDependency()
			for _, control in ipairs(target.Controls) do if control.Id then M.update(window, control.Id) end end
		else
			if target._dependsMode == "Hide" then target:_ApplyVisible() else target:_ApplyDisabled() end
			if target.Id then M.update(window, target.Id) end
		end
	end
	function M.update(window, id)
		local dependents = window._dependents[id]
		if not dependents then return end
		local list = {}
		for target in pairs(dependents) do list[#list + 1] = target end
		for _, target in ipairs(list) do evaluate(target) end
	end
	function M.attach(target, rules, mode)
		local window = target._window
		target._rules, target._dependsMode = rules, mode
		for _, item in ipairs(rules) do
			local dependents = window._dependents[item.Id] or {}
			window._dependents[item.Id] = dependents
			dependents[target] = true
			target._scope:Add(function() dependents[target] = nil end)
		end
		evaluate(target)
	end
	return M
end
