package ui;

import js.html.PointerEvent;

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
			case IntGrid: "IntGrids";
			case Tiles, AutoLayer: "Walls";
		}
	}

	public function groupRows() {
		var layers = editor.jLayerList;
		for(name in ["Entities", "IntGrids", "Walls"]) {
			var rows = layers.children('li.layer[data-group="$name"]');
			if( rows.length==0 )
				continue;

			var state = settings.makeStateId(LayerGroupCollapsed, name);
			var header = new J('<li class="layerGroup"><button type="button"><span class="label"></span><span class="current"></span><span class="count"></span></button></li>');
			var button = header.find("button");
			header.attr("data-group",name);
			button.find(".label").text(name);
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

	function bindEdge(edge:js.html.Element, horizontal:Bool) {
		var id:Settings.UiState = horizontal ? LayerPanelWidth : LayerPanelHeight;
		var pointer:Null<Int> = null;
		var start = 0;
		var size = 0;
		var changed = false;
		var pending = false;
		function position(ev:PointerEvent) return horizontal ? ev.clientX : ev.clientY;

		edge.addEventListener("pointerdown", (ev:PointerEvent)->{
			if( ev.button!=0 || pointer!=null ) return;
			ev.preventDefault();
			pointer = ev.pointerId;
			edge.setPointerCapture(ev.pointerId);
			start = position(ev);
			size = horizontal ? panel.offsetWidth : list.offsetHeight;
			changed = false;
			edge.classList.add("dragging");
		});
		edge.addEventListener("pointermove", (ev:PointerEvent)->{
			if( ev.pointerId!=pointer ) return;
			var next = bounded(size + position(ev) - start, horizontal);
			if( next==(horizontal ? width : height) ) return;
			if( horizontal ) width = next; else height = next;
			changed = true;
			if( !pending ) {
				pending = true;
				js.Browser.window.requestAnimationFrame(_->{
					pending = false;
					if( !editor.destroyed && pointer!=null )
						editor.onAppResize();
				});
			}
		});
		edge.addEventListener("lostpointercapture", (ev:PointerEvent)->{
			if( ev.pointerId!=pointer ) return;
			pointer = null;
			edge.classList.remove("dragging");
			if( changed && !editor.destroyed ) {
				settings.setUiStateInt(id, horizontal ? width : height);
				editor.onAppResize();
			}
		});
		edge.addEventListener("dblclick", _->{
			if( horizontal ) width = 300; else height = 0;
			settings.deleteUiState(id);
			editor.onAppResize();
		});
	}
}
