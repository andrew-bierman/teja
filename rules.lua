local function exclusion(profile, window)
    if not profile.enabled then return "App is set to float" end
    if not window.standard then return "Dialog or utility window" end
    local title = window.title:lower()
    if title == "" and #profile.titles > 0 then return "Waiting for window title" end
    for _, phrase in ipairs(profile.titles) do
        if title:find(phrase:lower(), 1, true) then return "Title matches “" .. phrase .. "”" end
    end
    local limit = profile.popup
    if limit and window.size.w <= limit.w and window.size.h <= limit.h then
        return "Opening size matches the small-window rule"
    end
end

if not hs then
    local profile = {enabled=true, titles={"Google Meet"}, popup={w=400,h=300}}
    assert(exclusion(profile, {standard=true,title="",size={w=500,h=500}}) == "Waiting for window title")
    assert(exclusion(profile, {standard=true,title="Chrome — google meet",size={w=500,h=500}}))
    assert(exclusion(profile, {standard=true,title="Popup",size={w=350,h=200}}))
    assert(not exclusion(profile, {standard=true,title="Chrome",size={w=500,h=500}}))
end

return {exclusion=exclusion}
