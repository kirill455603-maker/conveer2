extends "res://scripts/ink.gd"
## Travel poster shared by the dispatcher menu and the departure animation.
const SKY := Color("#abe1ed")
const STEEL := Color("#234058")
const IVORY := Color("#fff3d8")
const VERMILION := Color("#ee4836")
const GLASS := Color("#234860")

func masthead() -> void:
    var title := "Не тот поезд"
    var w := face(800).get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,94).x
    label(title, Vector2(345,203),94,INK,800)
    label("!",Vector2(359+w/2,203),94,VERMILION,800)

func panorama(time: float, nose: float, transform := Vector2.ZERO) -> void:
    var half := get_viewport_rect().size.x*0.5
    var left := 360-half
    var width := half*2
    # Fade the sky into the paper behind the lettering.
    draw_polygon([Vector2(left,254),Vector2(left+width,254),Vector2(left+width,525),Vector2(left,525)],
        [PAPER,PAPER,SKY,SKY])
    draw_rect(Rect2(left,525,width,297),SKY)
    disk(Vector2(524,442),106,Color("#ffce56"))
    for i in range(ceilf(width/510.0)+1):
        var x := left-170+fposmod(510*i-time*12+244,width+370)
        var y := 394.0+56*(i%2)
        for puff in [Vector3(-49,0,18),Vector3(-8,-14,32),Vector3(28,-4,22)]:
            disk(Vector2(x+puff.x,y+puff.y),puff.z,PAPER)
        stroke([Vector2(x-85,y+8),Vector2(x+89,y+8)],PAPER,20)
    for i in range(4):
        var bird := Vector2(318+i*39+12*sin(time*0.5),366+24*sin(i*2.3)+6*sin(time+i))
        var wing := Vector2(11,-5+3*sin(time*4+i))
        stroke([bird+Vector2(-wing.x,wing.y),bird,bird+wing],STEEL,3)
    for i in range(floori(left/68)-1,ceili((left+width)/68)+1):
        var x := i*68.0
        var h := 468.0+posmod(i*37,95)
        var color := Color("#77b7c8") if i%2 else Color("#8cc9d5")
        draw_rect(Rect2(x,h,70,680-h),color)
        draw_rect(Rect2(x+14,h-12,23,13),color)
        for j in range(3):
            draw_rect(Rect2(x+9+j*17,h+14,8,20),SKY)
    _clock_tower()
    for i in range(floori(left/97)-1,ceili((left+width)/97)+1):
        var x := i*97.0
        var y := 563.0 + posmod(i*47,52)
        var tint: Color = [IVORY,Color("#feae65"),Color("#ffe4a5"),Color("#ff8a68")][posmod(i,4)]
        draw_rect(Rect2(x,y,98,702-y),tint)
        draw_colored_polygon([Vector2(x-3,y),Vector2(x+12,y-25),Vector2(x+86,y-25),Vector2(x+101,y)],Color("#46718a"))
        for j in range(4):
            draw_rect(Rect2(x+10+j*22,y+10,10,19),STEEL)
    draw_rect(Rect2(left,686,width,144),Color("#69c1cf"))
    for i in range(ceilf(width/16)):
        var x := left+fposmod(i*97.0+18*time,width+120)-60
        var y := 718.0+posmod(i*37,108)
        stroke([Vector2(x,y),Vector2(x+16+i%5*12,y)],Color("#a2e1e1"),5)
    _viaduct(left,width)
    # Tile complete three-car trains, including the space between services.
    var cab := left-12+fposmod(nose-left+12,1240)
    while cab < left+width+1050:
        draw_set_transform(transform+Vector2(cab,668+sin(time*11)*1.2))
        for i in range(3):
            if cab-i*346 > left-12 and cab-i*346 < left+width+345:
                _coach(-346*i,i == 0,time)
        cab += 1240
    draw_set_transform(transform)
    for i in range(floori(left/720),ceili((left+width)/720)+1):
        var x := 720.0*i
        for tree in [Vector3(-54,765,65),Vector3(34,777,72),Vector3(96,814,55),Vector3(-117,825,48)]:
            _tree(Vector2(x+tree.x,tree.y),tree.z,time+x)
    draw_rect(Rect2(left,830,width,120),PAPER)

func _tree(p: Vector2, r: float, time: float) -> void:
    disk(p,r,Color("#147d71"))
    disk(p+Vector2(0.14,-0.25)*r,r*0.8,Color("#3bae82"))
    disk(p+Vector2(0.36,-0.6)*r,r*0.43,Color("#7bc989"))
    var tip := p+Vector2(2*sin(time*1.5),-0.47*r)
    stroke([p+Vector2(0,r),tip],STEEL,6)
    stroke([p,p+Vector2(-0.35,-0.24)*r],STEEL,5)

