-- Pale Signal | small print ornaments shared by the player and the archive.
local M = {}
local pi, sin, cos, floor = math.pi, math.sin, math.cos, math.floor
local fmt, concat = string.format, table.concat

-- Binary search once for a chapter number, title and range, including a possible
-- unchaptered lead-in. Exact boundaries belong to the incoming chapter.
function M.chapter(state, t)
    local list=state.chapters
    local low,high=0,#list
    while low<high do
        local mid=floor((low+high+1)/2)
        if list[mid].time<=t+0.001 then low=mid else high=mid-1 end
    end
    local current,next_ch=list[low],list[low+1]
    return (current and current.title) or '', low, current and current.time or 0,
        next_ch and next_ch.time or state.dur or 0
end

-- Six tapered petals cut from one silhouette. Build the unit artwork once,
-- then reuse it at the title, menu and standby sizes.
local petals={}
for i=0,5 do
    local u,v=cos(i*pi/3),sin(i*pi/3)
    local function point(x,y) return fmt('%.2f %.2f',100+u*x-v*y,100+v*x+u*y) end
    petals[#petals+1]=concat({'m',point(0,-16),'b',point(-35,-43),point(-19,-76),point(0,-100),
        point(4,-84),point(34,-64),point(17,-37),
        point(12,-29),point(8,-25),point(5,-23),
        point(10,-46),point(3,-62),point(-2,-74),
        point(2,-56),point(2,-34),point(0,-16)},' ')
end
local seal=concat(petals,' ')
function M.seal(c,x,y,r,ink,a)
    c:shape(x-r,y-r,seal,ink,a,r/100)
    c:diamond(x,y,r*0.105,ink,a)
end

-- A hairline rule with a pair of repeat dots and a heavy terminal.
function M.endbar(c, x, y, dir, s, col, a)
    local l = math.max(1, floor(s+0.5))
    c:rect(x, y-6*s, l,12*s,col,a)
    c:rect(x+dir*4*s-s, y-6*s,2*s,12*s,col,a)
    for i = -1, 1, 2 do c:diamond(x-dir*4*s,y+i*2.7*s,1.25*s,col,a) end
end

function M.rule(c, x, y, w, s, col, a, dir)
    if w < 32*s then return end
    local h = math.max(1, floor(s*0.8))
    c:rect(x,y,w,h,col,a)
    c:rect(x,y+dir*3*s,w,h,col,a*0.4)
    local step = math.max(1,floor(w/(56*s)))
    for i=0, step-1 do
        local at=x+(i+0.5)*w/step
        local py=y+dir*4*s
        c:diamond(at,py,s*3.1,col,a)
        c:diamond(at-6*s,py,s*1.35,col,a)
        c:diamond(at+6*s,py,s*1.35,col,a)
        c:rect(at-s*0.48,math.min(py,py+dir*s*7),s,7*s,col,a*0.8)
    end
end

-- Closed cubic outlines. One cached vector per diameter, independent of tint and location.
local circles, count = {}, 0
function M.circle(c, x, y, r, t, col, op)
    if r < 0.6 or t <= 0 or op <= 0.004 then return end
    local key = fmt('%.2f/%.2f',r,t)
    if not circles[key] then
        local path = {}
        local function loop(d,sign)
            local k = d*0.55228475
            local function p(u,v) return fmt('%.2f %.2f',r+u,r+v*sign) end
            path[#path+1] = concat({'m',p(d,0),'b',p(d,k),p(k,d),p(0,d),p(-k,d),p(-d,k),p(-d,0),
                p(-d,-k),p(-k,-d),p(0,-d),p(k,-d),p(d,-k),p(d,0)},' ')
        end
        loop(r,1)
        if r-t>0.15 then loop(r-t,-1) end
        if count > 80 then circles,count={},0 end
        circles[key],count=concat(path,' '),count+1
    end
    c:shape(x-r,y-r,circles[key],col,op)
end

return M
