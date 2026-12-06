-- Names for the entry points inside the embedded libraries (oUF, LibActionButton), so the stutter
-- recorder can tell their time apart. Loaded before the libraries; the measurement itself
-- (Core/Perf.lua) comes later, so the name is attached on the first call. The library lines that
-- use it are marked "mUI patch" and listed in libs/MUI-PATCHES.md (keep them on library updates).
local _, ns = ...

function ns.LazyProbe(name, fn, isEvent)
    if type(fn) ~= "function" then return fn end
    local probe
    return function(...)
        if not probe then
            local make = isEvent and ns.ProbedOnEvent or ns.PerfProbe
            if not make then return fn(...) end
            probe = make(name, fn)
        end
        return probe(...)
    end
end
