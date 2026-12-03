local decor = module.require("modules/decor.lua")

local function near(actual, expected, tolerance, label)
    if math.abs(actual - expected) > tolerance then
        error(string.format("%s: expected %s, got %s", label,
            tostring(expected), tostring(actual)), 2)
    end
end

local function truthy(value, label)
    if not value then error(label, 2) end
end

return {
    ["sizes the castle from the tank width"] = function()
        local shape = decor.castle(400, 0.19)
        near(shape.width, 152, 0.01, "span")
        near(shape.height, 109.8, 0.1, "height")
        near(shape.height / shape.width, 0.7225, 0.001, "aspect")
    end,

    ["scales the castle with a narrow tank"] = function()
        local shape = decor.castle(300, 0.19)
        near(shape.width, 114, 0.01, "span")
        near(shape.height, 82.3, 0.1, "height")
    end,

    ["keeps every vertex above the ground point"] = function()
        local shape = decor.castle(400, 0.19)
        local top = math.huge
        local bottom = -math.huge
        for index = 1, #shape.points do
            if shape.points[index].y < top then top = shape.points[index].y end
            if shape.points[index].y > bottom then
                bottom = shape.points[index].y
            end
        end
        for index = 1, #shape.flag do
            if shape.flag[index].y < top then top = shape.flag[index].y end
        end
        if shape.pole.y2 < top then top = shape.pole.y2 end
        near(bottom, 0, 1e-9, "ground")
        near(top, -38 * shape.s, 1e-9, "flag top")
        truthy(bottom <= 0 and top >= -38 * shape.s, "bounds")
    end,

    ["stays inside the requested width and aspect band"] = function()
        local shape = decor.castle(400, 0.19)
        truthy(shape.width >= 0.30 * 400 and shape.width <= 0.40 * 400,
            "width band")
        truthy(shape.height / shape.width >= 0.70
            and shape.height / shape.width <= 0.80, "aspect band")
    end,
}
