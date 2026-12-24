-- Only act on the game's result dialog. A win flag can also persist in Endless.
local function result_screen()
    local box, game = G.OVERLAY_MENU, G.GAME
    if
        G.STAGE ~= G.STAGES.RUN
        or G.screenwipe
        or G.OVERLAY_TUTORIAL
        or not G.SETTINGS.paused
        or type(box) ~= 'table'
        or not box.get_UIE_by_ID
        or not game
    then
        return
    end
    local id = G.STATE == G.STATES.GAME_OVER and 'from_game_over' or game.win_notified and 'from_game_won'
    -- The Challenges tab also has a from_game_over button, bound to challenge_list.
    local button = id and box:get_UIE_by_ID(id)
    if button and button.config and button.config.button == 'notify_then_setup_run' then return box end
end

return function(c, dt, window_ready)
    local screen = c.config.restart and c.mode == 'Auto' and not c.error and not c.restarting and result_screen()
    if not screen then
        c.countdown = nil
        return
    end
    local game = G.GAME
    if
        not game.selected_back
        or not game.selected_back.name
        or not game.stake
        or (game.challenge and (not game.challenge_tab or game.challenge_tab.id ~= game.challenge))
    then
        c.countdown = nil
        return
    end
    if not c.countdown or c.countdown.screen ~= screen then c.countdown = { screen = screen, left = 3 } end
    c.countdown.waiting = c.stats.unsaved()
    if c.countdown.waiting or c.menu or not window_ready or (G.CONTROLLER and G.CONTROLLER.is_cursor_down) then
        return
    end
    c.countdown.left = c.countdown.left - math.min(dt, 0.1)
    if c.countdown.left > 0 then return end

    -- start_run is asynchronous. Latch until the next game object is installed.
    c.countdown = nil
    c.invalidate()
    local args = { stake = game.stake, challenge = game.challenge and game.challenge_tab or nil }
    c.restarting = args
    G.FUNCS.exit_overlay_menu()
    -- The native restart button ignores a previewed deck and generates a new seed.
    G.FUNCS.start_run({ config = { id = 'restart_button' } }, args)
end
