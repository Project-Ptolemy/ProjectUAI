-- What the parameters shared by many tools mean. Dozens of tools take the same page,
-- capture and revision fields, and a model shown a bare name has to guess. A tool's own
-- description always wins; these fill the gaps when it is registered.
return function(_)
	local WORDS = {
		offset = { "integer", "Continue at the nextOffset of the previous result." },
		limit = { "integer", "Page size; the result budget can shorten a page." },
		cursor = { "string", "Cursor returned with the previous page." },
		after_sequence = { "integer", "Only records after this sequence number." },
		document_id = { "string", "Code document ID from code_tabs; default is the active document." },
		tab = { "string", "Code document by name or ID, instead of document_id." },
		expected_revision = { "integer", "Revision you last read; a newer one refuses the call." },
		action_id = { "string", "Saved action ID from code_action_list." },
		record_id = { "string", "Captured record ID from a list." },
		record_ids = { "array", "Captured record IDs to include; default is all." },
		session_id = { "string", "Capture session ID from the capture's status." },
		instance_id = { "string", "Instance ID from an instance or explorer result." },
		instance_ids = { "array", "Instance IDs from instance or explorer results." },
		root_id = { "string", "Instance ID to start from." },
		source_id = { "string", "Source ID from an earlier source result." },
		proposal_id = { "string", "Pending proposal ID from code_versions." },
		version_id = { "string", "Saved version ID from code_versions." },
		parent_id = { "string", "Parent instance ID." },
		decompile = { "boolean", "True skips readable source and decompiles. By default that is only the fallback." },
		focus = { "boolean", "Also show it in the user's window." },
		result_id = { "string", "Result ID given with the original result." },
		path = { "array", "Keys leading to a nested value, as a previous read listed them." },
		node_id = { "integer", "Node ID of a value inside the record." },
		batch_id = { "string", "Change batch ID from changes_list." },
		patch_id = { "string", "Patch ID from project_patch." },
		plan_id = { "string", "Plan ID from remote_replay_prepare." },
		digest = { "string", "Digest returned when this was prepared." },
		manifest = { "string", "Workspace path of the project manifest." },
		destination = { "string", "Workspace path to write; default is a new file in exports/." },
		timeout = { "number", "Seconds to wait before giving up." },
		persist = { "boolean", "Default true saves the change; false keeps it for this session." },
		refresh = { "boolean", "Read again instead of using a saved copy." },
	}
	local M = {}

	-- Properties are often one shared table, so a filled one is a copy.
	function M.describe(parameters)
		local properties = type(parameters) == "table" and parameters.properties
		if type(properties) ~= "table" then return end
		for name, entry in pairs(WORDS) do
			local schema = properties[name]
			if type(schema) == "table" and schema.type == entry[1] and schema.description == nil and schema.enum == nil then
				local filled = {}
				for key, value in pairs(schema) do filled[key] = value end
				filled.description = entry[2]
				properties[name] = filled
			end
		end
	end
	return M
end