func _clock_tower() -> void:
    var p := Vector2(151,483)
    draw_rect(Rect2(107,446,88,180),Color("#ee9564"))
    draw_rect(Rect2(107,446,68,180),Color("#ffd997"))
    stroke([p-Vector2(0,154),p],STEEL,5)
    disk(p-Vector2(0,149),7,VERMILION)
    draw_colored_polygon([Vector2(99,443),Vector2(151,353),Vector2(203,443)],Color("#147d71"))
    draw_colored_polygon([Vector2(151,353),Vector2(203,443),Vector2(167,443)],STEEL)
    for y in [444,524]:
        draw_rect(Rect2(98,y-4,106,10),STEEL)
    disk(p,31,STEEL)
    disk(p,26,PAPER)
    stroke([p+Vector2(-13,-10),p,p+Vector2(13,-16)],STEEL,5)
    for i in range(4):
        disk(p+Vector2.UP.rotated(PI*i/2)*21,2,STEEL)

func _viaduct(left: float,width: float) -> void:
    var brick := Color("#e78159")
    for i in range(floori(left/232)-1,ceili((left+width)/232)+1):
        var p := Vector2(128+232*i,822)
        draw_arc(p,96,PI,TAU,48,STEEL,32,true)
        draw_arc(p,108,PI,TAU,48,brick,27,true)
        draw_arc(p,114,PI,TAU,48,Color("#ffb676"),7,true)
        draw_rect(Rect2(p+Vector2(95,-118),Vector2(43,132)),brick)
        draw_rect(Rect2(p+Vector2(118,-118),Vector2(20,132)),Color("#ba5743"))
        for j in range(4):
            draw_rect(Rect2(p+Vector2(97,-18-24*j),Vector2(15,6)),Color("#ffb676"))
    draw_rect(Rect2(left,683,width,24),STEEL)
    draw_rect(Rect2(left,690,width,6),Color("#6992a2"))
    draw_rect(Rect2(left,706,width,10),Color("#ffb676"))

func _coach(x: float, front: bool, time: float) -> void:
    var start := x-339
    draw_rect(Rect2(start-10,-52,20,46),INK)
    for wheel in [start+41,start+79,start+231,start+269]:
        disk(Vector2(wheel,0),16,INK)
        disk(Vector2(wheel,0),8,Color("#7593a0"))
        disk(Vector2(wheel,0)+Vector2.RIGHT.rotated(time*6)*5,2,PAPER)
    box(Rect2(start+18,-18,284,21),INK,8)
    box(Rect2(start+36,-113,140,15),STEEL,5)
    box(Rect2(start,-104,284 if front else 339,98),VERMILION,16,INK,5)
    if front:
        var shell := PackedVector2Array([Vector2(x-100,-101),Vector2(x-67,-101),
            Vector2(x-45,-94),Vector2(x-9,-52),Vector2(x,-33),Vector2(x,-18),
            Vector2(x-13,-8),Vector2(x-100,-8)])
        draw_colored_polygon(shell,VERMILION)
        stroke(shell,INK,5)
        draw_rect(Rect2(x-113,-96,38,84),VERMILION)
    var length := 257 if front else 333
    draw_rect(Rect2(start+3,-87,length,57),IVORY)
    draw_rect(Rect2(start+3,-26,length,5),Color("#ffc15e"))
    for i in range(5 if front else 7):
        var wx := start+14+46*i
        if i == 1 or i == 5:
            box(Rect2(wx-4,-89,42,75),Color("#b52a30"),5)
            for u in [0,19]:
                box(Rect2(wx+u,-79,15,35),GLASS,4)
        else:
            box(Rect2(wx,-79,35,35),GLASS,6)
            draw_colored_polygon([Vector2(wx+4,-74),Vector2(wx+27,-74),Vector2(wx+4,-51)],Color("#538499"))
    if front:
        draw_colored_polygon([Vector2(x-79,-87),Vector2(x-55,-87),Vector2(x-17,-42),Vector2(x-79,-42)],GLASS)
        draw_colored_polygon([Vector2(x-73,-81),Vector2(x-58,-81),Vector2(x-44,-64),Vector2(x-73,-53)],Color("#80bfcb"))
        disk(Vector2(x-19,-27),14,INK)
        disk(Vector2(x-19,-27),10,YELLOW)
        disk(Vector2(x-19,-27),6,PAPER)
        disk(Vector2(x-19,-27),23+2*sin(time*3),Color(YELLOW,0.19))
