extends SceneTree
# Trace real draw calls without replacing their rendering.
class TraceMain extends "res://scripts/main.gd":
    var captured: Array = []
    func _draw() -> void:
        captured.clear()
        super._draw()
    func label(content: String,p:Vector2,height:int,color:Color=INK,weight:int=700,max_width:float=0,align:=HORIZONTAL_ALIGNMENT_CENTER)->void:
        var font := face(weight)
        var width := font.get_string_size(content,HORIZONTAL_ALIGNMENT_LEFT,-1,height).x
        if max_width>0 and width>max_width:
            height=floori(height*max_width/width)
            width=font.get_string_size(content,HORIZONTAL_ALIGNMENT_LEFT,-1,height).x
        var left := p.x if align==HORIZONTAL_ALIGNMENT_LEFT else (p.x-width if align==HORIZONTAL_ALIGNMENT_RIGHT else p.x-width*0.5)
        var box := Rect2(Vector2(left,p.y-font.get_height(height)*0.5),Vector2(width,font.get_height(height)))
        captured.append({"text":content,"pos":p,"rect":box,"height":height,"color":color})
        super.label(content,p,height,color,weight,max_width,align)
const Levels=preload("res://scripts/levels.gd")
const Stats=preload("res://scripts/play_stats.gd")
var checks:=0
var failures:=0
func _initialize(): run.call_deferred()
func expect(ok:bool, msg:String):
    checks+=1
    if not ok:
        failures+=1
        if failures<=15: push_error(msg)
func run():
    var ui=TraceMain.new()
    root.add_child(ui)
    ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    ui.set_process(false)
    ui.audio.enabled=false
    ui.stats=Stats.new("user://grid_test_"+str(Time.get_ticks_usec())+".cfg")
    var min_height := INF
    for px:Vector2i in [Vector2i(320,568),Vector2i(393,659),Vector2i(393,852)]:
        root.size=px
        await process_frame
        await process_frame
        ui.progress_data={"completed":6,"unlocked":7,"best":{}}
        ui.selected_level=7
        ui._show_screen("levels")
        await process_frame
        await process_frame
        var extent:=Rect2(-ui.origin,ui.size)
        expect(ui.captured.size()>=60,"captured actual full grid draw")
        expect(ui.size.x>=720.0 and ui.size.y>=1280.0,"logical extent fills reference grid")
        print("GRID PHYSICAL ",px," logical ",ui.size," origin ",ui.origin," labels ",ui.captured.size())
        var rects:Array[Rect2]=[]
        var titles:Array[Rect2]=[]
        for n in range(1,21):
            var pos:Vector2=ui._shift_position(n)
            var hit:Rect2=ui._shift_hit_rect(n)
            var lines:PackedStringArray=ui._shift_title_lines(n)
            expect(" ".join(lines)==Levels.TITLES[n-1],"exact title preserved at %d" % n)
            expect(lines.size()>=1 and lines.size()<=2,"one or two lines at %d" % n)
            var numbers:Array=ui.captured.filter(func(item):return item.text==("%02d"%n) and item.pos==pos)
            expect(numbers.size()==1,"real rendered numbered marker %d"%n)
            expect(extent.encloses(hit),"complete target fits screen at %d"%n)
            expect(ui.buttons.has(str(n))==(n<=7),"only unlocked buttons registered at %d"%n)
            if n<=7: expect(ui.buttons[str(n)]==hit,"real full card hit region at %d"%n)
            for previous in rects: expect(not previous.intersects(hit),"grid hit targets do not overlap at %d" % n)
            rects.append(hit)
            for i in range(lines.size()):
                var label_pos:=pos+Vector2(0,103 if lines.size()==1 else 87+34*i)
                var matches:Array=ui.captured.filter(func(item):return item.text==lines[i] and item.pos==label_pos)
                expect(matches.size()==1,"actual rendered title line %d/%d"%[n,i])
                if matches.size()!=1: continue
                var item:Dictionary=matches[0]
                expect(extent.encloses(item.rect),"title fully visible %d/%d"%[n,i])
                expect(item.color==(ui.INK if n<=7 else ui.MUTED),"locked vs unlocked title state %d"%n)
                expect(item.rect.position.y>pos.y+50.0,"title below number and star row %d"%n)
                for previous in titles: expect(not previous.intersects(item.rect),"visible title lines never overlap %d"%n)
                titles.append(item.rect)
                min_height=minf(min_height,float(item.height)*float(px.x)/ui.size.x)
        var locked_click:=InputEventMouseButton.new()
        locked_click.button_index=MOUSE_BUTTON_LEFT
        locked_click.pressed=true
        locked_click.position=ui._shift_position(8)+ui.origin+Vector2(0,103)
        ui._gui_input(locked_click)
        expect(ui.mode=="levels" and ui.selected_level==7,"click locked title cannot start anything")
        var unlocked_click:=InputEventMouseButton.new()
        unlocked_click.button_index=MOUSE_BUTTON_LEFT
        unlocked_click.pressed=true
        unlocked_click.position=ui._shift_position(6)+ui.origin+Vector2(0,103)
        ui._gui_input(unlocked_click)
        expect(ui.mode=="playing" and ui.selected_level==6,"click unlocked title opens correct shift")
    print("INDEPENDENT SHIFT GRID QA ",checks," checks, ",failures," failures, smallest physical title size ",min_height,"px")
    ui.queue_free()
    quit(1 if failures else 0)
