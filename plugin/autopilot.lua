for _, action in ipairs({ "Install", "Update", "Uninstall" }) do
	vim.api.nvim_create_user_command("Autopilot" .. action, function()
		require("autopilot.install").command(action)
	end, {})
end
