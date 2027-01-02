extends SceneTree
# Record actual visible draw calls and exercise the real GUI event dispatcher.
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
func frame(ui):
    ui.queue_redraw()
    await process_frame
    await process_frame
func mouse(ui,pos:Vector2,button:int,pressed:bool):
    var event:=InputEventMouseButton.new()
    event.button_index=button
    event.pressed=pressed
    event.position=pos+ui.origin
    ui._gui_input(event)
func drag(ui,from:Vector2,to:Vector2):
    mouse(ui,from,MOUSE_BUTTON_LEFT,true)
    var event:=InputEventMouseMotion.new()
    event.position=to+ui.origin
    event.relative=to-from
    event.button_mask=MOUSE_BUTTON_MASK_LEFT
    ui._gui_input(event)
    mouse(ui,to,MOUSE_BUTTON_LEFT,false)
func click(ui,pos:Vector2):
    mouse(ui,pos,MOUSE_BUTTON_LEFT,true)
    mouse(ui,pos,MOUSE_BUTTON_LEFT,false)
func touch(ui,pos:Vector2,pressed:bool):
    var event:=InputEventScreenTouch.new()
    event.index=0
    event.pressed=pressed
    event.position=(pos+ui.origin)*Vector2(root.size)/ui.size
    Input.parse_input_event(event)
    await frame(ui)
func touch_drag(ui,from:Vector2,to:Vector2):
    await touch(ui,from,true)
    var event:=InputEventScreenDrag.new()
    event.index=0
    event.position=(to+ui.origin)*Vector2(root.size)/ui.size
    event.relative=(to-from)*Vector2(root.size)/ui.size
    Input.parse_input_event(event)
    await frame(ui)
    await touch(ui,to,false)
