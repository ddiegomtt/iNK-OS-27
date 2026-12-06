-- Escala iOS -> Kindle. Las medidas de Apple están en puntos (iPhone de 390 pt
-- de ancho, ~163 ppp); en el Kindle un dp de KOReader equivale casi a un punto
-- físico, pero la pantalla es mucho más ancha (≈670 dp frente a 390 pt), así
-- que a 1:1 todo se ve pequeño y perdido. El factor agranda las medidas para
-- que la proporción con la pantalla se parezca a la del iPhone sin pasarse
-- (la proporción exacta daría texto de ~29 dp, demasiado grande).
-- Módulo puro: sin dependencias de KOReader.

local M = {}

M.BASE = 390                       -- ancho de referencia de iOS, en puntos

M.CHOICES = { compact = 1.0, normal = 1.25, large = 1.5 }

-- choice: "compact" | "normal" | "large" | "proportional"
-- width_dp: ancho de la pantalla en dp (solo para "proportional").
function M.factor(choice, width_dp)
    if choice == "proportional" then
        local f = (width_dp or M.BASE) / M.BASE
        return f < 1 and 1 or (f > 1.75 and 1.75 or f)
    end
    return M.CHOICES[choice] or M.CHOICES.normal
end

return M
