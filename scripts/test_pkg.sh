nvim --headless -u NONE --cmd "set rtp+=." -c 'lua require("insitu").setup({});' -c "sleep 15" -c "qa"
