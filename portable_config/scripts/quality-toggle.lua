-- Alt+Q controls scaling. Strength and grain are independent of the Alt+D master switch.
local choices = {maxq=false, ['strong-deband']=false, ['extra-grain']=false}
local function set(k,on)
    choices[k] = on
    mp.set_property('user-data/'..k,on and 'yes' or 'no')
end
for k in pairs(choices) do set(k,false) end

local function action(name,fn)
    mp.register_script_message(name,function()
        if mp.get_property_native('user-data/comparison') == 'clean' then
            return mp.osd_message('Exit clean comparison with Alt+C first')
        end
        fn()
    end)
end
local function toggle(name,key,title)
    action(name,function()
        set(key,not choices[key])
        local hint = (key ~= 'maxq' and not mp.get_property_bool('deband')) and '  /  Alt+D enables debanding' or ''
        mp.osd_message(title..(choices[key] and ' ON' or ' OFF')..hint)
    end)
end
toggle('toggle-maxq','maxq','MaxQuality scaling')
toggle('toggle-strength','strong-deband','Stronger debanding')
toggle('toggle-grain','extra-grain','Grain 48')
action('legacy', function()
    local on = not (choices.maxq and choices['extra-grain'] and choices['strong-deband'])
    for k in pairs(choices) do set(k,on) end
    mp.osd_message(on and 'Original MaxQuality preset ON' or 'Quality options reset')
end)
action('deband',function()
    local on = not mp.get_property_bool('deband')
    mp.set_property_bool('deband',on)
    mp.osd_message(on and 'Native deband ON' or 'Native deband OFF')
end)
mp.register_script_message('denoise',function(on)
    if mp.get_property_native('user-data/comparison') ~= 'off' then
        return mp.osd_message('Restore the picture before changing denoise')
    end
    local f = '~~/shaders/nlmeans.glsl'
    mp.commandv('change-list','glsl-shaders','del',f)
    if on == 'yes' then mp.commandv('change-list','glsl-shaders','pre',f) end
    mp.osd_message(on == 'yes' and 'nlmeans ON' or 'nlmeans OFF')
end)
