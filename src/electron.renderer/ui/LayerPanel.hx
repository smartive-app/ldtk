package ui;

import js.html.MouseEvent;

/** Presentation only. Never reorder the project's layers, visibility or shortcut indices. */
class LayerPanel {
	final editor:Editor;
	final panel:js.html.Element;
	final list:js.html.Element;
	final settings:Settings;
	var width:Int;
	var height:Int;

	public function new(editor:Editor) {
		this.editor = editor;
		settings = App.ME.settings;
		panel = editor.jMainPanel.get(0);
		list = editor.jLayerList.get(0);
		width = settings.getUiStateInt(LayerPanelWidth, null, 300);
		height = settings.getUiStateInt(LayerPanelHeight); // Zero keeps the compact, content-sized default.
		bindEdge(panel.querySelector(".resizeWidth"), true);
		bindEdge(panel.querySelector(".resizeHeight"), false);
		layout();
	}

	public static function groupName(type:ldtk.Json.LayerType):String {
		return switch type {
			case Entities: "Entities";
			case IntGrid, Tiles, AutoLayer: "Walls";
		}
	}

	public function groupRows() {
		var layers = editor.jLayerList;
		// Select all terrain rows in one pass so interleaved types keep project order.
		for(name in ["Entities", "Walls"]) {
			var rows = layers.children('li.layer[data-group="$name"]');
			if( rows.length==0 )
				continue;

			var state = settings.makeStateId(LayerGroupCollapsed, name);
			var header = new J('<li class="layerGroup"><button type="button"><span class="label"></span><span class="current"></span><span class="count"></span></button></li>');
			var button = header.find("button");
			header.attr("data-group",name);
			button.find(".label").text(name=="Walls" ? "IntGrids + Walls" : name);
			button.find(".count").text(Std.string(rows.length));
			button.find(".current").text(rows.filter(".active").find(".name").text());
			header.appendTo(layers);
			rows.appendTo(layers);

			function fold(collapsed:Bool) {
				button.attr("aria-expanded", collapsed ? "false" : "true");
				rows.toggleClass("layerFolded", collapsed);
			}
			fold(settings.getUiStateBool(state, editor.project));
			button.click(ev->{
				var collapsed = button.attr("aria-expanded")=="true";
				fold(collapsed);
				settings.setUiStateBool(state, collapsed, editor.project);
			});
		}
	}

	function bounded(value:Int, horizontal:Bool):Int {
		var win = js.Browser.window;
		var max = horizontal
			? M.imin(560, Std.int(win.innerWidth * 0.5))
			: M.imin(720, M.imin(Std.int(win.innerHeight * 0.65), M.imax(64, Std.int(win.innerHeight)-260)));
		return M.iclamp(value, M.imin(horizontal ? 280 : 96, max), max);
	}

	// Clamp only the displayed size when the window changes. Returning to a large screen
	// should restore the preferred dimensions without writing settings on every resize.
	public function layout() {
		js.Browser.document.body.style.setProperty("--editor-panel-width", bounded(width,true)+"px");
		list.style.maxHeight = bounded(height>0 ? height : 250, false)+"px";
		list.style.height = height>0 ? list.style.maxHeight : "auto";
	}

	var endDrag:Null<Void->Void>;

	public function dispose() {
		if( endDrag!=null ) endDrag();
	}

	function bindEdge(edge:js.html.Element, horizontal:Bool) {
		var id:Settings.UiState = horizontal ? LayerPanelWidth : LayerPanelHeight;
		var win = js.Browser.window;
		function position(ev:MouseEvent) return horizontal ? ev.clientX : ev.clientY;

		edge.addEventListener("mousedown", (ev:MouseEvent)->{
			if( ev.button!=0 || endDrag!=null ) return;
			ev.preventDefault();
			ev.stopPropagation();
			var start = position(ev);
			var size = horizontal ? panel.offsetWidth : list.offsetHeight;
			var changed = false;
			var frame:Null<Int> = null;

			function move(e:MouseEvent) {
				if( position(e)==start && !changed ) return;
				var next = bounded(size + position(e) - start, horizontal);
				if( next==(horizontal ? width : height) ) return;
				if( horizontal ) width = next; else height = next;
				changed = true;
				if( frame==null )
					frame = win.requestAnimationFrame(_->{
						frame = null;
						if( !editor.destroyed ) editor.onAppResize();
					});
			}
			function up(e:MouseEvent) {
				if( e.button!=0 ) return;
				move(e);
				endDrag();
			}
			endDrag = ()->{
				win.removeEventListener("mousemove", move, true);
				win.removeEventListener("mouseup", up, true);
				win.removeEventListener("blur", endDrag);
				endDrag = null;
				if( frame!=null ) win.cancelAnimationFrame(frame);
				edge.classList.remove("dragging");
				if( changed && !editor.destroyed ) {
					settings.setUiStateInt(id, horizontal ? width : height);
					editor.onAppResize();
				}
			};

			// A fast drag can cross the WebGL canvas before the edge follows the mouse.
			// Listen on the window until release, even if Electron changes the target.
			edge.classList.add("dragging");
			win.addEventListener("mousemove", move, true);
			win.addEventListener("mouseup", up, true);
			win.addEventListener("blur", endDrag);
		});
		edge.addEventListener("dblclick", _->{
			if( horizontal ) width = 300; else height = 0;
			settings.deleteUiState(id);
			editor.onAppResize();
		});
	}
}
