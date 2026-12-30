-- Pale Signal | ink illustration on a 500-unit plate. All curves are original.
-- Build transformed ASS drawings once per size. Each path includes its own ink wash.
local Signal=require('lib/signal')
local B={}
local sin,cos,pi=math.sin,math.cos,math.pi
local fmt,concat=string.format,table.concat
local layers, last

local function engrave(s)
    layers={}
    local function draw(col,op,d,x,y,angle,sx,sy)
        local a=(angle or 0)*pi/180
        local u,v=cos(a),sin(a)
        local path=d:gsub('([%d%.%-]+) +([%d%.%-]+)', function(a1,b1)
            local p,q=tonumber(a1)*(sx or 1),tonumber(b1)*(sy or sx or 1)
            return fmt('%.2f %.2f', ((x or 0)+p*u-q*v)*s, ((y or 0)+p*v+q*u)*s)
        end)
        layers[#layers+1]={col,op,path}
    end
    -- Small windblown petals cross the dial on its lower left and top right.
    local function flake(x,y,a,k)
        draw('ink',0.84,'m 0 0 b -7 -12 7 -27 18 -33 15 -18 13 -4 0 0',x,y,a,k)
        draw('paper',0.9,'m 1 -2 b 9 -9 12 -23 16 -30 11 -23 6 -8 1 -2',x,y,a,k)
    end
    flake(19,310,24,0.59)
    flake(46,351,-82,0.41)
    flake(97,372,47,0.67)
    flake(120,387,63,0.24)
    flake(365,57,38,0.44)
    flake(402,70,4,0.68)
    flake(427,43,33,0.28)
    -- Tapering stem, branching towards a smaller bud.
    draw('ink',0.94,'m 201 187 b 225 246 276 269 268 348 264 398 239 420 258 484 240 447 249 410 257 381 277 300 236 263 201 187')
    draw('ink',0.9,'m 251 421 b 266 349 331 347 364 271 341 343 269 364 253 435')
    draw('paper',0.73,'m 260 379 b 278 311 248 273 228 240 252 279 280 309 260 379')
    local function leaf(x,y,a,k,flip)
        local function d(col,op,path) draw(col,op,path,x,y,a,k*flip,k) end
        d('ink',0.95,'m 0 0 b -23 -40 -88 -55 -78 -169 -63 -111 1 -104 0 0')
        d('paper',0.87,'m -1 -4 b -15 -73 -63 -93 -74 -151 -58 -91 -8 -71 -1 -4')
        for i=1,5 do
            local f=i*0.095
            d('paper',0.43,fmt('m -3 -12 b %.1f %.1f %.1f %.1f -74 -151 %.1f %.1f %.1f %.1f -3 -12',
                -12-105*f,-63-10*f,-61-45*f,-85,-60-45*f,-85,-11-105*f,-63-10*f))
        end
    end
    leaf(258,389,-21,0.84,1)
    leaf(253,429,44,0.87,-1)
    leaf(309,353,13,0.55,1)
    leaf(253,303,43,0.69,-1)
    leaf(258,442,-38,0.60,1)
    -- Folded outer sepals and the furled flower.
    local function bud(x,y,a,k)
        local function d(col,op,path) draw(col,op,path,x,y,a,k) end
        d('ink',1,'m 0 0 b -33 -28 -19 -63 -9 -107 1 -78 34 -37 0 0')
        d('paper',1,'m -2 -5 b -25 -34 -19 -60 -9 -99 -6 -62 12 -46 -2 -5')
        d('ink',1,'m 1 -2 b -2 -27 13 -59 46 -72 23 -56 28 -21 1 -2')
        d('ink',0.95,'m 0 0 b -36 -25 -30 -42 -48 -59 -33 -54 -14 -40 0 0')
        d('ink',0.85,'m -2 -5 b 1 -39 -16 -61 -9 -95 -12 -63 5 -51 -2 -5')
        d('paper',0.8,'m 4 -7 b 15 -26 15 -43 34 -61 19 -44 20 -28 4 -7')
    end
    bud(357,289,34,0.89)
    -- The open flower uses independently drawn folds, fluted edges and fine veins.
    local function petal(a,k,w,flip)
        local function d(col,op,path) draw(col,op,path,204,194,a,w*flip,k) end
        d('ink',1,'m 0 0 b -7 -23 -59 -55 -32 -121 -23 -142 6 -154 9 -178 16 -155 30 -149 39 -126 60 -60 13 -44 0 0')
        d('paper',1,'m 1 -4 b -9 -29 -54 -57 -30 -118 -17 -145 3 -142 9 -173 10 -157 30 -144 37 -123 47 -75 15 -56 1 -4')
        d('ink',0.88,'m 0 0 b 8 -49 -8 -67 13 -109 -3 -67 14 -57 0 0')
        d('ink',0.95,'m 3 -4 b 11 -60 52 -74 26 -145 53 -77 16 -56 3 -4')
        d('ink',0.88,'m -32 -121 b -42 -93 -28 -57 -14 -45 -31 -52 -49 -95 -32 -121')
        d('ink',0.9,'m 9 -178 b 7 -149 -21 -136 -27 -123 -17 -142 5 -147 9 -178')
        for i=-6,6 do
            local t=i/6
            local tip=-113-27*cos(i*2.7)^2
            local x1,x2,x3 = t*12,t*50,4+t*19
            d('ink',0.40+0.12*cos(i),fmt('m %.2f -7 b %.2f -47 %.2f -75 %.2f %.2f %.2f -75 %.2f -47 %.2f -7',
                1+t*2,x1,x2,x3,tip,x2+0.5,x1+1.6,1+t*2))
        end
        -- Tapered marks accumulate in the throat of each petal.
        local stipple={}
        for i=1,25 do
            local x=sin(i*8)*math.min(17,5+i*0.78)
            local y=-21-i*1.91-7*sin(i*2.9)
            local r=1.5-i*0.031
            stipple[i]=fmt('m %.2f %.2f l %.2f %.2f %.2f %.2f',x,y,x-r,y+3*r,x+0.62*r,y+2*r)
        end
        d('ink',0.67,concat(stipple,' '))
    end
    petal(-78,0.86,0.97,-1)
    petal(41,0.85,1.08,1)
    petal(150,0.57,0.97,-1)
    petal(-19,0.96,1.15,1)
    petal(92,0.94,1.12,-1)
    petal(-128,0.77,1.06,1)
    -- Coloured anthers are the only red on the plate.
    for i,angle in ipairs({-86,-55,-33,-9,16,46,74}) do
        local k=0.76+0.24*cos(i*3.4)
        draw('ink',0.92,'m 1 4 b 1 -31 -10 -40 -5 -64 -9 -39 4 -31 1 4',204,194,angle,k)
        draw('accent',1,'m -7 -59 b -8 -68 -5 -74 -3 -72 0 -70 -3 -62 -7 -59',204,194,angle,k)
    end
    draw('ink',1,'m 193 186 b 203 192 208 191 215 186 208 191 205 198 203 207 202 197 198 191 193 186')
    last=s
end

function B.draw(ctx,ox,oy,size,alpha,pulse)
    local c,P=ctx.c,ctx.P
    local s=size/500
    if last~=s then engrave(s) end
    c:push_t(ox,oy)
    c:push_a(alpha)
    local x,y=249*s,243*s
    for _,v in ipairs({{114,0.13},{184,0.55},{190,0.32},{223,0.22}}) do
        Signal.circle(c,x,y,v[1]*s,math.max(0.7,s*0.85),P.ink,v[2])
    end
    for i=0,119 do
        local a=i*pi/60
        local u,v=cos(a),sin(a)
        local r=(i%10==0 and 177 or (i%5==0 and 191 or 196))*s
        c:line(x+u*r,y+v*r,x+u*199*s,y+v*199*s,math.max(0.7,0.88*s),P.ink,i%10==0 and 0.60 or 0.4)
        if i%10==0 then c:diamond(x+u*207*s,y+v*207*s,s*2.5,P.ink,0.7) end
    end
    c:rect(x,0,1,size,P.ink,0.24)
    c:rect(0,y,size,1,P.ink,0.24)
    c:diamond_ring(x,y,223*s,math.max(s,0.65),P.ink,0.22)
    for i=0,3 do
        local ax,ay=x+cos(i*pi/2)*223*s,y+sin(i*pi/2)*223*s
        c:diamond(ax,ay,6*s,P.ink,0.82)
        c:diamond(ax,ay,3*s,P.paper,1)
    end
    if pulse then
        local a=(pulse-0.25)*2*pi
        c:diamond(x+cos(a)*190*s,y+sin(a)*190*s,4*s,P.accent,1)
    end
    for _,d in ipairs(layers) do
        c:path(P[d[1]],d[2],d[3],nil,0,0,size,size)
    end
    c:pop_a()
    c:pop_t()
end
return B