func run():
    var ui=TraceMain.new()
    root.add_child(ui)
    ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    ui.set_process(false)
    ui.audio.enabled=false
    ui.stats=Stats.new("user://shift_list_"+str(Time.get_ticks_usec())+".cfg")
    var min_font:=INF
    var min_touch:=INF
    for px:Vector2i in [Vector2i(320,568),Vector2i(393,659),Vector2i(393,852)]:
        root.size=px
        await frame(ui)
        ui.progress_data={"completed":18,"unlocked":19,"best":{"1":{"score":300,"stars":3},"18":{"score":800,"stars":2}}}
        ui.selected_level=19
        ui._show_screen("menu")
        ui._show_screen("levels")
        await frame(ui)
        var view:Rect2=ui._shift_view()
        expect(view.encloses(ui._shift_hit_rect(19)),"selected shift scrolled into full view")
        expect(ui.buttons.has("19"),"current shift is actionable")
        expect(not ui.buttons.has("20"),"locked shift 20 absent from hit registry")
        var visible_titles:Array=ui.captured.filter(func(item):return item.text==Levels.TITLES[18] and view.encloses(item.rect))
        expect(visible_titles.size()==1,"selected title 19 shown initially")
        var scroll_before:float=ui.shift_scroll
        var locked_rect:Rect2=ui._shift_hit_rect(20)
        if not view.encloses(locked_rect):
            ui._set_shift_scroll(ui._shift_scroll_max())
            await frame(ui)
            locked_rect=ui._shift_hit_rect(20)
        expect(view.encloses(locked_rect),"final locked shift visible at bottom")
        click(ui,locked_rect.get_center())
        expect(ui.mode=="levels" and ui.selected_level==19,"locked final shift ignored")
        ui._set_shift_scroll(-5000.0)
        expect(ui.shift_scroll==0.0,"negative scroll clamped")
        await frame(ui)
        var original_progress:Dictionary=ui.progress_data.duplicate(true)
        var original_stats:bool=ui.stats.played(1)
        var origin_row:Rect2=ui._shift_hit_rect(2)
        expect(view.encloses(origin_row),"visible unlocked row at top")
        mouse(ui,origin_row.get_center(),MOUSE_BUTTON_LEFT,true)
        expect(ui.mode=="levels","press alone never starts a shift")
        var motion:=InputEventMouseMotion.new()
        motion.position=origin_row.get_center()+ui.origin+Vector2(0,-110)
        motion.relative=Vector2(0,-110)
        motion.button_mask=MOUSE_BUTTON_MASK_LEFT
        ui._gui_input(motion)
        mouse(ui,origin_row.get_center()+Vector2(0,-110),MOUSE_BUTTON_LEFT,false)
        expect(ui.mode=="levels" and ui.shift_scroll>0.0 and ui.selected_level==19,"drag from unlocked row scrolls without accidental click")
        expect(ui.progress_data==original_progress and ui.stats.played(1)==original_stats,"scroll does not affect save")
        ui._set_shift_scroll(0.0)
        await frame(ui)
        var seen:Dictionary={}
        var seen_numbers:Dictionary={}
        var scroll_values:=[]
        for i in range(40):
            await frame(ui)
            var viewport:Rect2=Rect2(-ui.origin,ui.size)
            var title_rects:Array[Rect2]=[]
            var hit_rects:Array[Rect2]=[]
            for n in range(1,21):
                var rect:Rect2=ui._shift_hit_rect(n)
                var actionable:=view.encloses(rect) and n<=19
                expect(ui.buttons.has(str(n))==actionable,"only fully visible unlocked rows registered %d"%n)
                if not view.encloses(rect): continue
                expect(viewport.encloses(rect),"visible row fits full viewport")
                if actionable:
                    expect(ui.buttons[str(n)]==rect,"real hit target matches visible row")
                    for previous in hit_rects: expect(not previous.intersects(rect),"row buttons never overlap")
                    hit_rects.append(rect)
                    min_touch=minf(min_touch,rect.size.y*float(px.x)/ui.size.x)
                var titles:Array=ui.captured.filter(func(item):return item.text==Levels.TITLES[n-1] and rect.encloses(item.rect))
                expect(titles.size()==1,"visible exact title drawn once at %d"%n)
                if titles.size()==1:
                    var item:Dictionary=titles[0]
                    expect(view.encloses(item.rect),"exact title fully visible in scroll view")
                    expect(item.color==(ui.INK if n<=19 else ui.MUTED),"locked/unlocked name styling")
                    min_font=minf(min_font,float(item.height)*float(px.x)/ui.size.x)
                    for previous in title_rects: expect(not previous.intersects(item.rect),"visible titles never overlap")
                    title_rects.append(item.rect)
                    seen[n]=true
                var markers:Array=ui.captured.filter(func(item):return item.text==("%02d"%n) and rect.encloses(item.rect))
                expect(markers.size()==1,"real numbered marker drawn at %d"%n)
                if markers.size()==1: seen_numbers[n]=true
            var old:float=ui.shift_scroll
            scroll_values.append(old)
            if ui.shift_scroll>=ui._shift_scroll_max()-0.01: break
            mouse(ui,view.get_center(),MOUSE_BUTTON_WHEEL_DOWN,true)
            expect(ui.shift_scroll>old,"mouse wheel down advances scroll")
        expect(seen.size()==20 and seen_numbers.size()==20,"all 20 names and numbers reachable through scroll")
        expect(ui.shift_scroll==ui._shift_scroll_max(),"wheel can reach and clamp bottom")
        var max_scroll:float=ui.shift_scroll
        mouse(ui,view.get_center(),MOUSE_BUTTON_WHEEL_DOWN,true)
        expect(ui.shift_scroll==max_scroll,"wheel beyond bottom clamped")
        mouse(ui,view.get_center(),MOUSE_BUTTON_WHEEL_UP,true)
        expect(ui.shift_scroll<max_scroll,"wheel up scrolls backward")
        ui._set_shift_scroll(0.0)
        await frame(ui)
        var rect:Rect2=ui._shift_hit_rect(2)
        var point:Vector2=rect.get_center()
        mouse(ui,point,MOUSE_BUTTON_LEFT,true)
        expect(ui.mode=="levels","second press still does not activate")
        mouse(ui,point+Vector2(3,3),MOUSE_BUTTON_LEFT,false)
        expect(ui.mode=="playing" and ui.selected_level==2,"small tap jitter opens correct unlocked shift")
        ui._show_screen("levels")
        ui.progress_data={"completed":0,"unlocked":1,"best":{}}
        ui.selected_level=1
        ui._show_screen("menu")
        ui._show_screen("levels")
        await frame(ui)
        expect(ui.shift_scroll==0.0 and ui.buttons.has("1") and not ui.buttons.has("2"),"new profile only shift1 actionable and no stale scroll")
        click(ui,ui._shift_hit_rect(2).get_center())
        expect(ui.mode=="levels" and ui.selected_level==1,"locked shift2 not actionable in new profile")
        var first_pos:Vector2=ui._shift_hit_rect(1).get_center()
        await touch(ui,first_pos,true)
        expect(ui.mode=="levels","real touch-down does not start shift")
        await touch(ui,first_pos,false)
        expect(ui.mode=="playing" and ui.selected_level==1,"fresh profile can start first shift through touchscreen emulation")
        ui._show_screen("levels")
        await frame(ui)
        await touch_drag(ui,first_pos,first_pos-Vector2(0,100))
        expect(ui.mode=="levels" and ui.shift_scroll>0.0,"actual touch drag scrolls without starting shift")
        print("SHIFT LIST QA ",px," logical ",ui.size," scroll visits ",scroll_values.size()," titles ",seen.size())
    expect(min_touch>=44.0,"visible row height >= 44 physical px at smallest viewport")
    expect(min_font>=14.0,"all titles at least 14 physical px")
    print("INDEPENDENT SHIFT LIST QA ",checks," checks, ",failures," failures. Smallest touch height ",min_touch,"px; title font ",min_font,"px")
    ui.queue_free()
    quit(1 if failures else 0)
