package ui;

import data.def.TilesetDef;

/** Search the active atlas. The original picker stays mounted, including zoom and pan. */
class TileSearch {
	static inline var ROW = 36;
	final td:TilesetDef;
	final atlas:js.html.CanvasElement;
	final pick:Int->Void;
	final input:QuickSearch;
	final results:J;
	final viewport:J;
	final content:J;
	var index:Null<Array<String>>;
	var matches:Array<Int> = [];
	var active = 0;
	var firstRendered = -1;
	var lastRendered = -1;

	public function new(parent:J, td:TilesetDef, atlas:js.html.CanvasElement, pick:Int->Void) {
		this.td = td;
		this.atlas = atlas;
		this.pick = pick;
		parent.addClass("searchableTiles");
		input = new QuickSearch(false, null);
		input.jWrapper.prependTo(parent);
		input.jSearch.attr("placeholder","Search tiles by name, tag or #ID...");
		input.jSearch.attr("aria-label","Search tiles");
		input.jSearch.attr("title","Search Custom Data, enum tags, tileset name or tile ID");
		results = new J('<div class="tileSearchResults"><div role="status"></div><div class="tileHits"><div></div></div></div>').appendTo(parent);
		results.hide();
		viewport = results.find(".tileHits");
		content = viewport.children();
		viewport.scroll(_->render());
		input.onSearch = filter;
		// Metadata can be edited in another panel while this picker stays mounted.
		input.jSearch.focus(_->{
			index = null;
			if( input.jSearch.val()!="" ) input.run();
		});
		input.jSearch.keydown(ev->{
			if( matches.length==0 || ev.keyCode==229 ) return;
			switch ev.key {
				case "Enter": choose(matches[active]);
				case "ArrowUp", "ArrowDown":
					active = M.iclamp(active + (ev.key=="ArrowUp" ? -1 : 1),0,matches.length-1);
					var top = active*ROW;
					var y = viewport.scrollTop();
					var h = viewport.innerHeight();
					if( top<y ) viewport.scrollTop(top);
					else if( top+ROW>y+h ) viewport.scrollTop(top+ROW-h);
					render(true);
				case _: return;
			}
			ev.preventDefault();
			ev.stopPropagation();
		});
	}

	function choose(id:Int) {
		input.clear();
		input.jSearch.blur();
		pick(id);
	}

	// LDtk has no mandatory per-cell name. Build once, only if a search actually runs.
	// Invert sparse tag lists instead of looking through every enum value for every cell.
	function buildIndex() {
		index = [];
		var prefix = td.identifier.toLowerCase()+" #";
		for(id in 0...td.cWid*td.cHei) {
			var data = td.getTileCustomData(id);
			index.push(prefix+id+(data==null ? "" : "\n"+data.toLowerCase()));
		}
		for(tag=>ids in td.enumTags)
			for(id in ids.keys())
				if( id>=0 && id<index.length )
					index[id] += "\n"+tag.toLowerCase();
	}

	function filter(raw:String) {
		var query = JsTools.cleanUpSearchString(raw);
		matches = [];
		active = 0;
		results.parent().toggleClass("filteringTiles",query!="");
		if( query=="" ) {
			results.hide();
			content.empty();
			return;
		}
		if( index==null ) buildIndex();
		for(id in 0...index.length)
			if( index[id].indexOf(query)>=0 )
				matches.push(id);

		results.show();
		results.children("[role=status]").text(matches.length==0 ? "No matching tiles" : matches.length+" / "+index.length+" tiles");
		content.height(matches.length*ROW);
		viewport.scrollTop(0);
		render(true);
	}

	// Only materialize the visible rows plus a small buffer, even for an atlas-wide hit.
	public function render(force=false) {
		if( matches.length==0 ) {
			content.empty();
			return;
		}
		var y = viewport.scrollTop();
		var first = M.imax(0, M.floor(y/ROW)-3);
		var last = M.imin(matches.length, M.ceil((y+viewport.innerHeight())/ROW)+3);
		if( !force && first==firstRendered && last==lastRendered ) return;
		firstRendered = first;
		lastRendered = last;
		content.empty();
		for(i in first...last) {
			var id = matches[i];
			var row = new J('<button type="button" class="tileHit" tabindex="-1"><canvas width="28" height="28"></canvas><span></span><small></small></button>');
			row.attr("data-tile-id",id).toggleClass("current", i==active);
			row.css("top",i*ROW+"px").height(ROW);
			var data = td.getTileCustomData(id);
			var parts = td.getAllTagsAt(id);
			if( data!=null && StringTools.trim(data)!="" ) parts.unshift(data);
			var label = parts.length>0 ? parts.join(" · ") : td.identifier;
			row.find("span").text(label);
			row.find("small").text("#"+id);
			row.attr("title",label+"  ("+td.identifier+" #"+id+")");
			var preview:js.html.CanvasElement = cast row.find("canvas").get(0);
			var ctx = preview.getContext2d();
			ctx.imageSmoothingEnabled = false;
			if( atlas.width>0 && atlas.height>0 )
				ctx.drawImage(atlas,td.getTileSourceX(id),td.getTileSourceY(id),td.tileGridSize,td.tileGridSize,0,0,28,28);
			row.click(_->choose(id));
			row.appendTo(content);
		}
	}
}
