-- Transiciones de iNK con la animación de la propia pantalla del Kindle (la que
-- KOReader usa para pasar página). La dibuja el controlador de tinta: no hay
-- cuadros intermedios ni esperas, y los toques siguen entrando. En equipos sin
-- ella no pasa nada. HIG «Motion»: breve, cancelable y opcional.

local M = { on = false }

local DOWN, UP = 0, 1  -- MTK_SWIPE_DOWN / UP

-- dir: "left" (adelante), "right" (atrás), "down" o "up". Vale para el
-- siguiente refresco. Devuelve true si habrá animación.
function M.slide(dir)
    if not M.on then return false end
    local ok, done = pcall(function()
        local Device = require("device")
        if not (Device.canDoSwipeAnimation and Device:canDoSwipeAnimation()) then return false end
        local screen = Device.screen
        if not (screen.setSwipeAnimations and screen.setSwipeDirection) then return false end
        if dir == "down" or dir == "up" then
            -- KOReader solo ofrece izquierda y derecha; la vertical se pone a
            -- mano y solo con la pantalla derecha.
            local data = screen.update_data and screen.update_data.swipe_data
            if not (data and screen.cur_rotation_mode == screen.DEVICE_ROTATED_UPRIGHT) then return false end
            screen:setSwipeDirection(true)
            data.direction = dir == "down" and DOWN or UP
        else
            screen:setSwipeDirection(dir == "left")
        end
        screen:setSwipeAnimations(true)
        return true
    end)
    return ok and done == true
end

return M
